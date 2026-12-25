-- Feature pickers.persistence (TESTS/sheets/features.lua) on the real fzf-lua: with `history.fzf_scope = "patch"` the
-- picker the user opens past pickers.nvim (:FzfLua files) uses the same history file. A query typed there is back on
-- <C-p> after the editor was quit and started again, there and in pickers.nvim's own files picker.
-- Needs fzf-lua and the programs fzf and fd; the workflow provides them.
-- A session: a project, pickers.nvim on fzf-lua. The history lies in the data directory, which outlives the editor.
local SESSION = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")
_G.mouse_project()
vim.fn.writefile({ "x" }, _G.proj .. "/gammaold.md")
_G.hist = vim.fn.stdpath("data") .. "/sheet-history"
vim.cmd("runtime! plugin/fzf-lua.lua")
require("fzf-lua")
require("pickers").setup({ engine = "fzf", history = { enabled = true, fzf_scope = "patch", dir = _G.hist } })
_G.stored = function()
  local ok, lines = pcall(vim.fn.readfile, _G.hist .. "/fzf_global.txt")
  return ok and lines or {}
end
_G.open = function() return vim.bo.filetype == "fzf" and vim.fn.mode() == "t" end]]

return {
  id = "pickers.history-fzf-lua",
  feature = "pickers.persistence",
  title = ":FzfLua files shares the patched history with the session before",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = {
    { lua = SESSION, note = "the first session: a project, pickers.nvim on fzf-lua" },
    { expect = [[_G.eq(_G.stored(), {})]], note = "with no history yet" },
    { input = ":FzfLua files<CR>", note = "fzf-lua's own command" },
    {
      wait = [[_G.open() and _G.on_screen("beta.txt") and _G.on_screen("gammaold.md")]],
      timeout = 15000,
      note = "lists the project",
    },
    { input = "gammaold", note = "type a query" },
    {
      wait = [[_G.on_screen("gammaold.md") and not _G.on_screen("beta.txt")]],
      timeout = 10000,
      note = "the list follows",
    },
    { input = "<CR>", note = "open the file" },
    {
      wait = [[vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "gammaold.md"]],
      timeout = 10000,
      note = "it is open",
    },
    {
      wait = [[vim.deep_equal(_G.stored(), { "gammaold" })]],
      timeout = 5000,
      note = "the query is stored",
    },

    { restart = true, note = "quit the editor and start it again" },
    { lua = SESSION, note = "the second session" },
    { input = ":FzfLua files<CR>", note = "fzf-lua's own command" },
    {
      wait = [[_G.open() and _G.on_screen("beta.txt") and _G.on_screen("gammaold.md")]],
      timeout = 15000,
      note = "lists the project",
    },
    { input = "<C-p>", note = "the query before" },
    {
      wait = [[_G.on_screen("gammaold.md") and not _G.on_screen("beta.txt")]],
      timeout = 10000,
      note = "is the one of the first session",
    },
    { input = "<C-u>beta", note = "type another" },
    {
      wait = [[_G.on_screen("beta.txt") and not _G.on_screen("gammaold.md")]],
      timeout = 10000,
      note = "the list follows",
    },
    { input = "<CR>", note = "open the file" },
    {
      wait = [[vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "beta.txt"]],
      timeout = 10000,
      note = "it is open",
    },
    {
      wait = [[vim.deep_equal(_G.stored(), { "gammaold", "beta" })]],
      timeout = 5000,
      note = "the query is stored behind the old one",
    },
    { input = ":Pickers cwd files<CR>", note = "pickers.nvim's own files picker" },
    {
      wait = [[_G.open() and _G.on_screen("gammaold.md")]],
      timeout = 15000,
      note = "lists the project",
    },
    { input = "<C-p>", note = "the query before" },
    {
      wait = [[_G.on_screen("beta.txt") and not _G.on_screen("gammaold.md")]],
      timeout = 10000,
      note = "is the one typed in :FzfLua files",
    },
    { input = "<Esc><Esc>", note = "close" },
    { wait = [[vim.bo.filetype ~= "fzf"]], timeout = 5000, note = "closed" },
  },
}
