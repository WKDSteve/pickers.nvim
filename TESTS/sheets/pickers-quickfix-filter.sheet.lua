-- Feature pickers.quickfix (TESTS/sheets/features.lua): in a quickfix window zf asks for a field and a text and keeps
-- the entries that match, once more narrows further, and zF brings the full list back. No picker library is involved.
return {
  id = "pickers.quickfix-filter",
  feature = "pickers.quickfix",
  title = "zf narrows the quickfix list, zF brings all of it back",
  engine = "rpc",
  prompts = "real",
  sizes = { { rows = 30, cols = 140 } },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.o.cmdheight = 3
      require("pickers").setup({})
      _G.mouse_project()
      vim.fn.setqflist({}, " ", {
        title = "Sheet",
        items = {
          { filename = "beta.txt", lnum = 1, text = "one TODO" },
          { filename = "beta.txt", lnum = 2, text = "two" },
          { filename = "src/alpha.lua", lnum = 1, text = "three TODO" },
        },
      })
      _G.texts = function() return vim.tbl_map(function(x) return x.text end, vim.fn.getqflist()) end]],
      note = "a list of three entries",
    },
    { keys = ":copen<CR>", note = "open it" },
    { input = "zf", note = "narrow" },
    { input = "3<CR>", note = "text contains" },
    { input = "TODO<CR>", note = "this" },
    {
      wait = [[vim.deep_equal(_G.texts(), { "one TODO", "three TODO" })]],
      timeout = 5000,
      note = "two entries are left",
    },
    {
      expect = [[vim.fn.getqflist({ title = 1 }).title:find("TODO", 1, true) ~= nil]],
      note = "the title names the filter",
    },
    { input = "zf", note = "once more" },
    { input = "1<CR>", note = "path contains" },
    { input = "alpha<CR>", note = "this" },
    {
      wait = [[vim.deep_equal(_G.texts(), { "three TODO" })]],
      timeout = 5000,
      note = "both filters hold",
    },
    { input = "zf", note = "a filter that is not finished" },
    { input = "1<CR>", note = "path contains" },
    { input = "<Esc>", note = "leave the question" },
    { steady = 300, note = "nothing more comes" },
    { expect = [[vim.deep_equal(_G.texts(), { "three TODO" })]], note = "the list is as before" },
    { input = "zF", note = "all of it" },
    {
      wait = [[vim.deep_equal(_G.texts(), { "one TODO", "two", "three TODO" })]],
      timeout = 5000,
      note = "the three entries are back, in their order",
    },
    { input = "gg<CR>", note = "the first one" },
    {
      wait = [[vim.api.nvim_buf_get_name(0):match("[^/\\]*$") == "beta.txt"]],
      timeout = 5000,
      note = "opens its file",
    },
  },
}
