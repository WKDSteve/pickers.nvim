---@module 'pickers.git_status_filtered'
---@brief A staged/unstaged/both-filterable list of uncommitted files, on
---the engine's own item picker, with the filter switchable at the top of the
---list.
---@description
--- Data source: `lib.nvim.git.status_porcelain_async` (`git status --porcelain -z
--- -u`, already parsed into a `path -> {code, orig_path}` map) -- the same parser
--- as the helper gitsuite.nvim's own `features.status` and filetree.nvim's
--- `features.git.git_status` decoration already build on, not a second
--- porcelain parser. Nothing here shells out to git directly, and nothing
--- blocks the editor: both git calls run in the background (see `M.open`).
---
--- Distinct from the existing `git_status` builtin (`builtins/init.lua`),
--- which dispatches straight into the engine's OWN native status picker
--- (`Snacks.picker.git_status()` and friends -- typically diff-preview
--- focused, no staged/unstaged split). This module builds its own item list
--- instead, the same "engine-agnostic list on `pick_item`" shape `pickers.
--- browse` already uses, because a staged/unstaged/both filter that reopens
--- the list is not something any of the three engines' native git-status
--- picker exposes as an option.
---
--- The filter is three rows AT THE TOP of the list (`[x] show: ...`), not a
--- raw keypress: when this was written `pick_item()` had no per-call keys on
--- any of the three engines (`pickers.items` has them since; the rows stay,
--- they need no key to remember), and `pickers.browse` already estab-
--- lishes "extra rows that reopen the list" as this codebase's answer to
--- "toggle a picker's own state without leaving it" -- reused here rather
--- than inventing a second mechanism.
---
--- Selecting a file row opens it (`vim.cmd.edit`), the plain picker default.
--- `pickers.entry_actions` (`[a`/`]a`/`[e`/`ML`, …) apply automatically, the
--- same as any other `pick_item()`-based list in this plugin -- the nvim-
--- config's own telescope/fzf-lua/snacks setup merges those in globally, not
--- per picker instance.

local notify = require("lib.nvim.notify").create("[pickers.git_status_filtered]")

local M = {}

---@alias Pickers.GitStatusFiltered.Filter "all"|"staged"|"unstaged"

---@type Pickers.GitStatusFiltered.Filter[]
M.FILTER_ORDER = { "all", "staged", "unstaged" }

---@type table<Pickers.GitStatusFiltered.Filter, string>
M.FILTER_LABELS = {
  all = "both (staged + unstaged)",
  staged = "staged only",
  unstaged = "unstaged only",
}

-- ── pure classification ──────────────────────────────────────────────────────

---Whether a two-character `git status --porcelain` code has a staged
---(index) change -- column X set to anything but blank/`?`.
---@param code string
---@return boolean
function M.is_staged(code)
  local x = code:sub(1, 1)
  return x ~= " " and x ~= "?"
end

---Whether `code` has an unstaged (worktree) change -- column Y set to
---anything but blank. An untracked file (`??`) counts as unstaged: it has no
---index entry at all, so "staged only" correctly excludes it.
---@param code string
---@return boolean
function M.is_unstaged(code)
  return code:sub(2, 2) ~= " "
end

---Whether `code` passes `filter`. `"all"` (and any unrecognised filter,
---defensively) never excludes anything.
---@param code string
---@param filter Pickers.GitStatusFiltered.Filter
---@return boolean
function M.matches_filter(code, filter)
  if filter == "staged" then return M.is_staged(code) end
  if filter == "unstaged" then return M.is_unstaged(code) end
  return true
end

-- ── pure list building ───────────────────────────────────────────────────────

---@class Pickers.GitStatusFiltered.Row
---@field path string       Repo-root-relative path.
---@field code string       Two-character XY status.
---@field orig_path string|nil  Source path of a rename/copy.

---Filter `map` (a `Lib.Git.StatusMap`) down to `filter`, sorted by path.
---Pure -- takes an already-parsed status map, so it is testable with a
---fixture, no git process and no repo needed.
---
---After `git rm --cached` git lists a path twice, `D ` and `??`; lib.nvim keeps
---the staged one in `index_code` (an older lib.nvim has no such field). Under
---"staged" the file is listed with that code, otherwise with `??`.
---@param map table<string, { code: string, orig_path: string|nil, index_code: string|nil }>
---@param filter Pickers.GitStatusFiltered.Filter
---@return Pickers.GitStatusFiltered.Row[]
function M.build_rows(map, filter)
  local out = {}
  for path, entry in pairs(map or {}) do
    local code = filter == "staged" and entry.index_code or entry.code
    if M.matches_filter(code, filter) then
      out[#out + 1] = { path = path, code = code, orig_path = entry.orig_path }
    end
  end
  table.sort(out, function(a, b)
    return a.path < b.path
  end)
  return out
end

---`rows` (repo-root-relative) into `Pickers.Item`s (`text`, `file` for the
---preview, plus `path`/`code`/`kind` riding along for `on_select`). Pure --
---string joins only, no filesystem access.
---@param rows Pickers.GitStatusFiltered.Row[]
---@param repo_root string
---@return table[] # Pickers.Item[], each also carrying kind="file"
function M.to_items(rows, repo_root)
  local out = {}
  for _, row in ipairs(rows) do
    out[#out + 1] = {
      text = ("[%s] %s"):format(row.code, row.path),
      file = repo_root .. "/" .. row.path,
      path = row.path,
      code = row.code,
      kind = "file",
    }
  end
  return out
end

---The three filter-toggle rows shown at the top of the list, current one
---marked. Pure.
---@param current Pickers.GitStatusFiltered.Filter
---@param root string|nil  Repo root, carried as `path` (see below). Omitted
---by the pure classification tests above, which don't exercise entry_actions.
---@return table[] # Pickers.Item[], each also carrying kind="toggle"/filter
function M.toggle_rows(current, root)
  local out = {}
  for _, f in ipairs(M.FILTER_ORDER) do
    local mark = (f == current) and "x" or " "
    out[#out + 1] = {
      text = ("[%s] show: %s"):format(mark, M.FILTER_LABELS[f]),
      kind = "toggle",
      filter = f,
      -- A real, harmless path -- same "give every row its own path" precedent
      -- pickers.browse's own action rows use (`path = dir`). Without this, a
      -- pickers.entry_actions key (`[a`/copy_absolute, …) fired on a toggle
      -- row falls through extract.snacks' `item.text` fallback and copies
      -- this row's DISPLAY LABEL ("[ ] show: staged only") as if it were a
      -- path, instead of warning "No valid path found".
      path = root,
    }
  end
  return out
end

-- ── the picker ───────────────────────────────────────────────────────────────

---@class Pickers.GitStatusFiltered.Opts
---@field engine_mod? table
---@field dir? string  Git dir/cwd to query (`git -C <dir> status ...`). Defaults to the cwd.
---@field filter? Pickers.GitStatusFiltered.Filter  Defaults to "all".
---@field asked? Pickers.GitStatusFiltered.Place  @internal Where the first list was asked for, passed on by its filter rows.

---@class Pickers.GitStatusFiltered.Place
---@field win integer
---@field buf integer
---@field mode string  First letter of the mode.

---Number of the newest `open()` call: the answer of an older one is dropped.
local latest = 0

---@return Pickers.GitStatusFiltered.Place
local function place()
  return {
    win = vim.api.nvim_get_current_win(),
    buf = vim.api.nvim_get_current_buf(),
    mode = vim.api.nvim_get_mode().mode:sub(1, 1),
  }
end

---Whether the user is still at one of `places`: same window, same buffer, and
---no other mode entered since (the list would take the keys typed there).
---Falling back to Normal mode is fine: an engine that closes its own list (the
---filter rows) leaves Insert mode only afterwards.
---@param places Pickers.GitStatusFiltered.Place[]
---@return boolean
local function still_there(places)
  local now = place()
  local at, mode = false, now.mode == "n"
  for _, p in ipairs(places) do
    at = at or (now.win == p.win and now.buf == p.buf)
    mode = mode or now.mode == p.mode
  end
  return at and mode
end

---@internal
---@param engine_mod table
---@param dir string
---@param filter Pickers.GitStatusFiltered.Filter
---@param root string
---@param map table
---@param asked Pickers.GitStatusFiltered.Place
local function show(engine_mod, dir, filter, root, map, asked)
  local rows = M.build_rows(map, filter)
  if #rows == 0 then notify.info("git status: no " .. M.FILTER_LABELS[filter] .. " changes") end

  local items = M.toggle_rows(filter, root)
  vim.list_extend(items, M.to_items(rows, root))

  engine_mod.pick_item({
    prompt = "Git status — " .. M.FILTER_LABELS[filter],
    items = items,
    on_select = function(item)
      if type(item) ~= "table" then return end
      if item.kind == "toggle" then
        -- next turn: an engine may call this before its windows are settled
        vim.schedule(function()
          M.open({ engine_mod = engine_mod, dir = dir, filter = item.filter, asked = asked })
        end)
      elseif item.kind == "file" then
        require("pickers.engines.literal").edit(item.file)
      end
    end,
  })
end

---Open the list on `opts.engine_mod` (default: the resolved engine).
---
---git runs in the background and the list opens when it has answered. Of two
---calls the newer one wins. The list takes the focus, so it stays closed, and
---the user is told, once they went to another window or buffer or started
---typing. The list a filter row was picked in does not count as going elsewhere.
---@param opts Pickers.GitStatusFiltered.Opts|nil
function M.open(opts)
  opts = opts or {}
  local engine_mod = opts.engine_mod or require("pickers.engines").load()
  if not engine_mod then return end

  local dir = opts.dir or vim.uv.cwd() or vim.fn.getcwd()
  local filter = opts.filter
  if not M.FILTER_LABELS[filter] then filter = "all" end

  latest = latest + 1
  local ticket = latest
  local here = place()
  local asked = opts.asked or here

  local git = require("lib.nvim.git")
  git.run_async({ "rev-parse", "--show-toplevel" }, { dir = dir }, function(res)
    if ticket ~= latest then return end
    local root = res.ok and vim.trim(res.stdout) or ""
    if root == "" then
      notify.warn("git status: not inside a git repository")
      return
    end

    git.status_porcelain_async({ dir = dir }, function(map, err)
      if ticket ~= latest then return end
      if not map then
        notify.error("git status: " .. tostring(err or "failed"))
        return
      end
      if not still_there({ asked, here }) then
        notify.info(
          "git status: list not opened since you moved on, "
            .. "`:Pickers builtin git_status_filtered` opens it"
        )
        return
      end
      show(engine_mod, dir, filter, root, map, asked)
    end)
  end)
end

return M
