-- TESTS/drives_argv_spec.lua — the exact argument list the drives source starts
-- PowerShell with. Starts no process: `vim.system` is a stub.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- luacheck: std +busted

local IS_WINDOWS = "lib.nvim.cross.platform.is_windows"

describe("drives on Windows", function()
  it("starts PowerShell without an execution policy switch", function()
    local saved_module = package.loaded[IS_WINDOWS]
    local saved_system = vim.system
    package.loaded[IS_WINDOWS] = function()
      return true
    end
    local seen
    vim.system = function(cmd)
      seen = cmd
    end

    local ok, err = pcall(function()
      local drives = require("pickers.sources.drives")
      drives.clear()
      drives.roots(function() end)
    end)

    vim.system = saved_system
    package.loaded[IS_WINDOWS] = saved_module
    assert(ok, err)

    seen = vim.list_extend({ (seen[1]:match("[^/\\]*$"):gsub("%.exe$", "")) }, seen, 2)
    assert.are.same({
      "powershell",
      "-NoProfile",
      "-Command",
      "Get-PSDrive -PSProvider FileSystem | Select -ExpandProperty Root",
    }, seen)
  end)
end)
