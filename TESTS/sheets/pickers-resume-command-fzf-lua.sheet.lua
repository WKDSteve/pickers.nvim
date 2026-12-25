-- Feature pickers.builtins (TESTS/sheets/features.lua) on the real fzf-lua: `:PickersResume` and `:Pickers builtin resume`
-- bring the last list back with what was typed, after `files`, `grep` and a list of `lib.nvim.pick`, dismissed or
-- answered. Without a list before there is a sentence and no error. Asked twice: fzf-lua hides its list before a choice
-- is told, or closes it (`no_hide`).
return {
  id = "pickers.resume-command-fzf-lua",
  feature = "pickers.builtins",
  title = ":PickersResume on fzf-lua brings the last list back with its query",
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
        vim.o.cmdheight = 4
        require("pickers").setup({ engine = "fzf", deps_popup = false })
        _G.provider_setup("fzf")
        ---fzf-lua hides its list before a choice is told, or closes it.
        function _G.kind(no_hide)
          require("fzf-lua").setup({ defaults = { no_hide = no_hide } }, true)
        end
        function _G.open(what)
          _G.ends, _G.notes, vim.v.errmsg = {}, {}, ""
          local opts = {
            on_select = function(item)
              table.insert(_G.ends, type(item) == "table" and vim.fs.basename(item.file) or item)
            end,
            on_cancel = function() table.insert(_G.ends, "cancel") end,
          }
          if what == "list" then
            opts.title, opts.items = "Rows", { "first row", "last row" }
          else
            opts.roots = { vim.fn.getcwd() .. "/docs" }
          end
          require("lib.nvim.pick")[what](opts)
        end
        ---The query stands in the prompt and its row in the list: a <CR> before that would find nothing to choose.
        function _G.typed(query, row)
          return _G.lists() == 1 and _G.on_screen(query) and _G.on_screen(row)
        end
        ---Every note since the list was opened, and how many of them say that it was answered already.
        function _G.said()
          local n = 0
          for _, note in ipairs(_G.notes) do
            if note:find("answered already", 1, true) then n = n + 1 end
          end
          return { #_G.notes, n }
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
    { input = ":PickersResume<CR>", note = "without a list before" },
    { wait = [[_G.later(500)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.on_screen("No resume data available"), _G.lists(), vim.fn.mode(), vim.v.errmsg }, { true, 0, "n", "" })]],
      note = "a sentence, no list and no error",
    },
    { lua = [[_G.kind(false)]], note = "hidden" },
    { lua = [[_G.open("list")]], note = "list" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "lstrw", note = "typed" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("lstrw") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("list")]], note = "list once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "lstrw", note = "typed" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("files")]], note = "files" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "CHNGLOG", note = "typed" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("CHNGLOG") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("files")]], note = "files once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "CHNGLOG", note = "typed" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("grep")]], note = "grep" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "picker[s]", note = "typed" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("picker[s]") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("grep")]], note = "grep once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "picker[s]", note = "typed" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
    { lua = [[_G.kind(true)]], note = "closed (no_hide)" },
    { lua = [[_G.open("list")]], note = "list" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "lstrw", note = "typed" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("lstrw") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("list")]], note = "list once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "lstrw", note = "typed" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("lstrw", "last row") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("files")]], note = "files" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "CHNGLOG", note = "typed" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("CHNGLOG") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("files")]], note = "files once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "CHNGLOG", note = "typed" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("CHNGLOG", "CHANGELOG.md") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("grep")]], note = "grep" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "picker[s]", note = "typed" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.on_screen("picker[s]") }, { { "cancel" }, false })]],
      note = "told",
    },
    { input = ":PickersResume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.said() }, { { "cancel" }, { _G.once, _G.once } })]],
      note = "it was answered already",
    },
    { lua = [[_G.open("grep")]], note = "grep once more" },
    {
      wait = [[_G.lists() == 1 and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "picker[s]", note = "typed" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "shown",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.ends[1] ~= "cancel", _G.said() }, { 1, true, { 0, 0 } })]],
      note = "told once",
    },
    { input = ":Pickers builtin resume<CR>", note = "brought back" },
    {
      wait = [[_G.typed("picker[s]", ".md:") and vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "with what was typed",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { input = "<CR>", note = "a second choice" },
    { wait = [[_G.lists() == 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "it closes" },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      expect = [[_G.eq({ #_G.ends, _G.said(), vim.v.errmsg }, { 1, { _G.once, _G.once }, "" })]],
      note = "it was answered already",
    },
  },
}
