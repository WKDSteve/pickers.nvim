---@module 'pickers.engines.fzf'
---@brief fzf-lua adapter — implements the pickers engine interface.
---@description
--- Interface contract (all methods that pickers.nvim calls on an engine):
---   available()        → boolean
---   pick_files(opts)   → nil
---   live_grep(opts)    → nil
---   smart(opts)        → nil   (combined grep + find, the `smart` action)
---   pick_item(opts)    → nil   (used by repos / collection sources)
---   pick_dir(opts)     → nil   (used by folder source)
---
--- Escape behaviour (double-escape to close):
---   fzf runs inside a Neovim terminal buffer.  A terminal-mode <Esc> keymap
---   is injected via winopts.on_create BEFORE fzf reads stdin, so Neovim
---   intercepts the key first:
---     1st <Esc>  (t-mode)  →  <C-\><C-n>  →  Normal mode of the fzf buffer
---     2nd <Esc>  (n-mode)  →  <C-c> to fzf  →  fzf aborts, fzf-lua closes the window

local notify = require("lib.nvim.notify").create("[pickers.engines.fzf]")

local M = {}

-- ── Double-escape helper ─────────────────────────────────────────────────────

---How long a report waits for the end of terminal mode at most.
---@internal
local TERMINAL_WAIT_MS = 500

---`fn`, but not before terminal mode is over. fzf-lua calls its actions with the window of fzf gone and the mode of
---its terminal still on; the end of that mode takes the Insert mode with it that a caller has started by then.
---@internal
---@param fn function|nil
---@return function|nil
function M.after_terminal(fn)
  if not fn then return nil end
  return function(...)
    if vim.api.nvim_get_mode().mode ~= "t" then return fn(...) end
    local args, n, done, autocmd = { ... }, select("#", ...), false, nil
    local function run()
      if done then return end
      done = true
      pcall(vim.api.nvim_del_autocmd, autocmd)
      fn(unpack(args, 1, n))
    end
    autocmd = vim.api.nvim_create_autocmd("ModeChanged", {
      pattern = "t:*",
      once = true,
      desc = "pickers.nvim: tell the choice of a closed fzf list",
      callback = vim.schedule_wrap(run),
    })
    -- the user is in another terminal by now: told all the same
    vim.defer_fn(run, TERMINAL_WAIT_MS)
  end
end

---A `pick_item` call whose reports wait for the end of terminal mode.
---@internal
---@param opts Pickers.PickItemOpts
---@return Pickers.PickItemOpts
local function told_after_terminal(opts)
  local keys = {}
  for i, key in ipairs(opts.keys or {}) do
    keys[i] = vim.tbl_extend("force", key, { run = M.after_terminal(key.run) })
  end
  return setmetatable({
    on_select = M.after_terminal(opts.on_select),
    on_cancel = M.after_terminal(opts.on_cancel),
    keys = keys,
  }, { __index = opts })
end

---How long fzf gets to abort before its window is closed regardless.
---@internal
local ABORT_WAIT_MS = 500

---Injected into winopts.on_create for every fzf-lua call.
---Sets buffer-local t-mode and n-mode <Esc> keymaps on the fzf terminal buffer
---so that the first <Esc> goes to Normal mode (without aborting fzf) and the
---second <Esc> aborts fzf, which closes the picker the way fzf-lua expects.
---
---The abort goes to fzf itself (<C-c>, its own key for it): closing the window under it left fzf-lua believing
---the picker was still open, and the next one then stayed on the screen after an action had run.
---@internal
local function setup_double_esc()
  local buf = vim.api.nvim_get_current_buf()

  -- t-mode: intercept <Esc> before fzf sees it → exit terminal mode
  vim.keymap.set("t", "<Esc>", "<C-\\><C-n>", {
    buffer = buf,
    silent = true,
    nowait = true,
  })

  -- n-mode: second <Esc> → fzf aborts and fzf-lua cleans up after it
  vim.keymap.set("n", "<Esc>", function()
    local win = vim.api.nvim_get_current_win()
    local channel = vim.bo[buf].channel -- 0 without a terminal
    local sent = channel > 0 and pcall(vim.api.nvim_chan_send, channel, "\3")
    -- fzf did not answer (ctrl-c bound to something else, no job): the window goes all the same
    vim.defer_fn(function()
      if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then return end
      local ok, err = pcall(vim.api.nvim_win_close, win, true)
      if not ok then notify.debug("win_close error (already closed?): " .. tostring(err)) end
    end, sent and ABORT_WAIT_MS or 0)
  end, {
    buffer = buf,
    silent = true,
    nowait = true,
  })
end

-- ── Other helpers ────────────────────────────────────────────────────────────

---@internal
---@return string|nil  "fd" | "fdfind" | nil
local function fd_exec()
  if require("pickers.installed")("fd") then return "fd" end
  if require("pickers.installed")("fdfind") then return "fdfind" end
  return nil
end

---Build the fd option string (everything after `fd`, before any path args) from
---the user's find flags. Reused for single-root fd_opts and multi-root cmd.
---@internal
---@param find Pickers.FindOpts|nil
---@return string
local function fd_opts_string(find)
  local f = find or {}
  local parts = { "--color=never", "--type", "f", "--exclude", ".git" }
  if f.hidden then parts[#parts + 1] = "--hidden" end
  if f.no_ignore then parts[#parts + 1] = "--no-ignore" end
  if f.follow then parts[#parts + 1] = "--follow" end
  if type(f.exclude) == "table" then
    for _, g in ipairs(f.exclude) do
      parts[#parts + 1] = "--exclude"
      parts[#parts + 1] = vim.fn.shellescape(g)
    end
  end
  return table.concat(parts, " ")
end

---Build a shell-safe fd command string for multi-root file listing.
---@internal
---@param roots string[]
---@param find  Pickers.FindOpts|nil
---@return string
local function multi_root_cmd(roots, find)
  local fd = fd_exec() or "fd"
  -- the `.` is the pattern: without one fd takes the first folder for it
  -- cmd.exe looks in the current folder first: the program by its full path, quoted
  local program = require("pickers.start_argv")({ fd })[1]
  if program ~= fd then program = vim.fn.shellescape(program) end
  local parts = { program, fd_opts_string(find), "." }
  for _, r in ipairs(roots) do
    parts[#parts + 1] = vim.fn.shellescape(r)
  end
  return table.concat(parts, " ")
end

---Safely call an fzf-lua function, surfacing errors via notify.
---@internal
---@param fn function
---@param opts table
local function safe_call(fn, opts)
  local ok, err = pcall(fn, opts)
  if not ok then notify.error("fzf-lua error: " .. tostring(err)) end
end

---`fzf_opts` fragment carrying a `--header` hint pointing at the cheatsheet
---key ("f1 cheatsheet"), or `{}` when the action is disabled -- fzf-lua's
---binding is fixed to f1 regardless of `keys.cheatsheet`'s lhs (see
---`pickers.entry_actions.adapters.fzf`), so unlike telescope's
---`results_title` this never needs `pickers.keys.resolve()`.
---@internal
---@return table
local function cheatsheet_header()
  local ok, cheatsheet = pcall(require, "pickers.cheatsheet")
  if not ok then return {} end
  local hint = cheatsheet.hint("fzf-lua")
  if hint == "" then return {} end
  return { ["--header"] = hint }
end

---`fzf_opts` for `--history`, or nil when history is disabled or scope isn't
---"plugin" (under "global"/"patch" the global fzf-lua default already covers
---it — see `pickers.history`).
---@internal
---@param kind "files"|"grep"|"item"|"dir"
---@return table|nil
local function history_fzf_opts(kind)
  local cfg = require("pickers.config").get()
  if not cfg.history.enabled or cfg.history.fzf_scope ~= "plugin" then return nil end
  return { ["--history"] = require("pickers.history").fzf_path(cfg, kind) }
end

---`path_shorten` opt for `fzf.files`/`fzf.live_grep`, or nil when the cosmetic
---"shorten long paths" toggle is off (the default). See `pickers.config`'s
---`Pickers.DisplayConfig`.
---@internal
---@return boolean|nil
local function path_shorten_opt()
  local cfg = require("pickers.config").get()
  if not (cfg.display and cfg.display.path_shorten) then return nil end
  return true
end

-- ── Public engine interface ───────────────────────────────────────────────────

---@return boolean
function M.available()
  local ok = pcall(require, "fzf-lua")
  return ok
end

---@internal
---The action fzf-lua would run on <CR> in a `files` picker: the user's own if they
---configured one (`actions.files.enter`, or its old name `default`), else
---fzf-lua's `file_edit_or_qf`. Wrapping this rather than fzf-lua's default keeps a
---customised <CR> customised.
---@return function|nil
local function configured_enter()
  local ok, cfg = pcall(require, "fzf-lua.config")
  local files = ok and cfg.globals and cfg.globals["actions.files"] or nil
  local act = type(files) == "table" and (files.enter or files.default) or nil
  if type(act) == "table" then act = act.fn end
  if type(act) == "function" then return act end
  local ok_fzf, fzf = pcall(require, "fzf-lua")
  return ok_fzf and fzf.actions and fzf.actions.file_edit_or_qf or nil
end

---@internal
---fzf-lua's <CR> action for `files`, followed by a report of the picked file.
---Only a single pick is reported (a multi-selection goes to the quickfix list,
---which is not "the file the user chose"). The entry is resolved by fzf-lua's own
---`entry_to_file`, which strips the icon/ANSI decoration the raw line carries.
---@param on_select (fun(path: string))|nil
---@param root string|nil  # Root a relative entry is against.
---@return (fun(selected: string[], o: table))|nil
local function default_action_with(on_select, root)
  if type(on_select) ~= "function" then return nil end
  local open = configured_enter()
  if not open then return nil end
  return function(selected, o)
    open(selected, o)
    if #selected ~= 1 then return end
    local ok, fzf_path = pcall(require, "fzf-lua.path")
    local entry = ok and fzf_path.entry_to_file(selected[1], o) or nil
    local file = entry and entry.path
    if type(file) ~= "string" or file == "" then return end
    require("pickers.engines.report").call(
      on_select,
      require("pickers.engines.report").absolute(file, o.cwd or root)
    )
  end
end

---One answer per showing of a list. fzf-lua hides a list before it tells a choice, and fzf runs on: a second <CR> right
---behind the first is a second choice. Shown again (`:FzfLua resume`) the list can be answered again.
---@internal
---@param winopts table  `on_create` is wrapped
---@return fun(): boolean  true when this answer is the first one
local function first_answer(winopts)
  local answered, on_create = false, winopts.on_create
  winopts.on_create = function(...)
    answered = false
    if on_create then return on_create(...) end
  end
  return function()
    local first = not answered
    answered = true
    return first
  end
end

---With `on_pick`: the default action reports the accepted lines instead of
---opening them, and a close without one reports `on_cancel`.
---@internal
---@param opts Pickers.EngineOpts
---@param call table  fzf-lua call options
---@param root string|nil  # Root a relative entry is against.
---@return table call
---@return Pickers.Outcome|nil
local function with_on_pick(opts, call, root)
  if type(opts.on_pick) ~= "function" then return call, nil end
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel)
  call.winopts = vim.tbl_extend("force", call.winopts or {}, { on_close = outcome.closed })
  local first = first_answer(call.winopts)
  call.actions = call.actions or {}
  call.actions["default"] = function(selected, o)
    local ok, fzf_path = pcall(require, "fzf-lua.path")
    local report = require("pickers.engines.report")
    local out = {}
    for _, line in ipairs(ok and selected or {}) do
      local entry = fzf_path.entry_to_file(line, o)
      if entry and type(entry.path) == "string" and entry.path ~= "" then
        out[#out + 1] = {
          file = report.absolute(entry.path, (o and o.cwd) or root),
          lnum = (entry.line or 0) > 0 and entry.line or nil,
          col = (entry.col or 0) > 0 and entry.col or nil,
          text = line:match(":%d+:%d+:(.*)$"),
        }
      end
    end
    if #out == 0 or not first() then return end
    outcome.take()
    vim.schedule(function()
      M.after_terminal(opts.on_pick)(out)
    end)
  end
  return call, outcome
end

---Run `start`, which hands `call` to fzf-lua, and say whether a list opened. fzf-lua reports its errors itself and
---returns: no run at all without a usable fzf, else a coroutine, which waits for fzf as long as the list is open and is
---over when none opened (from the command-line window, or after an error).
---@internal
---@param call table  fzf-lua call options
---@param start fun()
---@return boolean opened
local function opens(call, start)
  local created, co = false, nil
  local winopts = call.winopts
  local on_create = winopts.on_create
  winopts.on_create = function(...)
    created = true
    if on_create then return on_create(...) end
  end
  -- not every picker of fzf-lua returns the coroutine
  call.cb_co = function(run)
    co = run
  end
  start()
  if co then return coroutine.status(co) ~= "dead" end
  return created
end

---Open a picker of fzf-lua that reports to `on_pick`. When none opened, that is the end of the call.
---@internal
---@param call table  fzf-lua call options
---@param outcome Pickers.Outcome|nil
---@param start fun()
local function open_find(call, outcome, start)
  if not outcome then return start() end
  if not opens(call, start) then outcome.closed() end
end

---@param opts Pickers.EngineOpts
function M.pick_files(opts)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    notify.error("fzf-lua unavailable")
    return
  end

  local base = {
    prompt = opts.prompt,
    query = opts.query,
    winopts = { on_create = setup_double_esc },
    fzf_opts = vim.tbl_extend("force", history_fzf_opts("files") or {}, cheatsheet_header()),
    path_shorten = path_shorten_opt(),
  }
  local on_pick = default_action_with(opts.on_select, opts.roots[1])
  if on_pick then base.actions = { ["default"] = on_pick } end

  -- `on_pick` takes the default action over
  local _, outcome = with_on_pick(opts, base, opts.roots[1])
  local function open()
    open_find(base, outcome, function()
      safe_call(fzf.files, base)
    end)
  end

  -- Custom find command (system source: pre-built fd argv)
  if opts.find_command then
    local cmd_str = table.concat(vim.tbl_map(vim.fn.shellescape, opts.find_command), " ")
    base.cmd = cmd_str
    return open()
  end

  -- Multi-root: construct fd command spanning all roots
  if #opts.roots > 1 then
    base.cmd = multi_root_cmd(opts.roots, opts.find)
    return open()
  end

  -- Single root: standard fzf.files with cwd + user find flags
  base.cwd = opts.roots[1]
  base.fd_opts = fd_opts_string(opts.find)
  open()
end

---@param opts Pickers.EngineOpts
function M.live_grep(opts)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    notify.error("fzf-lua unavailable")
    return
  end

  local extra = opts.additional_args or {}
  -- fzf-lua adds the first two itself when they are missing, and says so in rows of the list
  local rg_opts_list = { "--line-number", "--column", "--hidden", "--no-ignore-vcs", "-S" }
  for _, g in ipairs((opts.find or {}).exclude or {}) do
    rg_opts_list[#rg_opts_list + 1] = "-g"
    rg_opts_list[#rg_opts_list + 1] = vim.fn.shellescape("!" .. g)
  end
  -- Every other value folded into this string goes through shellescape (the
  -- glob excludes above, the roots/paths in multi_root_cmd) before this list
  -- is joined into one shell command line below -- additional_args is source
  -- config today (see sources/drives.lua), not live keystroke input, but
  -- SEC-03's point stands regardless of how harmless a value looks right now:
  -- shellescape is idempotent on a plain flag like "--type"/"lua" (it just
  -- wraps it in quotes the shell strips back off), so escaping costs nothing
  -- here and closes the gap for whatever a future source config passes.
  for _, a in ipairs(extra) do
    rg_opts_list[#rg_opts_list + 1] = vim.fn.shellescape(a)
  end

  -- `search_paths`, NOT `search_dirs`. `search_dirs` is telescope's spelling;
  -- fzf-lua has never read it (its `defaults.lua` documents `search_paths?
  -- string[]`, and `make_entry.lua` is the only consumer), and an unknown
  -- option is dropped without a word -- so every scoped grep through this
  -- engine silently ran over the CWD instead of over `roots`. Nothing errored,
  -- results appeared, and only their paths gave it away.
  --
  -- `search_paths` takes FILES where it takes directories (fzf-lua adds rg's
  -- `-r` for exactly that reason), which is what lets a caller narrow a grep
  -- to a handful of files rather than a tree. Paths are made relative to the
  -- cwd by fzf-lua itself, and an absolute path outside it survives unchanged
  -- (`path.relative_to` falls back to its input).
  local call, outcome = with_on_pick(opts, {
    search_paths = opts.roots,
    prompt = opts.prompt,
    rg_opts = table.concat(rg_opts_list, " "),
    query = opts.query,
    winopts = { on_create = setup_double_esc },
    fzf_opts = vim.tbl_extend("force", history_fzf_opts("grep") or {}, cheatsheet_header()),
    path_shorten = path_shorten_opt(),
  }, nil)
  open_find(call, outcome, function()
    safe_call(fzf.live_grep, call)
  end)
end

---Combined grep + find-files picker (the `smart` action).
---
--- Uses fzf-lua's "live" mode (fuzzy matching disabled, contents reloaded per
--- keystroke) with a Lua contents function: on every query it hands fzf-lua a
--- writer that starts the shared core (pickers.smart.query) as a job through
--- one `pickers.smart.live` runner (debounced, the newest query wins, the
--- editor goes on while rg/fd run) and, once the job is done, writes the
--- already-merged, already-ranked list as grep-style (`path:line:col:text`) /
--- plain-path lines and closes the pipe. `--no-sort`
--- keeps fzf from reordering, so OUR relevance ranking is preserved. The native
--- `file_edit_or_qf` action + builtin previewer parse the grep lines and jump to
--- the matched line (file rows open at the top).
---
--- NOTE: the writer needs fzf-lua's `reload` path with the Lua function run in
--- this Neovim (`multiprocess = false`). Its `transform` path (fzf >= 0.45 with
--- `rg_glob = true`) only takes a finished list, so `rg_glob` stays off here.
---@param opts Pickers.EngineOpts
function M.smart(opts)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    notify.error("fzf-lua unavailable")
    return
  end
  local actions = require("fzf-lua.actions")

  local root = opts.roots and opts.roots[1] or vim.uv.cwd()
  local live = require("pickers.smart.live").new(opts.core, {
    roots = opts.roots,
    find = opts.find,
    additional_args = opts.additional_args,
  })

  ---The rows of `items` as fzf lines.
  ---@internal
  ---@param items Pickers.Smart.Item[]
  ---@return string[]
  local function lines_of(items)
    local lines = {}
    for i, it in ipairs(items) do
      -- Prefer a cwd-relative path (keeps "file:line:col" parseable — an
      -- absolute Windows path's drive colon would confuse it); fall back to the
      -- absolute path for hits from a secondary root.
      local p = (it.root == root) and it.path or it.abspath
      if it.kind == "grep" then
        lines[i] = string.format("%s:%d:%d:%s", p, it.lnum, it.col or 1, it.text or "")
      else
        lines[i] = p
      end
    end
    return lines
  end

  ---fzf-lua calls this per query (`{ query }`, or the query itself) and then the
  ---writer it returns with its line callback; `write(nil)` closes the pipe. A
  ---search superseded by a newer query closes its pipe without rows.
  ---@internal
  ---@param query string|string[]|nil
  ---@return fun(write: fun(line: string|nil))
  local function contents(query)
    if type(query) == "table" then query = query[1] end
    return function(write)
      live:run(type(query) == "string" and query or "", function(items)
        for _, line in ipairs(items and lines_of(items) or {}) do
          write(line)
        end
        write(nil)
      end)
    end
  end

  local call, outcome = with_on_pick(opts, {
    prompt = opts.prompt or "Smart> ",
    query = opts.query,
    cwd = root,
    is_live = true,
    multiprocess = false,
    previewer = "builtin",
    file_icons = false,
    git_icons = false,
    color_icons = false,
    fzf_opts = vim.tbl_extend(
      "force",
      { ["--no-sort"] = true },
      history_fzf_opts("grep") or {},
      cheatsheet_header()
    ),
    winopts = { on_create = setup_double_esc },
    actions = {
      ["default"] = actions.file_edit_or_qf,
    },
  }, root)
  open_find(call, outcome, function()
    fzf.fzf_live(contents, call)
  end)
end

---Closes a list whose terminal mode has not begun yet (see `closer`). The next list may not come before that.
---@internal
---@type fun()|nil
local close_pending

---What closes the list that has just been created, in the window `win`. fzf-lua has to do it: closed under it, the
---list stays the open one for fzf-lua, which then builds the next one into it.
---
---Not `fzf-lua.win.close()`, which closes the list fzf-lua knows as the open one. And marked as closing afterwards:
---the fzf of a closed list ends a moment later, fzf-lua closes that list once more and forgets the one that is open by
---then, whose keys then leave its window on the screen. While fzf-lua is still creating the list that waits for
---its terminal mode, which would otherwise start in the window behind, as Insert mode.
---@internal
---@param win integer
---@return fun()
local function closer(win)
  local ok, list = pcall(function()
    return require("fzf-lua.utils").fzf_winobj()
  end)
  local closed = false
  local function close()
    if closed then return end
    closed = true
    close_pending = nil
    if not (ok and list) then return pcall(vim.api.nvim_win_close, win, true) end
    pcall(list.close, list)
    list.closing = true
  end
  local creating = true
  vim.schedule(function()
    creating = false
  end)
  return function()
    if not creating then return close() end
    if closed then return end
    close_pending = close
    vim.api.nvim_create_autocmd("TermEnter", {
      once = true,
      desc = "pickers.nvim: close an fzf list nobody waits for any more",
      callback = vim.schedule_wrap(close),
    })
    vim.defer_fn(close, TERMINAL_WAIT_MS)
  end
end

---`on_cancel`, `on_open` and `cursor` of a `pick_item` call. Without any of
---them `exec_opts` comes back untouched.
---@internal
---@param opts Pickers.PickItemOpts
---@param exec_opts table
---@return table exec_opts
---@return Pickers.Outcome|nil
local function with_outcome(opts, exec_opts)
  if not (opts.on_cancel or opts.on_open or opts.cursor) then return exec_opts, nil end
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel, opts.on_take)
  local winopts = exec_opts.winopts or {}
  local first = first_answer(winopts)
  -- an action that ends the list takes the outcome; the preview toggle (a table) does not end it
  for name, action in pairs(exec_opts.actions or {}) do
    if type(action) == "function" then
      exec_opts.actions[name] = function(selected, o)
        -- a key acts on an empty list, too
        if name ~= "default" or (selected and selected[1]) then
          if not first() then return end
          outcome.take()
        end
        return action(selected, o)
      end
    end
  end
  local on_create = winopts.on_create
  winopts.on_close = outcome.closed
  if opts.on_open then
    winopts.on_create = function(...)
      local close = closer(vim.api.nvim_get_current_win())
      opts.on_open(function()
        outcome.take()
        close()
      end, nil, outcome.again())
      if on_create then return on_create(...) end
    end
  end
  exec_opts.winopts = winopts
  if opts.cursor then exec_opts.keymap = { fzf = { load = ("pos(%d)"):format(opts.cursor) } } end
  return exec_opts, outcome
end

---The extras of `pickers.items` on one `fzf_exec` call of `pick_item`: what was
---typed before (`query`), several marked rows (`multi`) and keys of the call
---(`keys`). Without any of them `exec_opts` comes back untouched.
---
---fzf prints the accepted lines, marked ones in the order they were marked. A
---line is found again by its position in `lines` (which run parallel to
---`opts.items`), so the items reach a callback in the order of the list, as on
---the other engines. Whether one printed line was marked or only under the
---cursor fzf does not say; it is the row the key acts on either way.
---@internal
---@param opts Pickers.PickItemOpts
---@param lines string[]
---@param exec_opts table
---@return table exec_opts
---@return Pickers.Outcome|nil
local function with_extras(opts, lines, exec_opts)
  local keys = opts.keys or {}
  if opts.query and opts.query ~= "" then exec_opts.query = opts.query end
  local places = opts.places and opts.places.known and opts.places
  if not opts.multi and #keys == 0 and not places and not opts.on_move then
    return with_outcome(opts, exec_opts)
  end

  local pos = {}
  for i, line in ipairs(lines) do
    pos[line] = pos[line] or i
  end
  ---@param selected string[]|nil
  ---@return integer[]
  local function rows_of(selected)
    local idxs = {}
    for _, line in ipairs(selected or {}) do
      if pos[line] then idxs[#idxs + 1] = pos[line] end
    end
    table.sort(idxs)
    return idxs
  end
  ---@param selected string[]|nil
  ---@param o table|nil  fzf-lua's options of the run; `last_query` is what was typed
  ---@return Pickers.ItemEnv
  local function env_of(selected, o)
    local idxs = rows_of(selected)
    local items = {}
    for i, idx in ipairs(idxs) do
      items[i] = opts.items[idx]
    end
    return { items = items, query = type(o) == "table" and o.last_query or "" }
  end

  exec_opts.actions = exec_opts.actions or {}
  if opts.on_move then
    require("lib.nvim.pick.engines.fzf_lua").on_move(exec_opts.actions, function(line)
      if not line then
        opts.on_move(nil)
      elseif pos[line] then
        opts.on_move(opts.items[pos[line]])
      end
      -- with words typed ahead the row of that number is any other one
    end, (opts.query or "") == "" and lines[opts.cursor] or nil)
  end
  if places then
    local lib_fzf = require("lib.nvim.pick.engines.fzf_lua")
    local left = false
    local ctx = setmetatable({
      rows = rows_of,
      leave = function(how, run)
        left = places.leave(how, run)
        return left
      end,
    }, { __index = places })
    for key, run in pairs(lib_fzf.place_actions(ctx)) do
      if key ~= "enter" and key ~= "default" then
        exec_opts.actions[key] = function(selected)
          left = false
          run(selected)
          -- fzf is gone, and nothing was opened
          if not left and opts.on_cancel then opts.on_cancel() end
        end
      end
    end
    local close = function() end
    local winopts = exec_opts.winopts or {}
    local on_create = winopts.on_create
    winopts.on_create = function(...)
      close = closer(vim.api.nvim_get_current_win())
      if on_create then return on_create(...) end
    end
    exec_opts.winopts = winopts
    local entry_ctx = {
      places = places.places,
      close = function()
        close()
      end,
    }
    local created = winopts.on_create
    winopts.on_create = function(...)
      -- again with every `:FzfLua resume`: what an action writes into is what is behind the list now
      entry_ctx.before = require("pickers.entry_actions.place").seen()
      if created then return created(...) end
    end
    local entry_actions =
      require("pickers.entry_actions.adapters.fzf").place_actions(entry_ctx, rows_of)
    for key, action in pairs(entry_actions) do
      if exec_opts.actions[key] == nil then exec_opts.actions[key] = action end
    end
    if not opts.preview then exec_opts.previewer = lib_fzf.place_previewer(ctx) end
  end
  if opts.multi then
    exec_opts.fzf_opts["--no-multi"] = nil
    exec_opts.fzf_opts["--multi"] = true
    exec_opts.actions["default"] = function(selected, o)
      local env = env_of(selected, o)
      if env.items[1] ~= nil then opts.on_select(env.items[1], env) end
    end
  end
  local pm = require("pickers.preview_modes")
  for _, key in ipairs(keys) do
    -- a plain action: fzf-lua closes fzf, then calls it
    exec_opts.actions[pm.fzf_key(key.key)] = function(selected, o)
      key.run(env_of(selected, o))
    end
  end
  return with_outcome(opts, exec_opts)
end

---Open the list of a `pick_item` call, or say why there is none.
---@internal
---@param fzf table
---@param lines string[]
---@param exec_opts table
---@param outcome Pickers.Outcome|nil
---@return false|nil opened
---@return string|nil reason
local function open_list(fzf, lines, exec_opts, outcome)
  local opened = opens(exec_opts, function()
    fzf.fzf_exec(lines, exec_opts)
  end)
  if opened then return end
  local reason = "fzf-lua opened nothing"
  if not outcome then return false, reason end
  return require("pickers.engines.outcome").not_opened(outcome, reason)
end

---Length of the well-formed UTF-8 character at `i`, or nil. `string.byte` and
---the ranges of the Unicode standard: `vim.str_utf_pos` does not validate.
---@param s string
---@param i integer
---@return integer|nil
local function utf8_len(s, i)
  local lead = s:byte(i)
  if lead < 0x80 then return 1 end
  local len = (lead >= 0xC2 and lead < 0xE0 and 2)
    or (lead >= 0xE0 and lead < 0xF0 and 3)
    or (lead >= 0xF0 and lead < 0xF5 and 4)
  if not len then return nil end
  -- the second byte is narrower after these leads (overlong, surrogate, too high)
  local low = (lead == 0xE0 and 0xA0) or (lead == 0xF0 and 0x90) or 0x80
  local high = (lead == 0xED and 0x9F) or (lead == 0xF4 and 0x8F) or 0xBF
  for k = 1, len - 1 do
    local byte = s:byte(i + k)
    if not byte or byte < low or byte > high then return nil end
    low, high = 0x80, 0xBF
  end
  return len
end

---`text` as fzf hands it back unchanged. It strips escape sequences (with
---`--ansi`), applies a backspace, drops SO/SI and repairs invalid UTF-8, and a
---row that comes back different is not found in `by_line`. Each such byte is
---shown as "?" instead.
---@param text string
---@return string
local function unchanged_by_fzf(text)
  -- every control byte but tab (the callers decide about it) and line breaks
  text = text:gsub("[%z\1-\8\11\12\14-\31\127]", "?")
  if not text:find("[\128-\255]") then return text end
  local out, i = {}, 1
  while i <= #text do
    local len = utf8_len(text, i)
    out[#out + 1] = len and text:sub(i, i + len - 1) or "?"
    i = i + (len or 1)
  end
  return table.concat(out)
end

---The shown text of an item: one line and no tab, which separates the hidden
---fields. A line break would make two rows of it, neither known to `by_line`.
---@internal
---@param it string|Pickers.Item
---@param keep_tab boolean|nil  the hidden field is read from the end of the line, a tab does no harm
---@return string
local function row_text(it, keep_tab)
  local text = tostring((type(it) == "table") and it.text or it)
  return unchanged_by_fzf((text:gsub(keep_tab and "[\r\n]+" or "[\r\n\t]+", " ")))
end

---Pick one item from a list (used by repos / collection sources, and by
---consumers like filetree.nvim's template picker). Items may be plain
---strings (unchanged — exact original code path, zero risk to existing
---callers) or `Pickers.Item` tables `{ text, file? }`.
---
---fzf is a separate process working on plain text lines, so there is no way
---to attach a hidden Lua object to a line the way telescope/snacks can:
---when at least one item carries `file`, every line instead gets a hidden
---second field (`<text>\t<file>`), `--delimiter`/`--with-nth=1` show/match
---only the first (the file path never appears or gets fuzzy-matched against),
---and `opts.preview` — a Lua function, not a shell command — reads that
---second field's file via `vim.fn.readfile` and returns its content. This
---avoids depending on `cat`/`bat` being on PATH (relevant on Windows).
---Selection still returns fzf's full untransformed line, so `by_line` maps it
---straight back to the original item for `on_select`.
---@param opts Pickers.PickItemOpts
---@return false|nil opened  false: nothing opened, `on_cancel` is told
---@return string|nil reason
function M.pick_item(opts)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    notify.error("fzf-lua unavailable")
    local outcome = require("pickers.engines.outcome")
    return outcome.not_opened(outcome.new(opts.on_cancel), "fzf-lua unavailable")
  end
  opts = told_after_terminal(opts)

  local has_preview = false
  for _, it in ipairs(opts.items) do
    if type(it) == "table" and it.file then
      has_preview = true
      break
    end
  end

  -- Items with `previews`: the preview follows the current mode and a key
  -- switches it (see `pickers.preview_modes`). fzf only sees text lines, so the
  -- hidden last field is the item's index, not a file; it is read from the end
  -- of the line, so an item text with a TAB in it still finds its index. The
  -- mode is kept in Lua only: the preview text itself starts near the spec's
  -- `line` (`pm.fzf_text`), and fzf's own scroll offset is left alone, so
  -- fzf-lua's resize/flex/fullscreen handling cannot pull it out of step.
  local pm = require("pickers.preview_modes")
  local modes = pm.new(opts)
  if modes then
    local lines, by_line = {}, {}
    for i, it in ipairs(opts.items) do
      local text = row_text(it, true)
      lines[i] = text .. "\t" .. i
      by_line[lines[i]] = it
    end
    local mode_actions = {
      ["default"] = function(selected)
        if selected and selected[1] then opts.on_select(by_line[selected[1]] or selected[1]) end
      end,
    }
    -- a preview callback (`opts.preview`) has one mode and no key
    if modes.key then
      mode_actions[pm.fzf_key(modes.key)] = {
        fn = function()
          modes:toggle()
        end,
        exec_silent = true,
        postfix = "refresh-preview",
      }
    end
    return open_list(
      fzf,
      lines,
      with_extras(opts, lines, {
        prompt = opts.prompt,
        -- the mode line on top of the text stays put when the preview is scrolled
        preview_offset = "~" .. pm.FZF_HEADER_LINES,
        fzf_opts = vim.tbl_extend("force", {
          ["--no-multi"] = true,
          ["--delimiter"] = "\\t",
          ["--with-nth"] = "1",
        }, history_fzf_opts("item") or {}, cheatsheet_header()),
        preview = function(selected, preview_lines)
          local line = (type(selected) == "table") and selected[1] or selected
          local idx = line and tonumber(line:match("\t(%d+)$"))
          -- fzf has no preview title: the first line names the modes, the current one in brackets
          local spec = idx and modes:spec(opts.items[idx])
          -- no window of the editor here: the preview answers with its text
          if spec and spec.render then spec = pm.render(spec, nil, nil) end
          return pm.fzf_text(modes:label(), spec, tonumber(preview_lines))
        end,
        winopts = {
          on_create = function()
            -- a resumed picker restarts fzf with this same state: start in the first mode
            modes:reset()
            setup_double_esc()
          end,
        },
        actions = mode_actions,
      })
    )
  end

  if not has_preview then
    -- `opts.items` may still be `Pickers.Item` tables even with no `file` set
    -- anywhere (`file` is optional -- see the type doc) -- fzf-lua's contents
    -- table wants plain strings, and `on_select` must get back the EXACT
    -- entry that was in `items` (PRIN-25: narrow the input before the
    -- foreign-API call, same as the has_preview branch below already does).
    local lines, by_line = {}, {}
    local seen, equal = {}, false
    for i, it in ipairs(opts.items) do
      local text = row_text(it)
      lines[i] = text
      equal = equal or seen[text] ~= nil
      seen[text] = true
    end
    -- equal texts would fold into one line: then every line carries its index as a hidden field
    local hidden_index = {}
    if equal or (opts.places and opts.places.known) then
      for i, text in ipairs(lines) do
        lines[i] = text .. "\t" .. i
      end
      hidden_index = { ["--delimiter"] = "\\t", ["--with-nth"] = "1" }
    end
    for i, line in ipairs(lines) do
      by_line[line] = opts.items[i]
    end

    return open_list(
      fzf,
      lines,
      with_extras(opts, lines, {
        prompt = opts.prompt,
        fzf_opts = vim.tbl_extend(
          "force",
          { ["--no-multi"] = true },
          hidden_index,
          history_fzf_opts("item") or {},
          cheatsheet_header()
        ),
        winopts = { on_create = setup_double_esc },
        actions = {
          ["default"] = function(selected)
            if selected and selected[1] then opts.on_select(by_line[selected[1]] or selected[1]) end
          end,
        },
      })
    )
  end

  local lines, by_line = {}, {}
  for i, it in ipairs(opts.items) do
    local text = row_text(it)
    local file = (type(it) == "table") and it.file or nil
    local line = file and (text .. "\t" .. file) or text
    -- the same text and file again (two hits in one file): the index keeps the rows apart
    if by_line[line] ~= nil then line = ("%s\t%d\t%s"):format(text, i, file or "") end
    lines[i] = line
    by_line[line] = it
  end

  return open_list(
    fzf,
    lines,
    with_extras(opts, lines, {
      prompt = opts.prompt,
      fzf_opts = vim.tbl_extend("force", {
        ["--no-multi"] = true,
        ["--delimiter"] = "\\t",
        ["--with-nth"] = "1",
      }, history_fzf_opts("item") or {}, cheatsheet_header()),
      preview = function(selected)
        local line = (type(selected) == "table") and selected[1] or selected
        local file = line and (line:match("^[^\t]*\t%d+\t(.*)$") or line:match("\t(.+)$"))
        if not file or file == "" then return "" end
        local ok_read, read_lines = pcall(vim.fn.readfile, file)
        if not ok_read then return "could not read " .. file end
        return table.concat(read_lines, "\n")
      end,
      winopts = { on_create = setup_double_esc },
      actions = {
        ["default"] = function(selected)
          if selected and selected[1] then opts.on_select(by_line[selected[1]] or selected[1]) end
        end,
      },
    })
  )
end

---Open a directory picker (used by folder source).
---@param opts { prompt: string, cwd: string|nil, on_select: fun(path: string) }
function M.pick_dir(opts)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    notify.error("fzf-lua unavailable")
    return
  end

  local cwd = opts.cwd or vim.fn.getcwd()

  fzf.files({
    prompt = opts.prompt or "Folder> ",
    cwd = cwd,
    fd_opts = "--type d --hidden --follow --exclude .git",
    winopts = { on_create = setup_double_esc },
    fzf_opts = vim.tbl_extend("force", history_fzf_opts("dir") or {}, cheatsheet_header()),
    actions = {
      ["default"] = function(selected, o)
        if not selected or not selected[1] then return end
        -- the row may start with an icon: fzf-lua's own reader takes it off
        local ok_entry, entry = pcall(function()
          return require("fzf-lua.path").entry_to_file(selected[1], o)
        end)
        local dir = ok_entry and type(entry) == "table" and entry.path or selected[1]
        opts.on_select(require("pickers.engines.report").absolute(dir, cwd))
      end,
    },
  })
end

-- fzf-lua asks for `fzf --version` synchronously when a picker opens. When fzf-lua is loaded by this very
-- picker, the asynchronous lookup (pickers.engines.fzf_version) has only just started, so the open is
-- deferred until it is done instead of blocking the editor on fzf-lua's own call. By then a list may have been closed
-- by its caller or replaced: it is not opened any more, because fzf-lua would build the next one into it.
---Close the list of fzf-lua that is still open, as this one takes its place. fzf-lua would build the new list into
---the window of the old one and take over its `winopts`, and the old one would never hear of its end. A lib.nvim
---without `close_open` has no way to say it.
---@internal
local function replace_open()
  local ok, adapter = pcall(require, "lib.nvim.pick.engines.fzf_lua")
  if ok and type(adapter.close_open) == "function" then adapter.close_open() end
end

for _, name in ipairs({ "pick_files", "live_grep", "smart", "pick_item", "pick_dir" }) do
  local open = M[name]
  M[name] = function(opts, ...)
    -- a folder that is really called `$NAME` is searched, previewed and opened as that one
    require("pickers.engines.literal").install("fzf-lua")
    if close_pending then close_pending() end
    local args, n = { ... }, select("#", ...)
    local ok, fv = pcall(require, "pickers.engines.fzf_version")
    if ok and pcall(require, "fzf-lua") and fv.install() and not fv.ready() then
      fv.when_ready(function()
        if opts.still_wanted and not opts.still_wanted() then return end
        replace_open()
        open(opts, unpack(args, 1, n))
      end)
      return
    end
    replace_open()
    return open(opts, ...)
  end
end

return M
