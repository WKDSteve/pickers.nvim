-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on the real fzf-lua. Preview,
-- split keys and quickfix list, a file on another computer, a list without places.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-fzf-lua",
  feature = "pickers.provider",
  title = "rows that are places in files are previewed and opened at their line on fzf-lua",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("fzf")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
