-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: `set_items` closes the open list and opens it
-- anew. The fzf of the closed one ends a moment later, and must not take the new one with it. Asked twice: fzf-lua hides
-- its list by default before a choice is told, with `no_hide` it closes it.
return {
  id = "pickers.reopen-fzf-lua",
  feature = "pickers.provider",
  title = "a list on fzf-lua that gets other rows can still be closed",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        require("fzf-lua").setup({})
        _G.provider_setup("fzf")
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
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "fzf" then n = n + 1 end
          end
          return n
        end]],
      note = "a list on the engine, and a count of the lists on the screen",
    },
    {
      lua = [[_G.list()
        _G.waits = not require("pickers.engines.fzf_version").ready()
        _G.handle.close()]],
      note = "a list that its caller closes before fzf-lua has opened it",
    },
    { expect = [[_G.waits]], note = "the first list waits for the version of fzf" },
    { wait = [[_G.later(1000)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.lists(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { {}, 0, "n", {}, "" })]],
      note = "there is none, no report and no error",
    },
    { lua = [[_G.list()]], note = "hidden: a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { steady = 150 },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it opens again, to be typed in",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(vim.fn.mode(), "t")]], note = "and stays so" },
    { lua = [[_G.handle.set_items({ "third row", "last row" })]], note = "and once more" },
    {
      wait = [[_G.on_screen("third row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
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
    { lua = [[_G.list()]], note = "hidden: a list that its caller closes after other rows" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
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
    {
      lua = [[require("fzf-lua").setup({ defaults = { no_hide = true } }, true)]],
      note = "from here on fzf-lua closes its list instead of hiding it",
    },
    { lua = [[_G.list()]], note = "closed: a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { steady = 150 },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it opens again, to be typed in",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(vim.fn.mode(), "t")]], note = "and stays so" },
    { lua = [[_G.handle.set_items({ "third row", "last row" })]], note = "and once more" },
    {
      wait = [[_G.on_screen("third row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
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
    { lua = [[_G.list()]], note = "closed: a list that its caller closes after other rows" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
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
  },
}
