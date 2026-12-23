-- Feature pickers.scopes (TESTS/sheets/features.lua): what a search over all drives finds, on the real snacks with
-- the real fd and rg (abnahme-runde-pickers-nvim-im-echten-editor, "Laufwerks-Suche"). The drives are two folders of
-- the sheet, put where the probe keeps its answer (the cache `pickers.nvim.drives`): no drive of the machine is
-- searched, and nothing is mapped. The cwd is on the first; the file and the text to be found are on the second.
-- The editor's own timer keeps ticking meanwhile, also while the real probe of the machine's drives runs.
-- Needs snacks.nvim, fd (or fdfind) and rg; the workflow provides them.
local SETUP = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
  require("snacks").setup({ picker = { enabled = true } })
  require("pickers").setup({ engine = "snacks" })
  local base = vim.fs.normalize(vim.fn.tempname())
  local files = {
    ["one/here/nearq7.txt"] = "nothing",
    ["two/away/farq7.txt"] = "wombatq7 on the other drive",
    ["two/.git/hiddenq7.txt"] = "wombatq7 in git",
    ["two/node_modules/m/hiddenq7.js"] = "wombatq7 in a module",
    ["two/dist/hiddenq7.js"] = "wombatq7 in dist",
    ["two/build/hiddenq7.o"] = "wombatq7 in build",
  }
  for rel, line in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(base .. "/" .. rel), "p")
    vim.fn.writefile({ line }, base .. "/" .. rel)
  end
  vim.cmd.cd(base .. "/one/here")
  _G.drives = function()
    require("lib.nvim.cache.memory").namespace("pickers.nvim.drives", { ttl = 60 })
      .set("roots", { base .. "/one", base .. "/two" })
  end
  _G.drives()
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
  -- the longest time between two ticks of a 20 ms timer: how long the editor stood still
  _G.gap, _G.last = 0, vim.uv.now()
  _G.watch = function() _G.gap, _G.last = 0, vim.uv.now() end
  vim.uv.new_timer():start(0, 20, vim.schedule_wrap(function()
    vim.uv.update_time()
    _G.gap, _G.last = math.max(_G.gap, vim.uv.now() - _G.last), vim.uv.now()
  end))]]

return {
  id = "pickers.scopes-drives-search-snacks",
  feature = "pickers.scopes",
  title = ":AllDrives and :AllDrivesGrep find a file and a text on another drive, without .git, node_modules, dist, build",
  task = "pickers.nvim/abnahme-runde-pickers-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 24, cols = 180 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
    { lua = [[vim.fn.executable("rg") == 1]], reason = "rg is not installed" },
  },
  steps = {
    { lua = SETUP, note = "two folders stand for the drives, the cwd is on the first" },

    { input = ":AllDrives<CR>", note = ":AllDrives" },
    { wait = [[_G.on_screen("All Drives> ") and _G.picker_open()]], timeout = 15000 },
    {
      input = "'farq7",
      note = "type the name of a file on the other drive (' = exact: a fuzzy f is found in some temp paths too)",
    },
    {
      wait = [[_G.on_screen("farq7.txt") and not _G.on_screen("nearq7.txt")]],
      timeout = 15000,
      note = "it is found",
    },
    { input = "<CR>" },
    {
      wait = [[vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "farq7.txt"]],
      timeout = 5000,
      note = "and opens",
    },

    { lua = [[vim.cmd("silent! %bwipeout!"); _G.drives()]] },
    { input = ":Pickers drives files<CR>", note = ":Pickers drives files does the same" },
    { wait = [[_G.on_screen("All Drives> ") and _G.picker_open()]], timeout = 15000 },
    { input = "'farq7" },
    {
      wait = [[_G.on_screen("farq7.txt") and not _G.on_screen("nearq7.txt")]],
      timeout = 15000,
    },
    { lua = "_G.close_pickers()" },
    { wait = [[not _G.on_screen("farq7.txt")]], timeout = 5000 },

    { lua = "_G.drives()" },
    { input = ":AllDrivesGrep<CR>", note = ":AllDrivesGrep" },
    { wait = [[_G.on_screen("All Drives> ") and _G.picker_open()]], timeout = 15000 },
    { input = "wombatq7", note = "type a text that also stands in the folders left out" },
    {
      wait = [[_G.on_screen("on the other drive") and _G.on_screen("1/1")]],
      timeout = 15000,
      note = "one hit, on the other drive",
    },
    {
      expect = [[not _G.on_screen("hiddenq7")]],
      note = "none from .git, node_modules, dist or build",
    },
    { lua = "_G.close_pickers()" },
    { wait = [[not _G.on_screen("on the other drive")]], timeout = 5000 },

    {
      lua = [[require("pickers.sources.drives").clear(); _G.watch()
      require("pickers.sources.drives").roots(function(roots) _G.roots = roots end)]],
      note = "now the real probe of the machine's drives",
    },
    { wait = [[_G.roots ~= nil and #_G.roots > 0]], timeout = 20000, note = "it names some" },
    {
      expect = [[_G.gap < 1500 or error("the editor stood still for " .. _G.gap .. " ms", 0)]],
      note = "and the editor did not stand still meanwhile",
    },
  },
}
