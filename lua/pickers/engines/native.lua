---@module 'pickers.engines.native'
---@brief Engine adapter: this plugin's own list (`pickers.native.view`), no picker library behind it.
---@description
--- Off unless `engine = "native"` is configured: "auto" never picks it.
---
--- It answers `pick_item` and the list handle of `lib.nvim.pick` (`list`) itself. Files, grep, smart, the
--- directory picker and the builtins are not its own yet: they are handed to the engine `native.fallback`
--- names ("auto": the first of telescope, fzf-lua, snacks that is installed), and `engine_name()` tells callers
--- that pick an engine's own implementation by name to take that one's.
---
--- The keys of a list beyond its own (`keys` of the call) are the action table `pickers.native.actions`: the
--- entry actions and the cheatsheet under their `keys.*` of the configuration, no engine configuration is
--- patched. The mouse is in the view (click, double click, wheel) and in `pickers.preview_mouse` (right click).
---
--- The preview of a list is `pickers.native.preview`: the modes of `pickers.preview_modes` (`previews`, `file`,
--- `preview` of `pick_item`), switched with `preview_toggle_key`.

local notify = require("lib.nvim.notify").create("[pickers.engines.native]")

---Why a list did not open, in words (`pickers.native.view.open`).
---@type table<string, string>
local NO_LIST = {
  no_core = "the native list needs lib.nvim with lib.nvim.pick.core",
  no_room = "the native list has no room: the editor is too small for its windows",
}

local M = {}

---@return boolean
function M.available()
  return require("pickers.native.view").available()
end

---The open list the cursor is in (its prompt or its rows), if any.
---@return Pickers.Native.View|nil
function M.current()
  return require("pickers.native.view").current()
end

---The engine that answers what this one does not have.
---@return table|nil mod
---@return string|nil name
function M.fallback()
  local cfg = require("pickers.config").get().native or {}
  local want = cfg.fallback
  if type(want) ~= "string" or want == "native" then want = "auto" end
  local mod, name = require("pickers.engines").probe(want)
  if mod == M then return nil, nil end
  return mod, name
end

---The name callers pick an engine's own implementation by: the fallback's, since this engine has none of those.
---@return string
function M.engine_name()
  local _, name = M.fallback()
  return name or "native"
end

---@param method string
---@return fun(opts: table): any
local function delegated(method)
  return function(opts)
    local mod = M.fallback()
    if not mod or type(mod[method]) ~= "function" then
      notify.error(
        ("%s is not the native engine's own yet and no other engine is installed"):format(method)
      )
      return
    end
    require("pickers.engines").ensure_mouse()
    return mod[method](opts)
  end
end

M.pick_files = delegated("pick_files")
M.live_grep = delegated("live_grep")
M.smart = delegated("smart")
M.pick_dir = delegated("pick_dir")

---@param item any
---@return string
local function item_text(item)
  if type(item) == "table" then return tostring(item.text) end
  return tostring(item)
end

---What the typed words are matched against.
---@param item any
---@return string
local function item_ordinal(item)
  if type(item) == "table" and item.ordinal then return tostring(item.ordinal) end
  return item_text(item)
end

---The name of a file for the title of its preview.
---@param spec Pickers.PreviewSpec|nil
---@return string|nil
local function file_title(spec)
  if spec and type(spec.file) == "string" then return vim.fn.fnamemodify(spec.file, ":t") end
  return nil
end

---The keys of a list: the action table first, then the caller's own, which win where both name a key.
---@param own Pickers.Native.Key[]
---@param close fun(view: Pickers.Native.View)  End the call as an action that was taken.
---@return Pickers.Native.Key[]
local function with_actions(own, close)
  local taken = {}
  for _, lhs_list in pairs((require("pickers.config").get().native or {}).keys or {}) do
    for _, lhs in ipairs(type(lhs_list) == "table" and lhs_list or { lhs_list }) do
      taken[lhs] = true
    end
  end
  for _, key in ipairs(own) do
    taken[key.key] = true
  end
  local keys = require("pickers.native.actions").keys({ close = close, taken = taken })
  vim.list_extend(keys, own)
  return keys
end

---The key of the caller that marks, beside those of the configuration.
---@param key string
---@return Pickers.Native.Key
local function mark_key(key)
  return {
    key = key,
    desc = "mark the row",
    fn = function(v)
      v.toggle_mark(1)
    end,
  }
end

---@param opts Pickers.PickItemOpts
---@return false|nil opened  false: nothing opened, `on_cancel` is told
---@return string|nil reason
function M.pick_item(opts)
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel)
  local view ---@type Pickers.Native.View|nil

  -- the preview: the modes of the call, else the file of an item
  local modes = require("pickers.preview_modes").new(opts)
  local preview ---@type (fun(item: any): Pickers.PreviewSpec|nil)|nil
  if modes then
    preview = function(item)
      return modes:spec(item)
    end
  else
    for _, item in ipairs(opts.items or {}) do
      if type(item) == "table" and item.file then
        preview = function(row)
          if type(row) == "table" and row.file then return { file = row.file, line = row.line } end
          return nil
        end
        break
      end
    end
  end

  ---@param v Pickers.Native.View
  ---@return Pickers.ItemEnv
  local function env_of(v)
    return { items = v.selection(), query = v.query() }
  end

  ---@type Pickers.Native.Key[]
  local keys = {}
  if opts.multi and opts.mark_key then keys[1] = mark_key(opts.mark_key) end
  for _, key in ipairs(opts.keys or {}) do
    keys[#keys + 1] = {
      key = key.key,
      desc = key.desc,
      fn = function(v)
        local env = env_of(v)
        outcome.take()
        v.close()
        -- after the close has settled, as the other engines do
        vim.schedule(function()
          key.run(env)
        end)
      end,
    }
  end
  if modes and modes.key then
    keys[#keys + 1] = {
      key = modes.key,
      desc = "next preview mode",
      quick = true,
      fn = function(v)
        modes:toggle()
        v.refresh_preview()
      end,
    }
  end

  local why
  view, why = require("pickers.native.view").open({
    items = opts.items,
    text = item_ordinal,
    format = item_text,
    preview = preview,
    preview_title = function(_, spec)
      if modes and not modes.callback then return modes:label() end
      return file_title(spec) or "Preview"
    end,
    title = opts.prompt,
    source = opts.prompt,
    query = opts.query,
    cursor = opts.cursor,
    multi = opts.multi == true,
    on_move = opts.on_move,
    keys = with_actions(keys, function(v)
      outcome.take()
      v.close()
    end),
    on_confirm = function(v)
      local env = env_of(v)
      if env.items[1] == nil then return end -- nothing to choose: the list stays open
      outcome.take()
      v.close()
      vim.schedule(function()
        opts.on_select(env.items[1], env)
      end)
    end,
    on_close = outcome.closed,
  })
  if not view then
    local reason = NO_LIST[why] or NO_LIST.no_core
    notify.error(reason)
    return require("pickers.engines.outcome").not_opened(outcome, reason)
  end
  if opts.on_open then
    opts.on_open(function()
      outcome.take()
      view.close()
    end, view.query)
  end
end

---The list of `lib.nvim.pick.list`, redrawn in place: `set_items` keeps the cursor and the marks by `key`,
---`append` adds rows to the open list, and a producer's rows show as they come.
---@param opts Lib.Pick.ListOpts
---@return Lib.Pick.Handle|nil
function M.list(opts)
  local ended = false -- the call has had its one end: a choice, a closing action, a dismissal, `close()`
  local stop_stream ---@type fun()|nil
  local view ---@type Pickers.Native.View|nil
  ---@diagnostic disable-next-line: missing-fields
  local handle = {} ---@type Lib.Pick.Handle

  local function stop()
    if stop_stream then
      pcall(stop_stream)
      stop_stream = nil
    end
  end

  local outcome = require("pickers.engines.outcome").new(function()
    if ended then return end
    ended = true
    stop()
    if opts.on_cancel then opts.on_cancel() end
  end)

  -- the places of the rows, asked by the item itself
  local places ---@type Lib.Pick.Places|nil
  if opts.location then
    local ok, place = pcall(require, "lib.nvim.pick.engines.place")
    places = ok and place.new(opts.location, function(item)
      return item
    end) or nil
  end

  ---@param v Pickers.Native.View
  ---@return Lib.Pick.Selection
  local function selection(v)
    local current = v.current()
    local marked = opts.marks ~= false and v.marked() or {}
    local items = marked
    if #items == 0 then items = current ~= nil and { current } or {} end
    return { current = current, marked = marked, items = items }
  end

  ---End the call without `on_cancel`, close the windows.
  ---@param v Pickers.Native.View
  local function finish(v)
    ended = true
    stop()
    outcome.take()
    v.close()
  end

  ---@type Pickers.Native.Key[]
  local keys = {}
  if opts.marks ~= false and opts.mark_key then keys[1] = mark_key(opts.mark_key) end
  local names = {}
  for name, action in pairs(opts.actions or {}) do
    if type(action) == "table" and action.key and action.fn then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local action = opts.actions[name]
    keys[#keys + 1] = {
      key = action.key,
      desc = action.desc or name,
      fn = function(v)
        if ended then return end
        local sel = selection(v)
        if action.close == false then
          action.fn(sel, handle)
          return
        end
        finish(v)
        vim.schedule(function()
          action.fn(sel, handle)
        end)
      end,
    }
  end

  -- `preview(item, surface)` draws into the surface itself or answers a description
  local preview ---@type (fun(item: any): Pickers.PreviewSpec|nil)|nil
  if type(opts.preview) == "function" then
    preview = function(item)
      return {
        render = function(winid, bufnr)
          local drawn
          local surface = {
            winid = winid,
            bufnr = bufnr,
            set_lines = function(_, lines)
              drawn = lines
            end,
          }
          local ok, desc = pcall(opts.preview, item, surface)
          if not ok then return { lines = { "preview failed: " .. tostring(desc) } } end
          if type(desc) == "table" then return desc end
          if drawn then return { lines = drawn } end
          return nil
        end,
      }
    end
  elseif places then
    preview = places.preview
  end

  local streaming = type(opts.items) == "function"
  local why
  view, why = require("pickers.native.view").open({
    preview = preview,
    preview_title = function(_, spec)
      return file_title(spec) or places and spec and spec.title or "Preview"
    end,
    items = streaming and {} or vim.list_slice(opts.items or {}),
    text = opts.text,
    format = opts.format,
    key = opts.key,
    selectable = opts.selectable,
    multi = opts.marks ~= false,
    marked_keys = opts.marked_keys,
    title = opts.title,
    source = opts.title,
    query = opts.query,
    cursor_key = opts.cursor_key,
    keys = with_actions(keys, finish),
    on_move = opts.on_move and function(item)
      if not ended then opts.on_move(item) end
    end or nil,
    on_confirm = function(v)
      if ended then return end
      local sel = selection(v)
      local first = sel.items[1]
      if first == nil then return end
      if opts.selectable and opts.selectable(first) == false then return end
      finish(v)
      vim.schedule(function()
        if opts.on_select then opts.on_select(first, sel) end
      end)
    end,
    on_close = outcome.closed,
  })
  if not view then
    -- too small an editor is said here: the caller only learns that there is no list
    if why == "no_room" then notify.error(NO_LIST.no_room) end
    return nil
  end

  if places then
    view.places = places
    view.before = require("pickers.entry_actions.place").seen()
    view.open_place = function(cmd)
      places.open(view.current(), cmd, function(how, run)
        if ended then return false end
        finish(view)
        vim.schedule(function()
          if opts.on_cancel then opts.on_cancel(how) end
          if run then run() end
        end)
        return true
      end)
    end
  end

  function handle.set_items(items, o)
    if not ended then view.set_items(vim.list_slice(items or {}), o) end
  end

  function handle.append(batch)
    if not ended and type(batch) == "table" then view.append(batch) end
  end

  function handle.done()
    -- the rows are shown as they come: nothing waits for the end of the stream
  end

  function handle.set_title(title)
    if not ended then view.set_title(title) end
  end

  function handle.current()
    if ended then return nil end
    return (view.current())
  end

  function handle.marked()
    if ended then return {} end
    return view.marked()
  end

  function handle.refresh()
    if not ended then view.refresh() end
  end

  function handle.close()
    if not ended then finish(view) end
  end

  function handle.is_closed()
    return ended or view.is_closed()
  end

  if streaming then
    local ok, got = pcall(opts.items, function(batch, last)
      handle.append(batch)
      if last then handle.done() end
    end)
    if not ok then
      notify.error("pick.list: the items producer failed: " .. tostring(got))
    elseif type(got) == "function" then
      if ended then
        pcall(got)
      else
        stop_stream = got
      end
    end
  end
  return handle
end

return M
