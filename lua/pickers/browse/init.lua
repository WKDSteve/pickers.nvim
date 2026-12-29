---@module 'pickers.browse'
---@brief A file browser on the engine's own item picker: one directory per
---picker, directories first, `..` to go up, and the file operations
---(new file, new directory, rename, delete) as rows of the same list --
---through fileops.nvim when it is installed, plain `vim.uv` otherwise.
---@description
--- The telescope-file-browser harvest, composed from two things this
--- collection already had: `pick_item` (the engine-agnostic list every
--- engine implements, with a file previewer when an item carries `file`)
--- and fileops.nvim's operations. Picking a directory reopens the browser
--- there, picking a file edits it, picking an action row asks for a name
--- with `vim.ui.input` and then reopens the browser so the result is
--- visible. Nothing here is engine-specific, which is also why fzf-lua --
--- the engine with no explorer at all -- gets one.
---
--- What it is not: a tree. It is a list of one directory at a time, which
--- is what a picker draws well; the tree is snacks' explorer or
--- filetree.nvim.

local listing = require("lib.nvim.fs.listing")
local notify = require("lib.nvim.notify").create("[pickers]")

local M = {}

---@class Pickers.BrowseEntry: Pickers.Item
---@field path string
---@field kind "dir"|"file"|"up"|"action"
---@field action? "new_file"|"new_dir"|"rename"|"delete"

---@class Pickers.BrowseOpts
---@field engine_mod? table
---@field hidden? boolean      # list dotfiles (default true)
---@field actions? boolean     # show the action rows (default true)

local ACTIONS = {
  { action = "new_file", text = "[+] new file…" },
  { action = "new_dir", text = "[+] new directory…" },
  { action = "rename", text = "[~] rename…" },
  { action = "delete", text = "[-] delete…" },
}

---@internal
---@param p string
---@return string
local function norm(p)
  p = vim.fs.normalize(p, { expand_env = false })
  if #p > 1 and p:sub(-1) == "/" then p = p:sub(1, -2) end
  return p
end

---The entries of `dir`, directories first (each with a trailing `/`),
---then files, both sorted by name case-insensitively -- the rule of
---`lib.nvim.fs.listing`, which filetree.nvim's own tree shows the same folder
---by; a link to a directory is a directory. `..` first when `dir` has a parent; the action rows last. Pure
---apart from the directory read (always a fresh one: the listing has to show
---what an action row just did, so it does not go through a cache).
---@param dir string
---@param opts Pickers.BrowseOpts|nil
---@return Pickers.BrowseEntry[]
function M.entries(dir, opts)
  opts = opts or {}
  dir = norm(dir)
  if vim.fn.isdirectory(dir) ~= 1 then return {} end
  -- What was read, as `lib.nvim.fs.listing` sorts it: the name (not `text`,
  -- whose trailing `/` would put `foo-x/` before `foo/`) and whether it is a
  -- folder. A link (a Windows junction too) or a file system that names no
  -- kind is decided by what it points to: `listing.is_dir`, as in the tree.
  ---@type { name: string, is_dir: boolean, path: string }[]
  local read = {}
  local ok = pcall(function()
    -- not `vim.fs.dir`, which expands a `$NAME` in the path
    -- (`norm` took the slash off a drive root, and `E:` alone is the working directory of that drive)
    local scan = assert(vim.uv.fs_scandir(dir:match("^%a:$") and dir .. "/" or dir))
    local function next_entry()
      return vim.uv.fs_scandir_next(scan)
    end
    for name, kind in next_entry do
      if opts.hidden ~= false or name:sub(1, 1) ~= "." then
        local path = dir .. "/" .. name
        read[#read + 1] = { name = name, is_dir = (listing.is_dir(path, kind)), path = path }
      end
    end
  end)
  if not ok then return {} end
  -- folders first, then by name: the one rule of lib.nvim, which the own tree
  -- of filetree.nvim sorts by too
  table.sort(read, listing.sorter())

  local out = {}
  local parent = vim.fs.dirname(dir)
  if parent and parent ~= dir then out[#out + 1] = { text = "../", path = parent, kind = "up" } end
  for _, e in ipairs(read) do
    if e.is_dir then
      out[#out + 1] = { text = e.name .. "/", path = e.path, kind = "dir" }
    else
      out[#out + 1] = { text = e.name, path = e.path, kind = "file", file = e.path }
    end
  end
  if opts.actions ~= false then
    for _, a in ipairs(ACTIONS) do
      out[#out + 1] = { text = a.text, path = dir, kind = "action", action = a.action }
    end
  end
  return out
end

-- ── operations ───────────────────────────────────────────────────────────────

---@internal
---@return table|nil  fileops.ops.file, when installed
local function fileops()
  local ok, mod = pcall(require, "fileops.ops.file")
  if ok and type(mod) == "table" then return mod end
  return nil
end

---@internal
---@param action string
---@param path string
local function changed(action, path)
  local fo = fileops()
  if fo and type(fo.notify_change) == "function" then
    pcall(fo.notify_change, action, path, { refresh_explorers = true })
  end
end

---@internal
---@param prompt string
---@param default string|nil
---@param cb fun(answer: string)
local function ask(prompt, default, cb)
  vim.ui.input({ prompt = prompt, default = default or "" }, function(answer)
    if type(answer) == "string" and answer ~= "" then cb(answer) end
  end)
end

---@internal
---Whether `name` is safe to join onto a directory as a single new path
---segment for new_file/new_dir/rename: no path separator (a bare name
---typed into "New file in <dir>: " must not reach outside `dir`, e.g.
---`../../etc/passwd` or `C:\Windows\...`) and not `.`/`..`.
---@param name string
---@return boolean
local function safe_name(name)
  if name == "" or name == "." or name == ".." then return false end
  return not name:find("[/\\]")
end

---Create and edit `path` (parents made). Not through fileops' `edit_new`: that one gives the CURRENT
---buffer the new name, so the file behind the picker would go on under it.
---@param path string
---@return boolean ok  false when the folder cannot be made
function M.new_file(path)
  if not pcall(vim.fn.mkdir, vim.fs.dirname(path), "p") then return false end
  require("pickers.engines.literal").edit(path)
  changed("new", path)
  return true
end

---Create directory `path` (parents made).
---@param path string
---@return boolean ok
function M.new_dir(path)
  -- mkdir() raises when a file has that name or the folder is not writable
  local made, res = pcall(vim.fn.mkdir, path, "p")
  local ok = made and res == 1
  if ok then changed("mkdir", path) end
  return ok
end

---@internal
---Whether both paths are the same file and differ in case only: a file system that ignores the case finds
---`readme.md` when it is asked whether `README.md` may be renamed to that.
---@param from string
---@param to string
---@return boolean
local function case_only(from, to)
  if norm(from) == norm(to) or norm(from):lower() ~= norm(to):lower() then return false end
  local a, b = vim.uv.fs_lstat(from), vim.uv.fs_lstat(to)
  if not (a and b and a.ino == b.ino and a.dev == b.dev) then return false end
  -- two hard links of one file are the same file, too: then the folder has an entry of the new name already, and
  -- a rename onto it does nothing and says it did
  local scan = vim.uv.fs_scandir(vim.fs.dirname(norm(to)))
  local name = scan and vim.uv.fs_scandir_next(scan)
  while name do
    if name == vim.fs.basename(norm(to)) then return false end
    name = vim.uv.fs_scandir_next(scan)
  end
  return scan ~= nil
end

---@internal
---Why `path` must not be handed to the file system, or nil. Windows drops a dot or a blank at the end of a name, so
---`notes.` reaches the file `notes` -- another one, that a listing shows next to it.
---@param path string
---@return string|nil
local function not_that_file(path)
  if vim.fn.has("win32") ~= 1 or vim.startswith(path, [[\\?\]]) then return nil end
  for part in path:gmatch("[^/\\]+") do
    if part ~= "." and part ~= ".." and part:find("[ .]$") then
      return ("Windows would take another file for %q (a dot or blank at the end of a name)"):format(
        path
      )
    end
  end
  return nil
end

---Rename `from` to `to`, refusing to overwrite.
---@param from string
---@param to string
---@return boolean ok
---@return string|nil err
function M.rename(from, to)
  local wrong = not_that_file(from)
  if wrong then return false, wrong end
  -- lstat: a link whose target is gone is something to overwrite, too
  if vim.uv.fs_lstat(to) and not case_only(from, to) then return false, "exists: " .. to end
  -- Looked up before the move: the path is gone afterwards.
  -- Without that nothing is renamed: a buffer that is missed would write the old file again.
  local buffers, reason = require("pickers.needs_lib").load("lib.nvim.fs.moved_buffers")
  if not buffers then return false, reason end
  local plan = vim.tbl_filter(function(item)
    return vim.api.nvim_buf_is_loaded(item.buf)
  end, buffers.plan(from, to))
  local ok, err = vim.uv.fs_rename(from, to)
  if not ok then return false, tostring(err) end
  -- A buffer showing the old path, or a file below a renamed folder, follows it.
  for _, left in ipairs((buffers.follow(plan))) do
    notify.warn("rename: " .. left.text)
  end
  changed("rename", to)
  return true, nil
end

---Delete `path` (a file, or a directory recursively), via fileops'
---`delete_path` when present (trash-aware there), `vim.fn.delete` otherwise.
---@param path string
---@return boolean ok
---@return string|nil err
function M.delete(path)
  local fo = fileops()
  if fo and type(fo.delete_path) == "function" then
    local ok, msg = fo.delete_path(path, {})
    return ok ~= false, ok and nil or msg
  end
  local wrong = not_that_file(path)
  if wrong then return false, wrong end
  local rc = vim.fn.delete(path, "rf")
  if rc ~= 0 then return false, "could not delete " .. path end
  changed("delete", path)
  return true, nil
end

-- ── the picker ───────────────────────────────────────────────────────────────

---@internal
---A second list over the plain entries of `dir`, for rename/delete.
---@param dir string
---@param prompt string
---@param engine_mod table
---@param cb fun(entry: Pickers.BrowseEntry)
local function pick_entry(dir, prompt, engine_mod, cb)
  local items = {}
  for _, e in ipairs(M.entries(dir, { actions = false })) do
    if e.kind == "dir" or e.kind == "file" then items[#items + 1] = e end
  end
  if #items == 0 then
    notify.info("nothing in " .. dir)
    return
  end
  engine_mod.pick_item({ prompt = prompt, items = items, on_select = cb })
end

---@internal
---The modification time of `path`, read here: the identity of an older lib.nvim leaves it out for a folder.
---@param path string
---@return { sec: integer, nsec: integer }|nil
local function mtime_of(path)
  local st = vim.uv.fs_lstat(path)
  return st and st.mtime
end

---@internal
---Whether the folder `path` holds what it held when `was` was read, as far as its modification time tells: an entry
---that is added, removed or renamed directly in it changes it (not one deeper down, nor a file written in place).
---`lib.nvim.fs.trash.is_same` takes a folder with the same file number for the same, whatever came into it since.
---A time that cannot be read, or none, says nothing: then it is not the same.
---@param path string
---@param was { sec: integer, nsec: integer }|nil  # its `mtime_of` from before
---@return boolean
local function untouched(path, was)
  local is = mtime_of(path)
  return was ~= nil and is ~= nil and was.sec ~= 0 and was.sec == is.sec and was.nsec == is.nsec
end

---@internal
---@param entry Pickers.BrowseEntry
---@param opts Pickers.BrowseOpts
local function run_action(entry, opts)
  local dir = entry.path
  local reopen = function()
    M.open(dir, opts)
  end
  if entry.action == "new_file" then
    ask("New file in " .. dir .. ": ", nil, function(name)
      if not safe_name(name) then
        notify.error("new file: invalid name " .. name)
        return
      end
      if not M.new_file(dir .. "/" .. name) then
        notify.error("new file: could not create the folder of " .. name)
      end
    end)
  elseif entry.action == "new_dir" then
    ask("New directory in " .. dir .. ": ", nil, function(name)
      if not safe_name(name) then
        notify.error("new directory: invalid name " .. name)
        return
      end
      if not M.new_dir(dir .. "/" .. name) then
        notify.error("new directory: could not create " .. name)
      end
      reopen()
    end)
  elseif entry.action == "rename" then
    pick_entry(dir, "Rename which?", opts.engine_mod, function(e)
      ask("Rename to: ", e.text:gsub("/$", ""), function(name)
        if not safe_name(name) then
          notify.error("rename: invalid name " .. name)
          reopen()
          return
        end
        local ok, err = M.rename(e.path, dir .. "/" .. name)
        if not ok then notify.error("rename: " .. tostring(err)) end
        reopen()
      end)
    end)
  elseif entry.action == "delete" then
    pick_entry(dir, "Delete which?", opts.engine_mod, function(e)
      -- What the question is about: a checkout or a sync can put something else there while it is open, and the
      -- delete goes by name (a folder with all that is in it).
      local trash, reason = require("pickers.needs_lib").load("lib.nvim.fs.trash")
      if not (trash and trash.identity) then
        notify.error(
          "delete: not deleted: "
            .. (reason or "needs a newer lib.nvim (lib.nvim.fs.trash.identity)")
        )
        reopen()
        return
      end
      local seen, written = trash.identity(e.path), mtime_of(e.path)
      if not seen then
        notify.error("delete: it is not there any more: " .. e.path)
        reopen()
        return
      end
      local function answered(accepted)
        if accepted and not trash.is_same(e.path, seen) then
          notify.error(
            "delete: not deleted: "
              .. e.path
              .. " is not what the question was about any more (replaced, written to or gone)"
          )
        elseif accepted and seen.type == "directory" and not untouched(e.path, written) then
          notify.error(
            "delete: not deleted: what is in "
              .. e.path
              .. " changed since the question (or its modification time cannot be read)"
          )
        elseif accepted then
          local ok, err = M.delete(e.path)
          if not ok then notify.error("delete: " .. tostring(err)) end
        end
        reopen()
      end
      local question = "Delete " .. e.path .. "?"
      require("lib.nvim.ui.dialog").yesno(question, "delete", answered, { kind = "danger" })
    end)
  end
end

---Open the browser at `dir` (default: the cwd) on `opts.engine_mod`
---(default: the resolved engine).
---@param dir string|nil
---@param opts Pickers.BrowseOpts|nil
function M.open(dir, opts)
  opts = opts or {}
  opts.engine_mod = opts.engine_mod or require("pickers.engines").load()
  if not opts.engine_mod then return end
  dir = norm(dir or vim.uv.cwd() or vim.fn.getcwd())
  local items = M.entries(dir, opts)
  if #items == 0 then
    notify.warn("not a readable directory: " .. dir)
    return
  end
  opts.engine_mod.pick_item({
    prompt = "Browse " .. vim.fn.fnamemodify(dir, ":~"),
    items = items,
    on_select = function(entry)
      if type(entry) ~= "table" then return end
      if entry.kind == "dir" or entry.kind == "up" then
        M.open(entry.path, opts)
      elseif entry.kind == "file" then
        require("pickers.engines.literal").edit(entry.path)
      elseif entry.kind == "action" then
        run_action(entry, opts)
      end
    end,
  })
end

return M
