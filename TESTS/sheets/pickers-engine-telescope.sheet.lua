-- Feature pickers.provider (TESTS/sheets/features.lua) on the real telescope: a call of `lib.nvim.pick` that names its
-- engine gets that one, not the configured one; an engine that is not here or fails is "not served" and nothing opens.
return {
  id = "pickers.engine-telescope",
  feature = "pickers.provider",
  title = "lib.nvim.pick with engine = telescope: this engine, or none and the reason",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("telescope.nvim", "plenary.nvim")]],
      reason = "telescope is not to be found",
    },
    {
      lua = [[type(require("lib.nvim.pick").serves) == "function"]],
      reason = "this lib.nvim has no pick.serves",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.provider_setup("native"); _G.named_list({ "fzf-lua", "telescope" })]],
      note = "configured is another engine; the first of the order is not here",
    },
    {
      wait = [[_G.open_engines() == "telescope" and _G.on_screen("gamma row") and _G.on_screen("Named")]],
      timeout = 15000,
      note = "the second one opens",
    },
    { expect = [[_G.opened and #_G.ends == 0]], note = "no report yet" },
    { input = "<CR>", note = "choose the row the cursor is on" },
    {
      wait = [[vim.deep_equal(_G.ends, { "beta row" })]],
      timeout = 10000,
      note = "that row, once",
    },
    { wait = [[_G.open_engines() == ""]], timeout = 5000, note = "the list is gone" },
    { lua = [[_G.named_select("telescope")]], note = "select" },
    {
      wait = [[_G.open_engines() == "telescope" and _G.on_screen("other row")]],
      timeout = 15000,
      note = "on the same engine",
    },
    { input = "<CR>", note = "choose the second of two equal rows" },
    {
      wait = [[vim.deep_equal(_G.ends, { "same row 2" })]],
      timeout = 10000,
      note = "with its index",
    },
    { wait = [[_G.open_engines() == ""]], timeout = 5000, note = "the list is gone" },
    { lua = [[_G.named_list("fzf-lua")]], note = "an engine that is not here" },
    { expect = [[not _G.opened and _G.why:find("fzf-lua: ", 1, true) ~= nil]], note = "says why" },
    { expect = [[_G.open_engines() == "" and #_G.ends == 0]], note = "and nothing else" },
    {
      lua = [[_G.break_engine("telescope"); _G.named_list({ "telescope", "kit" })]],
      note = "an engine that opens and then fails",
    },
    {
      expect = [[not _G.opened and _G.why:find("broken engine", 1, true) ~= nil]],
      note = "is not served",
    },
    {
      wait = [[_G.open_engines() == "" and vim.api.nvim_get_mode().mode == "n"]],
      timeout = 5000,
      note = "nothing stays open",
    },
    { lua = [[vim.wait(200)]], note = "and later" },
    { expect = [[_G.eq(_G.ends, {}) and _G.open_engines() == ""]], note = "nothing is reported" },
  },
}
