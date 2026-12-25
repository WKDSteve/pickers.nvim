---@module 'pickers.ui.action_picker'
---@brief Interactive action selection via ui.kit (with vim.ui.select fallback).

local M = {}

local ACTIONS = { "files", "grep", "smart", "filegrep" }

---Open the action picker and call callback with the chosen action (or nil on cancel).
---@param callback fun(action: Pickers.Action|nil) Called with the chosen action, or nil when the picker is cancelled.
function M.open(callback)
  local ok, kit = pcall(require, "ui.kit")
  if ok and kit and type(kit.select) == "function" then
    kit.select({
      title = "Pickers — Action",
      items = ACTIONS,
      on_select = callback,
      on_cancel = function()
        callback(nil)
      end,
    })
  else
    vim.ui.select(ACTIONS, { prompt = "Action:" }, callback)
  end
end

return M
