---@module 'pickers.entry_actions.path_copy'
---@brief Engine-agnostic path-copy actions for the selected picker entries:
---absolute path, parent directory, env-rooted path ($REPOS_DIR/…), project
---root / project-relative / buffer-relative paths, and Markdown links.
---@description
--- The curated subset of filetree.nvim's `path_copy`/`markdown_links`/
--- `copy_file_list` features that still makes sense on a PICKER RESULT ROW --
--- a plain path string, not a `FiletreeNode` (see filetree.nvim's
--- lua/filetree/features/paths/path_copy/init.lua and
--- lua/filetree/features/paths/markdown_links/init.lua for the reference
--- semantics this mirrors):
---
---   absolute           /home/user/project/src/foo.lua               ([a, [f)
---   dirname            /home/user/project/src  (parent directory)   (]a)
---   env_rooted         $REPOS_DIR/foo.nvim/x.lua                     ([e)
---   project_root       /home/user/project  (nearest .git ancestor)   ([R)
---   project_relative   src/foo.lua  (relative to that root)          (]R)
---   buffer_relative    ./foo.lua  (relative to the OPEN buffer)      (]b)
---   markdown_link      [foo.lua](relative/path)                      (ML, MM)
---
--- filetree.nvim's "marks if any, else the node under the cursor" idiom maps
--- onto the picker's own multi-selection (Tab on every engine): every format
--- works on ALL selected entries when there are any, else on the current one,
--- one line per entry. That is what `[f` (file list) and `MM` (links from the
--- marked entries) are in a picker -- there is no separate marks concept.
---
--- Deliberately NOT ported: the recursive markdown-link variant (`MR` -- a
--- result row is one file, not a directory subtree) and trash. filetree.nvim's
--- "gb" (add to buffer list, no focus switch) is not duplicated here either:
--- `pickers.entry_actions.open_background` (`keys.open_background`, default
--- <S-CR>/<C-o>) already IS that action on every engine -- the nvim-config's
--- own history literally renamed it from "open_badd" to "open_background"
--- (see entry_actions/adapters/telescope.lua's module doc).
---
--- Every format writes to both the "+" (system) and unnamed '"' registers,
--- matching filetree.nvim's and this plugin's own clipboard convention.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions.path_copy]")
-- Success feedback: also in `:messages` (see entry_actions.system for the why).
local feedback = require("lib.nvim.notify").create("[pickers]", { messages = true })
local unify_slashes = require("lib.nvim.cross.fs.separators.unify_slashes")
local relative = require("pickers.entry_actions.relative")
local roots = require("lib.nvim.fs.roots")

local fn = vim.fn

local M = {}

---@internal
---Fold the deepest named root (lib.nvim's `fs.roots` registry) back into an
---absolute path: `$REPOS_DIR/…`, `$NVIM_CONFIG_DIR/…`, or a root the user or
---another plugin registered. The plugin's own root is `pickers.config`'s
---already-resolved `repos_dir` (the one sanctioned place this env var is read
---in this plugin, see `pickers.config`'s own module doc), handed to the
---registry per call -- `setup()`/`register()` are never touched here. Falls
---back to the plain absolute path when `abs` is under no root -- same "no
---relative form, leave it as-is" posture as filetree.nvim's
---`util.path.env_rooted`. `force`: the user asked for this format by name.
---@param abs string
---@return string
local function env_rooted(abs)
  local repos_dir = require("pickers.config").get().repos_dir
  local extra = type(repos_dir) == "string" and repos_dir ~= "" and { REPOS_DIR = repos_dir } or nil
  return (roots.fold(abs, { vars = {}, extra = extra, nvim_config = true, force = true }))
end

---The link text for `abs`: its last segment. A trailing separator (`dir/`, which
---`:p` adds to a directory) must not leave the title empty -- `:t` of `dir/` is "".
---@param abs string
---@return string
function M.link_name(abs)
  local trimmed = abs:gsub("[/\\]+$", "")
  -- Both separators on every platform: `:t` only knows `\` on Windows, but a path
  -- written there (a link, a Windows-style entry) still ends in its last segment elsewhere.
  local name = trimmed:match("[^/\\]*$")
  return name ~= "" and name or abs
end

---Shorten `text` for a one-line status message: past `max` display columns only the
---tail is kept, behind an ellipsis. A message wider than the command line makes
---Neovim ask for a hit-enter prompt when no message UI (noice) is attached.
---@param text string
---@param max? integer  default: the editor width minus room for the message prefix
---@return string
function M.shorten_for_echo(text, max)
  max = max or math.max(20, vim.o.columns - 30)
  local width = fn.strdisplaywidth(text)
  if width <= max then return text end
  local chars = fn.strchars(text)
  local lo, hi = 1, chars
  -- the longest tail that fits in max - 1 columns (the ellipsis takes one)
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    if fn.strdisplaywidth(fn.strcharpart(text, chars - mid)) <= max - 1 then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return "…" .. fn.strcharpart(text, chars - lo)
end

---`[name](target)`. A target with a blank or a parenthesis would end the link early, so it goes in `<…>`.
---@param name string
---@param target string
---@return string
function M.markdown(name, target)
  if target:find("[%s()]") then target = "<" .. target .. ">" end
  return string.format("[%s](%s)", name, target)
end

---@internal
---Markdown link for `abs`, relative to cwd -- same convention as
---filetree.nvim's markdown_links feature (`[name](relative/path)`).
---@param abs string
---@return string
local function markdown_link(abs)
  local rel = unify_slashes(relative.to_cwd(abs))
  local name = M.link_name(abs)
  return M.markdown(name, rel)
end

---@internal
---Cached `.git`-marker root finder (lib.nvim), built on first use.
---@type Lib.Fs.FindRoot|nil
local root_finder

---@internal
---Nearest project root above `abs` -- the closest ancestor holding a `.git`
---entry -- falling back to the cwd when there is none, like filetree.nvim's
---`resolve_root`.
---@param abs string
---@return string
local function project_root(abs)
  root_finder = root_finder
    or require("lib.nvim.fs.find_root")({ markers = { ".git" }, cache_chain = true })
  local ok, root = pcall(root_finder.find, abs)
  if ok and type(root) == "string" and root ~= "" then return root end
  return fn.getcwd()
end

---@internal
---Directory the OPEN buffer lives in -- the base a link written into that
---buffer resolves against (cwd is the wrong base: `docs/A.md` linking to
---`docs/B.md` is `./B.md`, not `docs/B.md`). Same order as filetree.nvim's
---`editor_dir`: the window behind the picker, then the alternate file, then
---the cwd. `win` is that window when the engine knows it.
---@param win integer|nil
---@return string
local function editor_dir(win)
  if win and vim.api.nvim_win_is_valid(win) then
    local buf = vim.api.nvim_win_get_buf(win)
    local name = vim.api.nvim_buf_get_name(buf)
    -- A terminal/oil://.../help buffer has a name but no directory to resolve
    -- a link against; `:p:h` on "term://~//123:fzf" would yield garbage.
    local special = vim.bo[buf].buftype ~= "" or name:match("^%a[%w+.-]*://") ~= nil
    if name ~= "" and not special then return fn.fnamemodify(name, ":p:h") end
  end

  -- pcall'd: `expand("#:p")` THROWS E194 when there is no alternate file.
  local ok, alt = pcall(fn.expand, "#:p")
  if ok and type(alt) == "string" and alt ~= "" then return fn.fnamemodify(alt, ":p:h") end

  return fn.getcwd()
end

---One format builder per supported action. Every builder receives an
---already-absolute path plus the run context (`{ win = integer|nil }`) and
---returns the text to copy for that ONE entry.
---@type table<string, fun(abs: string, ctx: { win: integer|nil }): string>
M.FORMATS = {
  absolute = function(abs)
    return abs
  end,
  dirname = function(abs)
    -- `:p` puts a slash behind a folder, and `:h` of `dir/` is the folder itself
    return fn.fnamemodify(#abs > 1 and abs:gsub("([^:/\\])[/\\]+$", "%1") or abs, ":h")
  end,
  env_rooted = env_rooted,
  project_root = project_root,
  project_relative = function(abs)
    return require("lib.nvim.fs.relpath")(abs, project_root(abs))
  end,
  buffer_relative = function(abs, ctx)
    return relative.dotted(abs, editor_dir(ctx.win))
  end,
  markdown_link = markdown_link,
}

---Stable order the cheatsheet/tests iterate in.
---@type string[]
M.FORMAT_ORDER = {
  "absolute",
  "dirname",
  "env_rooted",
  "project_root",
  "project_relative",
  "buffer_relative",
  "markdown_link",
}

---path_copy format name -> `pickers.keys` action name, shared by the three
---engine adapters so none of them keeps its own copy of this table.
---@type table<string, string>
M.ACTION_FOR = {
  absolute = "copy_absolute",
  dirname = "copy_dirname",
  env_rooted = "copy_env_rooted",
  project_root = "copy_project_root",
  project_relative = "copy_project_relative",
  buffer_relative = "copy_buffer_relative",
  markdown_link = "markdown_link",
}

---The text for a path on another computer, by the path alone: what looks at the disk, or for a root above it, is not
---done there. A format that is not named here gives the path as it is, there is no shorter one from this computer.
---@type table<string, fun(path: string): string|nil>
local FOREIGN = {
  dirname = function(path)
    return path:gsub("([^/\\])[/\\]+$", "%1"):match("^(.*[^/\\])[/\\]+[^/\\]+$") or path
  end,
  markdown_link = function(path)
    return M.markdown(M.link_name(path), path)
  end,
  project_root = function() end,
  project_relative = function() end,
}

---@class Pickers.ForeignPath
---@field foreign string  A path on another computer, which must not be looked at.

---Build `fmt`'s text for `paths` without touching any register -- the pure
---half of `M.run`, split out so it can be unit-tested without stubbing
---`vim.fn.setreg`. One line per entry, blank paths skipped and repeated lines
---dropped (ten entries in one repo yield ONE `project_root` line).
---@param fmt string
---@param paths string|(string|Pickers.ForeignPath)[]|nil
---@param opts { win: integer|nil }|nil
---@return string|nil text  nil when `fmt` is unknown or there is no usable path.
function M.build(fmt, paths, opts)
  local builder = M.FORMATS[fmt]
  if not builder then return nil end
  if type(paths) == "string" then paths = { paths } end

  local ctx = { win = opts and opts.win or nil }
  local lines, seen = {}, {}
  for _, path in ipairs(paths or {}) do
    local line
    if type(path) == "table" then
      line = path.foreign
      if FOREIGN[fmt] then line = FOREIGN[fmt](line) end
    elseif type(path) == "string" and path ~= "" then
      line = builder(fn.fnamemodify(path, ":p"), ctx)
    end
    line = line and unify_slashes(line)
    if line and not seen[line] then
      seen[line] = true
      lines[#lines + 1] = line
    end
  end

  if #lines == 0 then return nil end
  return table.concat(lines, "\n")
end

---Copy `paths` in the given format to the "+" and unnamed registers, and
---notify. A path may be relative; every format resolves it to an absolute
---path first (a picker's selected entry is not guaranteed to already be
---absolute, unlike a filetree.nvim node's `path`).
---@param fmt string  One of `M.FORMAT_ORDER`.
---@param paths string|(string|Pickers.ForeignPath)[]|nil  The selected entries, or the current one.
---@param opts { win: integer|nil }|nil  `win` = the window behind the picker
---(the base of `buffer_relative`).
---@return boolean ok
function M.run(fmt, paths, opts)
  if not M.FORMATS[fmt] then
    notify.warn("Unknown path_copy format: " .. tostring(fmt))
    return false
  end

  local text = M.build(fmt, paths, opts)
  if not text then
    local foreign = type(paths) == "table" and type(paths[1]) == "table"
    notify.warn(
      foreign and "The project of a file on another computer is not looked for"
        or "No valid path found"
    )
    return false
  end

  fn.setreg("+", text)
  fn.setreg('"', text)

  local _, breaks = text:gsub("\n", "")
  if breaks == 0 then
    feedback.info(string.format("copied [%s] %s", fmt, M.shorten_for_echo(text)))
  else
    feedback.info(string.format("copied [%s] %d lines", fmt, breaks + 1))
  end
  return true
end

return M
