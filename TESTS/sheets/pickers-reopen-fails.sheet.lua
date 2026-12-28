-- Feature pickers.provider (TESTS/sheets/features.lua) on the real telescope: a list that opens later, after other rows,
-- an action or a producer, and whose engine raises then. Nobody else takes over by that time: the call ends once.
return {
  id = "pickers.reopen-fails",
  feature = "pickers.provider",
  task = "lib.nvim/pick-grep-nach-ctrl-o-resume-wird-on-select-nicht-mehr",
  title = "a list whose engine fails when it opens again ends its call once",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("telescope.nvim", "plenary.nvim")]],
      reason = "telescope is not to be found",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
        vim.o.cmdheight = 6 -- an error that is not caught is a message of several lines
        _G.provider_setup("telescope")
        local pickers = require("telescope.pickers")
        local new = pickers.new
        pickers.new = function(...)
          if _G.broken then error("telescope is broken", 0) end
          return new(...)
        end
        function _G.list(items)
          _G.ends, _G.notes, _G.broken, vim.v.errmsg = {}, {}, false, ""
          _G.handle = require("lib.nvim.pick").list({
            title = "Rows",
            items = items or { "first row" },
            actions = {
              stay = { key = "<M-k>", desc = "stay", close = false, fn = function() end },
            },
            on_select = function(item) table.insert(_G.ends, item) end,
            on_cancel = function() table.insert(_G.ends, "cancel") end,
          })
        end
        ---What is left: the reports, the end, how many notes name the cause, an error, the open lists.
        function _G.state()
          local said = 0
          for _, note in ipairs(_G.notes) do
            if note:find("telescope is broken", 1, true) then said = said + 1 end
          end
          return { _G.ends, _G.handle.is_closed(), said, vim.v.errmsg, _G.open_engines() }
        end]],
      note = "a list on telescope, which can be broken",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { lua = [[_G.handle.set_items({ "second row" })]], note = "gets other rows" },
    {
      wait = [[_G.on_screen("second row") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    {
      lua = [[_G.broken = true
        _G.handle.set_items({ "third row" })]],
      note = "and others once more, with a telescope that raises",
    },
    { wait = [[_G.later(500)]], timeout = 5000 },
    {
      expect = [[_G.eq(_G.state(), { { "cancel" }, true, 1, "", "" })]],
      note = "one end, the cause is told, no error and no list",
    },
    { lua = [[_G.list()]], note = "a list" },
    {
      wait = [[_G.on_screen("first row") and vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
      timeout = 15000,
      note = "it is there",
    },
    { wait = [[_G.later(200)]], timeout = 5000 },
    { lua = [[_G.broken = true]], note = "telescope raises" },
    { input = "<M-k>", note = "a key that keeps the list" },
    { wait = [[_G.later(500)]], timeout = 5000 },
    {
      expect = [[_G.eq(_G.state(), { { "cancel" }, true, 1, "", "" })]],
      note = "one end, the cause is told, no error and no list",
    },
    {
      lua = [[_G.list(function(emit)
          vim.defer_fn(function()
            _G.broken = true
            emit({ "late row" }, true)
          end, 50)
        end)]],
      note = "rows from a producer, with a telescope that raises by then",
    },
    { wait = [[_G.later(500)]], timeout = 5000 },
    {
      expect = [[_G.eq(_G.state(), { { "cancel" }, true, 1, "", "" })]],
      note = "one end, the cause is told, no error and no list",
    },
  },
}
