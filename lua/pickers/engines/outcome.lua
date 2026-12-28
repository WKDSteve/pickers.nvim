---@module 'pickers.engines.outcome'
---@brief One end of an open list: a choice was taken, or the list was dismissed.
---@description
--- The engines report a choice through their own actions and a dismissal only
--- as "the window closed", which also happens on a choice. An adapter calls
--- `take()` from its choosing actions before it closes, and `closed()` when the
--- window goes away; `on_cancel` runs, once and scheduled, only if nothing was
--- taken by then (fzf runs its action after the window closed, hence the
--- check inside the scheduled function).

local notify = require("lib.nvim.notify").create("[pickers.engines]")

local M = {}

-- set by `keep()`, used up by the next close that would report a dismissal
local kept = false

---The list is about to close although it is not over: an entry action ran and shows it again. That one close is no
---dismissal. Cleared after a moment, so an action whose list never closed does not swallow a later dismissal.
function M.keep()
  kept = true
  vim.defer_fn(function()
    kept = false
  end, 30)
end

---The end of a call whose list never opened, as `pick_item` returns it: `on_cancel` is told, and the caller learns
---why at once.
---@param outcome Pickers.Outcome
---@param reason string
---@return false opened
---@return string reason
function M.not_opened(outcome, reason)
  outcome.closed()
  return false, reason
end

---@class Pickers.Outcome
---@field take fun()    A choice (or a silent close) happened: there is no dismissal.
---@field closed fun()  The list went away.
---@field again fun(): boolean  The engine shows a list that went away once more: it can be answered and dismissed again. False: it was never away.

---@param on_cancel fun()|nil
---@param on_take fun()|nil  Told at once, the first time something is taken: the choice itself is told a step later.
---@return Pickers.Outcome
function M.new(on_cancel, on_take)
  local now = {} ---@type { taken?: boolean, told?: boolean, gone?: boolean }  one showing of the list
  return {
    take = function()
      if not now.taken and on_take then on_take() end
      now.taken = true
    end,
    closed = function()
      local mine = now
      mine.gone = true
      if mine.taken or mine.told or type(on_cancel) ~= "function" then return end
      vim.schedule(function()
        if mine.taken or mine.told then return end
        if kept then
          kept = false
          return
        end
        mine.told = true
        local ok, err = pcall(on_cancel)
        if not ok then notify.error("on_cancel failed: " .. tostring(err)) end
      end)
    end,
    again = function()
      if not now.gone then return false end
      now = {}
      return true
    end,
  }
end

return M
