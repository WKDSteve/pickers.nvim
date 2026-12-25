---@module 'pickers.smart.search'
-- handrolled-ok: a retry stamp for a missing tool lookup, not a throttle
---@brief Runs fd (files) + rg (grep) for one query and returns raw candidates.
---@description
--- Written as straight-line code, but it never makes the editor wait: the engines run it as a job
--- (`pickers.smart.job`, through `pickers.smart.live`), where every process run and every wait for a
--- listing suspends the job until the process exits; the next keystroke cancels it. Called directly
--- (no job) the same code waits for the exit callback with `vim.wait`.
---
--- The two halves deliberately mirror the existing single-purpose actions so
--- "smart" covers the same ground as running them separately:
---   * files half → honours cfg.find (hidden/no_ignore/follow/exclude), like
---     pickers.actions.files. See `M.fd_args`.
---   * grep  half → always --hidden --no-ignore-vcs --smart-case (+ any
---     source.additional_args), exactly like pickers.engines.*.live_grep;
---     `find.exclude` is honoured too (the other find.* flags don't apply,
---     same as live_grep). See `M.rg_args`.
---
--- The files half lists every root ONCE (`lib.nvim.fs.fast`: the file helper, `fd`, `rg`, Lua; the
--- picker starts it with `prefetch` when it opens) and filters that list in Lua on each keystroke,
--- the way `fd` applies its pattern: to the file name, smart-case, `.` any character. A query that
--- only a regex engine can answer (`[`, `*`, `|`, `/` ...) still runs `fd` for that keystroke. A list
--- is reused for LIST_TTL_MS, so a picker opened again soon starts at once.
---
--- `fd_args`/`rg_args` are exported (rather than kept local) purely so they
--- are unit-testable as pure functions -- both run through `vim.system`
--- with an argv list (no shell), so exclude globs are passed raw/unescaped
--- here, unlike `pickers.engines.fzf`'s shell-string `rg_opts`.

local M = {}

local uv = vim.uv or vim.loop
local spawn_env = require("lib.nvim.cross.run.env")
local job = require("pickers.smart.job")
local score = require("pickers.smart.score")

---Seconds before a tool that was not found is looked up on PATH again.
local TOOL_RETRY_S = 30
---@type table<string, number>  lookup key -> hrtime (s) of its last from-scratch retry
local tool_retry_at = {}

---First executable found among `names` (a name or a list), or nil. Through
---lib.nvim's memoised lookup: a PATH walk costs milliseconds on Windows and this
---runs on every keystroke. That memo also remembers "not installed" for the
---whole session, so a miss is re-checked from scratch at most once per
---TOOL_RETRY_S (per lookup key, not shared between tools): a tool installed
---while nvim runs is picked up without a restart, and a really missing one
---costs one PATH walk per window, not one per keystroke.
---@param names string|string[]
---@return string|nil
function M.find_tool(names)
  local exe = require("lib.nvim.cross.executable")
  local found = exe.find(names)
  if found then return found end
  local key = type(names) == "table" and table.concat(names, "|") or names
  local now = uv.hrtime() / 1e9
  local last = tool_retry_at[key]
  if last and now - last < TOOL_RETRY_S then return nil end
  tool_retry_at[key] = now
  for _, name in ipairs(type(names) == "table" and names or { names }) do
    exe.clear(name)
  end
  return exe.find(names)
end

---Forget the retry stamps, so the next miss looks the tool up again at once
---(tests, and a manual refresh).
function M.reset_tool_retry()
  tool_retry_at = {}
end

---@internal
---@param names string[]
---@return string|nil
local function first_exe(names)
  return M.find_tool(names)
end

---Seconds before the same problem message is shown again.
local REPORT_EVERY_S = 10
local last_msg, last_at = nil, 0

---Show the first problem of a run (ERR-11: a broken fd/rg run, or a prompt that
---was refused, must not look like zero matches), at most once per
---REPORT_EVERY_S for the same message so typing does not flood the screen. The
---engine adapters only read a core's items, so the cores call this themselves.
---@param problems string[]|nil
function M.report(problems)
  local msg = problems and problems[1]
  if not msg then return end
  local now = uv.hrtime() / 1e9
  if msg == last_msg and now - last_at < REPORT_EVERY_S then return end
  last_msg, last_at = msg, now
  vim.schedule(function()
    require("lib.nvim.notify").create("[pickers.search]").warn(msg)
  end)
end

---Forget the notification throttle (tests, and a manual refresh).
function M.reset_report()
  last_msg, last_at = nil, 0
end

-- ── one listing per root, filtered per keystroke ───────────────────────────

---How long a listing of a root is reused (ms).
M.LIST_TTL_MS = 15000

---False: every keystroke runs fd as before. `vim.g.pickers_smart_listing = false` before the first
---search turns it off (a fallback; the specs that stub fd per keystroke use it).
M.LISTING = vim.g.pickers_smart_listing ~= false

---@class Pickers.Smart.Listing
---@field root string       the root as the caller spelled it (normalized)
---@field rels string[]     paths relative to the root, `/`-separated
---@field names string[]    the file names (same index), for the pattern
---@field lower string[]    the file names lower-cased (smart-case)
---@field folded boolean|nil  letters outside ASCII in `lower` are lower-cased, too
---@field done boolean
---@field ok boolean
---@field at number         hrtime (ms) the listing started
---@field waiters fun()[]   called once when the listing is done

---@type table<string, Pickers.Smart.Listing>
local listings = {}

---@param root string
---@param find Pickers.FindOpts
---@return string
local function listing_key(root, find)
  local exclude = vim.deepcopy(find.exclude or {})
  table.sort(exclude)
  return table.concat({
    root,
    tostring(find.hidden == true),
    tostring(find.no_ignore == true),
    tostring(find.follow == true),
    table.concat(exclude, "\1"),
  }, "\0")
end

---What `fd_args` gives fd, as `lib.nvim.fs.fast.list` options.
---@param find Pickers.FindOpts
---@return table
function M.list_opts(find)
  return {
    hidden = find.hidden == true,
    ignore = find.no_ignore and "none" or "gitignore",
    follow = find.follow == true,
    exclude = find.exclude or {},
  }
end

---The listing of `root` for `find`: a fresh one is started when there is none or it is older than
---LIST_TTL_MS; it fills in while the caller goes on.
---@param root string  normalized
---@param find Pickers.FindOpts
---@return Pickers.Smart.Listing
function M.listing(root, find)
  local key = listing_key(root, find)
  local now = uv.hrtime() / 1e6
  local hit = listings[key]
  if hit and (not hit.done or now - hit.at < M.LIST_TTL_MS) then return hit end
  local fast = require("lib.nvim.fs.fast")
  local entry = {
    root = root,
    rels = {},
    names = {},
    lower = {},
    done = false,
    ok = false,
    at = now,
    waiters = {},
  }
  listings[key] = entry
  -- A tool may print the root as given or resolved (`fd --absolute-path` follows a link in it: on macOS
  -- the temp folder `/var/...` is `/private/var/...`): cut whichever of the two the path starts with.
  local prefixes = {}
  for _, spelled in ipairs({ root, uv.fs_realpath(root) }) do
    local p = fast.norm(spelled)
    prefixes[#prefixes + 1] = p:sub(-1) == "/" and p or (p .. "/")
  end
  ---@param path string
  ---@return string
  local function relative(path)
    for _, p in ipairs(prefixes) do
      if path:sub(1, #p) == p then return path:sub(#p + 1) end
    end
    return path
  end
  fast.list(root, M.list_opts(find), function(paths)
    for _, path in ipairs(paths) do
      local rel = relative(path)
      local name = rel:match("[^/]+$") or rel
      local i = #entry.rels + 1
      entry.rels[i] = rel
      entry.names[i] = name
      entry.lower[i] = name:lower()
    end
  end, function(ok)
    entry.done, entry.ok = true, ok
    local waiters = entry.waiters
    entry.waiters = {}
    for _, wake in ipairs(waiters) do
      wake()
    end
  end)
  return entry
end

---Wait up to `timeout` ms for `entry` to be done, without blocking the editor inside a job
---(`pickers.smart.job.await`).
---@param entry Pickers.Smart.Listing
---@param timeout integer
function M.wait_listing(entry, timeout)
  if entry.done then return end
  job.await(function(done)
    if entry.done then return done() end
    local timer = vim.defer_fn(done, timeout)
    entry.waiters[#entry.waiters + 1] = function()
      if not timer:is_closing() then
        timer:stop()
        timer:close()
      end
      done()
    end
  end, timeout)
end

---Start listing every root, so the first keystroke finds the list (ready or on its way).
---@param roots string[]|nil
---@param find Pickers.FindOpts|nil
function M.prefetch(roots, find)
  if not M.LISTING then return end
  for _, root in ipairs(roots or { uv.cwd() or "." }) do
    pcall(M.listing, vim.fs.normalize(root, { expand_env = false }), find or {})
  end
end

---Forget every listing (tests, and a manual refresh).
function M.clear_listings()
  listings = {}
end

---The Lua pattern for an fd query, or nil when only a regex engine can answer it. fd matches its
---pattern against the file name, unanchored; `.` is any character in both; smart-case: an upper-case
---letter makes it case-sensitive.
---@param query string
---@return string|nil pattern
---@return boolean ignore_case
function M.fd_pattern(query)
  if query:find("[%[%]%(%)%*%+%?{}|%^%$\\/]") then return nil, false end
  local ignore_case = score.fold(query) == query
  local pattern = query:gsub("[%-%%]", "%%%0")
  return pattern, ignore_case
end

---The files of a listing whose name matches `query` as fd would match it, waiting up to `timeout` ms
---for a listing still on its way. Nil when `query` needs fd itself.
---@param root string  normalized
---@param find Pickers.FindOpts
---@param query string
---@param timeout integer
---@return Pickers.Smart.File[]|nil files
---@return string|nil problem
function M.listed(root, find, query, timeout)
  local pattern, ignore_case = M.fd_pattern(query)
  if not pattern then return nil end
  local entry = M.listing(root, find)
  M.wait_listing(entry, timeout)
  local problem
  if not entry.done then
    problem = "listing "
      .. root
      .. " took longer than "
      .. timeout
      .. " ms -- results may be truncated"
  elseif not entry.ok then
    problem = "listing " .. root .. " failed -- results may be truncated"
  end
  if ignore_case and not entry.folded then
    -- the listing arrives in a fast event, where only ASCII letters could be folded
    entry.folded = entry.done
    for i, name in ipairs(entry.names) do
      if name:find("[\128-\255]") then entry.lower[i] = score.fold(name) end
    end
  end
  local names = ignore_case and entry.lower or entry.names
  local files = {} ---@type Pickers.Smart.File[]
  for i, name in ipairs(names) do
    if pattern == "" or name:find(pattern) then
      local rel = entry.rels[i]
      files[#files + 1] = { path = rel, root = root, abspath = M.join_root(root, rel) }
    end
  end
  return files, problem
end

---Characters cmd.exe interprets inside an argument.
M.CMD_META = '[&|<>%^%%!"]'

---True when `name` resolves to a `.cmd`/`.bat` shim: its command line then goes
---through cmd.exe, which interprets `& | < > ^ % !` and quotes in ANY argument.
---npm puts a shell script without extension beside `fd.cmd`, and the lookup may name that one: Windows cannot
---start it, and whoever looks again with another 'shell' gets the `.cmd`. So the file beside it decides, unless
---an `.exe` is there too.
---@param name string
---@return boolean
function M.is_cmd_shim(name)
  local path = require("lib.nvim.cross.executable").path(name)
  if not path then return false end
  local lower = path:lower()
  if lower:match("%.cmd$") or lower:match("%.bat$") then return true end
  if lower:match("%.[^./\\]*$") or not require("lib.nvim.cross.platform.is_windows")() then
    return false
  end
  local function beside(ext)
    return vim.uv.fs_stat(path .. ext) ~= nil
  end
  return not (beside(".com") or beside(".exe")) and (beside(".cmd") or beside(".bat"))
end

---A problem message when `text` would be interpreted by cmd.exe on its way to
---`tool` (a .cmd/.bat shim), else nil. Such a prompt is refused, not passed on.
---@param tool string
---@param text string
---@param what string|nil  what `text` is, for the message (default: "a pattern")
---@return string|nil
function M.shim_refusal(tool, text, what)
  if text:find(M.CMD_META) and M.is_cmd_shim(tool) then
    local binary = tool == "fdfind" and "fd" or tool -- the Debian alias has no .exe
    return tool
      .. " is a .cmd/.bat shim: "
      .. (what or "a pattern")
      .. ' containing & | < > ^ % ! or " cannot be '
      .. "passed to it safely (install "
      .. binary
      .. ".exe)"
  end
  return nil
end

---Forward-slash form of a path printed by fd/rg, without the `./` prefix some
---versions emit. A pure string transform on purpose: `vim.fs.normalize` also
---expands a leading `~` and `$VAR`, which would rewrite real file names such as
---`~$report.docx` (Office lock files) into a different, non-existent path.
---Backslashes are only separators on Windows; on POSIX they are legal file-name
---characters and are left alone.
---@param p string
---@return string
function M.unify_path(p)
  local s = p
  if require("lib.nvim.cross.platform.is_windows")() then
    s = require("lib.nvim.cross.fs.separators.unify_slashes")(p)
  end
  s = s:gsub("^%./", "")
  return s
end

---Join a (normalised) search root and a relative path without doubling the
---separator: a drive root arrives as `C:/`, which `root .. "/" .. rel` would turn
---into `C://rel`.
---@param root string
---@param rel string
---@return string
function M.join_root(root, rel)
  return (root:gsub("/+$", "")) .. "/" .. rel
end

---Build the fd argument list from find flags.
---@param find Pickers.FindOpts
---@param query string
---@return string[]
function M.fd_args(find, query)
  local args = { "--type", "f", "--color", "never", "--exclude", ".git" }
  if find.hidden then args[#args + 1] = "--hidden" end
  if find.no_ignore then args[#args + 1] = "--no-ignore" end
  if find.follow then args[#args + 1] = "--follow" end
  for _, e in ipairs(find.exclude or {}) do
    args[#args + 1] = "--exclude"
    args[#args + 1] = e
  end
  -- fd treats a bare positional as a regex matched against the path; an empty
  -- query lists everything (file-picker feel on an empty prompt).
  if query ~= "" then args[#args + 1] = query end
  return args
end

---Build the rg argument list (vimgrep format). Mirrors live_grep's flags.
---@param find Pickers.FindOpts  only `.exclude` is honoured (rest is hardcoded below)
---@param extra string[]|nil  source.additional_args
---@param query string
---@return string[]
function M.rg_args(find, extra, query)
  local args = {
    "--vimgrep",
    "--color",
    "never",
    "--smart-case",
    "--hidden",
    "--no-ignore-vcs",
    "--max-columns",
    "500",
    "-g",
    "!.git",
  }
  for _, e in ipairs((find or {}).exclude or {}) do
    args[#args + 1] = "-g"
    args[#args + 1] = "!" .. e
  end
  vim.list_extend(args, extra or {})
  args[#args + 1] = "--"
  args[#args + 1] = query
  return args
end

---Build the rg argument list for "which files contain `pattern`" (one path per
---line, no line numbers). Same flags as `rg_args`; used by pickers.filegrep to
---AND several `grep=` patterns together.
---@param find Pickers.FindOpts  only `.exclude` is honoured
---@param extra string[]|nil  source.additional_args
---@param pattern string
---@return string[]
function M.rg_files_args(find, extra, pattern)
  local args = {
    "--files-with-matches",
    "--color",
    "never",
    "--smart-case",
    "--hidden",
    "--no-ignore-vcs",
    "-g",
    "!.git",
  }
  for _, e in ipairs((find or {}).exclude or {}) do
    args[#args + 1] = "-g"
    args[#args + 1] = "!" .. e
  end
  vim.list_extend(args, extra or {})
  args[#args + 1] = "--"
  args[#args + 1] = pattern
  return args
end

---Classify a finished (or failed) `vim.system` run as a problem string, or
---nil for a normal outcome -- including a tool's own "no matches" exit code,
---which is not an error. Lets `M.collect` tell "empty because nothing
---matched" apart from "empty (or truncated) because the run itself broke"
---(ERR-11): a killed-at-timeout or non-zero run currently looks identical to
---a real zero-match query to every caller above this function.
---@internal
---@param tool string
---@param root string
---@param ok boolean               false when the process could not be started (`res` is the error)
---@param res vim.SystemCompleted|nil
---@param benign_code integer|nil  an extra exit code that is not an error (rg: 1 = no matches)
---@return string|nil
function M.classify_run(tool, root, ok, res, benign_code)
  if not ok then return tool .. " failed to run in " .. root .. ": " .. tostring(res) end
  if not res then return tool .. " produced no result in " .. root end
  if res.signal and res.signal ~= 0 then
    return tool
      .. " was killed (signal "
      .. res.signal
      .. ") in "
      .. root
      .. " -- results may be truncated"
  end
  if res.code ~= 0 and res.code ~= benign_code then
    return tool .. " exited " .. res.code .. " in " .. root
  end
  return nil
end

---Run fd + rg across every root and return the merged raw candidates.
---@param opts { roots: string[], query: string, find: Pickers.FindOpts, additional_args?: string[], timeout?: integer }
---@return Pickers.Smart.File[] files, Pickers.Smart.Grep[] greps, string[] problems  Empty `problems` means every run finished cleanly (an empty `files`/`greps` is then a real "no matches", not a broken run) -- see `classify_run`.
function M.collect(opts)
  local roots = opts.roots or { uv.cwd() or "." }
  local query = opts.query or ""
  local find = opts.find or {}
  local timeout = opts.timeout or 3000

  local fd = first_exe({ "fd", "fdfind" })
  local rg = first_exe({ "rg" })

  local files = {} ---@type Pickers.Smart.File[]
  local greps = {} ---@type Pickers.Smart.Grep[]
  local problems = {} ---@type string[]

  for _, root in ipairs(roots) do
    root = vim.fs.normalize(root, { expand_env = false })

    -- ── files: one listing, filtered here; fd only for a regex query ─────────
    local listed, list_problem
    if M.LISTING then
      listed, list_problem = M.listed(root, find, query, timeout)
      if list_problem then problems[#problems + 1] = list_problem end
      if listed then vim.list_extend(files, listed) end
    end
    local fd_refusal = not listed and fd and M.shim_refusal(fd, query)
    if fd_refusal then
      problems[#problems + 1] = fd_refusal
      fd = nil -- not for the remaining roots either: same prompt, same shim
    end
    if fd and not listed then
      local cmd = { fd }
      vim.list_extend(cmd, M.fd_args(find, query))
      local ok, res = job.system(cmd, spawn_env.apply({ cwd = root, text = true }), timeout)
      local problem = M.classify_run("fd", root, ok, res)
      if problem then problems[#problems + 1] = problem end
      if ok and res and res.stdout then
        for line in res.stdout:gmatch("[^\r\n]+") do
          local rel = M.unify_path(line) -- forward slashes on every OS
          files[#files + 1] = {
            path = rel,
            root = root,
            abspath = M.join_root(root, rel),
          }
        end
      end
    end

    -- ── grep (rg) ───────────────────────────────────────────────────────────
    -- Skip on an empty query: rg needs a pattern, and an empty prompt should
    -- behave like a file picker (files only), filling in once the user types.
    local rg_refusal = rg and query ~= "" and M.shim_refusal(rg, query)
    if rg_refusal then
      problems[#problems + 1] = rg_refusal
      rg = nil
    end
    if rg and query ~= "" then
      local cmd = { rg }
      vim.list_extend(cmd, M.rg_args(find, opts.additional_args, query))
      local ok, res = job.system(cmd, spawn_env.apply({ cwd = root, text = true }), timeout)
      -- rg's own exit code 1 means "ran fine, matched nothing" -- benign.
      local problem = M.classify_run("rg", root, ok, res, 1)
      -- Exit 2 WITH hits is a partial success (one unreadable file or dangling
      -- symlink in the tree): the hits stand, there is nothing to warn about.
      if
        problem
        and ok
        and res
        and res.code == 2
        and (res.signal == nil or res.signal == 0)
        and type(res.stdout) == "string"
        and res.stdout ~= ""
      then
        problem = nil
      end
      if problem then problems[#problems + 1] = problem end
      if ok and res and res.stdout then
        for line in res.stdout:gmatch("[^\r\n]+") do
          -- vimgrep: file:line:col:text
          local file, l, c, text = line:match("^(.-):(%d+):(%d+):(.*)$")
          if file then
            local rel = M.unify_path(file) -- forward slashes on every OS
            greps[#greps + 1] = {
              path = rel,
              root = root,
              abspath = M.join_root(root, rel),
              -- `(%d+)` guarantees digits, so neither conversion can fail and
              -- neither result is fractional.
              lnum = tonumber(l) --[[@as integer]],
              col = tonumber(c) --[[@as integer]],
              text = text,
            }
          end
        end
      end
    end
  end

  return files, greps, problems
end

return M
