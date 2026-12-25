-- Feature pickers.provider (TESTS/sheets/features.lua): a list whose rows are places in files, on the native list. The entry
-- actions for a file ask for the place. The native list has nothing that brings it back.
-- The steps are in _location.lua, the same for every engine.
return {
  id = "pickers.location-again-native",
  feature = "pickers.provider",
  title = "the path of a row that is a place is copied, revealed and opened behind the native list",
  engine = "rpc",
  sizes = { { rows = 30, cols = 160 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core, which the native engine needs",
    },
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").lib_reaches()]],
      reason = "this lib.nvim has no `places.reach`: no list with `location` is brought back to answer again, and no file on another computer is asked about",
    },
  },
  steps = {
    {
      lua = [[local sheets = vim.fn.getcwd() .. "/TESTS/sheets/"
        dofile(sheets .. "_helpers.lua")
        dofile(sheets .. "_location.lua")("native", "again")]],
      note = "a list on the engine; the steps start",
    },
    { wait = "_G.location_done()", timeout = 300000, note = "every step met the right place" },
  },
}
