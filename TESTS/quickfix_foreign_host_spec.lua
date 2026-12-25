-- luacheck: ignore 122
-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil, duplicate-set-field
-- pickers.nvim -- the quickfix preview and entries on another computer. Windows only, and played on every system: what
-- would look at a disk is replaced, writes down the path and answers from the case. No network. No list is made from
-- the names either: Neovim looks at a file itself when it makes the buffer of an entry.
--
-- Run:
--   nvim -l TESTS/quickfix_foreign_host_spec.lua

-- ── Self-bootstrapping runtimepath ──────────────────────────────────────────
local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(this, ":p:h:h")
vim.opt.runtimepath:append(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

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

local HOST = "lib.nvim.fs.foreign_host"
local FILE = { "local one = 1", "local two = 2", "local three = 3" }
local real = {
  has = vim.fn.has,
  getqflist = vim.fn.getqflist,
  getloclist = vim.fn.getloclist,
  filereadable = vim.fn.filereadable,
  fnamemodify = vim.fn.fnamemodify,
  open = io.open,
  cwd = vim.uv.cwd,
  buf_name = vim.api.nvim_buf_get_name,
}
local looks = {}

---@class QfForeignCase
---@field name string           the file name of the entry
---@field windows? boolean      default: true
---@field cwd? string
---@field origin? string        the name of the buffer the user came from
---@field loclist? boolean
---@field before? string        the entry shown before, in the same float
---@field by_buffer? boolean     the entry has a buffer that is not loaded, as every entry of a real list

require("pickers.config").apply({ quickfix = { preview = { height = 6, delay_ms = 0 } } })
local origin_win = vim.api.nvim_get_current_win()
local origin = vim.api.nvim_get_current_buf()
local entry = vim.fn.bufadd("quickfix_foreign_host_entry")

---Open a list with one entry in a played system, and read the float.
---@param quickfix table
---@param case QfForeignCase
---@return string[] lines
---@return string[] looked  every path something looked at
---@return string title
---@return boolean coloured  the float has the highlighter of a file
local function preview(quickfix, case)
  vim.api.nvim_set_current_win(origin_win)
  if case.loclist then
    vim.fn.setloclist(0, { { bufnr = origin, lnum = 2, text = "x" } })
    vim.cmd("lopen")
  else
    vim.fn.setqflist({ { bufnr = origin, lnum = 2, text = "x" } })
    vim.cmd("copen")
  end
  local win = vim.api.nvim_get_current_win()
  if case.loclist then
    -- the location list belongs to its window, whichever one was the last
    vim.cmd("new")
    vim.api.nvim_set_current_win(win)
  end
  local items = { { filename = case.name, lnum = 2, text = "x" } }
  if case.by_buffer then items = { { bufnr = entry, lnum = 2, text = "x" } } end
  looks = {}
  local function look(path)
    looks[#looks + 1] = path
  end
  vim.fn.has = function(what)
    if what == "win32" then return case.windows == false and 0 or 1 end
    return real.has(what)
  end
  vim.fn.getqflist = function()
    return { items = items, title = "" }
  end
  vim.fn.getloclist = function(nr, what)
    if what.items then return { items = items, title = "" } end
    return real.getloclist(nr, what)
  end
  vim.fn.filereadable = function(path)
    look(path)
    return 1
  end
  vim.fn.fnamemodify = function(path, mods)
    look(path)
    return real.fnamemodify(path, mods)
  end
  io.open = function(path, mode)
    -- the parser of a file type has queries to read
    if path ~= case.name and path ~= case.before then return real.open(path, mode) end
    look(path)
    local row = 0
    return {
      read = function()
        row = row + 1
        return FILE[row]
      end,
      close = function() end,
    }
  end
  vim.uv.cwd = function()
    return case.cwd or "C:\\work"
  end
  vim.api.nvim_buf_get_name = function(buf)
    if buf == origin then return case.origin or "C:/work/a.lua" end
    if buf == entry then return case.name end
    return real.buf_name(buf)
  end
  local ok, err = pcall(function()
    if case.before then
      local own = items
      items = { { filename = case.before, lnum = 2, text = "x" } }
      quickfix.preview(win)
      items, looks = own, {}
    end
    quickfix.preview(win)
  end)
  vim.fn.has, vim.fn.getqflist, vim.fn.getloclist = real.has, real.getqflist, real.getloclist
  vim.fn.filereadable, vim.fn.fnamemodify = real.filereadable, real.fnamemodify
  io.open, vim.uv.cwd, vim.api.nvim_buf_get_name = real.open, real.cwd, real.buf_name
  if not ok then error(err, 0) end

  local float = quickfix.preview_win(vim.api.nvim_win_get_buf(win))
  local lines, title, coloured = {}, "", false
  if float then
    local buf = vim.api.nvim_win_get_buf(float)
    lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    coloured = vim.treesitter.highlighter.active[buf] ~= nil
    title = vim.api.nvim_win_get_config(float).title[1][1]
  end
  local looked = looks
  quickfix.toggle_preview()
  vim.api.nvim_set_current_win(origin_win)
  vim.cmd("silent! only")
  quickfix.toggle_preview()
  return lines, looked, title, coloured
end

---@param quickfix table
---@param label string
---@param case QfForeignCase
---@param host string  what the line has to name
local function left_alone(quickfix, label, case, host)
  local lines, looked, title, coloured = preview(quickfix, case)
  check(label .. ": nothing looks at it", #looked == 0, vim.inspect(looked))
  check(
    label .. ": one line names the computer",
    #lines == 1 and lines[1]:find("(" .. host .. ")", 1, true) ~= nil,
    vim.inspect(lines)
  )
  check(
    label .. ": the title has the path",
    title == " " .. vim.fn.strtrans(case.name) .. ":2 ",
    title
  )
  check(label .. ": no colours of a file", not coloured)
end

---@param quickfix table
---@param label string
---@param case QfForeignCase
local function shown(quickfix, label, case)
  local lines, looked = preview(quickfix, case)
  check(label .. ": the file is shown", vim.deep_equal(lines, FILE), vim.inspect(lines))
  check(label .. ": it was read", vim.tbl_contains(looked, case.name), vim.inspect(looked))
end

---@param quickfix table
---@param with string
local function cases(quickfix, with)
  local UNCLEAR = "its name is not clear"
  left_alone(quickfix, with .. "//server", { name = "//Other/share/a.lua" }, "other")
  left_alone(quickfix, with .. "a file shown before", {
    name = "//other/share/a.lua",
    before = "C:/work/b.lua",
  }, "other")
  left_alone(quickfix, with .. "entry with a buffer", {
    name = "//other/share/a.lua",
    by_buffer = true,
  }, "other")
  left_alone(quickfix, with .. "\\\\server", { name = "\\\\other\\share\\a.lua" }, "other")
  left_alone(quickfix, with .. "mixed", { name = "/\\other/share/a.lua" }, "other")
  left_alone(quickfix, with .. "climbing", { name = "//own/share/../../other/s/a.lua" }, UNCLEAR)
  left_alone(quickfix, with .. "location list", {
    name = "//other/share/a.lua",
    loclist = true,
  }, "other")
  left_alone(quickfix, with .. "unclear, cwd the same", {
    name = "//?/pipe/a.lua",
    cwd = "//?/pipe",
    origin = "//?/pipe/b.lua",
  }, UNCLEAR)
  left_alone(quickfix, with .. "cwd on a third computer", {
    name = "//other/share/a.lua",
    cwd = "\\\\third\\share",
  }, "other")

  shown(quickfix, with .. "drive", { name = "C:/work/b.lua" })
  shown(quickfix, with .. "relative", { name = "lua/b.lua" })
  shown(quickfix, with .. "long drive path", { name = "\\\\?\\C:\\work\\b.lua" })
  shown(quickfix, with .. "computer of the cwd", {
    name = "//own/share/b.lua",
    cwd = "\\\\OWN\\share",
  })
  shown(quickfix, with .. "computer of the buffer one came from", {
    name = "//own/share/b.lua",
    origin = "//own/x/a.lua",
  })
  shown(quickfix, with .. "computer of the window of a location list", {
    name = "//own/share/b.lua",
    origin = "//own/x/a.lua",
    loclist = true,
  })
  shown(quickfix, with .. "not Windows", { name = "//other/share/a.lua", windows = false })
end

local has_lib = pcall(require, HOST)
if has_lib then
  local quickfix = require("pickers.quickfix")
  cases(quickfix, "")
  left_alone(quickfix, "file URI", { name = "file://other/share/a.lua" }, "other")
end

-- a lib.nvim without fs.foreign_host: the rule of the module itself
package.loaded["pickers.quickfix"], package.loaded[HOST] = nil, nil
package.preload[HOST] = function()
  error("not there")
end
local alone = require("pickers.quickfix")
cases(alone, "older lib.nvim: ")
left_alone(
  alone,
  "older lib.nvim: file URI",
  { name = "file://other/share/a.lua" },
  "its name is not clear"
)
package.preload[HOST], package.loaded["pickers.quickfix"] = nil, nil

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
