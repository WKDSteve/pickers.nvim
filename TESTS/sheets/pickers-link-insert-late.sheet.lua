-- Feature pickers.keys (TESTS/sheets/features.lua) on every real engine: <M-n> writes its link after the list is closed.
-- When the window behind shows another buffer by then, nothing is written and a message says so.
-- fzf-lua is asked twice: by default it only hides its list before a key acts, with `no_hide` it closes the list and
-- forgets which window it was opened from.
return {
  id = "pickers.link-insert-late",
  feature = "pickers.keys",
  title = "<M-n> writes a link into the buffer it was asked for, or none",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("plenary.nvim", "telescope.nvim", "fzf-lua", "snacks.nvim")]],
      reason = "telescope, fzf-lua or snacks is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core (the native engine needs it)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        require("snacks").setup({ picker = { enabled = true } })
        require("telescope").setup({})
        require("fzf-lua").setup({})
        require("pickers").setup({ engine = "native", deps_popup = false })
        _G.mouse_project()
        _G.win = vim.api.nvim_get_current_win()
        function _G.open(name, late)
          vim.cmd("stopinsert")
          vim.cmd("enew!")
          _G.note, _G.notes, _G.other = vim.api.nvim_get_current_buf(), {}, nil
          vim.api.nvim_buf_set_lines(_G.note, 0, -1, false, { "here" })
          if late then
            -- something else puts another buffer into the window as soon as the list is closed
            vim.schedule(function()
              vim.api.nvim_create_autocmd("WinEnter", {
                once = true,
                callback = function()
                  _G.other = vim.api.nvim_create_buf(true, false)
                  vim.api.nvim_win_set_buf(_G.win, _G.other)
                end,
              })
            end)
          end
          local engine = require("pickers.engines." .. name)
          -- on fzf-lua the lists of files have the key
          if name == "fzf" then
            return engine.pick_files({ prompt = "Files> ", roots = { vim.fn.getcwd() }, query = "beta", find = {} })
          end
          engine.pick_item({
            prompt = "Files",
            items = { { text = "beta", file = vim.fn.getcwd() .. "/beta.txt" } },
            on_select = function() end,
          })
        end
        function _G.text(buf) return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|") end]],
      note = "a project, and a way to open a list of one file on each engine",
    },
    { lua = [[_G.open("telescope", false)]], note = "telescope: nothing changes behind the list" },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[_G.text(_G.note):find("beta.txt", 1, true) ~= nil]],
      timeout = 9000,
      note = "it is written",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    {
      lua = [[_G.open("telescope", true)]],
      note = "telescope: the window gets another buffer meanwhile",
    },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[table.concat(_G.notes, "|"):find("no link inserted", 1, true) ~= nil]],
      timeout = 9000,
      note = "it says that nothing was written",
    },
    {
      expect = [[_G.eq({ _G.text(_G.note), _G.text(_G.other) }, { "here", "" })]],
      note = "neither into the buffer it was asked for nor into the other one",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    { lua = [[_G.open("fzf", false)]], note = "fzf: nothing changes behind the list" },
    {
      wait = [[_G.fzf_ready() and _G.on_screen("beta")]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[_G.text(_G.note):find("beta.txt", 1, true) ~= nil]],
      timeout = 9000,
      note = "it is written",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    { lua = [[_G.open("fzf", true)]], note = "fzf: the window gets another buffer meanwhile" },
    {
      wait = [[_G.fzf_ready() and _G.on_screen("beta")]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[table.concat(_G.notes, "|"):find("no link inserted", 1, true) ~= nil]],
      timeout = 9000,
      note = "it says that nothing was written",
    },
    {
      expect = [[_G.eq({ _G.text(_G.note), _G.text(_G.other) }, { "here", "" })]],
      note = "neither into the buffer it was asked for nor into the other one",
    },
    {
      -- on Windows the key ends fzf (the short bind of the entry actions), so there is nothing to hide
      expect = [[(require("fzf-lua.utils").__CTX() ~= nil) == (vim.fn.has("win32") == 0)]],
      note = "away from Windows fzf-lua only hid this list and kept its own context of it",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    {
      lua = [[require("fzf-lua").setup({ defaults = { no_hide = true } }, true)]],
      note = "from here on fzf-lua closes its list instead of hiding it",
    },
    { lua = [[_G.open("fzf", false)]], note = "fzf closed: nothing changes behind the list" },
    {
      wait = [[_G.fzf_ready() and _G.on_screen("beta")]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[_G.text(_G.note):find("beta.txt", 1, true) ~= nil]],
      timeout = 9000,
      note = "it is written",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    {
      lua = [[_G.open("fzf", true)]],
      note = "fzf closed: the window gets another buffer meanwhile",
    },
    {
      wait = [[_G.fzf_ready() and _G.on_screen("beta")]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[table.concat(_G.notes, "|"):find("no link inserted", 1, true) ~= nil]],
      timeout = 9000,
      note = "it says that nothing was written",
    },
    {
      expect = [[_G.eq({ _G.text(_G.note), _G.text(_G.other) }, { "here", "" })]],
      note = "neither into the buffer it was asked for nor into the other one",
    },
    {
      expect = [[require("fzf-lua.utils").__CTX() == nil]],
      note = "fzf-lua closed this list and has no context of its own any more",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    { lua = [[_G.open("snacks", false)]], note = "snacks: nothing changes behind the list" },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[_G.text(_G.note):find("beta.txt", 1, true) ~= nil]],
      timeout = 9000,
      note = "it is written",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    {
      lua = [[_G.open("snacks", true)]],
      note = "snacks: the window gets another buffer meanwhile",
    },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "snacks_picker_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[table.concat(_G.notes, "|"):find("no link inserted", 1, true) ~= nil]],
      timeout = 9000,
      note = "it says that nothing was written",
    },
    {
      expect = [[_G.eq({ _G.text(_G.note), _G.text(_G.other) }, { "here", "" })]],
      note = "neither into the buffer it was asked for nor into the other one",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    { lua = [[_G.open("native", false)]], note = "native: nothing changes behind the list" },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "pickers_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[_G.text(_G.note):find("beta.txt", 1, true) ~= nil]],
      timeout = 9000,
      note = "it is written",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
    {
      lua = [[_G.open("native", true)]],
      note = "native: the window gets another buffer meanwhile",
    },
    {
      wait = [[_G.on_screen("beta") and vim.bo.filetype == "pickers_input" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "the list",
    },
    { steady = 150 },
    { input = "<M-n>", note = "a link to the row" },
    {
      wait = [[table.concat(_G.notes, "|"):find("no link inserted", 1, true) ~= nil]],
      timeout = 9000,
      note = "it says that nothing was written",
    },
    {
      expect = [[_G.eq({ _G.text(_G.note), _G.text(_G.other) }, { "here", "" })]],
      note = "neither into the buffer it was asked for nor into the other one",
    },
    { input = "<Esc>", note = "Normal mode" },
    { wait = [[vim.fn.mode() == "n"]], timeout = 5000 },
  },
}
