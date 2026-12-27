---@module 'pickers.ui.input'
---@brief One line of input via ui.kit (with vim.ui.input fallback).

local M = {}

---@class Pickers.Ui.InputOpts
---@field title string
---@field default? string
---@field on_submit fun(input: string)
---@field on_cancel? fun()

---Ask for one line of text. `on_submit` gets what was typed (maybe ""), `on_cancel` runs when the prompt is dismissed.
---@param opts Pickers.Ui.InputOpts
function M.ask(opts)
  local ok, kit = pcall(require, "ui.kit")
  if ok and kit and type(kit.input) == "function" then
    kit.input(opts)
    return
  end
  vim.ui.input({ prompt = opts.title, default = opts.default }, function(input)
    if input ~= nil then
      opts.on_submit(input)
    elseif opts.on_cancel then
      opts.on_cancel()
    end
  end)
end

return M
