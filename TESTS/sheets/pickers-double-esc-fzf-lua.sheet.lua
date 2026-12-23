-- Two <Esc> close a picker on the real fzf-lua, and the next picker is as good as the first: after an action its
-- window goes. Closing the window under fzf (nvim_win_close) left fzf-lua believing the picker was open, and the next
-- one stayed on the screen, over what the action had opened.
-- Needs fzf-lua and the programs fzf and fd; the workflow provides them.
return {
  id = "pickers.double-esc-fzf-lua",
  feature = "pickers.keys",
  title = "fzf-lua: <Esc><Esc> closes the picker, and the next one closes after its action",
  task = "pickers.nvim/abnahme-runde-pickers-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      _G.mouse_project()
      -- an OCR that answers at once, in a split as images.nvim does it
      package.loaded["images.ocr"] = { available = function() return true end }
      package.loaded["images.integrations.picker"] = {
        available = function() return true end,
        is_image = function(p) return p:find("%.png$") ~= nil end,
        preview = function() return false end,
      }
      package.loaded["images"] = { ocr = function()
        vim.cmd("botright new")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, { "THE TEXT" })
        return true
      end }
      vim.fn.writefile({ "x" }, _G.proj .. "/imageq9.png")
      require("pickers").setup({ engine = "fzf" })
      _G.floats = function()
        return #vim.tbl_filter(function(w) return vim.api.nvim_win_get_config(w).relative ~= "" end,
          vim.api.nvim_list_wins())
      end
      _G.open = function()
        return vim.bo.filetype == "fzf" and vim.fn.mode() == "t" and _G.on_screen("imageq9.png")
      end]],
      note = "a project with an image, pickers.nvim on fzf-lua",
    },
    { input = ":Pickers cwd files<CR>" },
    { wait = "_G.open()", timeout = 15000, note = "the files picker is open" },
    { input = "<Esc>", note = "the first <Esc>: Normal mode" },
    { wait = [[vim.api.nvim_get_mode().mode == "nt" and _G.floats() > 0]], timeout = 5000 },
    { input = "<Esc>", note = "the second closes it" },
    { wait = [[_G.floats() == 0 and vim.api.nvim_get_mode().mode == "n"]], timeout = 5000 },

    { input = ":Pickers cwd files<CR>", note = "the next picker" },
    { wait = "_G.open()", timeout = 15000 },
    { input = "imageq9" },
    { wait = [[not _G.on_screen("beta.txt")]], timeout = 5000, note = "narrowed to the image" },
    { input = "<M-u>", note = "an action that shows its answer in a split" },
    { wait = [[_G.on_screen("THE TEXT")]], timeout = 10000 },
    {
      wait = [[_G.floats() == 0 and vim.api.nvim_get_mode().mode == "n"]],
      timeout = 5000,
      note = "the picker is gone, the answer has the focus",
    },
  },
}
