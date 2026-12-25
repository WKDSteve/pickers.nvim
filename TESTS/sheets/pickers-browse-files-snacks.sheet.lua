-- Feature pickers.browse (TESTS/sheets/features.lua) on the real snacks: the rows new file, new directory, rename and
-- delete of `:Pickers browse`, in a throw-away folder. A name that is taken is not overwritten, a buffer follows its
-- renamed file, and nothing goes without a yes.
-- Needs snacks.nvim; the workflow checks it out.
-- pickers.nvim on the real snacks, in a project of its own
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
require("snacks").setup({ picker = { enabled = true } })
require("pickers").setup({ engine = "snacks" })
_G.mouse_project()
vim.o.hidden = true
vim.o.cmdheight = 3
_G.ready = function()
  if #Snacks.picker.get() > 0 and vim.fn.mode() == "i" then return true end
  if #_G.notes > 0 then error(table.concat(_G.notes, " | "), 0) end
  return false
end
_G.there = function(name) return vim.uv.fs_lstat(_G.proj .. "/" .. name) ~= nil end
_G.rows = function()
  local p = Snacks.picker.get()[1]
  return p and #p:items() or 0
end
_G.asks = function(prompt)
  return vim.fn.mode() == "c" and _G.on_screen(prompt)
end]]

return {
  id = "pickers.browse-files-snacks",
  feature = "pickers.browse",
  title = "The browser makes, renames and deletes files, after asking",
  engine = "rpc",
  prompts = "real",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
  },
  steps = {
    { lua = SETUP, note = "a project with beta.txt and src/alpha.lua" },
    { keys = ":edit beta.txt<CR>", note = "beta.txt is open" },
    { input = ":Pickers browse<CR>", note = "the browser" },
    {
      wait = [[_G.on_screen("src/") and _G.on_screen("beta.txt") and _G.on_screen("[-] delete")]],
      timeout = 5000,
      note = "the folder and the rows for files",
    },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "directory", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "new directory" },
    { wait = [[_G.asks("New directory in")]], timeout = 5000, note = "it asks" },
    { input = "docs<CR>", note = "its name" },
    {
      wait = [[vim.fn.isdirectory(_G.proj .. "/docs") == 1]],
      timeout = 5000,
      note = "it is there",
    },
    {
      wait = [[_G.on_screen("docs/")]],
      timeout = 5000,
      note = "and in the list, which is open again",
    },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "rename", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "rename" },
    { wait = [[_G.on_screen("Rename which?")]], timeout = 5000, note = "it asks which" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "beta", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "beta.txt" },
    { wait = [[_G.asks("Rename to:")]], timeout = 5000, note = "it asks" },
    { input = "<C-u>src<CR>", note = "a name that is taken" },
    { wait = [[_G.note_with("rename: exists:") ~= nil]], timeout = 5000, note = "is refused" },
    {
      expect = [[_G.there("beta.txt") and _G.there("src/alpha.lua")]],
      note = "both are as before",
    },
    { lua = "_G.notes = {}", note = "the message is read" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "rename", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "rename again" },
    { wait = [[_G.on_screen("Rename which?")]], timeout = 5000, note = "which" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "beta", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "beta.txt" },
    { wait = [[_G.asks("Rename to:")]], timeout = 5000, note = "it asks" },
    { input = "<C-u>gamma.txt<CR>", note = "a free name" },
    {
      wait = [[_G.there("gamma.txt") and not _G.there("beta.txt")]],
      timeout = 5000,
      note = "the file has it",
    },
    {
      wait = [[vim.fn.bufnr(_G.proj .. "/gamma.txt") > 0]],
      timeout = 5000,
      note = "the open buffer too",
    },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "delete", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "delete" },
    { wait = [[_G.on_screen("Delete which?")]], timeout = 5000, note = "which" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "gamma", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "gamma.txt" },
    { wait = [[_G.on_screen("gamma.txt?")]], timeout = 5000, note = "it asks" },
    { input = "<CR>", note = "No is the answer already chosen" },
    { wait = [[_G.on_screen("[-] delete")]], timeout = 5000, note = "the list is open again" },
    { expect = [[_G.there("gamma.txt")]], note = "the file is still there" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "delete", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "delete again" },
    { wait = [[_G.on_screen("Delete which?")]], timeout = 5000, note = "which" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "gamma", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "gamma.txt" },
    { wait = [[_G.on_screen("gamma.txt?")]], timeout = 5000, note = "it asks" },
    { input = "y", note = "yes" },
    { wait = [[not _G.there("gamma.txt")]], timeout = 5000, note = "it is gone" },
    { expect = [[_G.there("src/alpha.lua") and _G.there("docs")]], note = "nothing else" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "new file", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "new file" },
    { wait = [[_G.asks("New file in")]], timeout = 5000, note = "it asks" },
    { input = "../out.txt<CR>", note = "a name that leaves the folder" },
    { wait = [[_G.note_with("invalid name") ~= nil]], timeout = 5000, note = "is refused" },
    {
      expect = [[vim.uv.fs_stat(vim.fs.dirname(_G.proj) .. "/out.txt") == nil]],
      note = "nothing was made outside",
    },
    { lua = "_G.notes = {}", note = "the message is read" },
    { input = ":Pickers browse<CR>", note = "the browser" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "new file", note = "narrow to one row" },
    { wait = "_G.rows() == 1", timeout = 10000, note = "it is the only one" },
    { steady = 200, note = "the list has settled" },
    { input = "<CR>", note = "new file" },
    { wait = [[_G.asks("New file in")]], timeout = 5000, note = "it asks" },
    { input = "delta.txt<CR>", note = "its name" },
    {
      wait = [[vim.api.nvim_buf_get_name(0):match("[^/\\]*$") == "delta.txt" and vim.bo.buftype == ""]],
      timeout = 5000,
      note = "it is open for editing",
    },
  },
}
