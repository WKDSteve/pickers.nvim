-- Feature pickers.items (TESTS/sheets/features.lua) on the native engine (`engine = "native"`, this plugin's own
-- list): the same walk as on the three picker libraries, with a UI attached. The list shows its three rows with
-- the count of matching rows in the frame of the prompt, `al` narrows it to two, <Tab> marks both, <M-s> acts on
-- the marked rows in the order of the list and the list comes back with `al` still typed; <M-p> changes the
-- layout and keeps what is typed; <CR> on marked rows hands both over.
-- Needs a lib.nvim with `lib.nvim.pick.core`.
return {
  id = "pickers.items-native",
  feature = "pickers.items",
  title = "pickers.items on the native engine: the list shows, two rows are marked, a key acts on them, the query stays",
  task = "pickers.nvim/native-engine-feature-sheet-engines-md-und-gate-nach-einer",
  engine = "rpc",
  sizes = { { rows = 24, cols = 100 } },
  requires = {
    {
      lua = [[(pcall(require, "lib.nvim.pick.core"))]],
      reason = "this lib.nvim has no lib.nvim.pick.core (the native engine needs it)",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua"); _G.open_list("native")]],
      note = "pickers.items with three rows, marks on, a key <M-s> and a preview, on the native engine",
    },
    {
      wait = [[_G.on_screen("alpha one") and _G.on_screen("beta two") and _G.on_screen("alpha three")]],
      timeout = 15000,
      note = "the list shows its three rows",
    },
    { expect = [[_G.on_screen("Sheet> ")]], note = "under the title of the call" },
    { expect = [[_G.on_screen("3/3")]], note = "and says that three of three rows match" },
    {
      wait = [[_G.on_screen("preview of alpha one")]],
      timeout = 5000,
      note = "with the preview worked out for the first row",
    },
    { input = "al", note = "type al" },
    {
      wait = [[not _G.on_screen("beta two") and _G.on_screen("2/3")]],
      timeout = 5000,
      note = "the list narrows to the two rows that match, and counts them",
    },
    { input = "<Tab><Tab>", note = "mark both rows" },
    {
      wait = [[_G.on_screen("+ alpha one") and _G.on_screen("+ alpha three")]],
      timeout = 5000,
      note = "both rows carry the mark",
    },

    -- another layout, the same list
    { input = "<M-p>", note = "the layout key" },
    {
      wait = [[require("pickers.engines.native").current().layout() == "vertical"]],
      timeout = 5000,
      note = "the preview is above the rows now",
    },
    {
      expect = [[_G.on_screen("+ alpha one") and _G.on_screen("+ alpha three") and not _G.on_screen("beta two")]],
      note = "the marks and the narrowed list are still there",
    },
    { expect = [[_G.on_screen("2/3")]], note = "and so is the count" },
    {
      expect = [[_G.eq(require("pickers.engines.native").current().query(), "al")]],
      note = "with al still typed",
    },
    { expect = [[_G.eq(_G.opened, 1)]], note = "the list was not opened again for it" },

    { input = "<M-s>", note = "the key of the call" },
    {
      wait = [[_G.noted("key: alpha one, alpha three | query: al")]],
      timeout = 10000,
      note = "it got both marked rows in the order of the list, and what was typed",
    },
    {
      wait = [[_G.opened == 2 and _G.on_screen("alpha three") and _G.on_screen("2/3")]],
      timeout = 15000,
      note = "the list is back, with al still typed",
    },
    { expect = [[not _G.on_screen("beta two")]], note = "and still narrowed" },
    {
      expect = [[not _G.on_screen("+ alpha one")]],
      note = "the marks are gone after the action",
    },

    -- <CR> on marked rows
    { input = "<Tab><Tab>", note = "mark both rows again" },
    { wait = [[_G.on_screen("+ alpha one") and _G.on_screen("+ alpha three")]], timeout = 5000 },
    { input = "<CR>", note = "accept" },
    {
      wait = [[_G.noted("enter: alpha one, alpha three")]],
      timeout = 10000,
      note = "<CR> hands both marked rows over",
    },
    {
      wait = [[not _G.on_screen("alpha one")]],
      timeout = 10000,
      note = "and the list is closed",
    },
    { expect = [[_G.eq(_G.opened, 2)]], note = "nothing opened it again" },
  },
  judge = {
    "After the key the list comes back looking as before (same border, same preview pane)",
    "In the vertical layout the preview sits above the prompt and the rows, nothing overlaps",
  },
  manual = {
    'A week of daily use with engine = "native" for lists: is it better than snacks? (the gate of S1, Stefan\'s verdict)',
  },
}
