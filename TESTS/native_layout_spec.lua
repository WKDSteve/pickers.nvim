-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- the native engine's layouts, its count of matching rows and its query history
-- (`pickers.native.view`, `pickers.native.history`).
--
-- Run:
--   nvim -l TESTS/native_layout_spec.lua
--
-- Headless, with real windows; the history writes into a temp folder.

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
vim.cmd("set columns=120 lines=40")

local hist_dir = vim.fs.normalize(vim.fn.tempname())
local config = require("pickers.config")
local function setup(extra)
  config.apply(vim.tbl_deep_extend("force", {
    engine = "native",
    history = { enabled = true, dir = hist_dir, limit = 3 },
  }, extra or {}))
end
setup()
local native = require("pickers.engines.native")
local View = require("pickers.native.view")
local history = require("pickers.native.history")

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
---@param lhs string
local function press(view, lhs)
  local buf = api.nvim_win_get_buf(view.windows().prompt)
  local want = api.nvim_replace_termcodes(lhs, true, false, true)
  for _, map in ipairs(api.nvim_buf_get_keymap(buf, "i")) do
    if api.nvim_replace_termcodes(map.lhs, true, false, true) == want then
      map.callback()
      settle()
      return
    end
  end
  error("no key " .. lhs .. " in the prompt")
end

---Type `text` into the prompt of `view` (in place of what is there).
---@param view Pickers.Native.View
---@param text string
local function type_in(view, text)
  api.nvim_buf_set_lines(api.nvim_win_get_buf(view.windows().prompt), 0, -1, false, { text })
  view.settle()
  settle()
end

---@param view Pickers.Native.View
---@return string
local function prompt_text(view)
  return api.nvim_buf_get_lines(api.nvim_win_get_buf(view.windows().prompt), 0, 1, false)[1]
end

---@param win integer
---@return { row: integer, col: integer, width: integer, height: integer }
local function box(win)
  local pos = api.nvim_win_get_position(win)
  return {
    row = pos[1],
    col = pos[2],
    width = api.nvim_win_get_width(win),
    height = api.nvim_win_get_height(win),
  }
end

---The count in the frame of the prompt.
---@param view Pickers.Native.View
---@return string
local function counter(view)
  local footer = api.nvim_win_get_config(view.windows().prompt).footer
  if type(footer) == "string" then return vim.trim(footer) end
  local out = {}
  for _, chunk in ipairs(footer or {}) do
    out[#out + 1] = chunk[1]
  end
  return vim.trim(table.concat(out))
end

local function close_all()
  local view = View.current()
  if view then view.close() end
  settle()
  vim.cmd("stopinsert")
end

local ITEMS = {}
for i, name in ipairs({ "alpha", "beta", "gamma", "delta", "epsilon" }) do
  ITEMS[i] = { text = name, previews = { normal = { lines = { "about " .. name } } } }
end

---@param extra table?
---@return Pickers.Native.View view
---@return table seen
local function open(extra)
  local seen = { cancelled = 0 }
  native.pick_item(vim.tbl_extend("force", {
    items = ITEMS,
    prompt = "Greek letters",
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

-- ── layouts ─────────────────────────────────────────────────────────────────
print("native layout: the three arrangements")
do
  local view, seen = open()
  local wins = view.windows()
  same("a list opens in the default layout", view.layout(), "default")
  check(
    "default: the preview beside the rows",
    wins.preview ~= nil
      and box(wins.preview).col > box(wins.list).col
      and box(wins.preview).row == box(wins.list).row
  )
  local wide = box(wins.prompt).width

  -- state that must survive the change
  type_in(view, "a")
  press(view, "<Down>")
  press(view, "<Tab>")
  local at = view.current().text
  local marked = view.marked()[1].text
  local old_prompt = wins.prompt

  press(view, "<M-p>")
  wins = view.windows()
  same("the layout key goes to the next one", view.layout(), "vertical")
  check("the old windows are gone", not api.nvim_win_is_valid(old_prompt))
  check(
    "vertical: the preview above the rows",
    wins.preview ~= nil
      and box(wins.preview).row < box(wins.list).row
      and box(wins.preview).col == box(wins.list).col,
    vim.inspect({ box(wins.preview or wins.list), box(wins.list) })
  )
  check(
    "and above the prompt, which stays with its rows",
    box(wins.preview).row < box(wins.prompt).row
  )
  same("what was typed is still typed", prompt_text(view), "a")
  same("the cursor is on its row", view.current().text, at)
  same("the mark is still there", view.marked()[1].text, marked)
  check(
    "the list is the one of the new windows",
    View.of(wins.prompt) == view and View.current() == view
  )
  check("the old window is nobody's", View.of(old_prompt) == nil)
  same("no cancel was reported for the change", seen.cancelled, 0)
  check(
    "the preview shows the row again",
    vim.wait(2000, function()
      return api.nvim_buf_get_lines(api.nvim_win_get_buf(wins.preview), 0, 1, false)[1]
        == "about " .. at
    end, 5)
  )
  same("the count is drawn in the new frame", counter(view), "4/5")

  press(view, "<M-p>")
  wins = view.windows()
  same("then select", view.layout(), "select")
  check("select: no preview", wins.preview == nil)
  check("and a smaller window", box(wins.prompt).width < wide, box(wins.prompt).width)
  same(
    "typed text, cursor and mark again",
    { prompt_text(view), view.current().text, view.marked()[1].text },
    {
      "a",
      at,
      marked,
    }
  )

  press(view, "<M-p>")
  same("and around to default", view.layout(), "default")
  check("with the preview back", view.windows().preview ~= nil)

  -- the keys of the list work in the new windows
  press(view, "<CR>")
  settle()
  check(
    "a choice after three changes is the marked row",
    seen.selected and seen.selected.text == marked
  )
  check("and closes the list", view.is_closed())
  close_all()

  -- by name
  view = open()
  check("a layout is set by its name", view.set_layout("select") and view.layout() == "select")
  check(
    "an unknown name is refused",
    view.set_layout("diagonal") == false and view.layout() == "select"
  )
  check("the same one is no change", view.set_layout("select") == false)
  close_all()

  -- from the configuration
  setup({ native = { layout = "vertical", layouts = { "vertical", "default" } } })
  view = open()
  same("native.layout is how a list opens", view.layout(), "vertical")
  press(view, "<M-p>")
  same("native.layouts is the order of the key", view.layout(), "default")
  press(view, "<M-p>")
  same("and its whole round", view.layout(), "vertical")
  close_all()
  setup({ native = { layout = "default", layouts = { "default", "vertical", "select" } } })

  -- a list without a preview has two looks, not three
  native.pick_item({ items = { "one", "two" }, prompt = "Plain", on_select = function() end })
  view = View.current()
  press(view, "<M-p>")
  same("without a preview the key skips vertical", view.layout(), "select")
  press(view, "<M-p>")
  same("and comes back", view.layout(), "default")
  close_all()

  -- a title set later stays through a change
  native.pick_item({ items = { "one" }, prompt = "First", on_select = function() end })
  view = View.current()
  view.set_title("Second")
  view.set_layout("select")
  local cfg_title = api.nvim_win_get_config(view.windows().prompt).title
  local shown = type(cfg_title) == "table" and cfg_title[1][1] or tostring(cfg_title)
  check("the title of the list goes along", shown:find("Second", 1, true) ~= nil, shown)
  close_all()
end

-- ── the count ───────────────────────────────────────────────────────────────
print("native layout: the count of matching rows")
do
  local view = open()
  same("all rows match at first", counter(view), "5/5")
  type_in(view, "bet")
  same("what matches, of all", counter(view), "1/5")
  type_in(view, "zzz")
  same("nothing matches", counter(view), "0/5")
  type_in(view, "")
  same("and all again", counter(view), "5/5")
  close_all()

  setup({ native = { counter = false } })
  view = open()
  same("native.counter = false: no count", counter(view), "")
  close_all()
  setup({ native = { counter = true } })
end

-- ── history ─────────────────────────────────────────────────────────────────
print("native layout: what was typed before")
do
  same("a source is a file name", history.slug("Greek letters"), "greek-letters")
  check(
    "a name that loses letters gets a hash of the whole name",
    history.slug("  Öffne: *.lua  "):match("^ffne%-lua%-%x%x%x%x%x%x%x%x$") ~= nil,
    history.slug("  Öffne: *.lua  ")
  )
  check("even nothing", history.slug("???"):match("^list%-%x%x%x%x%x%x%x%x$") ~= nil)
  check(
    "two names in another script are two files",
    history.slug("Дела") ~= history.slug("Файлы")
      and history.slug("Дела") == history.slug("Дела")
  )
  same("a count in brackets is not part of the name", history.slug("Files (23)"), "files")
  same("whatever it counts", history.slug("Grep (3/1,200)"), history.slug("Grep (17/1,200)"))
  same("brackets with words stay", history.slug("Files (all)"), "files-all")
  same("a name that is only a count stays one", history.slug("(23)"), "23")
  -- the choice of the layout section above was a use of this source, too
  same("the query of an earlier choice is there", history.load("Greek letters"), { "a" })
  vim.fn.delete(history.path("Greek letters"))

  local view, seen = open()
  type_in(view, "gam")
  press(view, "<CR>")
  settle()
  check("a choice was made", seen.selected and seen.selected.text == "gamma")
  same("its query is remembered under the source", history.load("Greek letters"), { "gam" })
  check("in a file of that source", vim.uv.fs_stat(hist_dir .. "/native-greek-letters.txt") ~= nil)

  view = open()
  type_in(view, "del")
  press(view, "<Esc>")
  settle()
  same("a list that was only dismissed remembers nothing", history.load("Greek letters"), { "gam" })

  view = open()
  type_in(view, "bet")
  press(view, "<CR>")
  settle()
  same("the newest is last", history.load("Greek letters"), { "gam", "bet" })
  same(
    "the write leaves nothing beside the file",
    vim.fn.readdir(hist_dir),
    { "native-greek-letters.txt" }
  )

  -- stepping through it
  view = open()
  type_in(view, "al")
  press(view, "<C-Up>")
  same("one back is the newest", prompt_text(view), "bet")
  same("and the list is filtered by it", view.current().text, "beta")
  press(view, "<C-Up>")
  same("one more is the one before", prompt_text(view), "gam")
  press(view, "<C-Up>")
  same("the oldest is the end", prompt_text(view), "gam")
  press(view, "<C-Down>")
  same("forward again", prompt_text(view), "bet")
  press(view, "<C-Down>")
  same("past the newest: what was typed", prompt_text(view), "al")
  same("with its rows", view.current().text, "alpha")
  press(view, "<C-Down>")
  same("and no further", prompt_text(view), "al")

  -- typing over a recalled query starts from the newest again
  press(view, "<C-Up>")
  press(view, "<C-Up>")
  type_in(view, "eps")
  press(view, "<C-Up>")
  same("after typing, back starts at the newest", prompt_text(view), "bet")
  press(view, "<C-Down>")
  same("and forward returns to what was typed", prompt_text(view), "eps")
  close_all()

  -- a query typed again moves to the end, and the limit holds
  history.add("Greek letters", "gam")
  same(
    "a repeated query is kept once, as the newest",
    history.load("Greek letters"),
    { "bet", "gam" }
  )
  history.add("Greek letters", "one")
  history.add("Greek letters", "two")
  same("history.limit queries are kept", history.load("Greek letters"), { "gam", "one", "two" })
  check("an empty query is not one", history.add("Greek letters", "  ") == false)

  -- another source has its own
  native.pick_item({ items = { "x", "y" }, prompt = "Other", on_select = function() end })
  view = View.current()
  press(view, "<C-Up>")
  same("another source knows none of it", prompt_text(view), "")
  close_all()

  -- a key of the call counts as use, too
  local ran
  view = open({
    keys = {
      {
        key = "<C-x>",
        run = function()
          ran = true
        end,
      },
    },
  })
  type_in(view, "eps")
  press(view, "<C-x>")
  settle()
  check("an action of the call", ran == true)
  same("remembers its query", history.load("Greek letters")[3], "eps")

  -- switched off
  setup({ history = { enabled = false } })
  view = open()
  type_in(view, "alp")
  press(view, "<C-Up>")
  same("history.enabled = false: the key recalls nothing", prompt_text(view), "alp")
  press(view, "<CR>")
  settle()
  setup()
  check("and nothing is written", not vim.tbl_contains(history.load("Greek letters"), "alp"))
end

vim.fn.delete(hist_dir, "rf")

-- ── Summary ─────────────────────────────────────────────────────────────────
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
