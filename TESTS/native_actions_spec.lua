-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- the actions of the native engine's lists (`pickers.native.actions`) and their mouse: one
-- table behind the keys, the entry actions and the cheatsheet, the click, double click and wheel of the view,
-- and the right-click menu of `pickers.preview_mouse` through the native adapter.
--
-- Run:
--   nvim -l TESTS/native_actions_spec.lua
--
-- Headless, with real windows and real files in a temp folder. The pointer is a stand-in of
-- `vim.fn.getmousepos`, the menu a stand-in of `lib.nvim.contextmenu.open` that keeps the entries.

-- ── Self-bootstrapping runtimepath ──────────────────────────────────────────
local this = debug.getinfo(1, "S").source:sub(2) -- strip leading '@'
local tests_dir = vim.fn.fnamemodify(this, ":p:h")
local root = vim.fn.fnamemodify(tests_dir, ":h") -- TESTS -> repo root
vim.opt.runtimepath:append(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
for _, name in ipairs({ "LIB_NVIM_DIR", "LIB_NVIM_PATH" }) do
  local dir = vim.env[name]
  if dir and dir ~= "" and vim.fn.isdirectory(dir) == 1 then
    lib = dir
    break
  end
end
if vim.fn.isdirectory(lib) ~= 1 and vim.env.REPOS_DIR then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

if not pcall(require, "lib.nvim.pick.core") then
  print("n/a  this lib.nvim has no lib.nvim.pick.core yet (the native engine needs it)")
  os.exit(0)
end

-- ── Tiny assertion harness ──────────────────────────────────────────────────
local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  → " .. tostring(detail)) or ""))
  end
end
local function same(name, got, want)
  check(name, vim.deep_equal(got, want), vim.inspect(got) .. " instead of " .. vim.inspect(want))
end

local api = vim.api
vim.cmd("set columns=120 lines=30 noswapfile")

local config = require("pickers.config")
config.apply({ engine = "native" })
require("pickers.engines").ensure_mouse()
local native = require("pickers.engines.native")
local View = require("pickers.native.view")
local actions = require("pickers.native.actions")
local keys = require("pickers.keys")

local function settle()
  local done = false
  vim.schedule(function()
    done = true
  end)
  vim.wait(1000, function()
    return done
  end)
end

---The map of `lhs` in `buf`, by its key code.
---@param buf integer
---@param lhs string
---@param mode string?
---@return table|nil
local function map_of(buf, lhs, mode)
  local want = api.nvim_replace_termcodes(lhs, true, false, true)
  for _, map in ipairs(api.nvim_buf_get_keymap(buf, mode or "i")) do
    if api.nvim_replace_termcodes(map.lhs, true, false, true) == want then return map end
  end
  return nil
end

---Press `lhs` in the prompt of `view`: what its map answers (an expr map: the keys it passes on).
---@param view Pickers.Native.View
---@param lhs string
---@return any
local function press(view, lhs)
  local map = map_of(api.nvim_win_get_buf(view.windows().prompt), lhs)
  if not map then error("no key " .. lhs .. " in the prompt") end
  local out = map.callback()
  settle()
  return out
end

-- the pointer
local pointer = { winid = 0, line = 0, column = 1 }
local real_mousepos = vim.fn.getmousepos
---@diagnostic disable-next-line: duplicate-set-field
vim.fn.getmousepos = function()
  return vim.tbl_extend("force", real_mousepos(), pointer)
end
---Put the pointer on `line` of `win`, as `getmousepos()` reports it: the row counts the top border. With
---`below`, that many rows under the line: under the last line Neovim still names the last one.
---@param win integer
---@param line integer
---@param below? integer
local function point(win, line, below)
  local border = api.nvim_win_get_config(win).border
  local edge = type(border) == "table" and border[2] or ""
  edge = type(edge) == "table" and edge[1] or edge
  local first = vim.fn.line("w0", win)
  local row = line - first + 1 + (edge ~= "" and 1 or 0) + (below or 0)
  pointer = { winid = win, line = line, column = 1, winrow = row, wincol = 1 }
end

-- the menu
local menu ---@type table[]|nil
local cm = require("lib.nvim.contextmenu")
---@diagnostic disable-next-line: duplicate-set-field
cm.open = function(items)
  menu = items
  return nil
end
---@param name string
---@return table|nil
local function entry(name)
  for _, it in ipairs(menu or {}) do
    if it.name == name then return it end
  end
  return nil
end

-- ── files ───────────────────────────────────────────────────────────────────
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
-- the name a buffer gets: on macOS the temp folder is a symbolic link (/tmp -> /private/tmp)
dir = vim.fs.normalize(assert(vim.uv.fs_realpath(dir)))
local function file(name)
  local path = dir .. "/" .. name
  vim.fn.writefile({ "first of " .. name, "second", "third" }, path)
  return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"))
end
local one, two, three = file("one.txt"), file("two.txt"), file("three.txt")

---@param extra table?
---@return Pickers.Native.View view
---@return table seen  What the call reported: `selected`, `cancelled`, `ran`.
local function open(extra)
  local seen = { cancelled = 0 }
  native.pick_item(vim.tbl_extend("force", {
    items = {
      { text = "one", file = one },
      { text = "two", file = two, line = 2 },
      { text = "three", file = three },
      { text = "no file" },
    },
    prompt = "Actions",
    multi = true,
    on_select = function(item)
      seen.selected = item
    end,
    on_cancel = function()
      seen.cancelled = seen.cancelled + 1
    end,
  }, extra or {}))
  return View.current(), seen
end

local function close_all()
  local view = View.current()
  if view then view.close() end
  settle()
  vim.cmd("stopinsert")
  vim.cmd("silent! only")
end

-- ── the table ───────────────────────────────────────────────────────────────
print("native actions: the table")
do
  local names = {}
  local unknown = {}
  for _, action in ipairs(actions.table()) do
    names[#names + 1] = action.name
    if not keys.ACTIONS[action.name] then unknown[#unknown + 1] = action.name end
  end
  same("every action is one of pickers.keys", unknown, {})
  check(
    "the entry actions are in it",
    vim.tbl_contains(names, "open_background")
      and vim.tbl_contains(names, "copy_absolute")
      and vim.tbl_contains(names, "markdown_link_insert")
      and vim.tbl_contains(names, "open_system")
  )
  check("and the cheatsheet", vim.tbl_contains(names, "cheatsheet"))
  check("what the list has nothing behind is not", not vim.tbl_contains(names, "history_back"))

  local bound = {}
  for _, key in ipairs(actions.keys()) do
    bound[key.key] = key.action
  end
  same("a key press is bound", bound["<C-y>"], "copy_absolute")
  check("a chord is not: the prompt would type it", bound["[a"] == nil and bound["ML"] == nil)
  same(
    "a key the list holds itself is left to it",
    (function()
      for _, key in ipairs(actions.keys({ taken = { ["<C-y>"] = true } })) do
        if key.key == "<C-y>" then return "bound" end
      end
      return "left"
    end)(),
    "left"
  )

  same(
    "however that key is spelled",
    (function()
      for _, key in ipairs(actions.keys({ taken = { ["<c-y>"] = true } })) do
        if key.key == "<C-y>" then return "bound" end
      end
      return "left"
    end)(),
    "left"
  )

  config.apply({ engine = "native", keys = { enable = false } })
  same("keys.enable = false: none", actions.keys(), {})
  config.apply({ engine = "native", keys = { enable = true, copy_absolute = "<F5>" } })
  bound = {}
  for _, key in ipairs(actions.keys()) do
    bound[key.key] = key.action
  end
  check("keys.<name> moves an action", bound["<F5>"] == "copy_absolute" and bound["<C-y>"] == nil)
  config.apply({
    engine = "native",
    keys = { enable = true, copy_absolute = { "<C-y>", "[a", "[f" } },
  })
end

-- ── keys of a list ──────────────────────────────────────────────────────────
print("native actions: keys of a list")
do
  local view, seen = open()
  vim.fn.setreg('"', "")
  press(view, "<C-y>")
  same("copy the path of the row", vim.fn.getreg('"'), one)
  check("the list stays open", not view.is_closed())

  press(view, "<Tab>")
  press(view, "<Tab>")
  press(view, "<C-y>")
  same("with marks, the copy takes all of them", vim.fn.getreg('"'), one .. "\n" .. two)
  press(view, "<Up>")
  press(view, "<Up>")
  press(view, "<Tab>")
  press(view, "<Tab>")

  press(view, "<Down>")
  vim.fn.setreg('"', "kept")
  press(view, "<C-y>")
  same("a row without a file copies nothing", vim.fn.getreg('"'), "kept")
  check("and the list stays open", not view.is_closed())

  -- add to the buffer list, without leaving
  press(view, "<Up>")
  same("the row", view.current().text, "three")
  press(view, "<C-o>")
  check("open_background lists the buffer", vim.fn.buflisted(vim.fn.bufnr(three)) == 1)
  check("and the list is still there", not view.is_closed())

  -- open in a split: the list ends, and not as a cancel
  press(view, "<Up>")
  local wins_before = #api.nvim_tabpage_list_wins(0)
  press(view, "<C-s>")
  settle()
  check("split closes the list", view.is_closed())
  same("opens the file of the row", vim.fs.normalize(api.nvim_buf_get_name(0)), two)
  same("at the line of the item", api.nvim_win_get_cursor(0)[1], 2)
  check(
    "in a new window",
    #api.nvim_tabpage_list_wins(0) == 2 and wins_before > 2,
    #api.nvim_tabpage_list_wins(0)
  )
  same("no cancel is reported for an action", seen.cancelled, 0)
  check("and nothing was chosen", seen.selected == nil)
  close_all()

  -- the caller's own key wins
  local own_ran
  view = open({
    keys = {
      {
        key = "<C-y>",
        desc = "the caller's own",
        run = function(env)
          own_ran = env.items[1].text
        end,
      },
    },
  })
  vim.fn.setreg('"', "kept")
  press(view, "<C-y>")
  settle()
  same("a key of the call wins over the table", own_ran, "one")
  same("the table's action did not run", vim.fn.getreg('"'), "kept")
  close_all()

  -- the same key in another spelling is one key, the caller's
  own_ran = nil
  view = open({
    keys = {
      {
        key = "<c-y>",
        run = function(env)
          own_ran = env.items[1].text
        end,
      },
    },
  })
  local spellings = 0
  for _, map in ipairs(api.nvim_buf_get_keymap(api.nvim_win_get_buf(view.windows().prompt), "i")) do
    if api.nvim_replace_termcodes(map.lhs, true, false, true) == vim.keycode("<C-y>") then
      spellings = spellings + 1
    end
  end
  same("a key spelled another way is bound once", spellings, 1)
  vim.fn.setreg('"', "kept")
  press(view, "<C-y>")
  settle()
  check("and it is the caller's", own_ran == "one" and vim.fn.getreg('"') == "kept")
  close_all()

  -- a key of the list itself, taken by the caller in another spelling
  own_ran = nil
  view = open({
    keys = {
      {
        key = "<c-n>",
        run = function(env)
          own_ran = env.items[1].text
        end,
      },
    },
  })
  press(view, "<C-n>")
  settle()
  same("the caller takes a key of the list in any spelling", own_ran, "one")
  close_all()

  -- run by name
  view = open()
  vim.fn.setreg('"', "")
  check("an action runs by its name", actions.run("copy_absolute", view))
  same("on the row under the cursor", vim.fn.getreg('"'), one)
  check("an unknown name is refused", not actions.run("no_such_action", view))
  close_all()
end

-- ── cheatsheet ──────────────────────────────────────────────────────────────
print("native actions: the cheatsheet")
do
  local view = open({
    keys = { { key = "<C-x>", desc = "delete the entry", run = function() end } },
  })
  local text = table.concat(actions.lines(view), "\n")
  check(
    "lists an action with its key",
    text:find("<C-y>", 1, true) and text:find("Copy absolute path", 1, true)
  )
  check(
    "the keys of the list itself",
    text:find("<Tab>", 1, true) and text:find("Mark the row", 1, true)
  )
  check(
    "the caller's own key",
    text:find("<C-x>  ", 1, true) and text:find("delete the entry", 1, true)
  )
  check("no chord it cannot press", not text:find("[a", 1, true))
  check("no action it does not have", not text:find("history", 1, true))
  check("the mouse", text:find("right click", 1, true))
  check(
    "the menu of the row has no key and is named with its option",
    text:find("%(not bound%)%s+Menu of the row %(native%.keys%.menu%)") ~= nil
  )
  check(
    "nor has the way back into the list",
    text:find("%(not bound%)%s+Back into this list from another window %(keymaps%.focus_list%)")
      ~= nil
  )
  check(
    "and no key opens the menu by default",
    map_of(api.nvim_win_get_buf(view.windows().prompt), "<M-m>") == nil
  )

  local floats_before = #api.nvim_list_wins()
  press(view, "<C-/>")
  check("its key opens the panel", #api.nvim_list_wins() > floats_before)
  local panel = api.nvim_get_current_win()
  local shown =
    table.concat(api.nvim_buf_get_lines(api.nvim_win_get_buf(panel), 0, -1, false), "\n")
  check("with these lines", shown:find("delete the entry", 1, true))
  check("the list stays open under it", not view.is_closed())
  if panel ~= view.windows().prompt then pcall(api.nvim_win_close, panel, true) end
  close_all()
end

-- ── the mouse ───────────────────────────────────────────────────────────────
print("native actions: click, double click, wheel")
do
  local view, seen = open()
  local wins = view.windows()

  point(wins.list, 3)
  same("a click on a row is taken", press(view, "<LeftMouse>"), "")
  same("and puts the cursor there", view.current().text, "three")
  check("the focus stays in the prompt", api.nvim_get_current_win() == wins.prompt)

  point(wins.prompt, 1)
  local passed_on = press(view, "<LeftMouse>")
  check(
    "a click elsewhere is passed on",
    passed_on ~= "" and passed_on ~= nil,
    vim.inspect(passed_on)
  )
  same("and moves nothing", view.current().text, "three")

  point(wins.list, 9)
  press(view, "<LeftMouse>")
  same("a click on a line that is not there moves nothing", view.current().text, "three")
  -- under the last row Neovim names the last line: only the row of the window says it is none
  point(wins.list, 4, 3)
  local void = press(view, "<LeftMouse>")
  same("a click below the last row moves nothing", view.current().text, "three")
  check("and is passed on", void ~= "" and void ~= nil, vim.inspect(void))
  press(view, "<2-LeftMouse>")
  settle()
  check("a double click there chooses nothing", not view.is_closed() and seen.selected == nil)
  point(wins.list, 4)
  press(view, "<LeftMouse>")
  same("the last row itself is one", view.current().text, "no file")
  point(wins.list, 3)
  press(view, "<LeftMouse>")

  point(wins.list, 1)
  press(view, "<ScrollWheelDown>")
  same("the wheel moves down the list", view.current().text, "no file")
  press(view, "<ScrollWheelUp>")
  same("and up", view.current().text, "one")
  point(wins.prompt, 1)
  check("a wheel elsewhere is passed on", press(view, "<ScrollWheelDown>") ~= "")

  -- a click into the preview takes the focus there: its maps are Normal mode maps
  vim.cmd("startinsert")
  settle()
  local was_insert = api.nvim_get_mode().mode:find("^i") ~= nil
  api.nvim_set_current_win(wins.preview)
  settle()
  if was_insert then
    check(
      "the preview is entered in Normal mode",
      api.nvim_get_mode().mode == "n",
      api.nvim_get_mode().mode
    )
  else
    print("n/a  this run has no Insert mode to leave")
  end
  api.nvim_set_current_win(wins.prompt)
  settle()

  check(
    "the rows have the same maps, should the focus get there",
    map_of(api.nvim_win_get_buf(wins.list), "<LeftMouse>", "n") ~= nil
  )

  point(wins.list, 2)
  press(view, "<2-LeftMouse>")
  settle()
  check("a double click chooses the row", seen.selected and seen.selected.text == "two")
  check("and closes the list", view.is_closed())
  close_all()

  config.apply({ engine = "native", preview_mouse = false })
  view = open()
  check(
    "preview_mouse = false: no mouse maps",
    map_of(api.nvim_win_get_buf(view.windows().prompt), "<LeftMouse>") == nil
  )
  close_all()
  config.apply({ engine = "native", preview_mouse = true })
end

-- ── the right-click menu ────────────────────────────────────────────────────
print("native actions: the right-click menu")
do
  local view = open()
  local wins = view.windows()
  local prompt_buf = api.nvim_win_get_buf(wins.prompt)
  local right = map_of(prompt_buf, "<RightMouse>", "i")
  check(
    "the prompt has the right click",
    right ~= nil and map_of(prompt_buf, "<RightMouse>", "n") ~= nil
  )

  local engines = require("pickers.preview_mouse_engines")
  local handle, part = engines.native.find(wins.list)
  same("the adapter knows the rows", part, "list")
  same("the prompt", select(2, engines.native.find(wins.prompt)), "input")
  same("and the preview", select(2, engines.native.find(wins.preview)), "preview")
  same("its items are the rows", #handle:items(), 4)
  same("as files", handle:items()[2], { text = "two", file = two, pos = { 2, 0 } })
  same("a window of no list is none of them", engines.native.find(view.origin()), nil)

  point(wins.list, 2)
  menu = nil
  right.callback()
  settle()
  check("a right click on a row opens the menu", menu ~= nil)
  same("after putting the cursor on it", view.current().text, "two")
  check("the menu every engine has", entry("Open in split") ~= nil and entry("Copy path") ~= nil)
  check("with the entries of the whole list", entry("Send all entries to quickfix") ~= nil)
  check("the list stays open under the menu", not view.is_closed())

  vim.fn.setreg('"', "")
  entry("Copy path").cmd()
  same("an entry acts on that row", vim.fn.getreg('"'), two)
  point(wins.list, 4, 3)
  menu = nil
  right.callback()
  settle()
  same("a right click below the last row leaves the cursor", view.current().text, "two")
  vim.fn.setreg('"', "")
  entry("Copy all entries").cmd()
  same("the list entries take every row", #vim.split(vim.fn.getreg('"'), "\n"), 4)

  -- a row without a file: the menu has no way to open it
  point(wins.list, 4)
  menu = nil
  right.callback()
  settle()
  check("a row without a file offers no open", menu ~= nil and entry("Open in split") == nil)

  -- in the preview
  point(wins.list, 1)
  right.callback()
  settle()
  vim.wait(2000, function()
    return api.nvim_buf_get_lines(api.nvim_win_get_buf(wins.preview), 0, 1, false)[1]
      == "first of one.txt"
  end, 5)
  pointer = { winid = wins.preview, line = 3, column = 1 }
  menu = nil
  right.callback()
  settle()
  check("a right click in the preview opens the menu of the line", entry("Copy this line") ~= nil)
  vim.fn.setreg('"', "")
  entry("Copy path:line").cmd()
  same("the line is the clicked one", vim.fn.getreg('"'), one .. ":3")

  entry("Open in vsplit").cmd()
  settle()
  settle()
  check("an entry that opens closes the list", view.is_closed())
  same("and opens the file", vim.fs.normalize(api.nvim_buf_get_name(0)), one)
  same("at the clicked line", api.nvim_win_get_cursor(0)[1], 3)
  close_all()
end

-- ── the list of lib.nvim.pick ───────────────────────────────────────────────
print("native actions: an early key is this list's, never the one before")
do
  -- telescope kept one selection for all pickers: a key pressed before a new list had its rows acted on the
  -- row of the list before it. Here every key is bound to its own list; this pins it.
  local view = open()
  press(view, "<Down>") -- on "two"
  vim.fn.setreg('"', "kept")
  press(view, "<C-y>")
  settle()
  check("the first list copies its row", vim.fn.getreg('"'):find("two.txt", 1, true) ~= nil)
  press(view, "<CR>")
  settle()

  -- the next list has no rows yet, and the keys come at once
  local got = { calls = 0 }
  local cancelled = 0
  native.pick_item({
    items = {},
    prompt = "Actions",
    multi = true,
    keys = {
      {
        key = "<C-x>",
        run = function(env)
          got.calls = got.calls + 1
          got.items, got.query = env.items, env.query
        end,
      },
    },
    on_select = function(item)
      got.selected = item or false
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  view = View.current()
  same("the new list has no row", view.current(), nil)
  vim.fn.setreg('"', "kept")
  press(view, "<C-y>")
  settle()
  same("an early copy copies nothing of the list before", vim.fn.getreg('"'), "kept")
  local wins_before = #api.nvim_tabpage_list_wins(0)
  press(view, "<C-s>")
  settle()
  check(
    "an early split opens no file of the list before",
    not api.nvim_buf_get_name(0):find("two.txt", 1, true)
      and #api.nvim_tabpage_list_wins(0) <= wins_before
  )
  view = View.current() or view
  if not view.is_closed() then
    press(view, "<C-x>")
    settle()
    same(
      "an early key of the call gets no row and nothing typed",
      { got.items, got.query },
      { {}, "" }
    )
  else
    print("n/a  the split closed the empty list")
  end
  close_all()

  -- <CR> at once on a list without rows
  got = { calls = 0 }
  native.pick_item({
    items = {},
    prompt = "Actions",
    on_select = function(item)
      got.selected = item or false
    end,
  })
  view = View.current()
  press(view, "<CR>")
  settle()
  check(
    "an early <CR> chooses no row of the list before",
    got.selected == nil or got.selected == false,
    vim.inspect(got.selected)
  )
  close_all()

  -- two lists open at once: a key of one acts on its own row
  local first = open()
  press(first, "<Down>")
  local second = open()
  check("two lists are open", first ~= second and not first.is_closed())
  vim.fn.setreg('"', "kept")
  press(second, "<C-y>")
  settle()
  check(
    "the key of the second list copies its own row, not the first one's",
    vim.fn.getreg('"'):find("one.txt", 1, true) ~= nil,
    vim.fn.getreg('"')
  )
  second.close()
  first.close()
  settle()
  close_all()
end

print("native actions: the list of lib.nvim.pick")
do
  local cancelled = 0
  local handle = require("pickers.pick_provider").provider.list({
    items = { { name = "a", file = one }, { name = "b", file = two } },
    text = function(item)
      return item.name
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  local view = View.current()
  vim.fn.setreg('"', "")
  press(view, "<C-y>")
  same("its rows have the actions too", vim.fn.getreg('"'), one)
  press(view, "<C-t>")
  settle()
  check("an action that opens ends the call", handle.is_closed())
  same("without a cancel", cancelled, 0)
  same("in a new tab", #api.nvim_list_tabpages(), 2)
  vim.cmd("silent! tabonly")
  close_all()
end

-- ── the same menu and the way back, by key ──────────────────────────────────
print("native actions: the menu of the row and the way back, by key")
do
  local before = vim.deepcopy(config.get())
  config.apply({
    native = { keys = { menu = { "<M-m>" } } },
    keymaps = { focus_list = "<leader>zl" },
  })
  require("pickers.bindings.keymaps").register(config.get().keymaps)

  local view = open()
  local wins = view.windows()
  check(
    "the key of native.keys.menu is in the prompt",
    map_of(api.nvim_win_get_buf(wins.prompt), "<M-m>") ~= nil
  )
  -- the pointer is somewhere else: the key means the row of the cursor
  pointer = { winid = view.origin(), line = 1, column = 1 }
  press(view, "<Down>")
  menu = nil
  press(view, "<M-m>")
  check("it opens the menu", menu ~= nil)
  vim.fn.setreg('"', "")
  entry("Copy path").cmd()
  same("of the row the cursor is on, not the pointer", vim.fn.getreg('"'), two)
  check("the list stays open under it", not view.is_closed())
  local text = table.concat(actions.lines(view), "\n")
  check("the cheatsheet names the key", text:find("<M%-m>%s+Menu of the row") ~= nil)
  check("and the key that leads back", text:find("<leader>zl%s+Back into this list") ~= nil)

  api.nvim_set_current_win(view.origin())
  vim.cmd("stopinsert")
  settle()
  local back = vim.fn.maparg("<leader>zl", "n", false, true)
  check("keymaps.focus_list is a normal-mode key", type(back.callback) == "function")
  back.callback()
  check("that leads back into the prompt", api.nvim_get_current_win() == wins.prompt)
  close_all()
  pcall(vim.keymap.del, "n", "<leader>zl")
  config.reset()
  config.apply(before)
end

vim.fn.getmousepos = real_mousepos
vim.fn.delete(dir, "rf")

-- ── Summary ─────────────────────────────────────────────────────────────────
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
