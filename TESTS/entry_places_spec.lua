---@diagnostic disable: need-check-nil, duplicate-set-field
-- luacheck: globals vim
-- pickers.nvim -- the entry actions for a file on the rows of a `lib.nvim.pick` list
-- (pickers.entry_actions.place): what they look at, what they ask and what they do. The
-- places are lib.nvim's own; the question, the system's handler and the list are
-- stand-ins. No program, no other computer (TESTS/sheets/pickers-location-again-*.sheet.lua
-- press the keys in the real engines).
--
-- Run:
--   nvim -l TESTS/entry_places_spec.lua

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(vim.fn.fnamemodify(this, ":p:h"), ":h")
vim.opt.runtimepath:append(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

local ok_place, lib_place = pcall(require, "lib.nvim.pick.engines.place")
if not (ok_place and lib_place.none().reach) then
  print("n/a  this lib.nvim has no `places.reach`")
  os.exit(0)
end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. tostring(detail)) or ""))
  end
end

local function pump()
  vim.wait(40, function()
    return false
  end)
end

local notes = {}
vim.notify = function(message)
  notes[#notes + 1] = tostring(message)
end
local function noted(text)
  for _, note in ipairs(notes) do
    if note:find(text, 1, true) then return true end
  end
  return false
end

-- nothing may look at the other computer: every way there is noted and answers nothing
local looked = {}
local function guard(tbl, key)
  local real = tbl[key]
  tbl[key] = function(path, ...)
    if type(path) == "string" and path:find("nowhere-host", 1, true) then
      looked[#looked + 1] = key
      return nil
    end
    return real(path, ...)
  end
end
for _, key in ipairs({ "fs_stat", "fs_lstat", "fs_open", "fs_realpath" }) do
  guard(vim.uv, key)
end
guard(io, "open")
for _, key in ipairs({ "filereadable", "isdirectory", "bufadd", "resolve" }) do
  guard(vim.fn, key)
end

local asked = {} ---@type { question: string, answer: fun(yes: boolean) }[]
require("lib.nvim.ui.dialog").yesno = function(question, _, answer)
  asked[#asked + 1] = { question = question, answer = answer }
end
vim.api.nvim_list_uis = function()
  return { {} }
end

local dir = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(dir .. "/sub", "p")
-- the name the list reports: a temp folder behind a symlink (macOS: /tmp) is resolved there
dir = vim.fs.normalize(assert(vim.uv.fs_realpath(dir)))
for _, name in ipairs({ "a.lua", "tool.jar", "sub/b.lua" }) do
  vim.fn.writefile({ "-- " .. name }, dir .. "/" .. name)
end
vim.cmd.cd(dir)

local far = "//nowhere-host/share/"
local ROWS = {
  { file = "a.lua" }, -- 1: a file here
  false, -- 2: a row without a place
  { file = "tool.jar" }, -- 3: a program here
  { file = far .. "a.lua" }, -- 4: a file on another computer
  { file = far .. "tool.jar" }, -- 5: a program there
  { file = "sub/b.lua" }, -- 6
}

local closes = 0
local function context()
  return {
    places = lib_place.new(function(item)
      return item or nil
    end, function(row)
      return ROWS[row]
    end),
    close = function()
      closes = closes + 1
    end,
  }
end

local opened = {}
require("pickers.entry_actions.system").LAUNCHERS.open = function(path)
  opened[#opened + 1] = vim.fs.normalize(path)
  return true
end

local place = require("pickers.entry_actions.place")

local function reset()
  notes, asked, opened, looked, closes = {}, {}, {}, {}, 0
end

-- ── open with the default application ────────────────────────────────────────
reset()
place.launch(context(), 1)
check(
  "a file here is handed to the system, nothing is asked, the list stays",
  vim.deep_equal(opened, { dir .. "/a.lua" }) and #asked == 0 and closes == 0,
  vim.inspect(opened)
)

reset()
place.launch(context(), 2)
check(
  "a row without a place says so and does nothing",
  noted("no file") and #opened == 0 and closes == 0
)

reset()
place.launch(context(), 3)
pump()
check("a program here is asked about", #asked == 1 and #opened == 0 and closes == 1)
check("as a program", asked[1] and asked[1].question:find("runs this file", 1, true))
asked[1].answer(false)
check("a no starts nothing", #opened == 0)
asked[1].answer(true)
check("a yes starts it, after one question", #opened == 1 and #asked == 1, vim.inspect(opened))

reset()
place.launch(context(), 4)
pump()
check(
  "another computer: asked first, nothing looked at",
  #asked == 1 and closes == 1 and #looked == 0 and #opened == 0,
  vim.inspect(looked)
)
check("about the computer", asked[1] and asked[1].question:find("another computer", 1, true))
asked[1].answer(false)
check("a no looks at nothing", #looked == 0 and #asked == 1)

reset()
local real_stat = vim.uv.fs_stat
-- the file is there for this one: what comes after the yes may look
vim.uv.fs_stat = function(path)
  if path:find("nowhere-host", 1, true) then return { type = "file", mode = 0 } end
  return real_stat(path)
end
place.launch(context(), 4)
pump()
asked[1].answer(true)
check(
  "a plain file there: one question, then it is opened",
  #asked == 1 and #opened == 1,
  vim.inspect(opened)
)
reset()
place.launch(context(), 5)
pump()
check("a program there: the computer first", #asked == 1)
asked[1].answer(true)
check(
  "then, as a second thing, the program",
  #asked == 2 and asked[2].question:find("runs this file", 1, true)
)
check("and nothing has started", #opened == 0)
asked[2].answer(true)
check("a second yes starts it", #opened == 1 and #asked == 2)
vim.uv.fs_stat = real_stat

-- ── create a file or folder ──────────────────────────────────────────────────
local typed = {} ---@type fun(name: string)[]
package.loaded["ui.kit"] = {
  input = function(o)
    typed[#typed + 1] = o.on_submit
  end,
}
local main = vim.api.nvim_get_current_win()
---Put another buffer in the current window (`:enew` keeps an empty one).
local function go_on()
  vim.api.nvim_win_set_buf(0, vim.api.nvim_create_buf(true, false))
end
local function behind_list()
  local ctx = context()
  ctx.before = place.seen()
  return ctx
end
local function start(row, win)
  reset()
  typed = {}
  vim.api.nvim_set_current_win(main)
  vim.cmd("enew!")
  place.create(behind_list(), row, win or main)
  pump()
end

start(6)
check("asked for a name, the list is closed", #typed == 1 and closes == 1)
typed[1]("new.lua")
pump()
check(
  "created beside the file of the row, and opened",
  vim.fn.filereadable(dir .. "/sub/new.lua") == 1
    and vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "new.lua"
)

start(1)
typed[1]("tool.jar")
pump()
check(
  "a file that is there is left as it is",
  noted("already exists") and vim.fn.readfile(dir .. "/tool.jar")[1] == "-- tool.jar"
)

start(2)
check(
  "a row without a place: nothing is asked or made",
  noted("no file") and #typed == 0 and closes == 0
)

ROWS[7] = { file = "gone/x.lua" }
start(7)
check(
  "no folder is made for a place that is not there",
  noted("folder of this file is not there")
    and #typed == 0
    and vim.fn.isdirectory(dir .. "/gone") == 0
)

start(1)
go_on()
local now = vim.api.nvim_get_current_buf()
typed[1]("late.lua")
pump()
check(
  "the window shows something else: created, not opened",
  vim.fn.filereadable(dir .. "/late.lua") == 1
    and vim.api.nvim_get_current_buf() == now
    and noted("not opened")
)

start(4)
check(
  "another computer: asked first, nothing looked at",
  #asked == 1 and #typed == 0 and #looked == 0
)
asked[1].answer(false)
check("a no asks for no name", #typed == 0 and #looked == 0)

start(4)
go_on()
asked[1].answer(true)
pump()
check(
  "a yes after the window has gone on: nothing is done",
  #typed == 0 and noted("nothing was done")
)

reset()
place.create(behind_list(), 4, nil)
pump()
check("no window behind the list: no question", #asked == 0 and closes == 0 and #looked == 0)

-- ── show in the file tree ────────────────────────────────────────────────────
local revealed, tree_there = {}, true
package.loaded["lib.nvim.explorer"] = {
  can_reveal = function()
    return tree_there
  end,
  reveal = function(path)
    revealed[#revealed + 1] = vim.fs.normalize(path)
    return true
  end,
}
local function ask_for(fn, row, win)
  reset()
  revealed = {}
  vim.api.nvim_set_current_win(main)
  place[fn](behind_list(), row, win or main)
  pump()
end

ask_for("tree", 1)
check(
  "tree: the file of the row, after the list is closed",
  vim.deep_equal(revealed, { dir .. "/a.lua" }) and closes == 1 and #asked == 0,
  vim.inspect(revealed)
)
ask_for("tree", 2)
check("tree: a row without a place", noted("no file") and #revealed == 0 and closes == 0)
ask_for("tree", 4)
check(
  "tree: another computer is asked about first",
  #asked == 1 and #revealed == 0 and #looked == 0
)
asked[1].answer(false)
check("tree: a no looks at nothing", #looked == 0 and #revealed == 0)
ask_for("tree", 4)
go_on()
asked[1].answer(true)
check(
  "tree: a yes after the window has gone on does nothing",
  #revealed == 0 and noted("nothing was done")
)
tree_there = false
ask_for("tree", 4)
check(
  "tree: none there, so no question",
  #asked == 0 and closes == 0 and noted("No file tree") and #looked == 0
)

-- ── OCR ──────────────────────────────────────────────────────────────────────
local read, ocr_there = {}, true
package.loaded["images.ocr"] = {
  available = function()
    return ocr_there
  end,
}
package.loaded["images"] = {
  ocr = function(path)
    read[#read + 1] = vim.fs.normalize(path)
    return true
  end,
}
package.loaded["pickers.integrations.images"] = {
  is_image = function(path)
    return path:match("%.png$") ~= nil
  end,
}
vim.fn.writefile({ "png" }, dir .. "/pic.png")
ROWS[8] = { file = "pic.png" }
ROWS[9] = { file = far .. "pic.png" }

read = {}
ask_for("ocr", 8)
check(
  "ocr: the picture of the row",
  vim.deep_equal(read, { dir .. "/pic.png" }) and closes == 1,
  vim.inspect(read)
)
read = {}
ask_for("ocr", 1)
check("ocr: not an image, the list stays", noted("Not an image") and #read == 0 and closes == 0)
ask_for("ocr", 2)
check("ocr: a row without a place", noted("no file") and #read == 0 and closes == 0)
ask_for("ocr", 4)
check(
  "ocr: another computer, no image: no question",
  #asked == 0 and #looked == 0 and noted("Not an image")
)
ask_for("ocr", 9)
check("ocr: a picture there is asked about first", #asked == 1 and #read == 0 and #looked == 0)
asked[1].answer(false)
check("ocr: a no looks at nothing", #looked == 0 and #read == 0)
ask_for("ocr", 9)
go_on()
asked[1].answer(true)
check(
  "ocr: a yes after the window has gone on reads nothing",
  #read == 0 and noted("nothing was done")
)
ocr_there = false
ask_for("ocr", 9)
check(
  "ocr: none there, so no question",
  #asked == 0 and closes == 0 and noted("OCR needs") and #looked == 0
)

-- ── insert a Markdown link ───────────────────────────────────────────────────
local link_insert = require("pickers.entry_actions.link_insert")
local note_file = dir .. "/note.md"
local function link(rows, win, change)
  reset()
  vim.api.nvim_set_current_win(main)
  vim.cmd("edit! " .. vim.fn.fnameescape(note_file))
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
  local ctx = behind_list()
  if change then change() end
  place.link(ctx, rows, win)
  pump()
  vim.cmd("stopinsert")
  return vim.api.nvim_buf_get_lines(vim.fn.bufnr(note_file), 0, -1, false)
end
if pcall(require, "lib.nvim.markdown.link_cursor") then
  local lines = link({ 1, 2, 6 }, main)
  check(
    "link: the files of the rows, relative to the buffer, one without a place left out",
    vim.deep_equal(lines, { "[a.lua](./a.lua)", "[b.lua](./sub/b.lua)" }) and closes == 1,
    vim.inspect(lines)
  )
  lines = link({ 2 }, main)
  check("link: a row without a place", noted("no file") and closes == 0 and lines[1] == "")
  lines = link({ 4 }, main)
  check(
    "link: another computer by its full path, without a look and without a question",
    lines[1] == "[a.lua](//nowhere-host/share/a.lua)" and #asked == 0 and #looked == 0,
    vim.inspect({ lines, looked })
  )
  local other
  lines = link({ 1 }, main, function()
    go_on()
    other = vim.api.nvim_get_current_buf()
  end)
  check(
    "link: the window shows something else: nothing written, said, the list stays",
    noted("no link inserted")
      and closes == 0
      and lines[1] == ""
      and vim.api.nvim_buf_get_lines(other, 0, -1, false)[1] == ""
  )
  lines = link({ 1 }, nil)
  check(
    "link: no window behind the list",
    noted("no link inserted") and closes == 0 and lines[1] == ""
  )
  check(
    "link: a path on another computer is built from its text",
    vim.deep_equal(
      link_insert.build(
        { { foreign = [[\\nowhere-host\share\a b.lua]] } },
        vim.api.nvim_get_current_buf()
      ),
      { "[a b.lua](<//nowhere-host/share/a b.lua>)" }
    ) and #looked == 0
  )
else
  print("  n/a  this lib.nvim cannot insert links")
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
