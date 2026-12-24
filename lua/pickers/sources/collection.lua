---@module 'pickers.sources.collection'
---@brief Generic directory-collection source for :Pickers.
---@description
--- Behaviour depends on the collection spec's `prefix` field:
---   prefix = nil    → use `dir` directly as the picker root (no subdir-picker)
---   prefix = ""     → list ALL immediate subdirectories of `dir` via engine subpicker
---   prefix = "xyz-" → list only subdirs whose name starts with that prefix

local notify = require("lib.nvim.notify").create("[pickers.sources.collection]")

local M = {}

-- ── Helpers ───────────────────────────────────────────────────────────────────

---List immediate subdirectories, optionally filtered by prefix, .git presence
---and/or an exclude list of exact basenames.
---@internal
---@param dir      string
---@param prefix   string|nil   nil or "" = all dirs, "xyz-" = prefix match
---@param only_git boolean
---@param exclude  string[]|nil  exact basenames to hide
---@return string[]  absolute paths
---@return string|nil err  Set only when `fs_scandir` itself failed (permissions, a broken mount, an I/O error) -- distinguishes that from a genuinely empty result (ERR-11).
local function list_subdirs(dir, prefix, only_git, exclude)
  local stat = vim.uv.fs_stat(dir)
  if not stat or stat.type ~= "directory" then return {} end

  local handle, scandir_err = vim.uv.fs_scandir(dir)
  if not handle then return {}, scandir_err end

  local excluded = {}
  for _, name in ipairs(exclude or {}) do
    excluded[name] = true
  end

  local result = {}
  local plen = prefix and #prefix or 0

  while true do
    local name, etype = vim.uv.fs_scandir_next(handle)
    if not name then break end
    if etype == "directory" and not excluded[name] then
      local full = dir .. "/" .. name
      local ok_prefix = (not prefix or prefix == "") or name:sub(1, plen) == prefix
      local ok_git = (not only_git) or (vim.uv.fs_stat(full .. "/.git") ~= nil)
      if ok_prefix and ok_git then result[#result + 1] = full end
    end
  end

  return result
end

-- ── Public API ────────────────────────────────────────────────────────────────

---List immediate subdirectories, optionally filtered by prefix, .git presence
---and/or an exclude list. Exposed for callers that need the raw path list
---without going through the engine sub-picker (e.g. command-line completion).
---@param dir      string
---@param prefix   string|nil   nil or "" = all dirs, "xyz-" = prefix match
---@param only_git boolean
---@param exclude  string[]|nil  exact basenames to hide
---@return string[]  absolute paths
---@return string|nil err  See the internal `list_subdirs` -- set only on a real scan failure, not on a genuinely empty result.
function M.list_subdirs(dir, prefix, only_git, exclude)
  return list_subdirs(dir, prefix, only_git, exclude)
end

---Resolve a collection to a Pickers.Source and call `callback`.
---
--- For prefix=nil collections the callback fires synchronously.
--- For prefix collections the engine subpicker fires asynchronously.
---
---@param coll       Pickers.Collection
---@param _cfg       Pickers.Config   (reserved for future use)
---@param callback   fun(source: Pickers.Source|nil)
---@param engine_mod table   Engine with pick_item()
function M.get(coll, _cfg, callback, engine_mod)
  local dir = coll.dir
  if not dir or dir == "" then
    notify.error("[" .. (coll.name or "?") .. "] dir not set")
    callback(nil)
    return
  end

  local stat = vim.uv.fs_stat(dir)
  if not stat or stat.type ~= "directory" then
    notify.error("[" .. tostring(coll.name) .. "] directory not found: " .. dir)
    callback(nil)
    return
  end

  -- Direct-root collection (no subdir picker)
  if coll.prefix == nil then
    callback({
      roots = { vim.fs.normalize(dir, { expand_env = false }) },
      prompt = coll.name .. "> ",
      find = coll.find,
    })
    return
  end

  -- Subdir-picker collection
  local prefix = coll.prefix
  local plen = #prefix
  local only_git = coll.only_git == true
  local subdirs, scandir_err = list_subdirs(dir, prefix, only_git, coll.exclude)

  if #subdirs == 0 then
    if scandir_err then
      -- Scanning itself failed (permissions, a broken mount, an I/O error) --
      -- a real error, not "no matches", so it must not read like one (ERR-11).
      notify.error("[" .. coll.name .. "] could not scan " .. dir .. ": " .. scandir_err)
    else
      local info = (prefix == "") and "no subdirs found"
        or ("no subdirs with prefix '" .. prefix .. "' found")
      notify.warn("[" .. coll.name .. "] " .. info .. " in: " .. dir)
    end
    callback(nil)
    return
  end

  -- Build display labels (strip prefix from basename)
  local labels = {}
  for i, path in ipairs(subdirs) do
    local basename = vim.fn.fnamemodify(path, ":t")
    labels[i] = (plen > 0) and basename:sub(plen + 1) or basename
  end

  engine_mod.pick_item({
    prompt = coll.name .. "> ",
    items = labels,
    on_select = function(label)
      for i, l in ipairs(labels) do
        if l == label then
          callback({
            roots = { vim.fs.normalize(subdirs[i], { expand_env = false }) },
            prompt = label .. "> ",
            find = coll.find,
          })
          return
        end
      end
      callback(nil)
    end,
  })
end

return M
