-- Feature pickers.items (TESTS/sheets/features.lua) on the native engine: the cursor of the window behind the list stays
-- where it was, whichever way a list is left from its prompt, and <M-n> writes its link there.
-- Needs a lib.nvim with `lib.nvim.pick.core`.
return {
  id = "pickers.items-native-cursor",
  feature = "pickers.items",
  title = "A list of the native engine leaves the cursor of the window behind it where it was",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core (the native engine needs it)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        require("pickers").setup({ engine = "native" })
        _G.mouse_project()
        vim.cmd.edit("notes.md")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { "see für here" })
        vim.api.nvim_win_set_cursor(0, { 1, 9 })
        _G.note = vim.api.nvim_get_current_win()
        _G.at = function() return vim.api.nvim_win_get_cursor(_G.note)[2] end
        vim.keymap.set("n", "gl", function()
          local dir = vim.fn.getcwd()
          require("pickers.engines.native").pick_item({
            prompt = "Files",
            items = { { text = "beta", file = dir .. "/beta.txt" }, { text = "alpha", file = dir .. "/src/alpha.lua" } },
            on_select = function() _G.chosen = _G.at() end,
            on_cancel = function() end,
          })
        end)
        _G.open = function() return _G.on_screen("beta") and vim.fn.mode() == "i" end
        _G.back = function() return vim.api.nvim_get_current_win() == _G.note and vim.fn.mode() == "n" end]],
      note = "a note, the cursor on the h of here; gl opens a list of two files",
    },
    { input = "gl", note = "the list" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "<Esc>", note = "<Esc>: no choice" },
    { wait = [[_G.back()]], timeout = 9000, note = "back in the note" },
    { steady = 300, note = "nothing more happens" },
    { expect = [[_G.eq(_G.at(), 9)]], note = "the cursor is still on the h" },
    { input = "gl", note = "the list again" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "<CR>", note = "<CR>: the first row" },
    { wait = [[_G.chosen ~= nil and _G.back()]], timeout = 9000, note = "it was chosen" },
    {
      expect = [[_G.eq({ _G.chosen, _G.at() }, { 9, 9 })]],
      note = "the choice was told with the cursor on the h",
    },
    { input = "gl", note = "and again" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "alp", note = "a part of the name of the second file" },
    { wait = [[not _G.on_screen("beta")]], timeout = 9000, note = "only this one is left" },
    { input = "<M-n>", note = "<M-n>: a link to it" },
    {
      wait = [[vim.api.nvim_get_current_line() ~= "see für here" and _G.at() > 9]],
      timeout = 9000,
      note = "it is there",
    },
    {
      expect = [[_G.eq(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(_G.note), 0, -1, false), { "see für [alpha.lua](./src/alpha.lua)here" })]],
      note = "between the two words, where the cursor was",
    },
    { input = "<Esc>", note = "Insert mode goes on behind the link; <Esc> ends it" },
    { wait = [[_G.back()]], timeout = 9000, note = "Normal mode" },
    {
      lua = [[
        vim.api.nvim_buf_set_lines(vim.api.nvim_win_get_buf(_G.note), 0, -1, false, { "see für here" })
        _G.start = function() vim.api.nvim_win_set_cursor(_G.note, { 1, 9 }) _G.jumped = nil end
        local function jump() vim.api.nvim_win_set_cursor(_G.note, { 1, 2 }) _G.jumped = true end
        vim.keymap.set("n", "gj", function()
          require("pickers.engines.native").pick_item({
            prompt = "Files", items = { { text = "beta" } }, on_select = jump, on_cancel = jump,
          })
        end)
        -- a caller of the view that does not wait for the close
        vim.keymap.set("n", "gJ", function()
          require("pickers.native.view").open({
            title = "Files", items = { { text = "beta" } }, text = function(i) return i.text end,
            on_confirm = function(v) v.close() jump() end,
          })
        end)
        _G.start()
      ]],
      note = "the plain line again; gj and gJ open a list whose choice is in the same line, further to the left",
    },
    { input = "gj", note = "the list" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "<CR>", note = "<CR>: jump to the choice" },
    { wait = [[_G.jumped and _G.back()]], timeout = 9000, note = "it was chosen" },
    { steady = 300, note = "nothing more happens" },
    { expect = [[_G.eq(_G.at(), 2)]], note = "the cursor stays on the choice" },
    { lua = [[_G.start()]], note = "back to the h" },
    { input = "gj", note = "the list again" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "<Esc>", note = "<Esc>, answered with a jump, too" },
    { wait = [[_G.jumped and _G.back()]], timeout = 9000, note = "it was answered" },
    { steady = 300, note = "nothing more happens" },
    { expect = [[_G.eq(_G.at(), 2)]], note = "the cursor stays where the jump put it" },
    { lua = [[_G.start()]], note = "back to the h" },
    { input = "gJ", note = "the list that jumps at once, without waiting for the close" },
    { wait = [[_G.open()]], timeout = 9000, note = "it takes input" },
    { input = "<CR>", note = "<CR>" },
    { wait = [[_G.jumped and _G.back()]], timeout = 9000, note = "it was chosen" },
    { steady = 300, note = "nothing more happens" },
    { expect = [[_G.eq(_G.at(), 2)]], note = "the cursor stays on the choice" },
  },
}
