-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on the native list. Preview,
-- split keys, a file on another computer, a list without places.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-native",
  feature = "pickers.provider",
  title = "rows that are places in files are previewed and opened at their line on the native list",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core, which the native engine needs",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("native")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
