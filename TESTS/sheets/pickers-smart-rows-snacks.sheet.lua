-- Feature pickers.actions (TESTS/sheets/features.lua) with the real rg and fd on the real snacks: the smart action lists
-- every matching line of a file as a row of its own (`smart.dedup_grep_rows = false`, the default), and one row per file
-- when it is on. Also :PickersScopes, which names each collection with its folder.
-- Needs snacks.nvim, rg and fd (or fdfind); the workflow checks snacks out and installs both tools.
return {
  id = "pickers.smart-rows-snacks",
  feature = "pickers.actions",
  title = "smart: a row per matching line or per file, and :PickersScopes with the folders",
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
      _G.smart_project()
      vim.fn.writefile({ "quokka3 first", "nothing", "quokka3 second", "quokka3 third" }, _G.proj .. "/notes/many.md")
      vim.fn.writefile({ "quokka3 alone" }, _G.proj .. "/other/one.md")
      _G.setup = function(dedup)
        require("pickers").setup({
          engine = "snacks",
          smart = { dedup_grep_rows = dedup },
          collections = { { name = "sheetnotes", dir = _G.proj .. "/notes" } },
        })
      end
      _G.setup(false)
  _G.picker_open = function()
    if #Snacks.picker.get() > 0 and vim.fn.mode() == "i" then return true end
    if #_G.notes > 0 then error(table.concat(_G.notes, " | "), 0) end
    return false
  end
  _G.close_pickers = function()
    for _, p in ipairs(Snacks.picker.get()) do p:close() end
    vim.cmd.stopinsert()
    return true
  end
      ---The file and line of every row of the open picker.
      _G.rows = function()
        local p = Snacks.picker.get()[1]
        local out = {}
        for _, item in ipairs(p and p:items() or {}) do
          out[#out + 1] = vim.fs.basename(item.file) .. ":" .. tostring((item.pos or {})[1] or 0)
        end
        table.sort(out)
        return out
      end]],
      note = "three matching lines in one file, one in another",
    },
    { input = ":Pickers cwd smart<CR>", note = "the smart action" },
    { wait = "_G.picker_open()", timeout = 15000, note = "the picker takes input" },
    { input = "quokka3", note = "a word of the content" },
    {
      wait = [[vim.deep_equal(_G.rows(), { "many.md:1", "many.md:3", "many.md:4", "one.md:1" })]],
      timeout = 20000,
      note = "every matching line is a row",
    },
    { lua = "_G.close_pickers()" },
    { wait = [[#Snacks.picker.get() == 0]], timeout = 5000, note = "closed" },
    { lua = "_G.setup(true)", note = "one row per file" },
    { input = ":Pickers cwd smart<CR>", note = "again" },
    { wait = "_G.picker_open()", timeout = 15000, note = "the picker takes input" },
    { input = "quokka3", note = "the same word" },
    {
      wait = [[#_G.rows() == 2 and _G.rows()[1]:find("many.md", 1, true) and _G.rows()[2] == "one.md:1"]],
      timeout = 20000,
      note = "each file is there once",
    },
    { lua = "_G.close_pickers()" },
    { wait = [[#Snacks.picker.get() == 0]], timeout = 5000, note = "closed" },
    { keys = ":PickersScopes<CR>", note = "the scopes" },
    { wait = [[_G.note_with("Built-in scopes:") ~= nil]], note = "are listed" },
    {
      expect = [[_G.note_with("sheetnotes") ~= nil and _G.note_with(_G.proj .. "/notes") ~= nil]],
      note = "the collection with its folder",
    },
  },
}
