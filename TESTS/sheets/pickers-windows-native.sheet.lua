-- Feature pickers.items on the native engine, two lists at once and a smaller editor: a second list opens over
-- the first, typing filters only the list the cursor is in, <Esc> closes that one and leaves the other, and
-- `require("pickers").focus()` leads into the list that is left. Then the editor gets smaller: the windows of
-- the list follow and stay inside it, with the rows and what was typed.
-- Needs a lib.nvim with `lib.nvim.pick.core`.
return {
  id = "pickers.windows-native",
  feature = "pickers.items",
  title = "pickers.items on the native engine: two lists at once, and the list follows the size of the editor",
  task = "pickers.nvim/native-engine-engines-native-lua-mit-liste-und-prompt-auf",
  engine = "rpc",
  sizes = { { rows = 30, cols = 110 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core (the native engine needs it)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.open_list("native")]],
      note = "pickers.items with three rows on the native engine",
    },
    {
      wait = [[_G.on_screen("alpha one") and _G.on_screen("beta two") and _G.on_screen("alpha three")]],
      timeout = 15000,
      note = "the first list shows its three rows",
    },
    {
      lua = [[
        _G.first = require("pickers").current()
        _G.inside = function(view)
          for _, win in pairs(view.windows()) do
            local c = vim.api.nvim_win_get_config(win)
            local row, col = vim.api.nvim_win_get_position(win)[1], vim.api.nvim_win_get_position(win)[2]
            if row < 0 or col < 0 then return false end
            if col + c.width > vim.o.columns or row + c.height > vim.o.lines then return false end
          end
          return true
        end
        _G.width_of = function(view)
          return vim.api.nvim_win_get_width(view.windows().prompt)
        end
        _G.second_choice = nil
        require("pickers.engines.native").pick_item({
          items = { "gamma four", "delta five", "gamma six" },
          prompt = "Second",
          on_select = function(item) _G.second_choice = item end,
        })
      ]],
      note = "a second list of the native engine, opened while the first is open",
    },
    {
      wait = [[_G.on_screen("gamma four") and _G.on_screen("delta five")]],
      timeout = 10000,
      note = "the second list shows its rows",
    },
    {
      expect = [[require("pickers").current() ~= _G.first and not _G.first.is_closed()]],
      note = "the cursor is in the second list, and the first is still open",
    },
    { input = "del", note = "type del" },
    {
      wait = [[_G.eq(require("pickers").current().query(), "del") and not _G.on_screen("gamma four")]],
      timeout = 5000,
      note = "the second list narrows to delta five",
    },
    { expect = [[_G.eq(_G.first.query(), "")]], note = "nothing was typed into the first list" },
    {
      expect = [[_G.eq(#vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(_G.first.windows().list), 0, -1, false), 3)]],
      note = "which still has its three rows",
    },
    { input = "<Esc>", note = "close the second list" },
    {
      wait = [[not _G.on_screen("delta five") and _G.on_screen("alpha one")]],
      timeout = 10000,
      note = "the second list is gone, the first is still there",
    },
    { expect = [[not _G.first.is_closed()]], note = "the first list was not closed with it" },
    {
      expect = [[require("pickers").current() == _G.first]],
      note = "pickers.current() names the list that is left",
    },
    { lua = [[_G.back = require("pickers").focus()]], note = "pickers.focus()" },
    {
      wait = [[_G.back == true and vim.api.nvim_get_current_win() == _G.first.windows().prompt and vim.api.nvim_get_mode().mode == "i"]],
      timeout = 5000,
      note = "the cursor is in the prompt of the first list, in Insert mode",
    },
    { input = "al", note = "type al" },
    {
      wait = [[_G.on_screen("2/3") and not _G.on_screen("beta two")]],
      timeout = 5000,
      note = "the first list filters",
    },

    -- a smaller editor
    {
      lua = [[_G.wide = _G.width_of(_G.first); vim.o.columns = 70; vim.o.lines = 20; vim.api.nvim_exec_autocmds("VimResized", {})]],
      note = "the editor shrinks to 70 columns and 20 lines",
    },
    {
      wait = [[_G.width_of(_G.first) < _G.wide and _G.inside(_G.first)]],
      timeout = 10000,
      note = "the windows of the list are narrower and inside the editor",
    },
    {
      expect = [[_G.on_screen("alpha one") and _G.on_screen("alpha three") and _G.on_screen("2/3")]],
      note = "with the narrowed rows and the count",
    },
    { expect = [[_G.eq(_G.first.query(), "al")]], note = "and al still typed" },
    {
      expect = [[vim.api.nvim_get_current_win() == _G.first.windows().prompt]],
      note = "the cursor is still in the prompt",
    },
    {
      lua = [[vim.o.columns = 110; vim.o.lines = 30; vim.api.nvim_exec_autocmds("VimResized", {})]],
      note = "back to 110 columns and 30 lines",
    },
    {
      wait = [[_G.width_of(_G.first) == _G.wide and _G.inside(_G.first)]],
      timeout = 10000,
      note = "the list is as wide as before",
    },
    { expect = [[_G.eq(_G.opened, 1)]], note = "the list was not opened again for any of it" },
    { input = "<Esc>", note = "close" },
    { wait = [[_G.first.is_closed()]], timeout = 10000, note = "the list is closed" },
    { expect = [[_G.second_choice == nil]], note = "nothing was chosen in the second list" },
  },
  judge = {
    "With two lists open, the second lies over the first and both are readable",
    "In the smaller editor nothing of the list is cut off or outside the screen",
  },
  manual = {
    "Should the height of a list be fixed (as now) or at most that high, shrinking to its rows?",
  },
}
