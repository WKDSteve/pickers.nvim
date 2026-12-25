-- Feature pickers.keys (TESTS/sheets/features.lua) on the real snacks: <C-a> in the files list makes a file or a folder
-- beside the selected row, <M-n> writes a link to it into the buffer behind the list.
-- Needs snacks.nvim, ui.nvim and fd (or fdfind); the workflow provides them.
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
  id = "pickers.keys-create-insert-snacks",
  feature = "pickers.keys",
  title = "The keys that make a file and insert a link from the files list",
  engine = "rpc",
  prompts = "real",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("ui.nvim")]],
      reason = "ui.nvim is not to be found",
    },
  },
  steps = {
    { lua = SETUP, note = "a project with beta.txt and src/alpha.lua" },
    {
      lua = [[vim.cmd.edit("notes.md")
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "see  here" })]],
      note = "a note, not saved",
    },
    { input = ":Pickers cwd files<CR>", note = "the files list" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "alpha", note = "narrow to one row" },
    {
      wait = [[_G.on_screen("alpha") and not _G.on_screen("beta.txt")]],
      timeout = 10000,
      note = "it is the only one",
    },
    { steady = 200, note = "the list has settled" },
    { input = "<C-a>", note = "create" },
    { wait = [[_G.on_screen("Create in")]], timeout = 5000, note = "it asks for a name" },
    { input = "made.lua<CR>", note = "a file" },
    {
      wait = [[_G.there("src/made.lua") or vim.api.nvim_buf_get_name(0):find("src/made.lua", 1, true) ~= nil]],
      timeout = 5000,
      note = "it is beside the row",
    },
    {
      wait = [[vim.api.nvim_buf_get_name(0):find("src/made.lua", 1, true) ~= nil]],
      timeout = 5000,
      note = "and open",
    },
    { lua = "_G.notes = {}", note = "the message is read" },
    { input = ":Pickers cwd files<CR>", note = "the files list" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "alpha", note = "narrow to one row" },
    {
      wait = [[_G.on_screen("alpha") and not _G.on_screen("beta.txt")]],
      timeout = 10000,
      note = "it is the only one",
    },
    { steady = 200, note = "the list has settled" },
    { input = "<C-a>", note = "create" },
    { wait = [[_G.on_screen("Create in")]], timeout = 5000, note = "it asks" },
    { input = "inner/<CR>", note = "a name with a slash" },
    {
      wait = [[vim.fn.isdirectory(_G.proj .. "/src/inner") == 1]],
      timeout = 5000,
      note = "is a folder",
    },
    { lua = "_G.notes = {}", note = "the message is read" },
    { keys = ":buffer notes.md<CR>04l", note = "back to the note, between two words" },
    { input = ":Pickers cwd files<CR>", note = "the files list" },
    { wait = "_G.ready()", timeout = 15000, note = "the list takes input" },
    { input = "alpha", note = "narrow to one row" },
    {
      wait = [[_G.on_screen("alpha") and not _G.on_screen("beta.txt")]],
      timeout = 10000,
      note = "it is the only one",
    },
    { steady = 200, note = "the list has settled" },
    { input = "<M-n>", note = "insert a link" },
    {
      wait = [[vim.api.nvim_buf_get_name(0):match("[^/\\]*$") == "notes.md" and vim.api.nvim_get_current_line() == "see [alpha.lua](./src/alpha.lua) here"]],
      timeout = 5000,
      note = "the link stands where the cursor was",
    },
    {
      wait = [[vim.fn.mode() == "i" and #Snacks.picker.get() == 0]],
      timeout = 5000,
      note = "the list is closed, and typing goes on in the note",
    },
  },
}
