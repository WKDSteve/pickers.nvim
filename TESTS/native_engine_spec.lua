-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- the native engine (`pickers.engines.native`): this plugin's own list for `pick_item` and for
-- the list handle of `lib.nvim.pick`, and what it hands to another engine.
--
-- Run:
--   nvim -l TESTS/native_engine_spec.lua
--
-- Headless, with real windows (floats open without a UI) and the real matcher of lib.nvim. No picker library
-- is needed; the engine the native one falls back to is a stand-in.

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

local said = {}
local real_notify = vim.notify
---@diagnostic disable-next-line: duplicate-set-field
vim.notify = function(msg)
  said[#said + 1] = tostring(msg)
end

local api = vim.api
vim.cmd("set columns=100 lines=30")

require("pickers.config").apply({ engine = "native" })
local engines = require("pickers.engines")
local native = require("pickers.engines.native")
local View = require("pickers.native.view")

---Let what was scheduled run (the callbacks of a choice come after the close has settled).
local function settle()
  local done = false
  vim.schedule(function()
    done = true
  end)
  vim.wait(1000, function()
    return done
  end)
end

---@param view Pickers.Native.View
---@return string[]
local function lines_of(view)
  return api.nvim_buf_get_lines(api.nvim_win_get_buf(view.windows().list), 0, -1, false)
end

---Type `text` into the prompt of `view`, as the user would.
---@param view Pickers.Native.View
---@param text string
local function type_in(view, text)
  local buf = api.nvim_win_get_buf(view.windows().prompt)
  api.nvim_buf_set_lines(buf, 0, -1, false, { text })
  api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
  view.settle()
end

---Press a key that is mapped in the prompt of `view`.
---@param view Pickers.Native.View
---@param lhs string
local function press(view, lhs)
  local buf = api.nvim_win_get_buf(view.windows().prompt)
  local want = api.nvim_replace_termcodes(lhs, true, false, true)
  for _, map in ipairs(api.nvim_buf_get_keymap(buf, "i")) do
    if api.nvim_replace_termcodes(map.lhs, true, false, true) == want then
      map.callback()
      return
    end
  end
  error("no key " .. lhs .. " in the prompt")
end

---@param view Pickers.Native.View
---@return integer row  The row of the list window the cursor is on.
local function cursor_row(view)
  return api.nvim_win_get_cursor(view.windows().list)[1]
end

local function many(n)
  local items = {}
  for i = 1, n do
    items[i] = { text = ("item %03d alpha"):format(i), n = i }
  end
  return items
end

-- ── the engine and what it hands on ─────────────────────────────────────────
print("native engine: resolution and fallback")
do
  check("available with lib.nvim.pick.core", native.available() == true)

  local mod, name = engines.probe()
  check("engine = native resolves to the native module", mod == native)
  check("without another engine its own name is reported", name == "native", name)

  -- a stand-in for snacks: the engine the native one hands files to
  local calls = {}
  local prev = package.loaded["pickers.engines.snacks"]
  package.loaded["pickers.engines.snacks"] = {
    available = function()
      return true
    end,
    pick_files = function(opts)
      calls[#calls + 1] = { "pick_files", opts }
    end,
    live_grep = function(opts)
      calls[#calls + 1] = { "live_grep", opts }
    end,
    smart = function(opts)
      calls[#calls + 1] = { "smart", opts }
    end,
    pick_dir = function(opts)
      calls[#calls + 1] = { "pick_dir", opts }
    end,
  }
  local _, with_fallback = engines.probe()
  check(
    "callers that pick by engine name get the fallback's",
    with_fallback == "snacks",
    with_fallback
  )
  local opts = { roots = { "x" }, prompt = "p" }
  native.pick_files(opts)
  native.live_grep(opts)
  native.smart(opts)
  native.pick_dir(opts)
  same("files, grep, smart and directories go to the fallback", {
    calls[1] and calls[1][1],
    calls[2] and calls[2][1],
    calls[3] and calls[3][1],
    calls[4] and calls[4][1],
  }, { "pick_files", "live_grep", "smart", "pick_dir" })
  check("with the caller's options", calls[1] and calls[1][2] == opts)

  -- "auto" never picks the native engine
  require("pickers.config").apply({ engine = "auto" })
  local auto_mod, auto_name = engines.probe()
  check(
    "auto resolves to an installed engine, not to native",
    auto_mod ~= native and auto_name == "snacks"
  )
  require("pickers.config").apply({ engine = "native" })

  package.loaded["pickers.engines.snacks"] = prev
  said = {}
  native.pick_files(opts)
  check(
    "without any other engine the hand-over says so",
    #said == 1 and said[1]:find("pick_files", 1, true) ~= nil,
    vim.inspect(said)
  )
end

-- ── pick_item ───────────────────────────────────────────────────────────────
print("native engine: pick_item")
do
  local items = many(500)
  items[42].text = "the beta row"
  local picked, cancelled = nil, 0
  native.pick_item({
    items = items,
    prompt = "Things",
    on_select = function(item, env)
      picked = { item = item, env = env }
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  local view = View.current()
  check("the list is open and the prompt has the focus", view ~= nil)
  local wins = view.windows()
  check(
    "filetypes of the two windows",
    vim.bo[api.nvim_win_get_buf(wins.prompt)].filetype == "pickers_input"
      and vim.bo[api.nvim_win_get_buf(wins.list)].filetype == "pickers_list"
  )
  check(
    "the buffers cannot be swapped out of the windows",
    vim.wo[wins.list].winfixbuf and vim.wo[wins.prompt].winfixbuf
  )
  local height = api.nvim_win_get_height(wins.list)
  check(
    "500 items: only the rows of one screen are in the buffer",
    #lines_of(view) == height,
    #lines_of(view) .. " lines, height " .. height
  )
  check("the first row is the first item", lines_of(view)[1] == "item 001 alpha", lines_of(view)[1])
  check(
    "the list is as wide as 80 % of the editor",
    api.nvim_win_get_width(wins.list) == math.floor(vim.o.columns * 0.8) - 2
  )
  check(
    "the prompt sits above the list",
    api.nvim_win_get_position(wins.prompt)[1] < api.nvim_win_get_position(wins.list)[1]
  )

  -- moving beyond the screen scrolls the rows, the buffer stays one screen
  for _ = 1, height + 2 do
    press(view, "<C-n>")
  end
  check("the cursor is on item " .. (height + 3), view.current().n == height + 3, view.current().n)
  check("still one screen of rows", #lines_of(view) == height)
  check(
    "the row under the cursor is the last of the screen",
    cursor_row(view) == height and lines_of(view)[height] == ("item %03d alpha"):format(height + 3)
  )
  press(view, "<PageUp>")
  press(view, "<PageUp>")
  check("a page up stops at the first row", view.current().n == 1)
  press(view, "<Up>")
  check("one step up from the first row wraps to the last", view.current().n == 500)
  press(view, "<Down>")
  check("and one step down from the last wraps to the first", view.current().n == 1)

  -- typing filters, and the match is highlighted
  type_in(view, "beta")
  same("typing filters the list", lines_of(view), { "the beta row" })
  local ns = api.nvim_get_namespaces().pickers_native_list
  local marks =
    api.nvim_buf_get_extmarks(api.nvim_win_get_buf(wins.list), ns, 0, -1, { details = true })
  check(
    "the matched characters are highlighted",
    #marks == 1
      and marks[1][3] == 4
      and marks[1][4].end_col == 8
      and marks[1][4].hl_group == "PickersNativeMatch",
    vim.inspect(marks)
  )
  type_in(view, "alpha '049 !beta")
  same("fzf syntax: words, an exact one and an inverse one", lines_of(view), { "item 049 alpha" })
  type_in(view, "nothing matches this")
  same("no match: an empty list", lines_of(view), { "" })
  press(view, "<CR>")
  settle()
  check(
    "<CR> on an empty list chooses nothing and leaves it open",
    picked == nil and not view.is_closed()
  )

  type_in(view, "beta")
  press(view, "<CR>")
  check("<CR> closes the list", view.is_closed())
  settle()
  check("the item that was passed in is reported", picked and picked.item == items[42])
  same("with what was typed", picked and picked.env.query, "beta")
  check("and the row as the selection", picked and picked.env.items[1] == items[42])
  check("a choice is not a dismissal", cancelled == 0)
  check(
    "the windows are gone",
    not api.nvim_win_is_valid(wins.list) and not api.nvim_win_is_valid(wins.prompt)
  )
  vim.cmd("stopinsert")
end

print("native engine: pick_item, marks, keys and the ways it ends")
do
  local items = { "one", "two", "three", "four" }
  local picked, key_env, cancelled = nil, nil, 0
  local close_it, read_it
  local function open(extra)
    picked, key_env = nil, nil
    native.pick_item(vim.tbl_extend("force", {
      items = items,
      prompt = "Marks",
      multi = true,
      on_select = function(item, env)
        picked = { item = item, env = env }
      end,
      on_cancel = function()
        cancelled = cancelled + 1
      end,
      on_open = function(close, typed)
        close_it, read_it = close, typed
      end,
      keys = {
        {
          key = "<M-x>",
          desc = "act",
          run = function(env)
            key_env = env
          end,
        },
      },
    }, extra or {}))
    return View.current()
  end

  local view = open({ query = "o", cursor = 2 })
  check("the list opens with the query typed", read_it() == "o", read_it())
  same("and filtered by it", lines_of(view), { "  one", "  two", "  four" })
  view.close()
  settle()
  check("closing the windows is a dismissal, reported once", cancelled == 1, cancelled)

  view = open({ mark_key = "<C-e>" })
  press(view, "<C-e>")
  same("one more key that marks", { view.current(), view.marked() }, { "two", { "one" } })
  view.close()
  view = open({ mark_key = "<C-e>", multi = false })
  check("not bound without marks", not pcall(press, view, "<C-e>"))
  view.close()
  settle()
  cancelled = 1

  view = open({ cursor = 3 })
  check("the cursor opens on the row asked for", view.current() == "three", view.current())
  press(view, "<Tab>")
  check(
    "<Tab> marks the row and moves down",
    view.current() == "four" and lines_of(view)[3] == "+ three"
  )
  press(view, "<Up>")
  press(view, "<Up>")
  press(view, "<Up>")
  press(view, "<Tab>")
  same("a second mark", lines_of(view), { "+ one", "  two", "+ three", "  four" })
  type_in(view, "tw")
  check("marks survive the filter", #view.marked() == 2)
  press(view, "<CR>")
  settle()
  same(
    "<CR> reports the marked rows in the order of the items",
    picked and picked.env.items,
    { "one", "three" }
  )
  check("and the first of them as the item", picked and picked.item == "one")

  view = open()
  press(view, "<Down>")
  press(view, "<M-x>")
  check("a key of the call closes the list", view.is_closed())
  settle()
  same("and gets the row under the cursor", key_env and key_env.items, { "two" })
  check("neither a choice nor a dismissal", picked == nil and cancelled == 1, cancelled)

  view = open()
  press(view, "<Tab>")
  press(view, "<S-Tab>")
  same("<S-Tab> marks and moves up", lines_of(view), { "+ one", "+ two", "  three", "  four" })
  close_it()
  settle()
  check("the close of on_open ends the list silently", view.is_closed() and cancelled == 1)

  -- a list without `multi` marks nothing
  view = open({ multi = false })
  press(view, "<Tab>")
  same("without multi <Tab> marks nothing", lines_of(view), { "one", "two", "three", "four" })
  press(view, "<Esc>")
  settle()
  check("<Esc> dismisses", view.is_closed() and cancelled == 2, cancelled)

  -- two lists at once, and the editor resized
  local editor = api.nvim_get_current_win()
  local first = open()
  check("current() is the list the cursor is in", native.current() == first)
  api.nvim_set_current_win(editor)
  settle()
  check("the list stays open when the focus leaves it", not first.is_closed())
  check("and current() is nil outside a list", native.current() == nil)
  api.nvim_set_current_win(first.windows().list)
  check("the rows count as the list too", native.current() == first)
  api.nvim_set_current_win(first.windows().prompt)
  local second = open({ items = { "x", "y" } })
  check("a second list opens beside the first", not first.is_closed() and not second.is_closed())
  check("each has its own rows", #lines_of(first) == 4 and #lines_of(second) == 2)
  second.close()
  check("closing one leaves the other", not first.is_closed())
  first.set_items(many(200))
  first.settle()
  local before = api.nvim_win_get_height(first.windows().list)
  vim.cmd("set lines=50")
  api.nvim_exec_autocmds("VimResized", {})
  settle()
  local after = api.nvim_win_get_height(first.windows().list)
  check("a larger editor gives a higher list", after > before, before .. " -> " .. after)
  check("and as many rows as it is high", #lines_of(first) == after, #lines_of(first))
  vim.cmd("set lines=30")
  first.close()
  settle()
  vim.cmd("stopinsert")
end

-- a row that shows one text and is matched against another (`Pickers.Item.ordinal`)
do
  local rows =
    { { text = "circle", ordinal = "gruen" }, { text = "gruen shown", ordinal = "other" } }
  local got
  native.pick_item({
    items = rows,
    prompt = "Two texts",
    query = "gruen",
    on_select = function(item)
      got = item
    end,
  })
  local view = View.current()
  view.settle()
  same("the row found by its ordinal is drawn with its text", lines_of(view), { "circle" })
  check(
    "the right-click menu names it by the shown text",
    require("pickers.preview_mouse_engines").native.item(view, rows[1]).text == "circle"
  )
  view.confirm()
  settle()
  check("and it is handed over", got == rows[1])
  vim.cmd("stopinsert")
end

-- ── the list handle of lib.nvim.pick ────────────────────────────────────────
print("native engine: the list of lib.nvim.pick")
do
  local provider = require("pickers.pick_provider").provider
  local rows = {
    { id = "h", title = "Heading", heading = true },
    { id = "a", title = "alpha" },
    { id = "b", title = "beta" },
    { id = "c", title = "gamma" },
  }
  local selected, cancelled, kept = nil, 0, nil
  local handle = provider.list({
    items = rows,
    key = function(item)
      return item.id
    end,
    text = function(item)
      return item.title
    end,
    format = function(item)
      return { { item.title, item.heading and "Title" or nil }, { "  " .. item.id, "Comment" } }
    end,
    selectable = function(item)
      return not item.heading
    end,
    title = "Rows",
    cursor_key = "b",
    marked_keys = { "c" },
    actions = {
      keep = {
        key = "<M-k>",
        close = false,
        fn = function(sel)
          kept = sel
        end,
      },
    },
    on_select = function(item, sel)
      selected = { item = item, sel = sel }
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  local view = View.current()
  check("the provider hands the list to the native engine", handle ~= nil and view ~= nil)
  view.settle()
  same("rows are drawn from the chunks of format", lines_of(view), {
    "  Heading  h",
    "  alpha  a",
    "  beta  b",
    "+ gamma  c",
  })
  check("the cursor opens on cursor_key", handle.current() == rows[3])
  check("marked_keys are marked", handle.marked()[1] == rows[4])

  -- an action that keeps the list open
  press(view, "<M-k>")
  check("an action with close = false leaves the list open", not handle.is_closed())
  check(
    "and gets the current row and the marks",
    kept and kept.current == rows[3] and kept.items[1] == rows[4]
  )

  -- set_items: the cursor and the marks stay with their items
  local replaced = {
    { id = "c", title = "gamma" },
    { id = "x", title = "xi" },
    { id = "b", title = "beta" },
  }
  handle.set_items(replaced)
  view.settle()
  same("set_items redraws in place", lines_of(view), { "+ gamma  c", "  xi  x", "  beta  b" })
  check("the cursor stays on its item", handle.current() == replaced[3])
  check("the list was not closed for it", not view.is_closed() and View.current() == view)

  handle.append({ { id = "z", title = "zeta" } })
  view.settle()
  check("append adds a row", #lines_of(view) == 4 and lines_of(view)[4] == "  zeta  z")
  handle.set_items(replaced, { keep_marks = false, cursor_key = "x" })
  view.settle()
  same(
    "keep_marks = false drops the marks",
    lines_of(view),
    { "  gamma  c", "  xi  x", "  beta  b" }
  )
  check("cursor_key moves the cursor", handle.current() == replaced[2])

  -- headings are stepped over, and cannot be chosen
  handle.set_items(rows, { cursor_key = "a" })
  view.settle()
  press(view, "<Up>")
  check("the cursor steps over a heading", handle.current() == rows[4], handle.current().id)
  press(view, "<CR>")
  settle()
  check("<CR> ends the call", handle.is_closed() and view.is_closed())
  check("with the row under the cursor", selected and selected.item == rows[4])
  check("no dismissal after a choice", cancelled == 0)

  -- without a `key` the item is its own identity
  local plain = provider.list({ items = { "one", "two", "three" }, cursor_key = "two" })
  local pview = View.current()
  pview.settle()
  check("cursor_key without key: the item itself", plain.current() == "two", plain.current())
  plain.set_items({ "zero", "one", "two" }, { cursor_key = "one" })
  pview.settle()
  check("and in set_items", plain.current() == "one", plain.current())
  plain.set_items({ 3, 2, 1 }, { cursor_key = 1 })
  pview.settle()
  check("a number is an item, not a row", plain.current() == 1, plain.current())
  plain.close()

  -- a list that starts with a heading opens below it, and so does a filtered one
  local grouped = provider.list({
    items = rows,
    text = function(item)
      return item.title
    end,
    selectable = function(item)
      return not item.heading
    end,
  })
  local gview = View.current()
  check("a list opens on the first row that can be chosen", grouped.current() == rows[2])
  type_in(gview, "Heading")
  same("a list of nothing but a heading", lines_of(gview), { "  Heading" })
  press(gview, "<CR>")
  settle()
  check("<CR> on a heading chooses nothing", not grouped.is_closed())
  type_in(gview, "")
  check("the emptied prompt is back on the first row to choose", grouped.current() == rows[2])
  grouped.close()
  settle()

  -- a producer: rows show as they come, and a dismissal stops it
  local emit, stopped = nil, 0
  cancelled = 0
  local streamed = provider.list({
    items = function(push)
      emit = push
      return function()
        stopped = stopped + 1
      end
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  local sview = View.current()
  same("a producer opens an empty list at once", lines_of(sview), { "" })
  emit({ "first", "second" })
  sview.settle()
  same("its rows show as they come", lines_of(sview), { "  first", "  second" })
  emit({ "third" }, true)
  sview.settle()
  check("up to the last batch", #lines_of(sview) == 3)
  press(sview, "<Esc>")
  settle()
  check("a dismissal is reported once and stops the producer", cancelled == 1 and stopped == 1)
  check("the handle knows", streamed.is_closed())

  -- on_move: an empty list says nothing while a long one is still searched
  local long_list, under = {}, {}
  for i = 1, 120000 do
    long_list[i] = ("row %d "):format(i) .. ("x"):rep(80)
  end
  long_list[#long_list + 1] = "zebra"
  local long = provider.list({
    items = long_list,
    on_move = function(item)
      local word = item and item:match("^%a+") or "nil"
      if under[#under] ~= word then under[#under + 1] = word end
    end,
  })
  local lview = View.current()
  lview.settle()
  ---Without `settle`: the list is drawn between the slices of the search, as when a user types.
  local function type_until(text, word)
    local buf = api.nvim_win_get_buf(lview.windows().prompt)
    api.nvim_buf_set_lines(buf, 0, -1, false, { text })
    api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
    vim.wait(20000, function()
      return under[#under] == word
    end, 5)
  end
  type_until("", "row")
  type_until("zebra", "zebra")
  type_until("zebraqq", "nil")
  same("on_move: nil only when the search is through", under, { "row", "zebra", "nil" })
  long.close()
  settle()

  -- close() of the handle is silent
  cancelled = 0
  local quiet = provider.list({
    items = { "a" },
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  quiet.close()
  settle()
  check(
    "handle.close() calls neither on_select nor on_cancel",
    cancelled == 0 and quiet.is_closed()
  )
  vim.cmd("stopinsert")
end

print("native engine: an editor without room for the list")
do
  local kit = require("lib.nvim.ui.kit.picker")
  local real_open = kit.open
  ---@diagnostic disable-next-line: duplicate-set-field
  kit.open = function()
    return nil
  end
  said = {}
  local cancelled = 0
  native.pick_item({
    items = { "a" },
    prompt = "Rows",
    on_select = function() end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  settle()
  check(
    "the message says there is no room, not that lib.nvim is missing",
    #said == 1
      and said[1]:find("no room", 1, true) ~= nil
      and not said[1]:find("needs lib.nvim", 1, true),
    vim.inspect(said)
  )
  same("the call ends as a dismissal", cancelled, 1)
  local pick = require("lib.nvim.pick")
  if type(pick.serves) ~= "function" then
    print("  n/a  this lib.nvim has no pick.serves: a named engine")
  else
    require("pickers.pick_provider").register()
    local told = 0
    local opened, why = pick.select({ "a" }, { engine = "native" }, function()
      told = told + 1
    end)
    settle()
    check(
      "a selection that names this engine is told that nothing opened, and why",
      opened == false and tostring(why):find("no room", 1, true) ~= nil,
      why
    )
    same("and no callback runs", told, 0)
  end
  said = {}
  local none = require("pickers.pick_provider").provider.list({ items = { "a" } })
  check("the list of lib.nvim.pick gets none", none == nil or none.is_closed())
  check(
    "and the reason is said",
    #said >= 1 and said[1]:find("no room", 1, true) ~= nil,
    vim.inspect(said)
  )
  kit.open = real_open
  said = {}
end

print("native engine: the cursor stays on its row while the list fills")
do
  local provider = require("pickers.pick_provider").provider
  local function text(item)
    return item.title
  end
  ---@param on_select fun(item: any)
  local function filling(on_select)
    local emit
    local handle = provider.list({
      items = function(push)
        emit = push
        return function() end
      end,
      text = text,
      on_select = on_select,
    })
    local view = View.current()
    emit({ { title = "xaxb one" }, { title = "xxaxxb two" }, { title = "xxxaxxxb three" } })
    type_in(view, "ab")
    return handle, view, emit
  end

  -- <CR> right after a better row came in: the row the user went to is chosen, not what stands there now
  local chosen
  local handle, view, emit = filling(function(item)
    chosen = item
  end)
  press(view, "<Down>")
  local mine = handle.current()
  check("the cursor is on the second row", cursor_row(view) == 2 and mine ~= nil)
  emit({ { title = "ab best" } })
  press(view, "<CR>")
  settle()
  check(
    "<CR> chooses the row the cursor was put on",
    chosen == mine,
    chosen and chosen.title or "nothing"
  )

  -- the same while the rows are only drawn again
  handle, view, emit = filling(function() end)
  press(view, "<Down>")
  mine = handle.current()
  emit({ { title = "ab best" } })
  view.settle()
  same("the better row is first", lines_of(view)[1], "  ab best")
  check("and the cursor went down with its row", handle.current() == mine and cursor_row(view) == 3)
  press(view, "<Up>")
  check("a step from there is a step from that row", cursor_row(view) == 2)

  -- a click chooses what the clicked line shows, not what the list would put there now
  mine = handle.current()
  local shown = lines_of(view)[3]
  emit({ { title = "ab better" } })
  check("a click on a drawn line is taken", view.select_line(3) == true)
  check(
    "and is on the row that line showed",
    handle.current() ~= mine and ("  " .. handle.current().title) == shown,
    handle.current().title
  )
  check("a line that shows no row is not one", view.select_line(40) == false)

  -- typing starts at the first row again
  type_in(view, "a")
  check("a new query is back on the first row", cursor_row(view) == 1)
  type_in(view, "ab")
  check("and stays there without a step of the user", cursor_row(view) == 1)
  emit({ { title = "ab" } })
  view.settle()
  check(
    "a list nobody moved in keeps the cursor on the best row",
    cursor_row(view) == 1 and handle.current().title == "ab",
    handle.current().title
  )
  handle.close()
  settle()

  -- a mark goes to the row the cursor was put on
  handle, view, emit = filling(function() end)
  press(view, "<Down>")
  mine = handle.current()
  emit({ { title = "ab best" } })
  press(view, "<Tab>")
  check("a mark marks the row the cursor was put on", handle.marked()[1] == mine)
  handle.close()
  settle()

  -- further down than the rows the list keeps in order at first
  local deep = {}
  for i = 1, 500 do
    deep[i] = { title = ("xaxxb %03d"):format(i) }
  end
  local demit
  handle = provider.list({
    items = function(push)
      demit = push
      return function() end
    end,
    text = text,
    on_select = function(item)
      chosen = item
    end,
  })
  view = View.current()
  demit(deep)
  type_in(view, "ab")
  view.move(399)
  view.settle()
  mine = handle.current()
  check("the cursor is far down the list", cursor_row(view) > 1 and mine ~= nil)
  demit({ { title = "ab best" } })
  view.settle()
  check(
    "a row far down keeps the cursor too",
    handle.current() == mine,
    handle.current() and handle.current().title or "nothing"
  )
  chosen = nil
  demit({ { title = "ab better" } })
  press(view, "<CR>")
  settle()
  check(
    "and <CR> right after another better row chooses it",
    chosen == mine,
    chosen and chosen.title or "nothing"
  )
  if not handle.is_closed() then handle.close() end
  settle()

  -- a list that is filtered in slices: the rest of the run brings the better row
  local crowd = {}
  for i = 1, 60000 do
    crowd[i] = { title = "xaxxb " .. i }
  end
  crowd[#crowd] = { title = "ab last" }
  local picked
  handle = provider.list({
    items = crowd,
    text = text,
    on_select = function(item)
      picked = item
    end,
  })
  view = View.current()
  local buf = api.nvim_win_get_buf(view.windows().prompt)
  api.nvim_buf_set_lines(buf, 0, -1, false, { "ab" })
  api.nvim_exec_autocmds("TextChangedI", { buffer = buf })
  view.move(1)
  mine = handle.current()
  if mine == nil or mine.title == "ab last" or cursor_row(view) ~= 2 then
    print("n/a  the first slice already had every row (or none)")
  else
    press(view, "<CR>")
    settle()
    check(
      "<CR> on a list that is still filtered chooses the row the cursor was on",
      picked == mine,
      picked and picked.title or "nothing"
    )
  end
  if not handle.is_closed() then handle.close() end
  settle()
  vim.cmd("stopinsert")
end

-- ── the windows, and answers that come late ─────────────────────────────────
print("native engine: its windows and late answers")
do
  local provider = require("pickers.pick_provider").provider
  local editor = api.nvim_get_current_win()
  local selected, cancelled = 0, 0
  local handle = provider.list({
    items = { { id = "a", title = "alpha" }, { id = "b", title = "beta" } },
    key = function(item)
      return item.id
    end,
    text = function(item)
      return item.title
    end,
    on_select = function()
      selected = selected + 1
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  local view = View.current()
  view.settle()
  local wins = view.windows()
  for _, name in ipairs({ "prompt", "list" }) do
    check(
      "the " .. name .. " window keeps its buffer (winfixbuf)",
      api.nvim_get_option_value("winfixbuf", { win = wins[name] }) == true
    )
  end
  local held = pcall(api.nvim_win_set_buf, wins.list, api.nvim_create_buf(false, true))
  check("another buffer is refused in the rows", not held)

  -- the reader went on to another window while the source is still answering
  api.nvim_set_current_win(editor)
  vim.cmd("stopinsert")
  settle()
  handle.set_items({
    { id = "c", title = "gamma" },
    { id = "d", title = "delta" },
    { id = "b", title = "beta" },
  })
  handle.append({ { id = "e", title = "epsilon" } })
  handle.done()
  view.settle()
  settle()
  check("rows that come late do not take the focus back", api.nvim_get_current_win() == editor)
  check("nor put Insert mode on", api.nvim_get_mode().mode == "n", api.nvim_get_mode().mode)
  check("but the list has them", #lines_of(view) == 4, #lines_of(view))
  check("and is still open", not handle.is_closed())

  -- back into the list without the mouse
  local pickers = require("pickers")
  check("the engine's current() is nil outside the list", native.current() == nil)
  check("pickers.current() is the list the cursor was in last", pickers.current() == view)
  native.pick_item({ items = { "x", "y" }, on_select = function() end })
  local other = View.current()
  check("a list opened later is the current one", pickers.current() == other and other ~= view)
  api.nvim_set_current_win(view.windows().list)
  api.nvim_set_current_win(editor)
  check("the rows count as being in the list", pickers.current() == view)
  check(
    "focus() puts the cursor into its prompt",
    pickers.focus() and api.nvim_get_current_win() == wins.prompt
  )
  other.close()
  settle()
  api.nvim_set_current_win(editor)
  vim.cmd("stopinsert")
  check("a closed list is not the current one", pickers.current() == view)

  -- the list was closed while the source was still answering
  handle.close()
  settle()
  local open_wins = #api.nvim_list_wins()
  local quiet = pcall(function()
    handle.set_items({ { id = "z", title = "too late" } })
    handle.append({ { id = "y", title = "later still" } })
    handle.done()
  end)
  settle()
  check("an answer after the close raises nothing", quiet)
  check("opens no window", #api.nvim_list_wins() == open_wins, #api.nvim_list_wins())
  check("leaves the focus where it is", api.nvim_get_current_win() == editor)
  check("and chooses nothing", selected == 0, selected)
  check("the close was said once", cancelled <= 1, cancelled)
  check("with no list open there is no current one", require("pickers").current() == nil)
  check("and focus() says so", require("pickers").focus() == false)
  vim.cmd("stopinsert")
end

vim.notify = real_notify

-- ── Summary ─────────────────────────────────────────────────────────────────
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
