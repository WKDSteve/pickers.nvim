---@module 'pickers.entry_actions.adapters.fzf'
---@brief fzf-lua entry-action registrations: create_file + open_background +
---cheatsheet + path_copy (copy_absolute/copy_dirname/copy_env_rooted/
---copy_project_root/copy_project_relative/copy_buffer_relative/markdown_link)
---+ system (open_system/reveal_in_manager) + tree_reveal (reveal_in_tree, alt-s).
---@description
--- fzf-lua action-table keys are fzf's own bind syntax ("ctrl-a", not
--- Neovim's "<C-a>"), so unlike the telescope/snacks adapters this one does
--- not read `keys.create_file`/`keys.open_background`/`keys.cheatsheet` —
--- there is no general, safe way to translate Neovim keymap syntax to fzf
--- bind syntax. Only `keys.enable` is honoured; the ctrl-a/ctrl-o/
--- f1 bindings themselves are fixed (matching the previous nvim-config
--- behavior exactly for the first two; f1 is new here).
---
--- The path_copy/system actions are fixed here too, for a second, more
--- fundamental reason than the others: fzf's own `--bind` syntax has no
--- concept of a multi-keystroke chord like vim's `[a` (it binds a single
--- logical key/event, not a pending-key state machine), so the chords have no
--- fzf equivalent at all. Fixed single physical keys are used instead -- the
--- same ones `pickers.keys`' direct (Ctrl/Alt) defaults resolve to on
--- telescope/snacks:
---
---   ctrl-y copy_absolute       alt-t copy_project_root    alt-l markdown_link
---   alt-y  copy_dirname        alt-e copy_project_relative alt-o open_system
---   alt-v  copy_env_rooted     alt-j copy_buffer_relative  alt-x reveal_in_manager
---
--- `ctrl-y` shadows fzf-lua's own git-picker-only `git_yank_commit`
--- (git_commits/git_bcommits/git_stash) exactly the way `ctrl-a`/`create_file`
--- already shadows those pickers' own `ctrl-a` overrides (git_branches/
--- git_worktrees) -- same accepted precedent, and harmless here too: a git-log
--- entry has no file path for `extract()` to find, so path_copy would just
--- warn "No valid path found" where the git-specific action fires instead.
--- The copy actions take every Tab-selected line (fzf hands them all to the
--- action), else the current one.
---
--- The cheatsheet needs its own resume dance, same shape as
--- do_open_background's but the other way round: fzf-lua's action table
--- always closes the running fzf process before the Lua callback runs (that's
--- how `--expect`/action wrapping works, not something an action can opt out
--- of), so the callback waits for the terminal to actually close, opens the
--- read-only panel, and resumes fzf once THAT closes. path_copy's and
--- system's own actions use the same resume dance (silently, no panel) since closing is
--- not optional here either -- filetree.nvim's non-disruptive "stay in
--- place" behavior is approximated by reopening right after the copy.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions.adapters.fzf]")
local extract = require("pickers.entry_actions.extract.fzf")
local report = require("pickers.engines.report")
local create_file = require("pickers.entry_actions.create_file")
local open_background = require("pickers.entry_actions.open_background")
local path_copy = require("pickers.entry_actions.path_copy")
local link_insert = require("pickers.entry_actions.link_insert")
local system = require("pickers.entry_actions.system")
local tree_reveal = require("pickers.entry_actions.tree_reveal")
local ocr_image = require("pickers.entry_actions.ocr_image")
local entry_place = require("pickers.entry_actions.place")

local M = {}

---@internal
---The window the picker was opened from, same role as telescope's
---original_win_id / snacks' picker.main. fzf-lua keeps it in the options of the
---run. Its cached context (`utils.__CTX()`) is there only while the list is
---hidden (the `hide` profile, on by default): a list that is closed (`no_hide`,
---another profile, fzf-tmux) has cleared it before the action runs.
---@param o table|nil  fzf-lua's options of the run
---@return integer|nil
---@return integer|nil buf  what that window showed when the picker opened
local function origin_win(o)
  local ctx = type(o) == "table" and o.__CTX or nil
  if not ctx then
    local ok, cached = pcall(function()
      return require("fzf-lua.utils").__CTX()
    end)
    ctx = ok and cached or nil
  end
  if not ctx then return nil, nil end
  return ctx.winid, ctx.bufnr
end

---@internal
---fzf-lua keeps the options of a list for `resume` and writes into them on every start: its previewer adds a `zero`
---bind (a few hundred characters, a new one each time) and a `--color` again. A list that is opened again and again
---(see `short_bind`) grew past the limit of cmd.exe that way, so the entries of the runs before are dropped.
---@param args any[]  `_fzf_cli_args` of those options; an entry is a string or a `{ value = ... }` of fzf-lua
local function drop_past_runs(args)
  local seen = {}
  for i = #args, 1, -1 do
    local arg = args[i]
    if type(arg) == "string" then
      -- `%W*`: the quoting of the shell in front of the value
      if arg:find("^%-%-bind=%W*zero:") or seen[arg] then table.remove(args, i) end
      seen[arg] = true
    elseif type(arg) == "table" and type(arg.value) == "string" and arg.value:find("^zero:") then
      table.remove(args, i)
    end
  end
end

---@internal
---`resume` of fzf-lua, with the options as the first run had them.
local function reopen()
  local ok, config = pcall(require, "fzf-lua.config")
  local data = ok and config.__resume_data or nil
  local args = data and data.opts and data.opts._fzf_cli_args
  if type(args) == "table" then drop_past_runs(args) end
  require("fzf-lua").resume()
end

---@internal
---Resume the picker right after an action ran: fzf-lua always closes the
---running fzf process before an action callback, so this approximates a
---non-disruptive "stay in place" (same defer as do_open_background).
local function resume()
  require("pickers.engines.outcome").keep()
  vim.defer_fn(reopen, 50)
end

---@internal
---The path of one fzf line. fzf-lua's own `entry_to_file` reads it: it knows the icon column, the
---`file:line:col:text` of a grep row and the root the row is relative to (`o.cwd`). A list row of
---`pickers.engines.fzf` that carries a hidden `\t<file>` field (`\t<index>\t<file>` for rows that read
---the same) is read by our extractor, as is every line when fzf-lua cannot answer.
---@param line string
---@param o table|nil  fzf-lua's options of the run
---@return string|nil
local function path_of(line, o)
  local shown, hidden = line:match("^([^\t]*)\t(.+)$")
  if hidden then hidden = hidden:gsub("^%d+\t", "") end
  local is_file = hidden
    and report.is_absolute(hidden)
    -- a grep row has a tab in its text, not a file
    and (vim.uv.fs_stat(hidden) ~= nil or not shown:find(":%d+:"))
  if not is_file and type(o) == "table" then
    local ok, entry = pcall(function()
      return require("fzf-lua.path").entry_to_file(line, o)
    end)
    if ok and type(entry) == "table" then
      if type(entry.path) ~= "string" or entry.path == "" then return nil end
      return report.absolute(entry.path, o.cwd)
    end
  end
  return extract({ line })
end

---@internal
---Every path in `selected` (fzf hands over all Tab-selected lines, or just the
---current one).
---@param selected table|string|nil
---@param o table|nil  fzf-lua's options of the run
---@return string[]
local function extract_all(selected, o)
  -- A metadata table (`{ path = ... }`) is ONE entry, a list is many lines.
  if type(selected) == "table" and (selected.path or selected.filename) then
    local path = extract(selected)
    return path and { path } or {}
  end

  local lines = type(selected) == "table" and selected or { selected }
  local paths = {}
  for _, line in ipairs(lines) do
    local path
    if type(line) == "string" then
      path = path_of(line, o)
    else
      path = extract(line)
    end
    if path then paths[#paths + 1] = path end
  end
  return paths
end

---What an action above does in a list whose rows are places (`M.place_actions`), by its function: the key it is on is
---the user's to choose (`actions.files` of fzf-lua).
---@type table<function, fun(ctx: Pickers.EntryPlaces, rows: integer[], win: integer|nil)>
local ON_PLACES = setmetatable({}, { __mode = "k" })

---@internal
---Path-copy entry action (see pickers.entry_actions.path_copy), then resume.
---@param fmt string
---@return fun(selected: table|string, o: table|nil)
local function do_copy(fmt)
  local function copy(selected, o)
    path_copy.run(fmt, extract_all(selected, o), { win = origin_win(o) })
    resume()
  end
  ON_PLACES[copy] = function(ctx, rows, win)
    entry_place.copy(ctx, rows, fmt, win)
  end
  return copy
end

---@internal
---Insert the selected entries as Markdown links into the window behind the
---picker (see pickers.entry_actions.link_insert). fzf-lua has already closed
---its process before an action runs, so there is nothing to close and, unlike
---the copy actions, nothing to resume.
---@param selected table|string
---@param o table|nil  fzf-lua's options of the run
local function do_link_insert(selected, o)
  local paths, win, buf = extract_all(selected, o), origin_win(o)
  vim.defer_fn(function()
    link_insert.run(paths, { win = win, buf = buf })
  end, 50)
end

---@internal
---System entry action (see pickers.entry_actions.system) on the first
---selected entry, then resume.
---@param action "open"|"reveal"
---@return fun(selected: table|string, o: table|nil)
local function do_system(action)
  local function run(selected, o)
    system.run(action, extract_all(selected, o)[1])
    resume()
  end
  ON_PLACES[run] = function(ctx, rows)
    local on_place = action == "reveal" and entry_place.reveal or entry_place.launch
    on_place(ctx, rows[1])
  end
  return run
end

---@internal
---Read the text of the first selected entry with images.nvim's OCR (see
---pickers.entry_actions.ocr_image). fzf-lua has already closed its process; a
---refusal (no OCR, not an image) resumes the picker, a read does not -- the
---text in its split is the answer.
---@param selected table|string
---@param o table|nil  fzf-lua's options of the run
local function do_ocr_image(selected, o)
  local abs = ocr_image.target(extract_all(selected, o)[1])
  if not abs then
    resume()
    return
  end
  vim.defer_fn(function()
    ocr_image.run(abs)
  end, 50)
end

---@internal
---Show the first selected entry in the file tree (see
---pickers.entry_actions.tree_reveal). fzf-lua has already closed its process;
---a refusal (no tree, no path) resumes the picker, a reveal does not -- the
---tree is the answer.
---@param selected table|string
---@param o table|nil  fzf-lua's options of the run
local function do_tree_reveal(selected, o)
  local abs = tree_reveal.target(extract_all(selected, o)[1])
  if not abs then
    resume()
    return
  end
  vim.defer_fn(function()
    tree_reveal.run(abs)
  end, 50)
end

---@internal
---@param selected table|string
---@param o table|nil  fzf-lua's options of the run
local function do_open_background(selected, o)
  local path = extract_all(selected, o)[1]
  if not path then
    notify.warn("No valid path found")
    return
  end
  -- No line/col here (would need to parse the raw grep-formatted entry) --
  -- best-effort.
  open_background.run(path, { win = origin_win(o) })
  resume()
end
ON_PLACES[do_open_background] = function(ctx, rows, win)
  entry_place.background(ctx, rows[1], win)
end

---@internal
---@param selected table|string
---@param o table|nil  fzf-lua's options of the run
local function do_create_file(selected, o)
  local path = extract_all(selected, o)[1]
  if not path then
    notify.warn("No valid path found")
    return
  end
  -- fzf-lua's picker runs in a terminal buffer; give it time to close
  -- before showing vim.ui.input (create_file.run schedules on top of this).
  vim.defer_fn(function()
    create_file.run(path)
  end, 150)
end

ON_PLACES[do_tree_reveal] = function(ctx, rows, win)
  entry_place.tree(ctx, rows[1], win)
end
ON_PLACES[do_ocr_image] = function(ctx, rows, win)
  entry_place.ocr(ctx, rows[1], win)
end
ON_PLACES[do_link_insert] = function(ctx, rows, win)
  entry_place.link(ctx, rows, win)
end
ON_PLACES[do_create_file] = function(ctx, rows, win)
  entry_place.create(ctx, rows[1], win)
end

---@internal
---The fixed fzf keys of the path_copy actions, keyed by path_copy format.
---@type table<string, string>
local COPY_KEYS = {
  absolute = "ctrl-y",
  dirname = "alt-y",
  env_rooted = "alt-v",
  project_root = "alt-t",
  project_relative = "alt-e",
  buffer_relative = "alt-j",
  markdown_link = "alt-l",
}

---@internal
---The fixed fzf key of the insert-link action.
local LINK_INSERT_KEY = "alt-n"

---@internal
---The fixed fzf key of the reveal-in-tree action.
local TREE_REVEAL_KEY = "alt-s"

---@internal
---The fixed fzf key of the OCR action.
local OCR_IMAGE_KEY = "alt-u"

---@internal
---The fixed fzf keys of the system actions, keyed by system action.
---@type table<string, string>
local SYSTEM_KEYS = {
  open = "alt-o",
  reveal = "alt-x",
}

---@internal
---Fixed lhs (fzf bind syntax) shown for the fzf-lua rows of the cheatsheet
---panel itself — the Neovim-notation defaults `pickers.keys.resolve()` would
---otherwise report don't apply on this engine (see @description above).
---@type table<string, string>
local FZF_OVERRIDES = {
  create_file = "ctrl-a",
  open_background = "ctrl-o",
  cheatsheet = "f1",
}
for fmt, key in pairs(COPY_KEYS) do
  FZF_OVERRIDES[path_copy.ACTION_FOR[fmt]] = key
end
for action, key in pairs(SYSTEM_KEYS) do
  FZF_OVERRIDES[system.ACTION_FOR[action]] = key
end
FZF_OVERRIDES[link_insert.ACTION] = LINK_INSERT_KEY
FZF_OVERRIDES[tree_reveal.ACTION] = TREE_REVEAL_KEY
FZF_OVERRIDES[ocr_image.ACTION] = OCR_IMAGE_KEY

--- The rows of the panel: the fixed keys above, and the preview scroll keys in force in fzf-lua.
---@return table<string, string|false>
local function cheatsheet_overrides()
  local scroll =
    require("pickers.keys.adapters.fzf").cheatsheet_keys(require("pickers.keys").resolve())
  return vim.tbl_extend("force", FZF_OVERRIDES, scroll)
end

local function do_cheatsheet()
  require("pickers.engines.outcome").keep()
  -- Let the fzf terminal buffer finish closing before opening the panel
  -- (same wait `do_create_file` gives `vim.ui.input`, see its comment).
  vim.defer_fn(function()
    require("pickers.cheatsheet").show({
      overrides = cheatsheet_overrides(),
      on_close = function()
        -- Same post-close delay `do_open_background` gives `fzf.resume()`.
        vim.defer_fn(reopen, 50)
      end,
    })
  end, 150)
end

---The actions for a list whose rows are places, on the keys they have in `actions.files` of fzf-lua (the lists of
---`fzf_exec` have none of those). They run while fzf stays open.
---@param ctx Pickers.EntryPlaces
---@param rows_of fun(selected: string[]|nil): integer[]
---@return table<string, table> actions
function M.place_actions(ctx, rows_of)
  local out = {}
  local configured = require("fzf-lua.config").globals.actions
  for key, action in pairs(configured and configured.files or {}) do
    local run = ON_PLACES[type(action) == "table" and (action.fn or action[1]) or action]
    if run then
      out[key] = {
        fn = function(selected)
          run(ctx, rows_of(selected), (origin_win()))
        end,
        exec_silent = true,
      }
    end
  end
  return out
end

---Build the fzf-lua `actions` table fragment for create_file/open_background/
---cheatsheet/path_copy/system.
---@return table<string, function> actions
function M.get_actions()
  if require("pickers.config").get().keys.enable == false then return {} end

  local actions = {
    ["ctrl-a"] = do_create_file,
    ["ctrl-o"] = do_open_background,
    ["f1"] = do_cheatsheet,
  }
  for fmt, key in pairs(COPY_KEYS) do
    actions[key] = do_copy(fmt)
  end
  actions[LINK_INSERT_KEY] = do_link_insert
  actions[TREE_REVEAL_KEY] = do_tree_reveal
  actions[OCR_IMAGE_KEY] = do_ocr_image
  for action, key in pairs(SYSTEM_KEYS) do
    actions[key] = do_system(action)
  end
  return actions
end

---`run` as an action fzf-lua binds as `print(<key>)+accept`: fzf ends, and the action runs. Without `reuse` the
---default `hide` profile turns a function into `execute-silent(<nvim> -l <rpc.lua> ...)`, a few hundred characters
---for every key. `reuse` also leaves the window of the ended fzf standing, so it is closed here.
---@internal
---@param run fun(selected: string[], o: table)
---@return table action
local function short_bind(run)
  local function fn(selected, o)
    local utils = require("fzf-lua.utils")
    local win = utils.fzf_winobj()
    if win then
      win:close()
      -- as fzf-lua does it for a list it closes itself
      if not utils.fzf_winobj() then utils.clear_CTX() end
    end
    run(selected, o)
  end
  ON_PLACES[fn] = ON_PLACES[run]
  return { fn = fn, reuse = true }
end

---The actions as `pickers.entry_actions.patch` hands them to fzf-lua's `setup()`. On Windows they are bound in the
---short form: a fzf-lua that starts fzf through cmd.exe has 8191 characters for the whole command line, and with a
---bind of the `hide` profile per action a grep does not fit (fzf ends with code 1, no list appears). The price there:
---fzf ends on such a key, and an action that keeps the picker open resumes it.
---@return table<string, function|table> actions
function M.get_setup_actions()
  local actions = M.get_actions()
  if vim.fn.has("win32") ~= 1 then return actions end
  local out = {}
  for key, run in pairs(actions) do
    out[key] = short_bind(run)
  end
  return out
end

return M
