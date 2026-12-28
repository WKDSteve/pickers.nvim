---@module 'pickers.native.preview'
---@brief The preview of the native engine's list: one window, one buffer, filled for the row under the cursor.
---@description
--- A preview is described by a `Pickers.PreviewSpec` (`pickers.preview_modes`): a `file` (with a `line` to put
--- in view) or `lines` (with a filetype to highlight them by).
---
--- - **One buffer**, the one the window was mounted with, is refilled for every row. No file is ever loaded as
---   a buffer: no swap file, no autocommands of a filetype, no language server for a file that was only looked at.
--- - **A file is read off the main loop** (`vim.uv`), at most `max_bytes` of it (1 MB), and every line is cut to
---   `max_line_len` characters (2000): a minified bundle or a dump costs a bounded redraw. A file with a NUL in
---   its head is not shown as text.
--- - **A picture or a PDF** is drawn into the window by images.nvim, when `pickers.integrations.images` says it
---   can; else it is treated like any other file.
--- - **The first preview is shown at once, the following ones after `debounce_ms`** (40): holding a key down
---   reads the file of the row it stops on, not of every row it passes.
---
--- A read that comes back after the cursor has moved on is dropped.

local api = vim.api
local uv = vim.uv

local M = {}

local ns = api.nvim_create_namespace("pickers_native_preview")

local DEFAULTS = { max_bytes = 1024 * 1024, max_line_len = 2000, debounce_ms = 40 }

---@class Pickers.Native.PreviewOpts
---@field max_bytes integer?
---@field max_line_len integer?
---@field debounce_ms integer?

---@class Pickers.Native.Preview
---@field show fun(spec: Pickers.PreviewSpec|nil, title?: string, now?: boolean)
---@field scroll fun(delta: integer, sideways: boolean?)
---@field close fun()
---@field pending fun(): boolean

---`text` cut to `max` bytes, between two characters.
---@param text string
---@param max integer
---@return string
local function clip(text, max)
  if #text <= max then return text end
  local cut = max
  for _ = 1, 3 do
    local b = text:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return text:sub(1, cut)
end

---The head of a file as lines a buffer takes.
---@param data string
---@param max_line_len integer
---@param whole boolean The data is the whole file (else its last line may be half a line: it is dropped).
---@return string[]
function M.to_lines(data, max_line_len, whole)
  local lines = vim.split(data, "\n", { plain = true })
  if #lines > 1 and (lines[#lines] == "" or not whole) then lines[#lines] = nil end
  for i, line in ipairs(lines) do
    if line:sub(-1) == "\r" then line = line:sub(1, -2) end
    lines[i] = clip(line, max_line_len)
  end
  return lines
end

---How a file is opened for reading. Never blocking where the system has that: an open of a named pipe waits
---for a writer, and it waits on one of libuv's four workers, which every file access of the editor shares.
---@type integer|string
local OPEN_FLAGS = "r"
do
  local c = uv.constants or {}
  if c.O_RDONLY and c.O_NONBLOCK then OPEN_FLAGS = c.O_RDONLY + c.O_NONBLOCK end
end

---@param stat { type: string }
---@return string|nil why  nil: a file that can be read
local function not_a_file(stat)
  if stat.type == "file" then return nil end
  return stat.type == "directory" and "a directory" or ("a " .. stat.type)
end

---Read the first `max` bytes of `path`, off the main loop. What is not a regular file (a directory, a named
---pipe, a device) is never opened: it is asked for its kind first.
---@param path string
---@param max integer
---@param done fun(err: string|nil, data: string|nil, size: integer|nil)  Called on the main loop.
local function read_head(path, max, done)
  local function finish(...)
    local args = vim.F.pack_len(...)
    vim.schedule(function()
      done(vim.F.unpack_len(args))
    end)
  end
  uv.fs_stat(path, function(kind_err, kind)
    if kind_err or not kind then return finish(kind_err or "cannot stat") end
    local why = not_a_file(kind)
    if why then return finish(why) end
    uv.fs_open(path, OPEN_FLAGS, 292, function(open_err, fd)
      if open_err or not fd then return finish(open_err or "cannot open") end
      -- again on what was opened: the path may name something else by now
      uv.fs_fstat(fd, function(stat_err, stat)
        if stat_err or not stat then
          uv.fs_close(fd)
          return finish(stat_err or "cannot stat")
        end
        why = not_a_file(stat)
        if why then
          uv.fs_close(fd)
          return finish(why)
        end
        uv.fs_read(fd, math.min(stat.size, max), 0, function(read_err, data)
          uv.fs_close(fd)
          if read_err then return finish(read_err) end
          finish(nil, data or "", stat.size)
        end)
      end)
    end)
  end)
end

---@param win integer  The preview window.
---@param opts? Pickers.Native.PreviewOpts
---@return Pickers.Native.Preview
function M.new(win, opts)
  local cfg = vim.tbl_extend("force", DEFAULTS, opts or {})
  local buf = api.nvim_win_get_buf(win)
  local generation = 0
  local shown_once = false
  local pending ---@type table|nil  # `lib.nvim.debounce` handle, made with the first row that waits
  local waiting ---@type { spec: Pickers.PreviewSpec|nil, title: string|nil }|nil
  local picture = false
  local closed = false

  ---@diagnostic disable-next-line: missing-fields
  local preview = {} ---@type Pickers.Native.Preview

  local function alive()
    return not closed and api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(buf)
  end

  ---@param title string|nil
  local function set_title(title)
    if title and api.nvim_win_get_config(win).relative ~= "" then
      pcall(api.nvim_win_set_config, win, { title = " " .. title .. " " })
    end
  end

  local function drop_picture()
    if picture then
      picture = false
      require("pickers.integrations.images").clear()
    end
  end

  ---Fill the buffer.
  ---@param lines string[]
  ---@param ft string|nil  Highlight by this filetype.
  ---@param line integer|nil  Put this line in view and mark it.
  local function fill(lines, ft, line)
    if not alive() then return end
    api.nvim_set_option_value("modifiable", true, { buf = buf })
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    api.nvim_set_option_value("modifiable", false, { buf = buf })
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    -- highlighting without the filetype itself: its autocommands and plugins are for files one edits
    pcall(vim.treesitter.stop, buf)
    api.nvim_set_option_value("syntax", "", { buf = buf })
    if ft and ft ~= "" then
      local lang = vim.treesitter.language.get_lang(ft) or ft
      if not pcall(vim.treesitter.start, buf, lang) then
        api.nvim_set_option_value("syntax", ft, { buf = buf })
      end
    end
    if line and #lines > 0 then
      local row = math.max(1, math.min(math.floor(line), #lines))
      pcall(api.nvim_buf_set_extmark, buf, ns, row - 1, 0, { line_hl_group = "CursorLine" })
      require("pickers.preview_modes").show_line(win, row)
    else
      pcall(api.nvim_win_set_cursor, win, { 1, 0 })
    end
  end

  ---@param text string
  local function say(text)
    fill({ "", "  " .. text }, nil, nil)
  end

  ---@param spec Pickers.PreviewSpec
  ---@param ticket integer
  local function show_file(spec, ticket)
    local file = spec.file ---@cast file string
    read_head(file, cfg.max_bytes, function(err, data, size)
      if ticket ~= generation or not alive() then return end
      if err or not data then return say("no preview: " .. tostring(err)) end
      if data:sub(1, 1024):find("%z") then return say("binary file") end
      local whole = (size or 0) <= cfg.max_bytes
      local lines = M.to_lines(data, cfg.max_line_len, whole)
      local ok_ft, ft =
        pcall(vim.filetype.match, { filename = file, contents = vim.list_slice(lines, 1, 20) })
      if not ok_ft then ft = nil end
      fill(lines, ft, spec.line)
      if not whole then
        pcall(api.nvim_buf_set_extmark, buf, ns, math.max(0, #lines - 1), 0, {
          virt_lines = {
            {
              {
                ("… the first %d KB of %d"):format(cfg.max_bytes / 1024, size / 1024),
                "Comment",
              },
            },
          },
        })
      end
    end)
  end

  ---@param spec Pickers.PreviewSpec|nil
  ---@param title string|nil
  local function render(spec, title)
    if not alive() then return end
    generation = generation + 1
    local ticket = generation
    shown_once = true
    -- nothing to show (an empty list): not the title of what was shown last
    set_title(title or (type(spec) ~= "table" and "Preview" or nil))
    if type(spec) ~= "table" then
      drop_picture()
      return fill({}, nil, nil)
    end
    if spec.render then
      -- it may draw into the window and the buffer itself
      drop_picture()
      fill({}, nil, nil)
      api.nvim_set_option_value("modifiable", true, { buf = buf })
      local got = require("pickers.preview_modes").render(spec, win, buf)
      if not alive() then return end
      api.nvim_set_option_value("modifiable", false, { buf = buf })
      if not got then return end
      spec = got
    end
    if spec.lines then
      drop_picture()
      local lines = {}
      for _, line in ipairs(spec.lines) do
        -- a buffer line holds no line break
        for _, part in ipairs(vim.split(tostring(line), "\n", { plain = true })) do
          lines[#lines + 1] = clip(part, cfg.max_line_len)
        end
      end
      return fill(lines, spec.ft, spec.line)
    end
    if type(spec.file) ~= "string" or spec.file == "" then
      drop_picture()
      return fill({}, nil, nil)
    end
    local images = require("pickers.integrations.images")
    if images.available() and images.is_previewable(spec.file) then
      fill(images.is_pdf(spec.file) and { "", "  rendering the page…" } or {}, nil, nil)
      picture = true
      local accepted = images.preview(win, spec.file, {
        on_ready = function()
          if ticket == generation then fill({}, nil, nil) end
        end,
        on_done = function(ok)
          if ok or ticket ~= generation then return end
          drop_picture()
          show_file(spec, ticket)
        end,
      })
      if accepted then return end
    end
    drop_picture()
    show_file(spec, ticket)
  end

  local function drop_pending()
    if pending then pending.cancel() end
  end

  ---Show the preview `spec`. The first one, and one asked for with `now`, is shown at once; any other once
  ---no further one came for the time of the debounce: with a key held down, the row the cursor stops on.
  ---@param spec Pickers.PreviewSpec|nil
  ---@param title? string
  ---@param now? boolean
  function preview.show(spec, title, now)
    if closed then return end
    if now or not shown_once or cfg.debounce_ms <= 0 then
      drop_pending()
      waiting = nil
      return render(spec, title)
    end
    waiting = { spec = spec, title = title }
    pending = pending
      or require("lib.nvim.debounce").new(function()
        local last = waiting
        waiting = nil
        if last then render(last.spec, last.title) end
      end, cfg.debounce_ms)
    pending.call() -- the wait starts again with every row
  end

  ---Whether a preview is still waiting for its debounce.
  ---@return boolean
  function preview.pending()
    return waiting ~= nil
  end

  ---Scroll the preview by `delta` half pages, or half screens to the side.
  ---@param delta integer
  ---@param sideways boolean?
  function preview.scroll(delta, sideways)
    if not alive() or delta == 0 then return end
    local key = vim.keycode(delta > 0 and "<C-d>" or "<C-u>")
    if sideways then key = delta > 0 and "zL" or "zH" end
    api.nvim_win_call(win, function()
      for _ = 1, math.abs(delta) do
        pcall(vim.cmd.normal, { args = { key }, bang = true })
      end
    end)
  end

  function preview.close()
    if closed then return end
    drop_pending()
    waiting = nil
    generation = generation + 1
    drop_picture()
    closed = true
  end

  return preview
end

return M
