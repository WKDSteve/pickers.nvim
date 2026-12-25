-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: `:FzfLua resume` brings a list back that is over.
-- One that its caller closed is shown like any other and reports nothing.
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
  },
}
