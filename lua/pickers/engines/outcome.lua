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

---@param on_cancel fun()|nil
---@param on_take fun()|nil  Told at once, the first time something is taken: the choice itself is told a step later.
---@return Pickers.Outcome
function M.new(on_cancel, on_take)
  local taken, told = false, false
  return {
    take = function()
      if not taken and on_take then on_take() end
      taken = true
    end,
    closed = function()
      if taken or told or type(on_cancel) ~= "function" then return end
      vim.schedule(function()
        if taken or told then return end
        told = true
        local ok, err = pcall(on_cancel)
        if not ok then notify.error("on_cancel failed: " .. tostring(err)) end
      end)
    end,
  }
end

return M
