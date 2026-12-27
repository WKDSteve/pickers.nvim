---@module 'pickers.sources.drives'
---@brief Source: all mount points / drive letters (cross-platform, TTL-cached).
---@description
--- Platform detection order:
---   1. lib.nvim.cross platform helpers (if available)
---   2. vim.fn.has("win32") / vim.fn.has("win64")
---   3. $WSLENV env var  →  WSL
---
--- Windows: PowerShell Get-PSDrive, fallback A-Z drive letter scan.
--- WSL:     /mnt/* directory scan.
--- POSIX:   df --output=fstype,target (GNU), else a fixed list.

local notify = require("lib.nvim.notify").create("[pickers.sources.drives]")
local spawn_env = require("lib.nvim.cross.run.env")

local M = {}

---@internal
---Run `cmd` and hand its stdout to `cb`, without blocking the UI thread.
---
---`lib.nvim.cross.run_argv.run_blocking_captured` takes no opts (no env
---support), so `Get-PSDrive`/`df` are run through `vim.system` directly with
---a completed env (PATH + session vars) instead — neither binary is exotic,
---but a short PATH from a non-login-shell start would still miss `df` on a
---minimal $PATH, and Windows PowerShell least of all should be assumed to be
---resolvable without it.
---
---This used to be `run_captured()`, blocking on `:wait()`. On Windows the
---command is PowerShell, whose startup alone costs several hundred
---milliseconds — the whole `drives` scope froze Neovim before the picker even
---appeared. `M.get` was already callback-shaped, so making the discovery
---asynchronous did not change the module's public surface at all.
---
---Falls back to `run_argv` (and, transitively, `vim.fn.system`) on
---Neovim < 0.10, matching the module's own fallback convention.
---@param cmd string[]
---@param cb fun(output: string)
local function run_captured(cmd, cb)
  if not vim.system then
    local _, out = require("lib.nvim.cross.run_argv").run_blocking_captured(cmd)
    cb(out or "")
    return
  end

  local opts = spawn_env.apply({ text = true })
  vim.system(require("pickers.start_argv")(cmd, { env = opts.env }), opts, function(obj)
    -- vim.system callbacks run off the main loop; everything downstream calls
    -- vim.fn.isdirectory and eventually opens a picker.
    vim.schedule(function()
      -- A process a signal ended (`code = 0, signal = N`) has listed a part of the mounts: that
      -- part would be cached as all of them. Without output the caller takes its fixed list.
      local killed = obj and (obj.signal or 0) ~= 0
      cb((obj and not killed and obj.stdout) or "")
    end)
  end)
end

-- A session-length cache would leave a drive plugged in (or removed) mid-
-- session invisible until Neovim restarts -- PERF-42 requires a defined
-- invalidation point. A TTL re-probes periodically instead of caching
-- forever, while still sparing a PowerShell/df spawn on every
-- `:Pickers drives` call within that window.
local DRIVES_CACHE_TTL_SECONDS = 60
local _cache_ns = require("lib.nvim.cache.memory").namespace(
  "pickers.nvim.drives",
  { ttl = DRIVES_CACHE_TTL_SECONDS }
)

-- ── Platform detection ────────────────────────────────────────────────────────

---@internal
---Detect Windows via lib.nvim.cross platform helpers, falling back to `vim.fn.has`.
---@return boolean
local function is_windows()
  local ok, m = pcall(require, "lib.nvim.cross.platform.is_windows")
  if ok and type(m) == "function" then return m() end
  if ok and type(m) == "table" and type(m.check) == "function" then return m.check() end
  return vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1
end

---@internal
---Detect WSL via lib.nvim.cross platform helpers, falling back to `$WSLENV` /
---`/proc/version`.
---@return boolean
local function is_wsl()
  local ok, m = pcall(require, "lib.nvim.cross.platform.is_wsl")
  if ok and type(m) == "function" then return m() end
  if ok and type(m) == "table" and type(m.check) == "function" then return m.check() end
  if vim.env.WSLENV then return true end
  local ok2, lines = pcall(vim.fn.readfile, "/proc/version")
  return ok2 and lines and lines[1] and lines[1]:lower():find("microsoft", 1, true) ~= nil
end

-- ── Root discovery ────────────────────────────────────────────────────────────

---@internal
---Windows mount points via `Get-PSDrive`, falling back to an A-Z drive-letter scan.
---@param cb fun(roots: string[])
local function windows_roots(cb)
  run_captured({
    "powershell",
    "-NoProfile",
    "-Command",
    "Get-PSDrive -PSProvider FileSystem | Select -ExpandProperty Root",
  }, function(out)
    local roots = {}
    for line in (out or ""):gmatch("[^\r\n]+") do
      local r = line:match("^%s*(.-)%s*$")
      if r and r ~= "" then
        r = r:gsub("[/\\]+$", "\\")
        if vim.fn.isdirectory(r) == 1 then roots[#roots + 1] = r end
      end
    end
    -- Fallback: brute-force drive letter scan
    if #roots == 0 then
      for byte = string.byte("A"), string.byte("Z") do
        local d = string.char(byte) .. ":\\"
        if vim.fn.isdirectory(d) == 1 then roots[#roots + 1] = d end
      end
    end
    cb(roots)
  end)
end

---@internal
---WSL mount points: existing `/mnt/<letter>` directories.
---@return string[]
local function wsl_roots()
  local dirs = {}
  for letter in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do
    local p = "/mnt/" .. letter
    if vim.fn.isdirectory(p) == 1 then dirs[#dirs + 1] = p end
  end
  return dirs
end

---@internal
---File systems that hold no files of the user.
local PSEUDO_FS = {
  autofs = true,
  binfmt_misc = true,
  bpf = true,
  cgroup = true,
  cgroup2 = true,
  configfs = true,
  debugfs = true,
  devpts = true,
  devtmpfs = true,
  efivarfs = true,
  fusectl = true,
  hugetlbfs = true,
  mqueue = true,
  overlay = true,
  proc = true,
  pstore = true,
  ramfs = true,
  securityfs = true,
  squashfs = true,
  sysfs = true,
  tmpfs = true,
  tracefs = true,
}

---@internal
---POSIX mount points via GNU `df`, falling back to a fixed candidate list
---(/, /Volumes, /media, /mnt) where `df` does not know `--output` (macOS, BusyBox).
---A mount below another one of the list is left out: the search of the upper one
---reaches it, and its files would be listed twice.
---@param cb fun(dirs: string[])
local function posix_roots(cb)
  -- no `-P`: GNU df refuses it together with `--output`
  run_captured({ "df", "--output=fstype,target" }, function(out)
    local mounts = {}
    local lines = vim.split(out or "", "\r?\n")
    for i = 2, #lines do -- the first line is the header
      local fstype, p = lines[i]:match("^%s*(%S+)%s+(/.-)%s*$")
      -- "/" stays whatever it is: in a container it is an overlay
      if p and (p == "/" or not PSEUDO_FS[fstype]) and vim.fn.isdirectory(p) == 1 then
        mounts[#mounts + 1] = p
      end
    end
    table.sort(mounts)
    local dirs = {}
    for _, p in ipairs(mounts) do
      local below = false
      for _, upper in ipairs(dirs) do
        local prefix = upper == "/" and "/" or (upper .. "/")
        below = below or p == upper or vim.startswith(p, prefix)
      end
      if not below then dirs[#dirs + 1] = p end
    end
    if #dirs == 0 then
      for _, p in ipairs({ "/", "/Volumes", "/media", "/mnt" }) do
        if vim.fn.isdirectory(p) == 1 then dirs[#dirs + 1] = p end
      end
    end
    cb(dirs)
  end)
end

---@internal
---Resolve and cache the current platform's mount-point/drive roots.
---@see M.get
---@param cb fun(roots: string[])
local function get_roots(cb)
  local cached = _cache_ns.get("roots")
  if cached then
    cb(cached)
    return
  end

  local function done(raw)
    local deduped = require("lib.lua.tables").dedup_list(raw)
    _cache_ns.set("roots", deduped)
    cb(deduped)
  end

  if is_windows() then
    windows_roots(done)
  elseif is_wsl() then
    -- Pure directory probing, no process involved -- stays inline.
    done(wsl_roots())
  else
    posix_roots(done)
  end
end

-- ── Public API ────────────────────────────────────────────────────────────────

---Whether the current platform is native Windows (not WSL). Exported because
---`pickers.sources.system` needs to know when `"/"` does not mean "everything":
---on native Windows it is just the *current* drive's root, so a systemwide
---search rooted there silently searches one drive.
---@return boolean
function M.is_windows()
  return is_windows()
end

---Every mount point / drive letter for this platform, cached for
---`DRIVES_CACHE_TTL_SECONDS` (PERF-42). Asynchronous because discovery shells
---out (PowerShell on Windows, `df` on POSIX) -- see `run_captured`'s note on
---why that must not block.
---Exported so a source that needs a "search everything" root list does not
---have to duplicate the platform detection.
---@param cb fun(roots: string[])
function M.roots(cb)
  get_roots(cb)
end

---Force the next `M.roots()`/`M.get()` call to re-probe rather than serve
---the cached list, ahead of the TTL. No-op if nothing was cached yet.
function M.clear()
  _cache_ns.clear()
end

---The drive/mount-point source, as `pickers.sources` expects it.
---@param _cfg    Pickers.Config
---@param callback fun(source: Pickers.Source|nil)
function M.get(_cfg, callback)
  get_roots(function(roots)
    if #roots == 0 then
      notify.warn("No drive roots / mount points found")
      callback(nil)
      return
    end

    callback({
      roots = roots,
      prompt = "All Drives> ",
      -- Exclude noisy directories that would explode search time
      additional_args = {
        "-g",
        "!.git/",
        "-g",
        "!node_modules/",
        "-g",
        "!dist/",
        "-g",
        "!build/",
        "-g",
        "!target/",
        "-g",
        "!vendor/",
        "-g",
        "!.cache/",
      },
    })
  end)
end

return M
