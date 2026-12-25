---@module 'pickers.needs_lib'
---@brief Load the part of the plugin that needs a newer lib.nvim, or say what is missing.
---@description
--- A plugin manager can update pickers.nvim and leave lib.nvim behind. Only the function that needs the missing module
--- is off then, not the whole `setup()`.

local M = {}

---Why a module did not load. Lua gives the cause only once: the next `require` says "loop or previous error".
---@type table<string, string>
local reasons = {}

---@type table<string, true>
local said = {}

---`require(module)`, or nil and the reason when a module of lib.nvim is missing for it. Any other error is raised.
---@param module string
---@return table|nil loaded
---@return string|nil reason
function M.load(module)
  if not reasons[module] then
    local ok, loaded = pcall(require, module)
    if ok then return loaded, nil end
    local missing = tostring(loaded):match("module '(lib%.nvim[%w_.]*)'")
    if not missing then error(loaded, 0) end
    reasons[module] = ("needs %s, which the installed lib.nvim does not have: update lib.nvim"):format(
      missing
    )
  end
  return nil, reasons[module]
end

---The same for a function nobody asks for at that moment: the reason is shown, once per session.
---@param module string
---@param feature string  what is off without it
---@return table|nil loaded
function M.load_or_say(module, feature)
  local loaded, reason = M.load(module)
  if not loaded and not said[feature] then
    said[feature] = true
    require("lib.nvim.notify")
      .create("[pickers]")
      .warn(("%s is off: it %s"):format(feature, reason))
  end
  return loaded
end

return M
