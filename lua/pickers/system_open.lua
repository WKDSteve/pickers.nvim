---@module 'pickers.system_open'
--- Open a path or URL in the application the system has for it: `vim.ui.open`, and on Windows and WSL
--- `lib.nvim.cross.open_default`, because the default command of `vim.ui.open` reads the target as command text there.

---@param target string
---@return any opened  a job object or true, nil or false when nothing could open it
---@return string|nil err
return function(target)
  if vim.fn.has("win32") == 1 or vim.fn.has("wsl") == 1 then
    return require("lib.nvim.cross.open_default")(target)
  end
  return vim.ui.open(target)
end
