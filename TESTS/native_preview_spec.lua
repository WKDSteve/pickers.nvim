-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- the preview of the native engine (`pickers.native.preview`): one buffer that is refilled, a
-- file read off the main loop with limits, the first preview at once and the next ones after a pause, the modes
-- of `pickers.preview_modes`, and a picture handed to images.nvim.
--
-- Run:
--   nvim -l TESTS/native_preview_spec.lua
--
-- Headless, with real windows and real files in a temp folder. images.nvim is a stand-in.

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
vim.cmd("set columns=120 lines=30")

local DEBOUNCE = 60
require("pickers.config").apply({
  engine = "native",
  native = { preview = { max_bytes = 4000, max_line_len = 50, debounce_ms = DEBOUNCE } },
})
local native = require("pickers.engines.native")
local View = require("pickers.native.view")
local Preview = require("pickers.native.preview")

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
local function shown(view)
  return api.nvim_buf_get_lines(api.nvim_win_get_buf(view.windows().preview), 0, -1, false)
end

---Wait until the preview of `view` shows `first` as its first line.
---@param view Pickers.Native.View
---@param first string
---@return boolean
local function wait_for(view, first)
  return vim.wait(3000, function()
    return shown(view)[1] == first
  end, 5)
end

---@param view Pickers.Native.View
---@return string
local function title_of(view)
  local title = api.nvim_win_get_config(view.windows().preview).title
  if type(title) == "string" then return vim.trim(title) end
  local out = {}
  for _, chunk in ipairs(title or {}) do
    out[#out + 1] = chunk[1]
  end
  return vim.trim(table.concat(out))
end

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

-- ── files to look at ────────────────────────────────────────────────────────
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local function file(name, lines, eol)
  local path = dir .. "/" .. name
  local fd = assert(io.open(path, "wb"))
  fd:write(table.concat(lines, eol or "\n") .. (eol or "\n"))
  fd:close()
  return path
end
local numbered = {}
for i = 1, 60 do
  numbered[i] = "line " .. i
end
local first_file = file("first.lua", numbered)
local second_file = file("second.txt", { "second one", "second two" }, "\r\n")
local long_lines = {}
for i = 1, 400 do
  long_lines[i] = ("%03d "):format(i) .. ("x"):rep(96)
end
local big_file = file("big.txt", long_lines)
local binary_file = file("blob.bin", { "ab" .. string.char(0) .. "cd" })
local picture_file = file("picture.png", { "not really a picture" })
local missing_file = dir .. "/gone.txt"

-- ── the text of a file as lines ─────────────────────────────────────────────
print("native preview: lines of a file")
do
  same("line ends of both kinds", Preview.to_lines("a\r\nb\nc\n", 100, true), { "a", "b", "c" })
  same("a last line without an end", Preview.to_lines("a\nb", 100, true), { "a", "b" })
  same("a head that stops in a line drops that half", Preview.to_lines("a\nb\nhal", 100, false), {
    "a",
    "b",
  })
  same("a long line is cut", Preview.to_lines("abcdefgh\nij", 3, true), { "abc", "ij" })
  same("between characters, not inside one", Preview.to_lines("aäö", 2, true), { "a" })
  same("an empty file", Preview.to_lines("", 100, true), { "" })
end

-- ── a list of files ─────────────────────────────────────────────────────────
print("native preview: the file of the row under the cursor")
do
  local buffers_before = #api.nvim_list_bufs()
  native.pick_item({
    items = {
      { text = "first", file = first_file, line = 40 },
      { text = "second", file = second_file },
      { text = "big", file = big_file },
      { text = "blob", file = binary_file },
      { text = "gone", file = missing_file },
      { text = "no file at all" },
    },
    prompt = "Files",
    on_select = function() end,
  })
  local view = View.current()
  local wins = view.windows()
  check(
    "the list has a preview window",
    wins.preview ~= nil and api.nvim_win_is_valid(wins.preview)
  )
  local buf = api.nvim_win_get_buf(wins.preview)
  check("with its own filetype", vim.bo[buf].filetype == "pickers_preview")
  check(
    "beside the list",
    api.nvim_win_get_position(wins.preview)[2] > api.nvim_win_get_position(wins.list)[2]
      and api.nvim_win_get_position(wins.preview)[1] == api.nvim_win_get_position(wins.list)[1]
  )
  check(
    "the cursor in the preview counts as the list",
    (function()
      local at = api.nvim_get_current_win()
      api.nvim_set_current_win(wins.preview)
      local found = View.current() == view
      api.nvim_set_current_win(at)
      return found
    end)()
  )

  -- the first preview: at once (no pause), read off the main loop
  check("the first preview does not wait for the pause", wait_for(view, "line 1"))
  same("the whole file is there", #shown(view), 60)
  check("its line is in view", api.nvim_win_get_cursor(wins.preview)[1] == 40)
  local ns = api.nvim_get_namespaces().pickers_native_preview
  local marks = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
  check("and marked", #marks == 1 and marks[1][2] == 39, vim.inspect(marks))
  same("the title names the file", title_of(view), "first.lua")
  check(
    "highlighted by its kind, without the filetype itself",
    vim.bo[buf].filetype == "pickers_preview"
  )
  check("the file is not loaded as a buffer", vim.fn.bufnr(first_file) == -1)

  -- the next one: after the pause, and only the row the cursor stops on
  press(view, "<Down>")
  press(view, "<Down>")
  press(view, "<Up>")
  check("a preview that is not the first waits", shown(view)[1] == "line 1")
  check("the second file follows after the pause", wait_for(view, "second one"))
  same("carriage returns are gone", shown(view), { "second one", "second two" })
  same("the title follows", title_of(view), "second.txt")
  check("it is the same buffer", api.nvim_win_get_buf(wins.preview) == buf)

  -- limits: the head of the file, the head of a line
  press(view, "<Down>")
  check("a big file shows", wait_for(view, ("001 " .. ("x"):rep(96)):sub(1, 50)))
  local lines = shown(view)
  local longest, bytes = 0, 0
  for _, line in ipairs(lines) do
    longest = math.max(longest, #line)
    bytes = bytes + #line
  end
  check("no line beyond the limit", longest == 50, longest)
  check("only the head of the file was read", #lines == 39, #lines)
  check(
    "and that is said",
    (function()
      local virt = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
      for _, mark in ipairs(virt) do
        if mark[4].virt_lines then
          return mark[4].virt_lines[1][1][1]:find("first 3 KB", 1, true)
        end
      end
      return false
    end)()
  )

  -- the preview scrolls with the keys of the plugin
  press(view, "<PageDown>")
  local top = vim.fn.line("w0", wins.preview)
  check(
    "<PageDown> scrolls the preview, not the list",
    top > 1 and view.current().text == "big",
    top
  )
  press(view, "<PageUp>")
  check("<PageUp> scrolls back", vim.fn.line("w0", wins.preview) < top)

  press(view, "<Down>")
  check("a binary file is not shown as text", wait_for(view, "") and vim.wait(2000, function()
    return (shown(view)[2] or ""):find("binary file", 1, true) ~= nil
  end, 5))
  press(view, "<Down>")
  check(
    "a file that is gone says so",
    vim.wait(2000, function()
      return (shown(view)[2] or ""):find("no preview", 1, true) ~= nil
    end, 5)
  )
  press(view, "<Down>")
  check(
    "a row without a file has an empty preview",
    vim.wait(2000, function()
      return vim.deep_equal(shown(view), { "" })
    end, 5)
  )

  check("no buffer was added for any of them", #api.nvim_list_bufs() - buffers_before <= 3)
  view.close()
  settle()
  check("the preview window goes with the list", not api.nvim_win_is_valid(wins.preview))
  vim.cmd("stopinsert")
end

-- ── a read that comes back late ─────────────────────────────────────────────
print("native preview: a read that is overtaken")
do
  native.pick_item({
    items = {
      { text = "big", file = big_file },
      { text = "lines", previews = { normal = { lines = { "typed" } } } },
    },
    prompt = "Race",
    on_select = function() end,
  })
  local view = View.current()
  -- the read of the first row is on its way; the second row is shown before it comes back
  press(view, "<Down>")
  view.refresh_preview()
  same("the row asked for last is shown", shown(view), { "typed" })
  vim.wait(300)
  same("and the late read does not replace it", shown(view), { "typed" })
  check(
    "the preview window keeps its buffer (winfixbuf)",
    api.nvim_get_option_value("winfixbuf", { win = view.windows().preview }) == true
  )

  -- the read of the first row is on its way again, and the list is closed before it comes back
  press(view, "<Up>")
  view.refresh_preview()
  local preview_buf = api.nvim_win_get_buf(view.windows().preview)
  local editor_lines = api.nvim_buf_get_lines(0, 0, -1, false)
  local wins_open = #api.nvim_list_wins()
  local errors_before = vim.v.errmsg
  view.close()
  local wins_closed = #api.nvim_list_wins()
  vim.wait(300)
  settle()
  check("the list closed with a read on its way", view.is_closed() and wins_closed < wins_open)
  check("the read that comes back then opens no window", #api.nvim_list_wins() == wins_closed)
  check("raises nothing", vim.v.errmsg == errors_before, vim.v.errmsg)
  check(
    "and writes into no buffer",
    not api.nvim_buf_is_valid(preview_buf)
      and vim.deep_equal(api.nvim_buf_get_lines(0, 0, -1, false), editor_lines)
  )
  vim.cmd("stopinsert")
end

-- ── what is not a file ──────────────────────────────────────────────────────
print("native preview: a named pipe is not opened")
do
  local pipe = dir .. "/pipe"
  local made = vim.fn.has("win32") == 0 and vim.fn.executable("mkfifo") == 1
  if made then
    vim.fn.system({ "mkfifo", pipe })
    made = vim.v.shell_error == 0 and (vim.uv.fs_stat(pipe) or {}).type == "fifo"
  end
  if not made then
    print("n/a  no named pipe on this system (mkfifo)")
  else
    -- more rows than libuv has workers: an open that waits for a writer would hold every one of them
    local items = {}
    for i = 1, 6 do
      items[i] = { text = "pipe " .. i, file = pipe }
    end
    items[#items + 1] = { text = "file", file = second_file }
    native.pick_item({ items = items, prompt = "Pipes", on_select = function() end })
    local view = View.current()
    check(
      "a named pipe says what it is",
      vim.wait(2000, function()
        return (shown(view)[2] or ""):find("a fifo", 1, true) ~= nil
      end, 5),
      vim.inspect(shown(view))
    )
    for _ = 1, 5 do
      press(view, "<Down>")
      view.refresh_preview()
    end
    press(view, "<Down>")
    check("and a file after six of them is still read", wait_for(view, "second one"))
    view.close()
    settle()
    vim.cmd("stopinsert")
  end
end

-- ── the wait starts again ───────────────────────────────────────────────────
print("native preview: the wait starts again with every row")
do
  local buf = api.nvim_create_buf(false, true)
  local win = api.nvim_open_win(buf, false, {
    relative = "editor",
    row = 1,
    col = 1,
    width = 30,
    height = 5,
    border = "single",
    title = " none ",
  })
  local pause = 300
  local pv = Preview.new(win, { debounce_ms = pause })
  local function first()
    return api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  end
  local function title()
    local t = api.nvim_win_get_config(win).title
    return vim.trim(type(t) == "table" and t[1][1] or tostring(t))
  end
  pv.show({ lines = { "a" } }, "a.txt")
  same("the first is shown", first(), "a")
  pv.show({ lines = { "b" } }, "b.txt")
  vim.wait(pause * 0.6)
  local since_c = vim.uv.hrtime()
  pv.show({ lines = { "c" } }, "c.txt")
  vim.wait(pause * 0.6)
  local at_once = first()
  -- the pause since "b" is over, the one since "c" is not: unless this machine was so busy that the wait
  -- itself took longer than the pause
  if (vim.uv.hrtime() - since_c) / 1e6 < pause * 0.9 then
    same("a row that follows starts the wait again", at_once, "a")
  else
    print("n/a  the machine was too busy to tell a restarted wait from one that ran out")
  end
  check(
    "the last row is shown once nothing follows",
    vim.wait(2000, function()
      return first() == "c"
    end, 5)
  )
  same("with its title", title(), "c.txt")

  pv.show(nil, nil, true)
  same("an empty list shows nothing", first(), "")
  same("and not the title of the last file", title(), "Preview")
  pv.close()
  api.nvim_win_close(win, true)
end

-- ── the pause ───────────────────────────────────────────────────────────────
print("native preview: the first at once, the next after a pause")
do
  local asked = {}
  native.pick_item({
    items = { "one", "two", "three" },
    prompt = "Pause",
    preview = function(item)
      asked[#asked + 1] = item
      return { lines = { "about " .. item } }
    end,
    on_select = function() end,
  })
  local view = View.current()
  same("the first preview is there when the list opens", shown(view), { "about one" })
  press(view, "<Down>")
  same("the next one is not, yet", shown(view), { "about one" })
  press(view, "<Down>")
  check(
    "it comes after the pause, for the row the cursor stopped on",
    vim.wait(2000, function()
      return shown(view)[1] == "about three"
    end, 5)
  )
  local saw_two = false
  vim.wait(DEBOUNCE * 2, function()
    saw_two = saw_two or shown(view)[1] == "about two"
    return false
  end, 5)
  check("the row that was only passed is never shown", not saw_two)
  view.close()
  settle()
  vim.cmd("stopinsert")
end

-- ── modes ───────────────────────────────────────────────────────────────────
print("native preview: modes")
do
  local items = {
    {
      text = "alpha",
      previews = {
        normal = { lines = { "alpha as text" } },
        table = { lines = { "| a |", "| b |" }, ft = "markdown", line = 2 },
      },
    },
    { text = "beta", file = second_file },
    "plain",
  }
  native.pick_item({ items = items, prompt = "Modes", on_select = function() end })
  local view = View.current()
  check("the first mode is shown", wait_for(view, "alpha as text"))
  same("the title lists the modes", title_of(view), "[normal] table")
  press(view, "<M-c>")
  same("<M-c> switches the mode at once", shown(view), { "| a |", "| b |" })
  same("and the title", title_of(view), "normal [table]")
  check("the line of the mode is in view", api.nvim_win_get_cursor(view.windows().preview)[1] == 2)
  check("the list stays open", not view.is_closed())
  press(view, "<Down>")
  check(
    "an item without that mode has an empty preview",
    vim.wait(2000, function()
      return vim.deep_equal(shown(view), { "" })
    end, 5)
  )
  press(view, "<M-c>")
  check("its file stands in for the normal mode", wait_for(view, "second one"))
  view.close()
  settle()

  -- the order of the modes and another key
  native.pick_item({
    items = items,
    prompt = "Modes",
    preview_modes = { "table", "normal" },
    preview_toggle_key = "<M-p>",
    on_select = function() end,
  })
  view = View.current()
  check("preview_modes fixes the order", wait_for(view, "| a |"))
  press(view, "<M-p>")
  same("preview_toggle_key is the key", shown(view), { "alpha as text" })
  view.close()
  settle()

  -- a preview worked out per item
  native.pick_item({
    items = { "one", "two" },
    prompt = "Callback",
    preview = function(item)
      if item == "two" then error("broken") end
      return { lines = { "about " .. item, "with\na break" } }
    end,
    on_select = function() end,
  })
  view = View.current()
  check("a preview function is asked per item", wait_for(view, "about one"))
  same("a line break in a line makes two lines", shown(view), { "about one", "with", "a break" })
  same("its title", title_of(view), "Preview")
  press(view, "<Down>")
  check("one that raises says so and the list lives", vim.wait(2000, function()
    return (shown(view)[1] or ""):find("preview failed", 1, true) ~= nil
  end, 5) and not view.is_closed())
  view.close()
  settle()

  -- nothing to preview: no window for it
  native.pick_item({ items = { "a", "b" }, prompt = "None", on_select = function() end })
  view = View.current()
  check("a list without previews has no preview window", view.windows().preview == nil)
  view.close()
  settle()
  vim.cmd("stopinsert")
end

-- ── the list of lib.nvim.pick ───────────────────────────────────────────────
print("native preview: the list of lib.nvim.pick")
do
  local provider = require("pickers.pick_provider").provider
  local handle = provider.list({
    items = { { id = 1 }, { id = 2 }, { id = 3 } },
    text = function(item)
      return "row " .. item.id
    end,
    preview = function(item, surface)
      if item.id == 1 then return { lines = { "described " .. item.id } } end
      if item.id == 2 then return { file = second_file } end
      surface:set_lines({ "drawn " .. item.id })
    end,
  })
  local view = View.current()
  check("a description is drawn", wait_for(view, "described 1"))
  press(view, "<Down>")
  check("a file is read", wait_for(view, "second one"))
  press(view, "<Down>")
  check("lines the callback set itself are shown", wait_for(view, "drawn 3"))
  -- other items in the same rows: the preview is theirs
  handle.set_items({ { id = 7 }, { id = 8 }, { id = 9 } })
  check("new items in the same place are previewed anew", wait_for(view, "drawn 9"))
  handle.close()
  settle()
  vim.cmd("stopinsert")
end

-- ── a preview that draws into the window itself ─────────────────────────────
print("native preview: surface.winid and surface.bufnr")
do
  local provider = require("pickers.pick_provider").provider
  local seen
  local handle = provider.list({
    items = { { id = 1 }, { id = 2 } },
    text = function(item)
      return "row " .. item.id
    end,
    preview = function(item, surface)
      seen = { winid = surface.winid, bufnr = surface.bufnr }
      if surface.bufnr then
        vim.api.nvim_buf_set_lines(surface.bufnr, 0, -1, false, { "painted " .. item.id })
      end
    end,
  })
  local view = View.current()
  check("what the callback painted stays", wait_for(view, "painted 1"))
  check(
    "it gets the window and the buffer of the preview",
    seen ~= nil
      and seen.winid == view.windows().preview
      and seen.bufnr == vim.api.nvim_win_get_buf(seen.winid)
  )
  press(view, "<Down>")
  check("and again for the next row", wait_for(view, "painted 2"))
  handle.close()
  settle()
  vim.cmd("stopinsert")
end

-- ── a picture ───────────────────────────────────────────────────────────────
print("native preview: a picture goes to images.nvim")
do
  local drawn, cleared, fail = {}, 0, nil
  local prev = package.loaded["pickers.integrations.images"]
  package.loaded["pickers.integrations.images"] = {
    available = function()
      return true
    end,
    is_previewable = function(path)
      return path:match("%.png$") ~= nil
    end,
    is_pdf = function()
      return false
    end,
    preview = function(win, path, opts)
      drawn[#drawn + 1] = { win = win, path = path }
      fail = function()
        opts.on_done(false, "cannot draw")
      end
      return true
    end,
    clear = function()
      cleared = cleared + 1
    end,
  }
  native.pick_item({
    items = { { text = "pic", file = picture_file }, { text = "text", file = second_file } },
    prompt = "Pictures",
    on_select = function() end,
  })
  local view = View.current()
  check(
    "the picture is drawn into the preview window",
    #drawn == 1 and drawn[1].win == view.windows().preview and drawn[1].path == picture_file
  )
  same("the buffer under it is empty", shown(view), { "" })
  press(view, "<Down>")
  check("the next row is text again", wait_for(view, "second one"))
  check("and the picture was taken away first", cleared >= 1, cleared)
  press(view, "<Up>")
  vim.wait(DEBOUNCE * 4, function()
    return #drawn == 2
  end, 5)
  check("back on the picture it is drawn again", #drawn == 2)
  fail()
  check("a picture that cannot be drawn is read as a file", wait_for(view, "not really a picture"))
  view.close()
  settle()
  package.loaded["pickers.integrations.images"] = prev
  vim.cmd("stopinsert")
end

vim.fn.delete(dir, "rf")

-- ── Summary ─────────────────────────────────────────────────────────────────
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
