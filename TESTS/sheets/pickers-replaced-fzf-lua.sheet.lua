-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: two lists in one step, `set_items` right after
-- the list was asked for, or `close()` and a new one. The first list of an editor waits for the version of fzf, and is
-- replaced before it has opened. The second one stands, is answered and ends once; the first tells nothing.
return {
  id = "pickers.replaced-fzf-lua",
  feature = "pickers.provider",
  title = "a list on fzf-lua that is replaced in the same step does not take the next one with it",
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
        _G.provider_setup("fzf")
        ---fzf-lua hides its list before a choice is told, or closes it.
        function _G.kind(no_hide)
          require("fzf-lua").setup({ defaults = { no_hide = no_hide } }, true)
        end
        ---As in a fresh editor: the version of fzf has to be looked up again.
        function _G.fresh()
          package.loaded["pickers.engines.fzf_version"] = nil
        end
        function _G.list(name, row)
          local ends = {}
          _G.ends[name] = ends
          return require("lib.nvim.pick").list({
            title = "Rows",
            items = { row },
            on_select = function(item) table.insert(ends, item) end,
            on_cancel = function() table.insert(ends, "cancel") end,
          })
        end
        ---A list and, in the same step, what takes its place. `_G.waits`: the version of fzf is not known yet.
        _G.ways = {
          set_items = function()
            _G.handle = _G.list("second", "first row")
            _G.handle.set_items({ "second row" })
          end,
          new_list = function()
            local first = _G.list("first", "first row")
            first.close()
            _G.handle = _G.list("second", "second row")
          end,
        }
        function _G.go(way)
          _G.ends, _G.notes, vim.v.errmsg = { first = {} }, {}, ""
          _G.ways[way]()
          _G.waits = not require("pickers.engines.fzf_version").ready()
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
    { lua = [[_G.kind(false)]], note = "hidden, the version is looked up" },
    { lua = [[_G.go("set_items")]], note = "other rows in the same step" },
    { expect = [[_G.waits == true]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<CR>", note = "a choice" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "second row" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(false)]], note = "hidden, the version is looked up" },
    { lua = [[_G.fresh()]], note = "as in a fresh editor" },
    { lua = [[_G.go("new_list")]], note = "closed, and a new list in the same step" },
    { expect = [[_G.waits == true]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "cancel" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(true)]], note = "closed, the version is looked up" },
    { lua = [[_G.fresh()]], note = "as in a fresh editor" },
    { lua = [[_G.go("set_items")]], note = "other rows in the same step" },
    { expect = [[_G.waits == true]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<CR>", note = "a choice" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "second row" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(true)]], note = "closed, the version is looked up" },
    { lua = [[_G.fresh()]], note = "as in a fresh editor" },
    { lua = [[_G.go("new_list")]], note = "closed, and a new list in the same step" },
    { expect = [[_G.waits == true]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<CR>", note = "a choice" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "second row" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(false)]], note = "hidden, the version is known" },
    { lua = [[_G.go("set_items")]], note = "other rows in the same step" },
    { expect = [[_G.waits == false]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "cancel" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(false)]], note = "hidden, the version is known" },
    { lua = [[_G.go("new_list")]], note = "closed, and a new list in the same step" },
    { expect = [[_G.waits == false]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<CR>", note = "a choice" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "second row" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(true)]], note = "closed, the version is known" },
    { lua = [[_G.go("set_items")]], note = "other rows in the same step" },
    { expect = [[_G.waits == false]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<CR>", note = "a choice" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "second row" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
    { lua = [[_G.kind(true)]], note = "closed, the version is known" },
    { lua = [[_G.go("new_list")]], note = "closed, and a new list in the same step" },
    { expect = [[_G.waits == false]] },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "the second list is there",
    },
    { wait = [[_G.later(900)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.lists(), vim.fn.mode(), _G.handle.is_closed(), _G.ends }, { 1, "t", false, { first = {}, second = {} } })]],
      note = "and stays, nothing is told",
    },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends.second > 0 and _G.lists() == 0]], timeout = 5000, note = "it ends" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.handle.is_closed(), #vim.api.nvim_list_wins(), vim.fn.mode(), _G.notes, vim.v.errmsg }, { { first = {}, second = { "cancel" } }, true, 1, "n", {}, "" })]],
      note = "once, the first tells nothing, no window is left",
    },
  },
}
