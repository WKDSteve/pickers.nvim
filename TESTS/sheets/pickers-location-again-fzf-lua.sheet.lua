-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on fzf-lua. The entry
-- actions for a file ask for the place, and a list that the engine brings back answers again.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-again-fzf-lua",
  feature = "pickers.provider",
  title = "the path of a row that is a place is copied, revealed and opened behind fzf-lua, and the list answers again when it is brought back",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").lib_reaches()]],
      reason = "this lib.nvim has no `places.reach`: no list with `location` is brought back to answer again, and no file on another computer is asked about",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("fzf", "again")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
