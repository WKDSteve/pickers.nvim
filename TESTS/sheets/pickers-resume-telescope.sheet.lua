-- Feature pickers.provider (TESTS/sheets/features.lua) on the real telescope: `:Telescope resume` brings a list back that is over.
-- One that its caller closed is shown like any other and reports nothing.
return {
  id = "pickers.resume-telescope",
  feature = "pickers.provider",
  title = "a list on telescope that is over can be brought back, and tells nothing twice",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("telescope.nvim", "plenary.nvim")]],
      reason = "telescope is not to be found",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        _G.provider_setup("telescope")
        function _G.resume()
          _G.notes = {}
          require("telescope.builtin").resume()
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
            if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "TelescopePrompt" then n = n + 1 end
          end
          return n
        end]],
      note = "a list on the engine, and a count of the lists on the screen",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { lua = [[_G.handle.close()]], note = "its caller closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { lua = [[_G.resume()]], note = "the user brings it back" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there again",
    },
    { wait = [[_G.later(400)]], timeout = 5000 },
    { expect = [[_G.eq({ _G.lists(), vim.fn.mode() }, { 1, "i" })]], note = "and stays" },
    { input = "<CR>", note = "a choice in it" },
    { wait = [[_G.lists() == 0]], timeout = 5000, note = "closes it" },
    { wait = [[_G.later(400)]], timeout = 5000 },
    {
      expect = [[_G.eq({ _G.ends, _G.notes, vim.fn.mode() }, { {}, {}, "n" })]],
      note = "without a report: its caller has closed it",
    },
  },
}
