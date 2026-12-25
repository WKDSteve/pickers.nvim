-- Feature pickers.builtins (TESTS/sheets/features.lua) on the real telescope: a builtin only snacks has says so and opens
-- nothing, and one that telescope has too opens afterwards.
-- Needs telescope.nvim and plenary.nvim; the workflow checks both out.
return {
  id = "pickers.builtins-missing-telescope",
  feature = "pickers.builtins",
  title = ":Pickers builtin names the engine when telescope does not have the picker",
  engine = "rpc",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("plenary.nvim", "telescope.nvim")]],
      reason = "telescope.nvim or plenary.nvim is not to be found",
    },
    { lua = [[vim.fn.executable("git") == 1]], reason = "git is not installed" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("telescope").setup({})
      require("pickers").setup({ engine = "telescope" })
      _G.blame_project()
      _G.fixture_git("branch", "-M", "trunkq1")
      _G.wins = #vim.api.nvim_list_wins()]],
      note = "a repository, pickers.nvim on telescope",
    },
    { keys = ":Pickers builtin git_log_line<CR>", note = "a builtin only snacks has" },
    {
      wait = [[_G.note_with("'git_log_line' has no telescope implementation (supported: snacks)") ~= nil]],
      note = "it says so, and which engine has it",
    },
    { steady = 300, note = "a picker would be open by now" },
    { expect = [[_G.eq(#vim.api.nvim_list_wins(), _G.wins)]], note = "nothing opened" },
    { input = ":Pickers builtin git_branches<CR>", note = "a builtin telescope has" },
    {
      wait = [[vim.bo.filetype == "TelescopePrompt" and _G.on_screen("trunkq1")]],
      timeout = 15000,
      note = "opens with the branch",
    },
  },
}
