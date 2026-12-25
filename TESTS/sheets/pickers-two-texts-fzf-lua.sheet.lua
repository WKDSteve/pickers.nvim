-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: the limit of a list of `lib.nvim.pick`
-- with `format` and `text`. fzf matches the text it shows and nothing else, so `text` does not count there; the row
-- that is handed over is the right one all the same.
return {
  id = "pickers.two-texts-fzf-lua",
  feature = "pickers.provider",
  title = "lib.nvim.pick on fzf-lua: a row is found by the text it shows only",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.provider_setup("fzf"); _G.two_texts()]],
      note = "four rows",
    },
    {
      wait = [[_G.on_screen("ring") and _G.on_screen("alpha beta")]],
      timeout = 15000,
      note = "the shown texts",
    },
    { expect = [[not _G.on_screen("rundes")]], note = "and nothing of the matched ones" },
    { input = "gruen", note = "a word that one row shows and two others would be found by" },
    {
      wait = [[_G.on_screen("gruen shown only") and not _G.on_screen("ring")]],
      timeout = 10000,
      note = "the row that shows it",
    },
    { input = "<CR>", note = "choose it" },
    { wait = [[_G.chosen == "gruen shown only"]], timeout = 10000, note = "the row itself" },
  },
}
