-- Feature pickers.provider (TESTS/sheets/features.lua) on the real fzf-lua: `lib.nvim.pick` answered by
-- pickers.nvim. select reports the item and its index, a dismissal reports (nil, nil); a list reports on_select or
-- on_cancel, once, and a files call hands the chosen file over instead of opening it.
-- Needs fzf-lua and the program fzf (.deps/, beside this repository, or the lazy.nvim directory of the real editor).
return {
  id = "pickers.provider-fzf-lua",
  feature = "pickers.provider",
  title = "lib.nvim.pick on fzf-lua: every open call ends once, with the item or a dismissal",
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
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.provider_setup("fzf")
        require("lib.nvim.pick").select({ "alpha", "beta" }, { prompt = "Sheet" }, function(item, idx)
          vim.notify("select: " .. tostring(item) .. " / " .. tostring(idx))
        end)]],
      note = "a select through lib.nvim.pick",
    },
    {
      wait = [[_G.on_screen("alpha") and _G.on_screen("beta")]],
      timeout = 15000,
      note = "the list shows its rows",
    },
    { input = "<CR>", note = "accept the first row" },
    { wait = [[_G.noted("select: alpha / 1")]], timeout = 10000, note = "the item and its index" },
    {
      lua = [[_G.cancels = 0; require("lib.nvim.pick").list({
        items = { "gamma", "delta" },
        on_select = function(item) vim.notify("list: " .. item) end,
        on_cancel = function() _G.cancels = _G.cancels + 1 end,
      })]],
      note = "a list with both ends",
    },
    { wait = [[_G.on_screen("delta")]], timeout = 15000, note = "it shows" },
    { input = "<C-c>", note = "dismiss it" },
    { wait = [[_G.cancels == 1]], timeout = 10000, note = "on_cancel, once" },
    { wait = [[not _G.on_screen("delta")]], timeout = 10000, note = "and it is closed" },
    {
      expect = [[not _G.noted("list: gamma") and not _G.noted("list: delta")]],
      note = "nothing was selected",
    },
    {
      lua = [[require("lib.nvim.pick").files({
        roots = { vim.fn.getcwd() .. "/lua/pickers/items" },
        on_select = function(item) vim.notify("file: " .. vim.fs.basename(item.file)) end,
      })]],
      note = "a files call with on_select",
    },
    { wait = [[_G.on_screen("init.lua")]], timeout = 15000, note = "the file is listed" },
    { input = "<CR>", note = "choose it" },
    { wait = [[_G.noted("file: init.lua")]], timeout = 10000, note = "the path is handed over" },
    { expect = [[_G.eq(_G.cancels, 1)]], note = "no dismissal was reported for a choice" },
    {
      expect = [[not vim.api.nvim_buf_get_name(0):find("items", 1, true)]],
      note = "and the file was not opened",
    },
  },
}
