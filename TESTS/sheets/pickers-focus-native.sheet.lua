-- Feature pickers.items on the native engine, the windows of the list: the cursor leaves the list for the window
-- behind it and the list stays open; rows that arrive then do not take the cursor back; `require("pickers").focus()`
-- leads back into the prompt, with what was typed still there, and typing goes on; <Esc> closes the list.
-- Needs a lib.nvim with `lib.nvim.pick.core`.
return {
  id = "pickers.focus-native",
  feature = "pickers.items",
  title = "pickers.items on the native engine: the list survives a change of window, and focus() leads back into it",
  task = "pickers.nvim/native-engine-engines-native-lua-mit-liste-und-prompt-auf",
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
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.editor_win = vim.api.nvim_get_current_win(); _G.open_list("native")]],
      note = "pickers.items with three rows on the native engine; the window behind it is remembered",
    },
    {
      wait = [[_G.on_screen("alpha one") and _G.on_screen("beta two") and _G.on_screen("alpha three")]],
      timeout = 15000,
      note = "the list shows its three rows",
    },
    { input = "al", note = "type al" },
    { wait = [[_G.on_screen("2/3")]], timeout = 5000, note = "two rows match" },
    {
      expect = [[require("pickers").current() == require("pickers.engines.native").current()]],
      note = "pickers.current() is the list the cursor is in",
    },

    -- the cursor leaves the list
    {
      lua = [[_G.the_list = require("pickers").current(); vim.cmd("stopinsert"); vim.api.nvim_set_current_win(_G.editor_win)]],
      note = "go to the window behind the list, as <C-w>w or a click outside does",
    },
    {
      wait = [[vim.api.nvim_get_current_win() == _G.editor_win and vim.api.nvim_get_mode().mode == "n"]],
      timeout = 5000,
      note = "the cursor is in the window behind the list, in Normal mode",
    },
    {
      expect = [[_G.on_screen("alpha one") and _G.on_screen("alpha three") and _G.on_screen("2/3")]],
      note = "the list is still open, as it was",
    },
    {
      expect = [[require("pickers.engines.native").current() == nil]],
      note = "the engine has no list under the cursor",
    },
    {
      expect = [[require("pickers").current() == _G.the_list]],
      note = "pickers.current() still names the list the cursor was in last",
    },

    -- back without the mouse
    { lua = [[_G.back = require("pickers").focus()]], note = "pickers.focus()" },
    {
      wait = [[_G.back == true and vim.api.nvim_get_current_win() == _G.the_list.windows().prompt]],
      timeout = 5000,
      note = "the cursor is in the prompt of the list again",
    },
    { wait = [[vim.api.nvim_get_mode().mode == "i"]], timeout = 5000, note = "in Insert mode" },
    { expect = [[_G.eq(_G.the_list.query(), "al")]], note = "with al still typed" },
    { input = "p", note = "type on: p" },
    {
      wait = [[_G.on_screen("1/3") or _G.on_screen("2/3")]],
      timeout = 5000,
      note = "the list filters by alp",
    },
    { expect = [[_G.eq(_G.the_list.query(), "alp")]], note = "the key went behind what was typed" },
    { expect = [[_G.eq(_G.opened, 1)]], note = "the list was not opened again for any of it" },

    { input = "<Esc>", note = "close" },
    {
      wait = [[_G.the_list.is_closed() and not _G.on_screen("alpha three")]],
      timeout = 10000,
      note = "the list is closed",
    },
    { expect = [[require("pickers").current() == nil]], note = "and pickers.current() names none" },
    {
      expect = [[require("pickers").focus() == false]],
      note = "focus() says there is none to go to",
    },
  },
  judge = {
    "With the cursor in the window behind it, the list looks the same as before (border, rows, counter)",
  },
  manual = {
    "Click outside the list with the mouse, then use your own mapping of require('pickers').focus(): does it feel right, and should a key be bound by default?",
  },
}
