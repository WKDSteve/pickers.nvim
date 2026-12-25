-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: `files`, `grep` and `smart` of `lib.nvim.pick`
-- that cannot open, without the program fzf and from the command-line window. fzf-lua says so itself and returns.
-- Every call has its one end then, `on_cancel`.
return {
  id = "pickers.find-not-opened",
  feature = "pickers.provider",
  title = "files, grep and smart that cannot open end their call once",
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
        vim.o.cmdheight = 6 -- the errors of fzf-lua are messages of several lines
        require("fzf-lua").setup({})
        _G.provider_setup("fzf")
        ---One call of each; `_G.ends` is every report.
        function _G.ask()
          _G.ends = {}
          for _, what in ipairs({ "files", "grep", "smart" }) do
            require("lib.nvim.pick")[what]({
              roots = { vim.fn.getcwd() .. "/docs" },
              on_select = function() table.insert(_G.ends, what .. " chosen") end,
              on_cancel = function() table.insert(_G.ends, what) end,
            })
          end
        end
        ---The reports in the order of their names.
        function _G.sorted()
          local got = vim.deepcopy(_G.ends)
          table.sort(got)
          return got
        end
        _G.path = vim.env.PATH
        vim.env.PATH = ""
        _G.ask()]],
      note = "without the program fzf, before its version was looked up",
    },
    { wait = [[#_G.ends >= 3]], timeout = 9000, note = "the calls end" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.sorted(), { "files", "grep", "smart" })]], note = "once each" },
    { lua = [[_G.ask()]], note = "without it, once more" },
    { wait = [[#_G.ends >= 3]], timeout = 9000, note = "the calls end" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.sorted(), { "files", "grep", "smart" })]], note = "once each" },
    { lua = [[vim.env.PATH = _G.path]], note = "fzf is there again" },
    { input = "q:", note = "the command-line window" },
    { wait = [[vim.fn.getcmdwintype() == ":"]], timeout = 3000 },
    { lua = [[_G.ask()]], note = "fzf-lua does not open from there" },
    { wait = [[#_G.ends >= 3]], timeout = 9000, note = "the calls end" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.sorted(), { "files", "grep", "smart" })]], note = "once each" },
    { input = ":q<CR>", note = "out of the command-line window" },
    { wait = [[vim.fn.getcmdwintype() == "" and vim.fn.mode() == "n"]], timeout = 3000 },
    {
      lua = [[_G.ends = {}
        require("lib.nvim.pick").files({
          roots = { vim.fn.getcwd() .. "/docs" },
          on_cancel = function() table.insert(_G.ends, "files") end,
        })]],
      note = "files with fzf",
    },
    {
      wait = [[vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "opens",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, {})]], note = "without a report" },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends > 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "is told" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, { "files" })]], note = "once" },
    {
      lua = [[_G.ends = {}
        require("lib.nvim.pick").grep({
          roots = { vim.fn.getcwd() .. "/docs" },
          on_cancel = function() table.insert(_G.ends, "grep") end,
        })]],
      note = "grep with fzf",
    },
    {
      wait = [[vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "opens",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, {})]], note = "without a report" },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends > 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "is told" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, { "grep" })]], note = "once" },
    {
      lua = [[_G.ends = {}
        require("lib.nvim.pick").smart({
          roots = { vim.fn.getcwd() .. "/docs" },
          on_cancel = function() table.insert(_G.ends, "smart") end,
        })]],
      note = "smart with fzf",
    },
    {
      wait = [[vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
      timeout = 15000,
      note = "opens",
    },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, {})]], note = "without a report" },
    { input = "<C-c>", note = "dismissed" },
    { wait = [[#_G.ends > 0 and vim.fn.mode() == "n"]], timeout = 5000, note = "is told" },
    { wait = [[_G.later(300)]], timeout = 5000 },
    { expect = [[_G.eq(_G.ends, { "smart" })]], note = "once" },
  },
}
