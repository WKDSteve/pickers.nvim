-- TESTS/sheets/_helpers.lua -- what the pickers.nvim test sheets need in their child editor. Not a sheet
-- (`testing.sheet` only reads *.sheet.lua); a sheet's `requires` and its first step run it with `dofile`, the
-- child's cwd is the project root. The directory is in the spec's @cache-inputs, so a change here re-runs the
-- sheets.
--
-- The sheets open `pickers.items` on the REAL picker libraries (telescope, fzf-lua, snacks), with a UI attached:
-- what the specs can only pin on stand-ins (fzf-lua draws no list without a UI) is typed and read here.

-- luacheck: globals vim

local M = {}

---The named picker libraries on the runtimepath; false when one is not to be found. For `requires`.
---TESTS/minimal_init.lua looked them up ($<NAME>_DIR, .deps/<name>, ../<name>, the lazy.nvim directory of the
---real editor) and left what it found in `vim.g.pickers_sheets_deps`.
---@param ... string
---@return boolean
function M.add_deps(...)
  local found = vim.g.pickers_sheets_deps or {}
  for _, name in ipairs({ ... }) do
    if type(found[name]) ~= "string" then return false end
  end
  for _, name in ipairs({ ... }) do
    vim.opt.rtp:append(found[name])
  end
  return true
end

---Whether this lib.nvim brings a list with `location` back and asks about its files (`places.reach`, the later of
---the two). For `requires` of the sheets pickers.location-again-<engine>: asked of the library, not of a version.
---@return boolean
function M.lib_reaches()
  local ok, place = pcall(require, "lib.nvim.pick.engines.place")
  return ok and place.none().reach ~= nil
end

vim.o.swapfile = false
vim.opt.shortmess:append("I")

-- Every notification is kept instead of shown: a long one would become a hit-enter prompt.
_G.notes = {}
vim.notify = function(msg)
  _G.notes[#_G.notes + 1] = tostring(msg)
end

---Whether a notification so far is exactly `text`.
---@param text string
---@return boolean
function _G.noted(text)
  return vim.tbl_contains(_G.notes, text)
end

---`got == want`, or an error that says what came instead (the failure line of the sheet shows it).
---@param got any
---@param want any
---@return boolean
function _G.eq(got, want)
  if not vim.deep_equal(got, want) then
    error(("got %s, wanted %s"):format(vim.inspect(got), vim.inspect(want)), 0)
  end
  return true
end

local due ---@type number|nil

---For a `wait` step: true once `ms` have gone by since the step began. For what must not happen, or has to hold after
---a moment; a `steady` step is over at once when the screen was at rest before it.
---@param ms integer
---@return boolean
function _G.later(ms)
  local now = vim.uv.hrtime() / 1e6
  due = due or now + ms
  if now < due then return false end
  due = nil
  return true
end

---Whether the fzf of the current window has drawn its counter (`2/2`, `0/0`). The window and terminal mode are there
---long before the program is, and a key sent in between is lost (Windows, seen with all processors in use).
---@return boolean
function _G.fzf_ready()
  if vim.bo.filetype ~= "fzf" or vim.fn.mode() ~= "t" then return false end
  vim.cmd("redraw")
  for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find("%f[%d]%d+/%d+") then return true end
  end
  return false
end

---The screen as text, one row per line: a picker is floats, a terminal (fzf) or both, and only the screen is
---the same question on all three.
---@return string
function _G.screen_text()
  vim.cmd("redraw")
  local rows = {}
  for row = 1, vim.o.lines do
    local cells = {}
    for col = 1, vim.o.columns do
      cells[#cells + 1] = vim.fn.screenstring(row, col)
    end
    rows[#rows + 1] = table.concat(cells)
  end
  return table.concat(rows, "\n")
end

---Whether the screen shows `text` (plain, within one row).
---@param text string
---@return boolean
function _G.on_screen(text)
  return _G.screen_text():find(text, 1, true) ~= nil
end

---Where `text` first appears on the screen, as the 0-based row and column `nvim_input_mouse` takes
---(grid 0: the whole screen). A cell may hold a multi-byte character (an icon), so the column counts
---cells, not bytes. With `win`, only the text area of that window is searched (a file name can
---also stand in the title of another window). nil when it is not there.
---@param text string
---@param win? integer
---@return integer|nil row, integer|nil col
function _G.screen_pos(text, win)
  vim.cmd("redraw")
  local top, left, bottom, right = 1, 1, vim.o.lines, vim.o.columns
  if win then
    local pos = vim.fn.win_screenpos(win) -- 1-based row, col of the text area
    top, left = pos[1], pos[2]
    bottom = top + vim.api.nvim_win_get_height(win) - 1
    right = left + vim.api.nvim_win_get_width(win) - 1
  end
  for row = top, bottom do
    local cells = {}
    for col = left, right do
      cells[#cells + 1] = vim.fn.screenstring(row, col)
    end
    local at = table.concat(cells):find(text, 1, true)
    if at then
      local bytes = 0
      for i, cell in ipairs(cells) do
        -- the right half of a double-width character is an empty cell: never the start of `text`
        if cell ~= "" and bytes + 1 >= at then return row - 1, left + i - 2 end
        bytes = bytes + #cell
      end
    end
  end
  return nil
end

---Click with the mouse on the first place the screen shows `text`: `button` "left" or "right",
---`count` 2 for a double click (two presses on one cell within 'mousetime'). Raises when the
---text is not on the screen, so the step that clicks names what was missing.
---@param button "left"|"right"
---@param text string
---@param count? integer
---@param win? integer  search only this window (see `screen_pos`)
function _G.click(button, text, count, win)
  local row, col = _G.screen_pos(text, win)
  if not row then error(("not on the screen: %q"):format(text), 0) end
  for _ = 1, count or 1 do
    vim.api.nvim_input_mouse(button, "press", "", 0, row, col)
    vim.api.nvim_input_mouse(button, "release", "", 0, row, col)
  end
end

---A project for the mouse sheet: `beta.txt` and `src/alpha.lua` as the cwd. Sets `_G.proj`.
function _G.mouse_project()
  _G.proj = vim.fs.normalize(vim.fn.tempname())
  vim.fn.mkdir(_G.proj .. "/src", "p")
  vim.fn.writefile({ "local alpha = 1", "return alpha" }, _G.proj .. "/src/alpha.lua")
  vim.fn.writefile({ "beta line one", "beta line two", "beta line three" }, _G.proj .. "/beta.txt")
  vim.cmd.cd(_G.proj)
end

-- what points git at another repository or configuration: a run from a git hook has `$GIT_DIR`, and a fixture's
-- commit would go to the real repository
local GIT_POINTERS = {
  GIT_DIR = true,
  GIT_WORK_TREE = true,
  GIT_INDEX_FILE = true,
  GIT_COMMON_DIR = true,
  GIT_OBJECT_DIRECTORY = true,
  GIT_NAMESPACE = true,
  GIT_CONFIG = true,
  GIT_CONFIG_COUNT = true,
  GIT_CONFIG_PARAMETERS = true,
}

---git in `_G.proj` without the global and system configuration of the machine (signing key, global hooks) and without
---git's pointers: an empty GIT_CONFIG_GLOBAL, the identity is passed with `-c`. A failure raises.
---@param ... string
---@return string stdout
function _G.fixture_git(...)
  local empty = vim.fs.normalize(vim.fn.tempname())
  vim.fn.writefile({}, empty)
  local env = {}
  for name, value in pairs(vim.fn.environ()) do
    if not GIT_POINTERS[name:upper()] then env[name] = value end
  end
  env.GIT_CONFIG_GLOBAL, env.GIT_CONFIG_NOSYSTEM = empty, "1"
  local args =
    { "git", "-c", "user.name=Sheet Author", "-c", "user.email=sheet@example.invalid", ... }
  local r = vim.system(args, { cwd = _G.proj, text = true, env = env, clear_env = true }):wait()
  if r.code ~= 0 then error(("%s: %s"):format(table.concat(args, " "), r.stderr or ""), 0) end
  return vim.trim(r.stdout or "")
end

---The mouse project as a git repository with one commit of a known author ("Sheet Author", subject "add the
---files"), plus `gamma.txt`, which is not checked in. Sets `_G.proj` and `_G.sha` (the full sha of the commit).
---git runs through `_G.fixture_git`: nothing of the developer's or the runner's git setup reaches the repository.
function _G.blame_project()
  _G.mouse_project()
  local git = _G.fixture_git
  git("init", "-q")
  git("add", "beta.txt", "src/alpha.lua")
  git("commit", "-q", "-m", "add the files")
  _G.sha = git("rev-parse", "HEAD")
  vim.fn.writefile({ "gamma line one", "gamma line two" }, _G.proj .. "/gamma.txt")
end

---The notification so far that contains `text` (plain), or nil.
---@param text string
---@return string|nil
function _G.note_with(text)
  for _, n in ipairs(_G.notes) do
    if n:find(text, 1, true) then return n end
  end
  return nil
end

---The line under the cursor of the filetree window, or nil when no tree is shown.
---@return string|nil
function _G.tree_cursor_line()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == "filetree" then
      local row = vim.api.nvim_win_get_cursor(win)[1]
      return vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
    end
  end
  return nil
end

---A project of three files as the cwd, for the smart/filegrep sheets: `needlek2_file.lua` (found by its name),
---`plain.md` holding `quokka2` (found by its content) and `haystack.txt` (found by neither). Sets `_G.proj`.
function _G.smart_project()
  _G.proj = vim.fs.normalize(vim.fn.tempname())
  local files = {
    ["src/needlek2_file.lua"] = { "local x = 1" },
    ["notes/plain.md"] = { "the quokka2 lives here" },
    ["other/haystack.txt"] = { "nothing" },
  }
  for rel, lines in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(_G.proj .. "/" .. rel), "p")
    vim.fn.writefile(lines, _G.proj .. "/" .. rel)
  end
  vim.cmd.cd(_G.proj)
end

---The rows of the list every sheet opens.
local ROWS = { { text = "alpha one" }, { text = "beta two" }, { text = "alpha three" } }

---@param sel table[]
---@return string
local function names(sel)
  return table.concat(
    vim.tbl_map(function(row)
      return row.text
    end, sel),
    ", "
  )
end

---Open `pickers.items` on the engine `name` ("telescope", "fzf", "snacks", "native"): three rows, marks on, a preview
---worked out per row, the key <M-s> that says which rows it got and what was typed and opens the list again,
---and <CR> that says which rows it got. `_G.opened` counts how often the list was opened.
---@param name string
---`lib.nvim.pick` with pickers.nvim as its provider on the engine `name`.
---@param name string
function _G.provider_setup(name)
  if name == "snacks" then require("snacks").setup({ picker = { enabled = true } }) end
  require("pickers.config").apply({ engine = name, deps_popup = false })
  assert(require("pickers.pick_provider").register(), "lib.nvim.pick is not there")
end

---The engines whose list is open, by the names of `lib.nvim.pick`, "" without one.
---@return string
function _G.open_engines()
  local engine_of = {
    TelescopePrompt = "telescope",
    fzf = "fzf-lua",
    snacks_picker_input = "snacks",
    pickers_input = "native",
    ["lib-kit-picker-results"] = "kit",
  }
  local got = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local name = engine_of[vim.bo[vim.api.nvim_win_get_buf(win)].filetype]
    if name then got[#got + 1] = name end
  end
  return table.concat(got, " ")
end

---A list of three rows that names its engine; `_G.ends` is every report, `_G.opened` and `_G.why` what came back.
---@param engine string|string[]
function _G.named_list(engine)
  _G.ends = {}
  local handle, why = require("lib.nvim.pick").list({
    engine = engine,
    title = "Named",
    items = { "alpha row", "beta row", "gamma row" },
    key = tostring,
    cursor_key = "beta row",
    on_select = function(item)
      table.insert(_G.ends, item)
    end,
    on_cancel = function()
      table.insert(_G.ends, "cancel")
    end,
  })
  _G.handle, _G.opened, _G.why = handle, handle ~= nil, why
end

---`select` with two equal rows and a third.
---@param engine string|string[]
function _G.named_select(engine)
  _G.ends = {}
  _G.opened, _G.why = require("lib.nvim.pick").select(
    { "same row", "same row", "other row" },
    { engine = engine, prompt = "Which", initial_index = 2 },
    function(item, idx)
      table.insert(_G.ends, tostring(item) .. " " .. tostring(idx))
    end
  )
end

---The adapter of `name` (its module below `pickers.engines`) opens its list and then raises.
---@param name string
function _G.break_engine(name)
  local mod = require("pickers.engines." .. name)
  for _, fn in ipairs({ "pick_item", "list" }) do
    local real = mod[fn]
    if real then
      mod[fn] = function(opts)
        real(opts)
        error("broken engine", 0)
      end
    end
  end
end

---A list whose rows show one text and are matched against another (`format` and `text`). `_G.chosen` is what
---`on_select` got: the shown texts of the rows, in their order.
---@param cursor_key? string  the row the cursor opens on, by its shown text
function _G.two_texts(cursor_key)
  _G.chosen = nil
  local rows = {
    { shown = "ring", words = "rundes gruen" },
    { shown = "gruen shown only", words = "other" },
    { shown = "square", words = "eckiges gruen" },
    { shown = "alpha beta", words = "alpha beta gamma" },
  }
  require("lib.nvim.pick").list({
    title = "Two texts",
    items = rows,
    cursor_key = cursor_key,
    key = function(row)
      return row.shown
    end,
    format = function(row)
      return { { row.shown } }
    end,
    text = function(row)
      return row.words
    end,
    on_select = function(_, sel)
      local got = {}
      for i, row in ipairs(sel.items) do
        -- the very table that was handed over, not a copy of it
        got[i] = vim.tbl_contains(rows, function(own)
          return own == row
        end, { predicate = true }) and row.shown or "a copy"
      end
      _G.chosen = table.concat(got, ", ")
    end,
  })
end

---What the list marks as matched, joined, from the extmarks of all windows ("" when nothing is). Telescope may draw
---a row twice and mark it twice: a place counts once.
---@return string
function _G.match_marks()
  local groups = { TelescopeMatching = true, SnacksPickerMatch = true, PickersNativeMatch = true }
  local out = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf, seen = vim.api.nvim_win_get_buf(win), {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      local row, col, d = mark[2], mark[3], mark[4]
      local place = ("%d:%d:%s"):format(row, col, d.end_col)
      if groups[d.hl_group] and d.end_col and not seen[place] then
        seen[place] = true
        local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
        out[#out + 1] = line:sub(col + 1, d.end_col)
      end
    end
  end
  return table.concat(out)
end

function _G.open_list(name)
  if name == "snacks" then require("snacks").setup({ picker = { enabled = true } }) end
  _G.opened = 0
  local engine = require("pickers.engines." .. name)
  local items = require("pickers.items")
  items.open({
    engine_mod = engine,
    items = function()
      _G.opened = _G.opened + 1
      return ROWS
    end,
    title = "Sheet> ",
    marks = true,
    preview = function(item)
      return { lines = { "preview of " .. item.text } }
    end,
    actions = {
      show = {
        key = "<M-s>",
        desc = "show",
        fn = function(sel, ctx)
          vim.notify("key: " .. names(sel) .. " | query: " .. ctx.query)
          ctx.reopen()
        end,
      },
    },
    on_select = function(_, sel)
      vim.notify("enter: " .. names(sel))
    end,
  })
end

return M
