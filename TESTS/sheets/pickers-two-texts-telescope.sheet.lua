-- Feature pickers.provider (TESTS/sheets/features.lua) on the real telescope: a list of `lib.nvim.pick` with `format`
-- and `text` shows the first and matches the second. The chosen rows, the row the cursor opens on and the marks of
-- a match are right also where the shown text does not hold what was typed.
return {
  id = "pickers.two-texts-telescope",
  feature = "pickers.provider",
  title = "lib.nvim.pick on telescope: a row shows one text and is found by another",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("plenary.nvim", "telescope.nvim")]],
      reason = "telescope is not to be found",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.provider_setup("telescope"); _G.two_texts("square")]],
      note = "four rows, the cursor on the third",
    },
    {
      wait = [[_G.on_screen("ring") and _G.on_screen("alpha beta") and vim.api.nvim_get_mode().mode == "i"]],
      timeout = 15000,
      note = "the shown texts",
    },
    { expect = [[not _G.on_screen("rundes")]], note = "and not the matched ones" },
    { input = "<CR>", note = "choose without typing" },
    { wait = [[_G.chosen == "square"]], timeout = 10000, note = "the row of the cursor_key" },
    { lua = [[_G.two_texts()]], note = "the list again" },
    {
      wait = [[_G.on_screen("ring") and vim.api.nvim_get_mode().mode == "i"]],
      timeout = 15000,
      note = "it shows",
    },
    { input = "gruen", note = "a word of the matched text" },
    {
      wait = [[_G.on_screen("ring") and _G.on_screen("square") and not _G.on_screen("gruen shown only")]],
      timeout = 10000,
      note = "the rows matched by it stay, the one that only shows it goes",
    },
    { expect = [[_G.eq(_G.match_marks(), "")]], note = "nothing is marked: no row shows the word" },
    { input = "<Tab>", note = "mark a row" },
    { input = "<Tab>", note = "and the other one" },
    { input = "<CR>", note = "take both" },
    {
      wait = [[_G.chosen == "ring, square"]],
      timeout = 10000,
      note = "both, in the order of the list",
    },
    { lua = [[_G.two_texts()]], note = "the list again" },
    {
      wait = [[_G.on_screen("ring") and vim.api.nvim_get_mode().mode == "i"]],
      timeout = 15000,
      note = "it shows",
    },
    {
      input = "rundes",
      note = "a word as long as the line of its row, with its two leading cells",
    },
    {
      wait = [[_G.on_screen("ring") and not _G.on_screen("square")]],
      timeout = 10000,
      note = "one row",
    },
    { expect = [[_G.eq(_G.match_marks(), "")]], note = "not marked" },
    { input = "<C-w>beta", note = "a word in both texts" },
    {
      wait = [[_G.on_screen("alpha beta") and not _G.on_screen("ring")]],
      timeout = 10000,
      note = "its row",
    },
    {
      wait = [[_G.match_marks() == "beta"]],
      timeout = 10000,
      note = "the match is marked where it is shown",
    },
    { input = "<CR>", note = "choose it" },
    { wait = [[_G.chosen == "alpha beta"]], timeout = 10000, note = "the row itself" },
  },
}
