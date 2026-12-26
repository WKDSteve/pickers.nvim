---@module 'pickers.entry_actions.place'
---@brief The entry actions for a file on the rows of a `lib.nvim.pick` list.
---@description
--- Such a list says where its rows are with `location`; lib.nvim works the place
--- out (`lib.nvim.pick.engines.place`). These actions ask there, never the entry
--- of the engine, which does not have a path. In a list without places, and for a
--- row that is nowhere, they say so and do nothing.
---
--- Copying takes the text of the name. A file on another computer is not looked at
--- for that. The other actions need the file: the user is asked before, and the list
--- is closed for the question, as if it had been dismissed.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions]")

local M = {}

---@class Pickers.EntryPlaces
---@field places Lib.Pick.Places
---@field close fun()  Close the list as the user would.
---@field before? table<integer, integer>  The buffer of each window behind the list when it came up (`M.seen`).

---What the windows behind a list show: asked when it comes up, for an action that writes into one of them later.
---@return table<integer, integer> buffers  by window; no floating window is in it
function M.seen()
  local out = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative == "" then
      out[win] = vim.api.nvim_win_get_buf(win)
    end
  end
  return out
end

---The window behind the list with what it showed then, nil when that was never known.
---@param ctx Pickers.EntryPlaces
---@param win integer|nil
---@return { win: integer, buf: integer }|nil
local function behind(ctx, win)
  local buf = win and ctx.before and ctx.before[win]
  return buf and { win = win, buf = buf } or nil
end

---@param target { win: integer, buf: integer }|nil
---@return boolean  the window is there and shows what it did
local function unchanged(target)
  return target ~= nil
    and vim.api.nvim_win_is_valid(target.win)
    and vim.api.nvim_win_get_buf(target.win) == target.buf
end

local GONE = "the window behind the list is gone or shows another file"

---@type table<integer, Pickers.EntryPlaces>
local by_prompt = {}

---The field of a list that is an object. Not a table with weak keys: `close` holds the list.
local FIELD = "pickers_entry_places"

---Say what the rows of the list behind `picker` are.
---@param picker integer|table  what the engine hands its actions: the prompt buffer (telescope), the list (snacks)
---@param ctx Pickers.EntryPlaces
function M.set(picker, ctx)
  ctx.before = ctx.before or M.seen()
  if type(picker) == "table" then
    picker[FIELD] = ctx
    return
  end
  for buf in pairs(by_prompt) do
    if not vim.api.nvim_buf_is_valid(buf) then by_prompt[buf] = nil end
  end
  by_prompt[picker] = ctx
end

---@param picker integer|table|nil
---@return Pickers.EntryPlaces|nil  nil: no list of `lib.nvim.pick`, or a lib.nvim without places
function M.get(picker)
  if type(picker) == "table" then return rawget(picker, FIELD) end
  return picker and by_prompt[picker] or nil
end

local function nowhere()
  notify.warn("this row has no file")
end

---The files of `rows` by their names; one on another computer as `{ foreign = ... }`, which is not looked at.
---@param ctx Pickers.EntryPlaces
---@param rows integer[]
---@return (string|Pickers.ForeignPath)[]
local function paths_of(ctx, rows)
  local paths = {}
  for _, row in ipairs(rows) do
    local loc = ctx.places.at(row)
    if loc then paths[#paths + 1] = loc.host and { foreign = loc.file } or loc.file end
  end
  return paths
end

---Copy the paths of `rows`.
---@param ctx Pickers.EntryPlaces
---@param rows integer[]
---@param fmt string  see `pickers.entry_actions.path_copy`
---@param win integer|nil  the window behind the list
function M.copy(ctx, rows, fmt, win)
  local paths = paths_of(ctx, rows)
  if #paths == 0 then return nowhere() end
  require("pickers.entry_actions.path_copy").run(fmt, paths, { win = win })
end

---Close the list, then call `fn` once its windows and its terminal mode are gone.
---@param ctx Pickers.EntryPlaces
---@param fn fun()
local function after_close(ctx, fn)
  ctx.close()
  vim.schedule(function()
    require("lib.nvim.pick.engines.closing").after_terminal(fn)
  end)
end

---Hand the place of `row` to `run`, after a yes for one on another computer.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param run fun(loc: Lib.Pick.Place, asked: boolean)
local function reach(ctx, row, run)
  local loc = ctx.places.at(row)
  if not loc then return nowhere() end
  if not loc.host then return run(loc, false) end
  if type(ctx.places.reach) ~= "function" then
    notify.warn("this file is on another computer, asking about it needs a newer lib.nvim")
    return
  end
  -- the question takes the focus, and an engine may close its list without it
  after_close(ctx, function()
    ctx.places.reach(row, function(agreed)
      run(agreed, true)
    end)
  end)
end

---Open the file of `row` with the system's default application. A program is started only after a yes to the question
---lib.nvim puts for one (`lib.nvim.fs.open.ask_program`). On another computer the computer is asked about first.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
function M.launch(ctx, row)
  local loc = ctx.places.at(row)
  if not loc then return nowhere() end

  local function open()
    return require("pickers.entry_actions.system").run("open", loc.file)
  end
  local function ask_then_open()
    -- the computer is the user's own, or they have just said yes to it: only the program is asked about
    require("lib.nvim.fs.open.ask_program")(loc.file, open, function(message)
      notify.warn(message)
    end, { host_asked = true })
  end

  if loc.host then
    return reach(ctx, row, function()
      -- a name that is not there is no program to ask about: `open` says that it is missing
      if vim.uv.fs_stat(loc.file) then return ask_then_open() end
      open()
    end)
  end
  if
    vim.uv.fs_stat(loc.file) and require("lib.nvim.fs.open.is_program").path(loc.file)
  then
    return after_close(ctx, ask_then_open)
  end
  open()
end

---Ask for a name and create it beside the file of `row` (in it, when that is a folder). Nothing that is there is
---overwritten. The list closes. A new file is opened in the window behind it, while that still shows what it did.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param win integer|nil  the window behind the list
function M.create(ctx, row, win)
  local loc = ctx.places.at(row)
  if not loc then return nowhere() end
  local target = behind(ctx, win)

  ---@param file string
  ---@return boolean  its folder is there; no folder is made for a place
  local function has_folder(file)
    if vim.fn.isdirectory(file) == 1 or vim.fn.isdirectory(vim.fn.fnamemodify(file, ":h")) == 1 then
      return true
    end
    notify.warn("the folder of this file is not there, nothing was created: " .. vim.fn.strtrans(file))
    return false
  end

  local function prompt()
    require("pickers.entry_actions.create_file").run(loc.file, {
      open = function(path)
        if not unchanged(target) then
          notify.warn(GONE .. ", created and not opened: " .. vim.fn.strtrans(path))
          return
        end
        ---@cast target -nil
        vim.api.nvim_set_current_win(target.win)
        require("pickers.engines.literal").edit(path)
      end,
    })
  end

  if not loc.host then
    if has_folder(loc.file) then after_close(ctx, prompt) end
    return
  end
  -- the answer comes later, and the new file goes into that window: no question without one
  if not unchanged(target) then
    notify.warn(GONE .. ": nothing was done")
    return
  end
  reach(ctx, row, function()
    if not unchanged(target) then
      notify.warn(GONE .. ": nothing was done")
      return
    end
    if has_folder(loc.file) then prompt() end
  end)
end

---Show the file of `row` with a module that asks in two steps (`refusal`, `target`) and needs the list closed to run.
---A refusal keeps the list. For a file on another computer the answer comes later: nothing happens when the window
---behind the list is not as it was.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param win integer|nil  the window behind the list
---@param mod { refusal: fun(path: string): string|nil, target: fun(path: string): string|nil, run: fun(abs: string) }
---@param say fun(message: string)
local function view_with(ctx, row, win, mod, say)
  local loc = ctx.places.at(row)
  if not loc then return nowhere() end
  local why = mod.refusal(loc.file) -- by the name alone
  if why then return say(why) end

  if not loc.host then
    local abs = mod.target(loc.file)
    if abs then
      after_close(ctx, function()
        mod.run(abs)
      end)
    end
    return
  end
  local target = behind(ctx, win)
  if not unchanged(target) then
    notify.warn(GONE .. ": nothing was done")
    return
  end
  reach(ctx, row, function()
    if not unchanged(target) then
      notify.warn(GONE .. ": nothing was done")
      return
    end
    local abs = mod.target(loc.file)
    if abs then mod.run(abs) end
  end)
end

---Show the file of `row` in the file tree (see `pickers.entry_actions.tree_reveal`).
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param win integer|nil  the window behind the list
function M.tree(ctx, row, win)
  view_with(ctx, row, win, require("pickers.entry_actions.tree_reveal"), notify.warn)
end

---Read the text of the image in `row` (see `pickers.entry_actions.ocr_image`). Whether it is an image is judged by its
---name; images.nvim gets the path as one that was agreed to and does not ask again.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param win integer|nil  the window behind the list
function M.ocr(ctx, row, win)
  view_with(ctx, row, win, require("pickers.entry_actions.ocr_image"), notify.warn)
end

---Close the list and insert Markdown links to the files of `rows` into the window behind it, while that shows what it
---did when the list came up; else the list stays and says why. Only names are written: nothing on another computer is
---looked at, so nothing is asked, and such a link holds the full path (as `markdown_link` of `path_copy` does).
---@param ctx Pickers.EntryPlaces
---@param rows integer[]
---@param win integer|nil  the window behind the list
---@param before_insert? fun()  Called between the closing of the list and the insertion.
function M.link(ctx, rows, win, before_insert)
  local paths = paths_of(ctx, rows)
  if #paths == 0 then return nowhere() end
  local target = behind(ctx, win)
  if not unchanged(target) then
    notify.warn(GONE .. ": no link inserted")
    return
  end
  after_close(ctx, function()
    if before_insert then before_insert() end
    require("pickers.entry_actions.link_insert").run(paths, target)
  end)
end

---Show the file of `row` in the file manager.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
function M.reveal(ctx, row)
  reach(ctx, row, function(loc)
    require("pickers.entry_actions.system").run("reveal", loc.file)
  end)
end

---Open the file of `row` in the background.
---@param ctx Pickers.EntryPlaces
---@param row integer|nil
---@param win integer|nil  the window behind the list
function M.background(ctx, row, win)
  local buf = win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) or nil
  reach(ctx, row, function(loc, asked)
    if
      asked
      and not (buf and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf)
    then
      win = nil -- the user has gone on until the answer: nothing is shown there
    end
    require("pickers.entry_actions.open_background").run(loc.file, {
      win = win,
      pos = loc.lnum and { loc.lnum, (loc.col or 1) - 1 } or nil,
    })
  end)
end

return M
