-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: a list that cannot open.
-- fzf-lua says so itself and returns: nothing without the program fzf, a call that is over from the command-line window.
-- A call of `lib.nvim.pick` ends once then; one that names its engine is told that nothing opened, and no callback runs.
return {
  id = "pickers.provider-not-opened",
  feature = "pickers.provider",
  title = "a list that cannot open ends its call once",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[type((require("lib.nvim.pick")).serves) == "function"]],
      reason = "this lib.nvim has no pick.serves (a named engine)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        vim.o.cmdheight = 6 -- the errors of fzf-lua are messages of several lines
        require("fzf-lua").setup({})
        _G.provider_setup("fzf")
        ---`list` and `select`, by the configured engine or by a named one. `_G.ends` is every report.
        function _G.ask(engine)
          _G.ends, _G.back = {}, {}
          local pick = require("lib.nvim.pick")
          local function told(what)
            return function(item) table.insert(_G.ends, what .. " " .. tostring(item)) end
          end
          local handle, why = pick.list({
            engine = engine,
            title = "List",
            items = { "alpha", "beta" },
            on_select = told("list"),
            on_cancel = told("list"),
          })
          _G.handle = handle
          local opened, reason = pick.select({ "alpha", "beta" }, { engine = engine, prompt = "Select" }, told("select"))
          _G.back = { handle ~= nil, why ~= nil, opened, reason ~= nil }
        end]],
      note = "a list and a selection on the engine of lib.nvim.pick",
    },
    {
      wait = [[require("pickers.engines.fzf_version").install() and require("pickers.engines.fzf_version").ready()]],
      timeout = 9000,
      note = "the version of fzf is known: a list opens in the call itself",
    },
    {
      lua = [[_G.path = vim.env.PATH
        vim.env.PATH = ""
        _G.ask(nil)
        vim.env.PATH = _G.path]],
      note = "without the program fzf",
    },
    {
      wait = [[#_G.ends >= 2]],
      timeout = 3000,
      note = "both calls end",
    },
    { steady = 150 },
    {
      expect = [[_G.eq(_G.ends, { "list nil", "select nil" }) and _G.handle.is_closed()]],
      note = "once each, as dismissed",
    },
    { input = "q:", note = "the command-line window" },
    { wait = [[vim.fn.getcmdwintype() == ":"]], timeout = 3000 },
    { lua = [[_G.ask(nil)]], note = "fzf-lua does not open from there" },
    { wait = [[#_G.ends >= 2]], timeout = 3000, note = "both calls end" },
    { steady = 150 },
    { expect = [[_G.eq(_G.ends, { "list nil", "select nil" })]], note = "once each" },
    { input = ":q<CR>", note = "out of the command-line window" },
    { wait = [[vim.fn.getcmdwintype() == "" and vim.fn.mode() == "n"]], timeout = 3000 },
    {
      lua = [[vim.env.PATH = ""
        -- lib.nvim asks for the program itself: here it goes away after that
        require("lib.nvim.pick.engines").missing = function() end
        _G.ask("fzf-lua")
        vim.env.PATH = _G.path]],
      note = "fzf-lua by name, without the program fzf",
    },
    { steady = 300 },
    {
      expect = [[_G.eq({ _G.back, _G.ends }, { { false, true, false, true }, {} })]],
      note = "nothing opened, a reason, no callback",
    },
  },
}
