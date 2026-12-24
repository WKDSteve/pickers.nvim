-- A folder that is really called `$NAME`, next to the one the variable points at, on the real telescope: find files,
-- grep, smart, filegrep and the folder picker show, preview, open and send to the quickfix list the literal one.
-- The steps are in _literal.lua, the same for the three engines.
return {
  id = "pickers.literal-telescope",
  feature = "pickers.actions",
  title = "A folder called $NAME is searched, previewed and opened as that folder on telescope",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("plenary.nvim", "telescope.nvim")]],
      reason = "telescope.nvim or plenary.nvim is not to be found",
    },
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        require("telescope").setup({})
        require("pickers").setup({ engine = "telescope" })
        dofile(sheets .. "_literal.lua")("telescope")]],
      note = "telescope, pickers.nvim on it, both folders; the steps start",
    },
    { wait = "_G.literal_done()", timeout = 120000, note = "every step met the literal folder" },
  },
}
