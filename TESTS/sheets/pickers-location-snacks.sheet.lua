-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on the real snacks. Preview,
-- split keys and quickfix list, a file on another computer, a list without places.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-snacks",
  feature = "pickers.provider",
  title = "rows that are places in files are previewed and opened at their line on snacks",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks is not to be found",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("snacks")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
