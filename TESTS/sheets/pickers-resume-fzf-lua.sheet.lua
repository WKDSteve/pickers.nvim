-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: `:FzfLua resume` brings a list back that is over.
-- One that its caller closed is shown like any other and reports nothing. In one that was answered or dismissed a choice
-- and a key reach no callback, and the user is told once that it was answered already.
return {
  id = "pickers.resume-fzf-lua",
  feature = "pickers.provider",
  title = "a list on fzf-lua that is over can be brought back, and tells nothing twice",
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
        function _G.resume()
          _G.notes = {}
          require("fzf-lua").resume()
        end
        function _G.list()
          _G.ends, _G.notes = {}, {}
          _G.handle = require("lib.nvim.pick").list({
            title = "Rows",
            items = { "first row" },
            actions = {
              key = { key = "<M-k>", desc = "key", fn = function() table.insert(_G.ends, "key") end },
            },
            on_select = function(item) table.insert(_G.ends, item) end,
            on_cancel = function() table.insert(_G.ends, "cancel") end,
          })
        end
        function _G.choose()
          _G.ends, _G.notes = {}, {}
          require("lib.nvim.pick").select({ "first row" }, { prompt = "Rows" }, function(item)
            table.insert(_G.ends, item or "cancel")
          end)
        end
        function _G.find()
          _G.ends, _G.notes = {}, {}
          require("lib.nvim.pick").files({
            roots = { vim.fn.getcwd() .. "/docs" },
            query = "CHANGELOG",
            on_select = function(item) table.insert(_G.ends, vim.fs.basename(item.file)) end,
          })
        end
        ---How often the user was told; a lib.nvim before that sentence has none.
        function _G.said()
          local n = 0
          for _, note in ipairs(_G.notes) do
            if note:find("answered already", 1, true) then n = n + 1 end
          end
          return n
        end
        local ok, closing = pcall(require, "lib.nvim.pick.engines.closing")
        _G.once = ok and closing.answered_before and 1 or 0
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
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { lua = [[_G.handle.close()]], note = "its caller closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { lua = [[_G.resume()]], note = "the user brings it back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { expect = [[_G.eq({ _G.lists(), vim.fn.mode() }, { 1, "t" })]], note = "and stays" },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.notes, vim.fn.mode() }, { {}, {}, "n" })]],
      note = "without a report: its caller has closed it",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR><CR>", note = "a choice, with a second <CR> behind it" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, 0 })]],
      note = "one report",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR>", note = "chosen again" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, _G.once })]],
      note = "nothing is done, and the user is told so once",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<M-k>", note = "the key" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, _G.once })]],
      note = "nothing is done, and the user is told so once",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, 0 })]],
      note = "a dismissal is no answer",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<M-k>", note = "the key" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "key" }, 0 })]],
      note = "one report",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR>", note = "a choice after the key" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "key" }, _G.once })]],
      note = "nothing is done, and the user is told so once",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, 0 })]],
      note = "one report",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR>", note = "a choice after the dismissal" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, _G.once })]],
      note = "nothing is done, and the user is told so once",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { lua = [[_G.handle.set_items({ "first row", "other" })]], note = "that gets other rows" },
    { wait = [[_G.on_screen("other")]], timeout = 15000, note = "it opens again" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "to be typed in",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, 0 })]],
      note = "one report, nothing about the list before",
    },
    { lua = [[_G.choose()]], note = "a select" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR><CR>", note = "a choice, with a second <CR> behind it" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, 0 })]],
      note = "one report",
    },
    { lua = [[_G.resume()]], note = "brought back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR>", note = "chosen again" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "first row" }, _G.once })]],
      note = "nothing is done, and the user is told so once",
    },
    { lua = [[_G.find()]], note = "the files" },
    {
      wait = [[_G.on_screen("CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "are there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { input = "<CR><CR>", note = "a choice, with a second <CR> behind it" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "CHANGELOG.md" }, 0 })]],
      note = "one report",
    },
  },
}
