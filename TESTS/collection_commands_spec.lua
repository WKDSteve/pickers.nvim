-- pickers.nvim -- the argument counts of the generated collection commands (no framework, no network,
-- no picker library, no external program).
--
-- Run:
--   nvim -l TESTS/collection_commands_spec.lua
--
-- `:<Name>Files`, `:<Name>Grep` and `:<Name>Smart` take no argument: they used to accept one (`?`) and
-- drop it silently. `:<Name>FileGrep` keeps its free-text query.

-- ── Self-bootstrapping runtimepath ──────────────────────────────────────────
local this = debug.getinfo(1, "S").source:sub(2) -- strip leading '@'
local tests_dir = vim.fn.fnamemodify(this, ":p:h")
local root = vim.fn.fnamemodify(tests_dir, ":h") -- TESTS -> repo root
vim.opt.runtimepath:append(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

-- ── Tiny assertion harness ──────────────────────────────────────────────────
local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  → " .. tostring(detail)) or ""))
  end
end

local captured
package.loaded["pickers.command"] = {
  handle = function(cmd)
    captured = cmd
  end,
}

require("pickers.bindings.collections").register({ name = "zzqux", dir = "/tmp/zzqux" })
local commands = vim.api.nvim_get_commands({})

for _, suffix in ipairs({ "Files", "Grep", "Smart" }) do
  local name = "Zzqux" .. suffix
  local nargs = commands[name] and commands[name].nargs
  check(":" .. name .. " takes no argument", nargs == "0", "nargs=" .. tostring(nargs))

  captured = nil
  local ok = pcall(vim.cmd, name .. " stray")
  check(":" .. name .. " refuses an argument", not ok and captured == nil)

  captured = nil
  vim.cmd(name)
  check(
    ":" .. name .. " still dispatches",
    captured and vim.deep_equal(captured.fargs, { "zzqux", suffix:lower() })
  )
end

captured = nil
vim.cmd("ZzquxFileGrep a b")
check(":ZzquxFileGrep keeps its query", captured and captured.query == "a b")

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
