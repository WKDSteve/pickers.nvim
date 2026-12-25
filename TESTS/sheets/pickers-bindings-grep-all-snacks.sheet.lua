-- Feature pickers.actions (TESTS/sheets/features.lua) with the real rg and fd on the real snacks: the word "all" lifts the
-- filters of `files` only. `:Pickers cwd grep all` lists the same rows as `:Pickers cwd grep` (hidden files are searched
-- by default): what .ignore names stays out of both.
-- Needs snacks.nvim, rg and fd (or fdfind); the workflow provides them.
return {
  id = "pickers.bindings-grep-all-snacks",
  feature = "pickers.actions",
  title = ":Pickers cwd grep all lists what :Pickers cwd grep lists",
  engine = "rpc",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("snacks").setup({ picker = { enabled = true } })
      require("pickers").setup({ engine = "snacks" })
      _G.mouse_project()
      for _, name in ipairs({ "plain.txt", "second.txt", ".hiddenq.txt", "ignoredq.txt" }) do
        vim.fn.writefile({ "zebraq in " .. name }, _G.proj .. "/" .. name)
      end
      vim.fn.writefile({ "ignoredq.txt" }, _G.proj .. "/.ignore")
      ---The files of the rows of the open picker, sorted; nil while it searches.
      _G.files = function()
        local p = Snacks.picker.get()[1]
        if not p or p:is_active() then return nil end
        local out = {}
        for _, item in ipairs(p:items()) do out[#out + 1] = vim.fs.basename(item.file) end
        table.sort(out)
        return out
      end
      _G.ready = function() return #Snacks.picker.get() == 1 and vim.fn.mode() == "i" end
      _G.shut = function()
        for _, p in ipairs(Snacks.picker.get()) do p:close() end
        vim.cmd.stopinsert()
      end]],
      note = "two plain files, a hidden and an ignored one, all with the same word",
    },
    { input = ":Pickers cwd grep<CR>", note = "grep" },
    { wait = "_G.ready()", timeout = 15000, note = "the picker takes input" },
    { input = "zebraq", note = "the word" },
    {
      wait = [[vim.deep_equal(_G.files(), { ".hiddenq.txt", "plain.txt", "second.txt" })]],
      timeout = 15000,
      note = "all but the ignored one",
    },
    { lua = "_G.shut()", note = "close" },
    {
      wait = [[#Snacks.picker.get() == 0 and vim.fn.mode() == "n"]],
      timeout = 5000,
      note = "closed",
    },
    { input = ":Pickers cwd grep all<CR>", note = "grep all" },
    { wait = "_G.ready()", timeout = 15000, note = "the picker takes input" },
    { input = "zebraq", note = "the word" },
    { wait = [[#(_G.files() or {}) >= 3]], timeout = 15000, note = "rows are there" },
    { steady = 500, note = "the search is through" },
    {
      expect = [[_G.eq(_G.files(), { ".hiddenq.txt", "plain.txt", "second.txt" })]],
      note = "the same three",
    },
    { lua = "_G.shut()", note = "close" },
    {
      wait = [[#Snacks.picker.get() == 0 and vim.fn.mode() == "n"]],
      timeout = 5000,
      note = "closed",
    },
    { input = ":Pickers cwd files all<CR>", note = "files all" },
    { wait = "_G.ready()", timeout = 15000, note = "the picker takes input" },
    {
      wait = [[vim.tbl_contains(_G.files() or {}, ".hiddenq.txt") and vim.tbl_contains(_G.files() or {}, "ignoredq.txt")]],
      timeout = 15000,
      note = "there the word counts: the ignored file is listed too",
    },
    { lua = "_G.shut()", note = "close" },
  },
}
