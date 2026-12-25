-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on telescope. One that the
-- engine brings back answers again.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-again-telescope",
  feature = "pickers.provider",
  title = "a list of places on telescope answers again when it is brought back",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("telescope.nvim", "plenary.nvim")]],
      reason = "telescope is not to be found",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("telescope", "again")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
