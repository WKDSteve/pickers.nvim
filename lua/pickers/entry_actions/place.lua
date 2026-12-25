---@module 'pickers.entry_actions.place'
---@brief The entry actions for a file (copy the path, reveal it, open it in the background) on the rows of a `lib.nvim.pick` list.
---@description
--- Such a list says where its rows are with `location`; lib.nvim works the place
--- out (`lib.nvim.pick.engines.place`). These actions ask there, never the entry
--- of the engine, which does not have a path. In a list without places, and for a
--- row that is nowhere, they say so and do nothing.
---
--- Copying takes the text of the name. A file on another computer is not looked at
--- for that. The other two need the file: the user is asked before, and the list is
--- closed for the question, as if it had been dismissed.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions]")

local M = {}

---@class Pickers.EntryPlaces
---@field places Lib.Pick.Places
---@field close fun()  Close the list as the user would.

---@type table<integer, Pickers.EntryPlaces>
local by_prompt = {}

---The field of a list that is an object. Not a table with weak keys: `close` holds the list.
local FIELD = "pickers_entry_places"

---Say what the rows of the list behind `picker` are.
---@param picker integer|table  what the engine hands its actions: the prompt buffer (telescope), the list (snacks)
---@param ctx Pickers.EntryPlaces
function M.set(picker, ctx)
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

---Copy the paths of `rows`.
---@param ctx Pickers.EntryPlaces
---@param rows integer[]
---@param fmt string  see `pickers.entry_actions.path_copy`
---@param win integer|nil  the window behind the list
function M.copy(ctx, rows, fmt, win)
  local paths = {}
  for _, row in ipairs(rows) do
    local loc = ctx.places.at(row)
    if loc then paths[#paths + 1] = loc.host and { foreign = loc.file } or loc.file end
  end
  if #paths == 0 then return nowhere() end
  require("pickers.entry_actions.path_copy").run(fmt, paths, { win = win })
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
  ctx.close()
  vim.schedule(function()
    require("lib.nvim.pick.engines.closing").after_terminal(function()
      ctx.places.reach(row, function(agreed)
        run(agreed, true)
      end)
    end)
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
