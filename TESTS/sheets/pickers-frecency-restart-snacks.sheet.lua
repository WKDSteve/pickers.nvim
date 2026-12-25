-- Feature pickers.persistence (TESTS/sheets/features.lua): with `smart.frecency.enabled` a file that was opened is
-- remembered when the editor quits, and the smart list of the next session puts it before an equal match.
-- Needs snacks.nvim, rg and fd (or fdfind); the workflow provides them.
-- A session: the project lies in the data directory, which outlives the editor.
local SESSION = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")
require("snacks").setup({ picker = { enabled = true } })
require("pickers").setup({ engine = "snacks", smart = { frecency = { enabled = true, weight = 50 } } })
vim.fn.mkdir(vim.fn.stdpath("data") .. "/sheet-project", "p")
_G.proj = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.stdpath("data") .. "/sheet-project"))
for _, name in ipairs({ "quokka-a.md", "quokka-b.md" }) do vim.fn.writefile({ "x" }, _G.proj .. "/" .. name) end
vim.cmd.cd(_G.proj)
_G.stored = function()
  local ok, lines = pcall(vim.fn.readfile, vim.fn.stdpath("data") .. "/pickers.nvim/frecency.json")
  return ok and table.concat(lines, "\n") or ""
end
_G.ready = function() return #Snacks.picker.get() == 1 and vim.fn.mode() == "i" end
---The files of the open list, in its order.
_G.files = function()
  local p, out = Snacks.picker.get()[1], {}
  for _, item in ipairs(p and p:items() or {}) do out[#out + 1] = vim.fs.basename(item.file) end
  return out
end]]

return {
  id = "pickers.frecency-restart-snacks",
  feature = "pickers.persistence",
  title = "A file opened in one session comes first in the smart list of the next",
  engine = "rpc",
  prompts = "real",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = {
    { lua = SESSION, note = "the first session, two files" },
    { input = ":Pickers cwd smart<CR>", note = "the smart list" },
    { wait = "_G.ready()", timeout = 15000, note = "takes input" },
    { input = "quokka", note = "both files match alike" },
    {
      wait = [[vim.deep_equal(_G.files(), { "quokka-a.md", "quokka-b.md" })]],
      timeout = 15000,
      note = "a before b",
    },
    {
      lua = [[for _, p in ipairs(Snacks.picker.get()) do p:close() end
      vim.cmd.stopinsert()]],
      note = "close",
    },
    {
      wait = [[#Snacks.picker.get() == 0 and vim.fn.mode() == "n"]],
      timeout = 5000,
      note = "closed",
    },
    { keys = ":edit quokka-b.md<CR>", note = "open b" },
    { expect = [[_G.stored() == ""]], note = "nothing is written yet" },
    { restart = true, note = "quit the editor and start it again" },
    { lua = SESSION, note = "the second session" },
    {
      expect = [[_G.stored():find("quokka-b.md", 1, true) ~= nil and not _G.stored():find("quokka-a.md", 1, true)]],
      note = "the visit was written at the end, only that one",
    },
    { input = ":Pickers cwd smart<CR>", note = "the smart list" },
    { wait = "_G.ready()", timeout = 15000, note = "takes input" },
    { input = "quokka", note = "both files match alike" },
    {
      wait = [[vim.deep_equal(_G.files(), { "quokka-b.md", "quokka-a.md" })]],
      timeout = 15000,
      note = "b before a now",
    },
  },
}
