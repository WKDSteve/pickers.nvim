---@module 'pickers.installed'
--- Whether a program is installed. A file of the current folder alone does not count: on Windows
--- `vim.fn.executable` answers yes for it, so a cloned project that holds a `fd.exe` made fd look installed.
--- `lib.nvim.cross.executable` knows the difference; with a lib.nvim that does not yet, Vim's answer is used.

---@param name string
---@return boolean
return function(name)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.installed) == "function" then return executable.installed(name) end
  return vim.fn.executable(name) == 1
end
