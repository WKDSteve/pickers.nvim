-- Feature pickers.keys (TESTS/sheets/features.lua) on the real snacks, each key typed in a files picker: the preview
-- scrolls with <PageDown>/<PageUp> and sideways with the keys the config names instead of <C-Left>/<C-Right>, <C-o>
-- buffers the row without leaving the picker, <C-s>, <C-v> and <C-t> open it in a split, a vertical split and a tab, and
-- <C-p>/<C-n> walk through snacks' own history (pickers.nvim's `history` writes no file for snacks, :checkhealth says so).
-- Needs snacks.nvim and fd (or fdfind: snacks' files source); the workflow checks snacks out and installs fd.
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
  -- the preview wraps by default, and a window that wraps has no sideways to scroll to
  require("snacks").setup({ picker = { enabled = true, win = { preview = { wo = { wrap = false } } } } })
  require("pickers").setup({
    engine = "snacks",
    history = { enabled = true },
    keys = { preview_scroll_left = "<M-Left>", preview_scroll_right = "<M-Right>" },
  })
  _G.proj = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(_G.proj, "p")
  local long = {}
  for i = 1, 200 do long[i] = ("row%03d "):format(i) .. ("x"):rep(150) .. "THE-END" end
  vim.fn.writefile(long, _G.proj .. "/longq7.txt")
  vim.fn.writefile({ "short" }, _G.proj .. "/shortq8.txt")
  vim.cmd.cd(_G.proj)
  _G.picker_open = function()
    if #Snacks.picker.get() > 0 and vim.fn.mode() == "i" then return true end
    if #_G.notes > 0 then error(table.concat(_G.notes, " | "), 0) end
    return false
  end
  _G.close_pickers = function()
    for _, p in ipairs(Snacks.picker.get()) do p:close() end
    vim.cmd.stopinsert()
    return true
  end
  _G.view = function()
    return vim.api.nvim_win_call(Snacks.picker.get()[1].preview.win.win, vim.fn.winsaveview)
  end
  _G.prompt = function() return vim.api.nvim_get_current_line() end
  _G.name = function(win) return vim.fs.basename(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win or 0))) end]]

return {
  id = "pickers.keys-open-snacks",
  feature = "pickers.keys",
  title = "In a snacks picker: preview scroll, open in the background, split, vsplit, tab, and the history",
  engine = "rpc",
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
  },
  steps = {
    { lua = SETUP, note = "snacks, pickers.nvim on it, a file of 200 long rows and a short one" },

    -- the preview
    { input = ":Pickers cwd files<CR>", note = "files in the cwd" },
    { wait = "_G.picker_open()", timeout = 15000, note = "the picker takes input" },
    { input = "longq7", note = "narrow to the long file" },
    {
      wait = [[_G.on_screen("row001") and not _G.on_screen("shortq8")]],
      timeout = 10000,
      note = "its preview shows the start",
    },
    { input = "<PageDown>", note = "scroll the preview down" },
    {
      wait = [[not _G.on_screen("row001") and _G.view().topline > 1]],
      timeout = 5000,
      note = "the start has scrolled away",
    },
    { input = "<PageUp>", note = "and up" },
    {
      wait = [[_G.on_screen("row001") and _G.view().topline == 1]],
      timeout = 5000,
      note = "the start is back",
    },
    { input = "<M-Right>", note = "sideways, with the configured key" },
    { wait = [[_G.view().leftcol > 0]], timeout = 5000, note = "the preview moves to the right" },
    { input = "<M-Left>", note = "and back" },
    { wait = [[_G.view().leftcol == 0]], timeout = 5000, note = "at the start of the rows" },
    { input = "<C-Right>", note = "the default key, which the configured one replaced" },
    { steady = 300, note = "a redraw would be through" },
    { expect = [[_G.view().leftcol == 0]], note = "does not move the preview any more" },
    { expect = [[_G.eq(_G.prompt(), "longq7")]], note = "nothing was typed into the prompt" },

    -- open in the background
    {
      lua = [[_G.before = { wins = #vim.api.nvim_list_wins(), win = vim.api.nvim_get_current_win() }]],
    },
    { input = "<C-o>", note = "open in the background" },
    { wait = [[_G.note_with("Buffered: longq7.txt") ~= nil]], timeout = 5000, note = "it says so" },
    {
      expect = [[vim.fn.bufloaded(_G.proj .. "/longq7.txt") == 1 and vim.fn.bufwinid(_G.proj .. "/longq7.txt") == -1]],
      note = "the file is loaded, and stands in no window",
    },
    {
      expect = [[_G.eq({ #vim.api.nvim_list_wins(), vim.api.nvim_get_current_win() }, { _G.before.wins, _G.before.win })]],
      note = "no window came, the cursor is still in the prompt",
    },
    {
      expect = [[#Snacks.picker.get() == 1 and vim.fn.mode() == "i"]],
      note = "of the open picker",
    },

    -- split, vertical split, tab
    { input = "<C-s>", note = "in a split" },
    {
      wait = [[#Snacks.picker.get() == 0 and #vim.api.nvim_tabpage_list_wins(0) == 2]],
      timeout = 10000,
      note = "two windows",
    },
    {
      expect = [[_G.eq({ _G.name(), vim.fn.winlayout()[1] }, { "longq7.txt", "col" })]],
      note = "one above the other, the cursor in the file",
    },
    { lua = "vim.cmd.only(); _G.notes = {}" },
    { input = ":Pickers cwd files<CR>", note = "the next picker" },
    { wait = "_G.picker_open()", timeout = 15000, note = "is open" },
    { input = "shortq8", note = "narrow to the short file" },
    {
      wait = [[#Snacks.picker.get()[1]:items() == 1]],
      timeout = 10000,
      note = "it is the only row",
    },
    { steady = 300, note = "the list has settled" },
    { input = "<C-v>", note = "in a vertical split" },
    {
      wait = [[#Snacks.picker.get() == 0 and #vim.api.nvim_tabpage_list_wins(0) == 2]],
      timeout = 10000,
      note = "two windows",
    },
    {
      expect = [[_G.eq({ _G.name(), vim.fn.winlayout()[1] }, { "shortq8.txt", "row" })]],
      note = "side by side, the cursor in the file",
    },
    { lua = "vim.cmd.only(); _G.notes = {}" },

    -- the history: what was typed into the two pickers above, by snacks itself
    { input = ":Pickers cwd files<CR>", note = "the next picker" },
    { wait = "_G.picker_open()", timeout = 15000, note = "is open, with nothing typed" },
    { input = "<C-p>", note = "the query before" },
    { wait = [[_G.prompt() == "shortq8"]], timeout = 5000, note = "is shortq8" },
    { input = "<C-p>", note = "the one before that" },
    { wait = [[_G.prompt() == "longq7"]], timeout = 5000, note = "is longq7" },
    {
      wait = [[(function()
        local items = Snacks.picker.get()[1]:items()
        return #items == 1 and items[1].file:find("longq7", 1, true) ~= nil
      end)()]],
      timeout = 5000,
      note = "and the list follows",
    },
    { input = "<C-n>", note = "forward" },
    { wait = [[_G.prompt() == "shortq8"]], timeout = 5000, note = "shortq8 again" },
    { wait = [[_G.on_screen("shortq8.txt")]], timeout = 5000, note = "with its row" },
    { steady = 300, note = "the list has settled" },
    { input = "<C-t>", note = "in a tab" },
    {
      wait = [[#Snacks.picker.get() == 0 and #vim.api.nvim_list_tabpages() == 2]],
      timeout = 10000,
      note = "a second tab",
    },
    { expect = [[_G.eq(_G.name(), "shortq8.txt")]], note = "with the file" },
    {
      expect = [[vim.uv.fs_stat(vim.fn.stdpath("data") .. "/pickers.nvim/history") == nil]],
      note = "history.enabled wrote nothing of its own for snacks",
    },
    { keys = ":checkhealth pickers<CR>", note = "the health check" },
    {
      wait = [[table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), " "):find("history.enabled has no effect on snacks", 1, true)]],
      timeout = 20000,
      note = "says that the option does nothing here",
    },
  },
}
