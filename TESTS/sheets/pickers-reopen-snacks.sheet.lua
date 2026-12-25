-- Feature pickers.provider (TESTS/sheets/features.lua) on the real snacks: `set_items` closes the open list and opens it
-- anew. The end of Insert mode of the closed one must not reach the prompt of the new one.
return {
  id = "pickers.reopen-snacks",
  feature = "pickers.provider",
  title = "a list on snacks that gets other rows can still be typed in",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks is not to be found",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        _G.provider_setup("snacks")
        function _G.list()
          _G.ends = {}
          _G.handle = require("lib.nvim.pick").list({
            title = "Rows",
            items = { "first row" },
            on_select = function(item) table.insert(_G.ends, item) end,
            on_cancel = function() table.insert(_G.ends, "cancel") end,
          })
        end
        ---How many windows show a list.
        function _G.lists()
          local n = 0
          for _, win in ipairs(vim.api.nvim_list_wins()) do
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "snacks_picker_input" then n = n + 1 end
          end
          return n
        end]],
      note = "a list on the engine, and a count of the lists on the screen",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { steady = 150 },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it opens again, to be typed in",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(vim.fn.mode(), "i")]], note = "and stays so" },
    { lua = [[_G.handle.set_items({ "third row", "last row" })]], note = "and once more" },
    {
      wait = [[_G.on_screen("third row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "again",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), _G.on_screen("first row"), _G.on_screen("second row") }, { 1, false, false })]],
      note = "one list, the ones before are gone",
    },
    { input = "last", note = "typed" },
    { wait = [[not _G.on_screen("third row")]], timeout = 5000, note = "it filters" },
    { input = "<CR>", note = "the choice" },
    { wait = [[#_G.ends > 0]], timeout = 5000, note = "is told" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.lists(), vim.fn.mode() }, { { "last row" }, 0, "n" })]],
      note = "once, and no list stays on the screen",
    },
    { lua = [[_G.list()]], note = "a list that its caller closes after other rows" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it opens again",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { lua = [[_G.handle.close()]], note = "closed by the caller" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.lists(), vim.fn.mode() }, { {}, 0, "n" })]],
      note = "gone, without a report",
    },
    { lua = [[_G.list()]], note = "a list that is dismissed after other rows" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it opens again",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends > 0 and _G.lists() == 0]], timeout = 5000, note = "it closes" },
    { expect = [[_G.eq(_G.ends, { "cancel" })]], note = "told once" },
  },
}
