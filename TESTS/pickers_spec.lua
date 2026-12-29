-- Test code: when something here comes back nil -- a `pcall(require, ...)`,
-- a fixture read, a uv handle -- this file must crash and name it. The nil
-- guards LuaLS asks for below would hide the very failure it exists to report.
---@diagnostic disable: need-check-nil
-- pickers.nvim — unit tests (no framework, no network).
--
-- Run:
--   nvim -l TESTS/pickers_spec.lua
--
-- The script derives its own runtimepath from its location and picks up
-- lib.nvim as a sibling repo (../lib.nvim) if present. Exits non-zero on
-- failure so it can be used in CI.

-- ── Self-bootstrapping runtimepath ──────────────────────────────────────────
local this = debug.getinfo(1, "S").source:sub(2) -- strip leading '@'
local tests_dir = vim.fn.fnamemodify(this, ":p:h") -- absolute, also for `nvim -l TESTS/...`
local root = vim.fn.fnamemodify(tests_dir, ":h") -- TESTS → repo root
vim.opt.runtimepath:append(root)

-- $LIB_NVIM_PATH is the convention shared with lib.nvim's other dependents
-- (see lib.nvim/templates/README.md); $REPOS_DIR is kept for back-compat.
local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

-- ── Tiny assertion harness ──────────────────────────────────────────────────
local passed, failed = 0, 0
-- The cases below stub `vim.system` to play fd per keystroke; the shared listing has its own block
-- near the end, which turns it back on.
vim.g.pickers_smart_listing = false

---What a `vim.system` stand-in hands out: the exit callback gets `res` at once, and `wait()`
---raises -- the search cores must never block the editor on a process (they start it with an exit
---callback; `pickers.smart.job`).
---@param res table|nil
---@param on_exit fun(res: table|nil)|nil
---@return table
local function exited(res, on_exit)
  if on_exit then on_exit(res) end
  return {
    wait = function()
      error("vim.system():wait() blocks the editor", 2)
    end,
    kill = function() end,
  }
end

local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  → " .. detail) or ""))
  end
end
local function has(list, val)
  return vim.tbl_contains(list, val)
end

---The program of an argv by its bare name: on Windows it is started by its full path (`pickers.start_argv`).
---@param argv string[]|nil
---@return string|nil
local function program(argv)
  return argv and (argv[1]:match("[^/\\]*$"):gsub("%.%a+$", "")) or nil
end

-- ── In-memory clipboard provider ────────────────────────────────────────────
-- The specs read the "+" register back. A headless CI runner has no clipboard tool, and the
-- developer's machine has a real one the specs must not clobber -- so both use this provider.
-- It has to be registered before the first clipboard access (the provider is resolved lazily).
do
  local held = { ["+"] = { {}, "v" }, ["*"] = { {}, "v" } }
  local function copy(reg)
    return function(lines, regtype)
      held[reg] = { vim.deepcopy(lines), regtype }
    end
  end
  local function paste(reg)
    return function()
      return held[reg]
    end
  end
  vim.g.clipboard = {
    name = "pickers-spec-memory",
    copy = { ["+"] = copy("+"), ["*"] = copy("*") },
    paste = { ["+"] = paste("+"), ["*"] = paste("*") },
  }
end

-- ── to_pascal ───────────────────────────────────────────────────────────────
do
  local util = require("pickers.bindings.util")
  check("to_pascal: notes", util.to_pascal("notes") == "Notes")
  check("to_pascal: notes_lua", util.to_pascal("notes_lua") == "NotesLua")
  check("to_pascal: a_b_c", util.to_pascal("a_b_c") == "ABC")
end

-- ── config.apply — collection normalisation & merges ────────────────────────
do
  local config = require("pickers.config")
  config.apply({
    engine = "fzf",
    collections = {
      { name = "notes", dir = "/tmp/notes" },
      { name = "", dir = "/x" }, -- invalid: empty name → dropped
      ---@diagnostic disable-next-line: missing-fields -- being invalid is the point
      { dir = "/y" }, -- invalid: no name    → dropped
      -- invalid: "-" makes the derived :{Pascal}Files command illegal (ERR-22)
      { name = "my-notes", dir = "/z" },
      { name = "proj", dir = "/tmp/proj", prefix = "", only_git = true, find = { hidden = false } },
    },
    keymaps = { cwd_grep = "<leader>zz" },
  })
  local cfg = config.get()

  check("apply: engine set", cfg.engine == "fzf", tostring(cfg.engine))
  check("apply: invalid collections dropped", #cfg.collections == 2, "#=" .. #cfg.collections)
  check(
    "apply: a name that would produce an illegal command name is dropped too",
    not vim.tbl_contains(
      vim.tbl_map(function(c)
        return c.name
      end, cfg.collections),
      "my-notes"
    )
  )
  check("apply: first collection name", cfg.collections[1] and cfg.collections[1].name == "notes")
  check("apply: only_git normalised", cfg.collections[2] and cfg.collections[2].only_git == true)
  check("apply: prefix empty-string kept", cfg.collections[2] and cfg.collections[2].prefix == "")
  check(
    "apply: collection find override kept",
    cfg.collections[2] and cfg.collections[2].find.hidden == false
  )
  check(
    "apply: collection with no find override → nil",
    cfg.collections[1] and cfg.collections[1].find == nil
  )
  check("apply: keymap overridden", cfg.keymaps.cwd_grep == "<leader>zz")
  check("apply: keymap default kept", cfg.keymaps.config_files == "<leader>fc")
  check("apply: repos_files default nil", cfg.keymaps.repos_files == nil)
  check("apply: repos_grep default nil", cfg.keymaps.repos_grep == nil)
  check("apply: system_files default nil", cfg.keymaps.system_files == nil)

  -- find defaults (hidden/follow on, no_ignore off so .gitignore is respected)
  check("find: hidden default true", cfg.find.hidden == true)
  check("find: no_ignore default false", cfg.find.no_ignore == false)
  check("find: follow default true", cfg.find.follow == true)

  -- find override merges over defaults
  config.apply({ find = { no_ignore = true } })
  local cfg2 = config.get()
  check("find: no_ignore overridden", cfg2.find.no_ignore == true)
  check("find: hidden still default", cfg2.find.hidden == true)

  -- smart config defaults + deep-merge
  check(
    "smart: weights default",
    cfg.smart.weights.filename == 1.0 and cfg.smart.weights.both == 25
  )
  check("smart: limit default", cfg.smart.limit == 2000)
  config.apply({ smart = { weights = { content = 2.0 } } })
  local cfg3 = config.get()
  check("smart: weight overridden", cfg3.smart.weights.content == 2.0)
  check("smart: sibling weight kept", cfg3.smart.weights.filename == 1.0)

  -- smart.frecency: opt-in, off by default
  check("smart.frecency: default disabled", cfg.smart.frecency.enabled == false)
  check("smart.frecency: default weight", cfg.smart.frecency.weight == 1.0)
  config.apply({ smart = { frecency = { enabled = true, weight = 2.5 } } })
  local cfg4 = config.get()
  check("smart.frecency: enabled overridden", cfg4.smart.frecency.enabled == true)
  check("smart.frecency: weight overridden", cfg4.smart.frecency.weight == 2.5)
  check("smart.frecency: sibling weights untouched", cfg4.smart.weights.filename == 1.0)
  config.apply({ smart = { frecency = { enabled = false, weight = 1.0 } } })

  -- smart.dedup_grep_rows: opt-in, off by default
  check("smart.dedup_grep_rows: default disabled", cfg.smart.dedup_grep_rows == false)
  config.apply({ smart = { dedup_grep_rows = true } })
  check("smart.dedup_grep_rows: overridden", config.get().smart.dedup_grep_rows == true)
  config.apply({ smart = { dedup_grep_rows = false } })
end

-- ── keymaps = false / usercmds = false switch the groups off (REL-20) ───────
do
  local config = require("pickers.config")
  local function count_pickers_maps()
    local n = 0
    for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
      if (m.desc or ""):find("^pickers:") then n = n + 1 end
    end
    return n
  end
  local before = count_pickers_maps()
  config.apply({ keymaps = false, usercmds = false })
  local cfg = config.get()
  check("keymaps = false: keymaps.enable is false", cfg.keymaps.enable == false)
  check("usercmds = false: usercmds.enable is false", cfg.usercmds.enable == false)
  require("pickers.bindings").setup(cfg)
  check(
    "keymaps = false: bindings register no keymap",
    count_pickers_maps() == before,
    count_pickers_maps() .. " vs " .. before
  )
  config.apply({ keymaps = true, usercmds = true })
  cfg = config.get()
  check("keymaps = true: the defaults are enabled", cfg.keymaps.enable == true)
  check("usercmds = true: the defaults are enabled", cfg.usercmds.enable == true)
end

-- ── pickers.bindings.keymaps — repos_files/repos_grep/system_files opt-in ───
do
  local config = require("pickers.config")
  config.apply({
    keymaps = {
      repos_files = "<leader>zrf",
      repos_grep = "<leader>zrg",
      system_files = "<leader>zsf",
    },
  })
  require("pickers.bindings.keymaps").register(config.get().keymaps)

  local rf = vim.fn.maparg("<leader>zrf", "n", false, true)
  local rg = vim.fn.maparg("<leader>zrg", "n", false, true)
  local sf = vim.fn.maparg("<leader>zsf", "n", false, true)
  check("keymaps: repos_files registered", not vim.tbl_isempty(rf))
  -- `pickers: `, not `[pickers] `: the desc prefix comes from
  -- lib.nvim's keymap registry since the migration to it, and it writes
  -- `<plugin>: <desc>`.
  check("keymaps: repos_files desc", rf.desc == "pickers: Pick a repo, then find files")
  check("keymaps: repos_grep registered", not vim.tbl_isempty(rg))
  check("keymaps: system_files registered", not vim.tbl_isempty(sf))

  -- cwd_files stays nil (unset) → map() must no-op, not throw or register "".
  local ok = pcall(require("pickers.bindings.keymaps").register, config.get().keymaps)
  check("keymaps: re-register with unset cwd_files does not throw", ok)
end

-- ── pickers.actions.files — per-collection find override merges over cfg.find ─
do
  local config = require("pickers.config")
  local files = require("pickers.actions.files")

  config.apply({ find = { hidden = true, follow = true, no_ignore = false } })

  local captured
  local fake_engine = {
    pick_files = function(opts)
      captured = opts
    end,
  }

  -- No override on the source: falls through to global cfg.find unchanged.
  files.run({ roots = { "/tmp" }, prompt = "cwd> " }, fake_engine)
  check(
    "actions.files: no override → global find",
    vim.deep_equal(captured.find, config.get().find)
  )

  -- Partial override: only the given fields change, the rest stays global.
  files.run(
    { roots = { "/tmp" }, prompt = "notes> ", find = { hidden = false, exclude = { "*.md" } } },
    fake_engine
  )
  check("actions.files: override hidden=false applied", captured.find.hidden == false)
  check("actions.files: override exclude applied", has(captured.find.exclude, "*.md"))
  check("actions.files: unmentioned field (follow) stays global", captured.find.follow == true)
  check(
    "actions.files: global cfg.find itself untouched by override",
    config.get().find.hidden == true
  )

  -- 3rd-arg override (the "find all" escape hatch): forced on top of
  -- cfg.find/source.find, regardless of configured defaults.
  config.apply({ find = { hidden = false, no_ignore = false, follow = false } })
  files.run(
    { roots = { "/tmp" }, prompt = "cwd> " },
    fake_engine,
    { hidden = true, no_ignore = true, follow = true }
  )
  check("actions.files: override forces hidden=true", captured.find.hidden == true)
  check("actions.files: override forces no_ignore=true", captured.find.no_ignore == true)
  check("actions.files: override forces follow=true", captured.find.follow == true)
  check(
    "actions.files: override does not mutate global cfg.find",
    config.get().find.hidden == false
  )
  config.apply({ find = { hidden = true, no_ignore = false, follow = true } })

  -- sources.collection passes coll.find through to the resolved Source.
  local collection_source = require("pickers.sources.collection")
  config.apply({
    collections = {
      { name = "notes", dir = vim.fn.getcwd(), find = { hidden = false } },
    },
  })
  local coll = config.get().collections[1]
  local resolved
  collection_source.get(coll, config.get(), function(src)
    resolved = src
  end, {})
  check(
    "sources.collection: find passed through to Source",
    resolved and resolved.find and resolved.find.hidden == false
  )

  -- list_subdirs: a real scan failure must be distinguishable from a
  -- genuinely empty directory -- both used to collapse into a bare `{}` with
  -- the error from fs_scandir discarded entirely (ERR-11).
  local empty_dir = vim.fn.tempname()
  vim.fn.mkdir(empty_dir, "p")
  local paths, scan_err = collection_source.list_subdirs(empty_dir, "", false, nil)
  check("list_subdirs: a real empty directory reports no error", scan_err == nil)
  check("list_subdirs: and returns no paths", #paths == 0)

  local orig_scandir = vim.uv.fs_scandir
  vim.uv.fs_scandir = function(_dir)
    return nil, "EACCES: permission denied: simulated"
  end
  local paths2, scan_err2 = collection_source.list_subdirs(empty_dir, "", false, nil)
  check(
    "list_subdirs: a scandir failure is reported distinctly",
    scan_err2 ~= nil,
    tostring(scan_err2)
  )
  check("list_subdirs: and still returns no paths", #paths2 == 0)
  vim.uv.fs_scandir = orig_scandir

  vim.fn.delete(empty_dir, "rf")
end

-- ── pickers.last / pickers.command.dispatch — :PickersRepeat state ──────────
do
  local last = require("pickers.last")
  local cmd = require("pickers.command")

  local calls = {}
  local fake_engine = {
    pick_files = function(opts)
      calls[#calls + 1] = { kind = "files", opts = opts }
    end,
    live_grep = function(opts)
      calls[#calls + 1] = { kind = "grep", opts = opts }
    end,
  }

  -- pickers.command.dispatch is the single choke point every scope (standard,
  -- collection, dir) routes through -- it must record into pickers.last.
  cmd.dispatch("files", { roots = { "/a" }, prompt = "A> " }, fake_engine)
  check("last: records action", last.get().action == "files")
  check("last: records source", last.get().source.roots[1] == "/a")
  check("dispatch: reached the engine", #calls == 1 and calls[1].kind == "files")

  -- A second dispatch overwrites, not accumulates -- only the most recent.
  cmd.dispatch("grep", { roots = { "/b" }, prompt = "B> " }, fake_engine)
  check("last: overwritten by second dispatch", last.get().action == "grep")
  check("last: overwritten source", last.get().source.roots[1] == "/b")

  -- last.run() replays the exact same {action, source} via a freshly
  -- resolved engine, without needing to re-specify anything.
  local ok = pcall(last.run)
  check("last.run: does not throw", ok)
end

-- ── pickers.command.handle — "find all" escape hatch (:Pickers cwd files all) ─
do
  local config = require("pickers.config")
  local engines = require("pickers.engines")
  local cmd = require("pickers.command")

  config.apply({ find = { hidden = false, no_ignore = false, follow = false } })

  local captured
  local fake_engine = {
    pick_files = function(opts)
      captured = opts
    end,
    live_grep = function(opts)
      captured = opts
    end,
  }
  local real_load = engines.load
  -- A test double over a typed module surface: replacing the field is the
  -- point of the case, not a second definition of it.
  ---@diagnostic disable-next-line: duplicate-set-field
  engines.load = function()
    return fake_engine
  end

  cmd.handle({ fargs = { "cwd", "files", "all" } })
  check(
    "command.handle: 'files all' forces hidden",
    captured and captured.find and captured.find.hidden == true
  )
  ---@cast captured table
  check("command.handle: 'files all' forces no_ignore", captured.find.no_ignore == true)
  check("command.handle: 'files all' forces follow", captured.find.follow == true)
  check(
    "command.handle: 'files all' does not mutate global cfg.find",
    config.get().find.hidden == false
  )

  -- Without the "all" token, plain configured defaults apply unforced.
  captured = nil
  cmd.handle({ fargs = { "cwd", "files" } })
  ---@cast captured table
  check(
    "command.handle: plain 'files' keeps configured hidden=false",
    captured.find.hidden == false
  )

  -- "all" is a no-op for grep (files-only escape hatch).
  captured = nil
  cmd.handle({ fargs = { "cwd", "grep", "all" } })
  check("command.handle: 'grep all' still dispatches grep, ignoring 'all'", captured ~= nil)

  -- opts.engine threads straight into pickers.engines.load(requested).
  local seen_requested
  -- A test double over a typed module surface: replacing the field is the
  -- point of the case, not a second definition of it.
  ---@diagnostic disable-next-line: duplicate-set-field
  engines.load = function(requested)
    seen_requested = requested
    return fake_engine
  end
  cmd.handle({ fargs = { "cwd", "files" }, engine = "telescope" })
  check("command.handle: opts.engine reaches engines.load", seen_requested == "telescope")
  cmd.handle({ fargs = { "cwd", "files" } })
  check("command.handle: unset opts.engine passes nil (default resolution)", seen_requested == nil)

  engines.load = real_load
  config.apply({ find = { hidden = true, no_ignore = false, follow = true } })
end

-- ── pickers.mappings — name classification + registration ───────────────────
do
  local mappings = require("pickers.mappings")
  local config = require("pickers.config")

  -- classify(): builtin names win over the <scope>_<action> pattern.
  check("mappings.classify: builtin name", mappings.classify("explorer") == "builtin")
  local kind, scope, action = mappings.classify("cwd_files")
  check("mappings.classify: scope_action kind", kind == "scope_action")
  check("mappings.classify: scope_action scope", scope == "cwd", tostring(scope))
  check("mappings.classify: scope_action action", action == "files", tostring(action))

  local k2, s2, a2 = mappings.classify("notes_lua_grep")
  check("mappings.classify: scope with underscore kind", k2 == "scope_action")
  check("mappings.classify: scope with underscore", s2 == "notes_lua" and a2 == "grep", s2)

  local k3, s3 = mappings.classify("cwd_find_all")
  check("mappings.classify: find_all kind", k3 == "find_all")
  check("mappings.classify: find_all scope", s3 == "cwd", tostring(s3))

  check("mappings.classify: unresolvable name", mappings.classify("not_a_real_thing_xyz") == nil)

  -- apply(): valid entries register a normal-mode keymap; malformed/
  -- unresolvable entries are skipped (no keymap, no throw).
  config.apply({
    mappings = {
      cwd_files = { "<leader>ZZtestfiles" },
      explorer = { "<leader>ZZtestexplorer", "snacks" },
      bogus_entry_name = { "<leader>ZZtestbogus" },
      malformed = "not-a-table",
      recent = { { "<leader>ZZtestr1", "<leader>ZZtestr2" }, desc = "My recent" },
      lsp_references = { "<leader>ZZtestnowait", nowait = true },
      grep_word = { { "<leader>ZZtestbad", "" } },
    },
  })
  local ok_apply = pcall(mappings.apply, config.get())
  check("mappings.apply: does not throw", ok_apply)
  check(
    "mappings.apply: valid scope_action entry registers a keymap",
    vim.fn.maparg("<leader>ZZtestfiles", "n") ~= ""
  )
  check(
    "mappings.apply: valid builtin entry registers a keymap",
    vim.fn.maparg("<leader>ZZtestexplorer", "n") ~= ""
  )
  check(
    "mappings.apply: unresolvable name registers no keymap",
    vim.fn.maparg("<leader>ZZtestbogus", "n") == ""
  )

  check(
    "mappings.apply: a list of lhs binds each one",
    vim.fn.maparg("<leader>ZZtestr1", "n") ~= "" and vim.fn.maparg("<leader>ZZtestr2", "n") ~= ""
  )
  check(
    "mappings.apply: desc is honoured",
    vim.fn.maparg("<leader>ZZtestr1", "n", false, true).desc == "My recent"
  )
  check(
    "mappings.apply: nowait is honoured",
    vim.fn.maparg("<leader>ZZtestnowait", "n", false, true).nowait == 1
  )
  check(
    "mappings.apply: a list with an empty lhs binds nothing",
    vim.fn.maparg("<leader>ZZtestbad", "n") == ""
  )

  -- Cleanup: unset the test keymaps and reset mappings config.
  for _, l in ipairs({ "r1", "r2", "nowait" }) do
    pcall(vim.keymap.del, "n", "<leader>ZZtest" .. l)
  end
  pcall(vim.keymap.del, "n", "<leader>ZZtestfiles")
  pcall(vim.keymap.del, "n", "<leader>ZZtestexplorer")
  config.apply({ mappings = {} })
end

-- ── pickers.plugin_spec — engine ownership + auto-install spec builder ──────
do
  local pickers = require("pickers")
  local plugin_spec = pickers.plugin_spec

  -- own_engine unset/false: single entry, no engine dependency added.
  local plain = plugin_spec({})
  check("plugin_spec: own_engine=false returns 1 entry", #plain == 1, "#=" .. #plain)
  check("plugin_spec: repo is pickers.nvim", plain[1][1] == "WKDSteve/pickers.nvim")
  check(
    "plugin_spec: deps are just lib.nvim",
    #plain[1].dependencies == 1 and plain[1].dependencies[1] == "WKDSteve/lib.nvim"
  )
  check(
    "plugin_spec: own_engine=false entry is explicitly lazy=false (LUA-93)",
    plain[1].lazy == false
  )

  local real_setup = pickers.setup
  local captured_opts
  -- A test double over a typed module surface: replacing the field is the
  -- point of the case, not a second definition of it.
  ---@diagnostic disable-next-line: duplicate-set-field
  pickers.setup = function(o)
    captured_opts = o
  end
  plain[1].config()
  check("plugin_spec: plain config() calls pickers.setup", captured_opts ~= nil)
  pickers.setup = real_setup

  -- own_engine=true, engine="auto" (or unset): errors immediately, at
  -- spec-build time -- "auto" has no single engine to install.
  local ok_auto = pcall(plugin_spec, { own_engine = true, engine = "auto" })
  check("plugin_spec: own_engine=true + engine='auto' errors", not ok_auto)
  local ok_unset = pcall(plugin_spec, { own_engine = true })
  check("plugin_spec: own_engine=true + no engine errors", not ok_unset)

  -- own_engine=true, engine="snacks": 2 entries, engine repo first (no
  -- pickers.nvim dependency loop), pickers.nvim depends on both lib.nvim
  -- and the engine repo.
  local snacks_spec = plugin_spec({ own_engine = true, engine = "snacks", engine_opts = { x = 1 } })
  check("plugin_spec: own_engine=true returns 2 entries", #snacks_spec == 2, "#=" .. #snacks_spec)
  check("plugin_spec: engine entry repo", snacks_spec[1][1] == "folke/snacks.nvim")
  check("plugin_spec: pickers entry repo", snacks_spec[2][1] == "WKDSteve/pickers.nvim")
  check(
    "plugin_spec: pickers entry depends on both lib.nvim and the engine",
    has(snacks_spec[2].dependencies, "WKDSteve/lib.nvim")
      and has(snacks_spec[2].dependencies, "folke/snacks.nvim")
  )
  check(
    "plugin_spec: own_engine=true engine entry is explicitly lazy=false (LUA-93)",
    snacks_spec[1].lazy == false
  )
  check(
    "plugin_spec: own_engine=true pickers entry is explicitly lazy=false (LUA-93)",
    snacks_spec[2].lazy == false
  )

  -- engine entry's config() calls the engine's own setup() with engine_opts
  -- (stubbed via package.loaded so this doesn't require snacks installed).
  local captured_engine_opts
  package.loaded["snacks"] = {
    setup = function(o)
      captured_engine_opts = o
    end,
  }
  snacks_spec[1].config()
  check(
    "plugin_spec: engine config() calls Snacks.setup(engine_opts)",
    captured_engine_opts and captured_engine_opts.x == 1
  )
  package.loaded["snacks"] = nil

  -- pickers entry's config() calls pickers.setup() with engine filled in.
  -- A test double over a typed module surface: replacing the field is the
  -- point of the case, not a second definition of it.
  ---@diagnostic disable-next-line: duplicate-set-field
  pickers.setup = function(o)
    captured_opts = o
  end
  snacks_spec[2].config()
  check("plugin_spec: pickers config() fills in engine=snacks", captured_opts.engine == "snacks")
  pickers.setup = real_setup

  -- telescope pulls in plenary as an extra dependency.
  local ts_spec = plugin_spec({ own_engine = true, engine = "telescope" })
  check(
    "plugin_spec: telescope entry depends on plenary",
    has(ts_spec[1].dependencies, "nvim-lua/plenary.nvim")
  )
end

-- ── pickers.ui.scope_picker.list() — :PickersScopes' data source ────────────
do
  local config = require("pickers.config")
  local scope_picker = require("pickers.ui.scope_picker")

  config.apply({ collections = { { name = "notes", dir = "/tmp/notes" } } })
  local scopes = scope_picker.list()

  check("scope_picker.list: includes built-in cwd", has(scopes, "cwd"))
  check("scope_picker.list: includes built-in dir", has(scopes, "dir"))
  check("scope_picker.list: includes collection name", has(scopes, "notes"))
  check(
    "scope_picker.list: built-ins come before collections",
    (function()
      local cwd_i, notes_i
      for i, s in ipairs(scopes) do
        if s == "cwd" then cwd_i = i end
        if s == "notes" then notes_i = i end
      end
      return cwd_i and notes_i and cwd_i < notes_i
    end)()
  )
end

-- ── config.apply — unknown-key validation, before the merge (ERR-50) ────────
do
  local config = require("pickers.config")

  -- Baseline to diff against below.
  config.apply({ engine = "auto", find = { hidden = true }, smart = { limit = 2000 } })

  -- Top-level typo: dropped, does not land anywhere in cfg.
  ---@diagnostic disable-next-line: assign-type-mismatch
  local ok_top = pcall(config.apply, { engien = "fzf" })
  check("apply: a top-level typo does not throw", ok_top)
  check("apply: a top-level typo does not change engine", config.get().engine == "auto")

  -- Nested-and-dropped: display.path_shortern (typo of path_shorten) used to
  -- vanish silently; smart.limmit (typo of limit) used to be ABSORBED into
  -- cfg.smart via the blind vim.tbl_deep_extend merge -- the nastier half,
  -- since the wrong key would sit in the live config table.
  ---@diagnostic disable-next-line: assign-type-mismatch
  local ok_nested = pcall(config.apply, {
    display = { path_shortern = true },
    ---@diagnostic disable-next-line: assign-type-mismatch
    smart = { limmit = 500 },
  })
  check("apply: a nested typo does not throw", ok_nested)
  local cfg = config.get()
  check("apply: display typo does not flip path_shorten", cfg.display.path_shorten == false)
  check("apply: smart typo does not change limit", cfg.smart.limit == 2000)
  check("apply: smart typo is not itself absorbed into cfg.smart", cfg.smart.limmit == nil)

  config.apply({ engine = "auto", find = { hidden = true }, smart = { limit = 2000 } })
end

-- ── config.reset — a second setup() must not compose on the first (LUA-87) ──
do
  local config = require("pickers.config")

  config.apply({ engine = "fzf", find = { no_ignore = true } })
  local before = config.get()
  check("reset: apply() alone still accumulates (unchanged)", before.engine == "fzf")
  check("reset: and the override is live", before.find.no_ignore == true)

  config.reset()
  config.apply({}) -- the "pickers.setup({}) after pickers.setup({engine=...})" case
  local after = config.get()
  check(
    "reset: a plain apply({}) after reset() is back to the default engine",
    after.engine == "auto"
  )
  check("reset: and find is back to its default too", after.find.no_ignore == false)

  config.apply({ engine = "auto", find = { hidden = true } })
end

-- ── config.apply — removed selected_index shape is ignored, not applied ─────
do
  local config = require("pickers.config")
  ---@diagnostic disable-next-line: assign-type-mismatch
  local ok = pcall(config.apply, { selected_index = { enabled = true } })
  check("removed selected_index opts: apply() does not throw", ok)
  ---@diagnostic disable-next-line: assign-type-mismatch
  local ok2 = pcall(config.apply, { experimental = { selected_index = { enabled = true } } })
  check("removed experimental opts: apply() does not throw", ok2)
end

-- ── config.apply — result_count normalisation; wrap_attach_mappings contract ─
do
  local config = require("pickers.config")
  local result_count = require("pickers.result_count")

  local cfg0 = config.get()
  check("result_count: default disabled", cfg0.result_count.enabled == false)

  -- Fully inert contract: disabled → wrap returns `orig` completely
  -- unchanged, including nil.
  check(
    "result_count.wrap: disabled → nil stays nil",
    result_count.wrap_attach_mappings(nil) == nil
  )
  local passthrough = function() end
  check(
    "result_count.wrap: disabled → orig fn unchanged",
    result_count.wrap_attach_mappings(passthrough) == passthrough
  )

  config.apply({ result_count = { enabled = true } })
  local cfg1 = config.get()
  check("result_count: enabled overridden", cfg1.result_count.enabled == true)
  check(
    "result_count.wrap: enabled → wraps into a new function",
    type(result_count.wrap_attach_mappings(nil)) == "function"
  )

  config.apply({ result_count = { enabled = false } })
  check("result_count: restored to disabled", config.get().result_count.enabled == false)
end

-- ── config.apply — display.path_shorten normalisation (cosmetic, optional) ──
do
  local config = require("pickers.config")

  local cfg0 = config.get()
  check("display: default path_shorten disabled", cfg0.display.path_shorten == false)

  config.apply({ display = { path_shorten = true } })
  check("display: path_shorten overridden", config.get().display.path_shorten == true)

  -- Invalid value is silently ignored, keeping the previous value.
  config.apply({ display = { path_shorten = "yes" } })
  check("display: non-boolean ignored, keeps previous", config.get().display.path_shorten == true)

  config.apply({ display = { path_shorten = false } })
  check("display: restored to disabled", config.get().display.path_shorten == false)
end

-- ── config.apply — history normalisation ────────────────────────────────────
do
  local config = require("pickers.config")
  local cfg0 = config.get()
  check("history: default disabled", cfg0.history.enabled == false)
  check("history: default fzf_scope", cfg0.history.fzf_scope == "plugin")
  check("history: default limit", cfg0.history.limit == 200)

  config.apply({ history = { enabled = true, fzf_scope = "patch", dir = "/tmp/hist", limit = 50 } })
  local cfg1 = config.get()
  check("history: enabled overridden", cfg1.history.enabled == true)
  check("history: fzf_scope overridden", cfg1.history.fzf_scope == "patch")
  check("history: dir overridden", cfg1.history.dir == "/tmp/hist")
  check("history: limit overridden", cfg1.history.limit == 50)

  config.apply({ history = { fzf_scope = "not_a_real_scope" } })
  local cfg2 = config.get()
  check(
    "history: invalid fzf_scope falls back to previous",
    cfg2.history.fzf_scope == "patch",
    tostring(cfg2.history.fzf_scope)
  )

  config.apply({ history = { limit = -5 } })
  local cfg3 = config.get()
  check(
    "history: invalid limit keeps previous",
    cfg3.history.limit == 50,
    tostring(cfg3.history.limit)
  )
end

-- ── pickers.keys — resolve / per-engine adapters / normalisation ────────────
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  -- Defaults
  local cfg0 = config.get()
  check("keys: default enabled", cfg0.keys.enable == true)
  check("keys: default preview_scroll_down", cfg0.keys.preview_scroll_down == "<PageDown>")

  -- resolve(): action → { lhs, modes }
  local r = keys.resolve(cfg0)
  local scroll_modes = r.preview_scroll_down.modes
  local hist_modes = r.history_back.modes
  check("keys.resolve: scroll lhs", has(r.preview_scroll_down.lhs, "<PageDown>"))
  check("keys.resolve: scroll modes i+n", has(scroll_modes, "i") and has(scroll_modes, "n"))
  check("keys.resolve: history lhs", has(r.history_back.lhs, "<C-p>"))
  check("keys.resolve: history mode i only", has(hist_modes, "i") and not has(hist_modes, "n"))

  -- snacks adapter: preview scroll reaches every window, history input-only
  local win = keys.snacks_win(cfg0)
  check("keys.snacks: input has PageDown", win.input.keys["<PageDown>"] ~= nil)
  check("keys.snacks: list has PageDown", win.list.keys["<PageDown>"] == "preview_scroll_down")
  check("keys.snacks: preview has PageDown", win.preview.keys["<PageDown>"] ~= nil)
  check("keys.snacks: input has history <C-p>", win.input.keys["<C-p>"] ~= nil)
  check("keys.snacks: list has NO history <C-p>", win.list.keys["<C-p>"] == nil)
  -- create_file/open_background are entry_actions' own concern (list-window
  -- only, via pickers.entry_actions.adapters.snacks) -- snacks_win() must not
  -- also bind them, or a user merging both would get duplicate/conflicting
  -- bindings in the input/preview windows.
  check("keys.snacks: win() excludes create_file", win.input.keys["<C-a>"] == nil)
  check("keys.snacks: win() excludes open_background", win.input.keys["<S-CR>"] == nil)

  -- fzf adapter: only vertical preview scroll translates
  local fk = keys.fzf_keymap(cfg0)
  check("keys.fzf: PageDown → preview-page-down", fk["<PageDown>"] == "preview-page-down")
  check("keys.fzf: PageUp → preview-page-up", fk["<PageUp>"] == "preview-page-up")
  check("keys.fzf: no horizontal scroll", fk["<C-Left>"] == nil and fk["<C-Right>"] == nil)
  check("keys.fzf: no history binding", fk["<C-p>"] == nil and fk["<C-n>"] == nil)

  -- fzf_skipped(): reports bound-but-unmappable actions, for :checkhealth
  local skipped = keys.fzf_skipped(cfg0)
  check("keys.fzf_skipped: lists history_back", has(skipped, "history_back"))
  check("keys.fzf_skipped: lists preview_scroll_left", has(skipped, "preview_scroll_left"))
  check("keys.fzf_skipped: excludes mapped scroll_down", not has(skipped, "preview_scroll_down"))

  -- Normalisation: list form, false (unbind), and enable toggle
  config.apply({ keys = { preview_scroll_down = { "<PageDown>", "<C-d>" }, history_back = false } })
  local r1 = keys.resolve(config.get())
  local dl = r1.preview_scroll_down.lhs
  check("keys: list form both lhs", has(dl, "<PageDown>") and has(dl, "<C-d>"))
  check("keys: false unbinds", #r1.history_back.lhs == 0)

  -- telescope adapter degrades to empty mappings when telescope is absent
  local tm = keys.telescope_mappings(cfg0)
  check("keys.telescope: i/n buckets present", type(tm.i) == "table" and type(tm.n) == "table")

  -- patch() must never throw, regardless of which engines are installed
  local ok_patch = pcall(keys.patch, cfg0)
  check("keys.patch: does not throw", ok_patch)

  config.apply({ keys = { enable = false } })
  check("keys.resolve: disabled → empty", vim.tbl_isempty(keys.resolve(config.get())))

  -- Restore defaults for any later blocks relying on them.
  config.apply({
    keys = {
      enable = true,
      preview_scroll_down = "<PageDown>",
      history_back = "<C-p>",
      create_file = "<C-a>",
      open_background = { "<S-CR>", "<C-o>" },
      preview_toggle = false,
    },
  })
end

-- ── pickers.keys — tab_next / tab_prev: opt-in, listed in DEFAULTS.lua ──────
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check("keys: default tab_next is false (stated in DEFAULTS.lua)", cfg0.keys.tab_next == false)
  check("keys: default tab_prev is false (stated in DEFAULTS.lua)", cfg0.keys.tab_prev == false)
  check("keys.resolve: default tab_next unbound", #keys.resolve(cfg0).tab_next.lhs == 0)
end

-- ── pickers.keys — preview_toggle: opt-in, telescope-only ───────────────────
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check("keys: default preview_toggle is false", cfg0.keys.preview_toggle == false)
  check("keys.resolve: default preview_toggle unbound", #keys.resolve(cfg0).preview_toggle.lhs == 0)

  config.apply({ keys = { preview_toggle = "<M-p>" } })
  local cfg1 = config.get()
  local r = keys.resolve(cfg1)
  check("keys.resolve: preview_toggle lhs", has(r.preview_toggle.lhs, "<M-p>"))

  -- telescope adapter binds it (actions.layout.toggle_preview, not actions.*)
  -- when telescope is on the runtimepath; degrades to empty otherwise, same
  -- as every other keys.telescope_mappings() case in this suite.
  local tm = keys.telescope_mappings(cfg1)
  if pcall(require, "telescope.actions.layout") then
    check("keys.telescope: preview_toggle bound (i)", tm.i["<M-p>"] ~= nil)
    check("keys.telescope: preview_toggle bound (n)", tm.n["<M-p>"] ~= nil)
  else
    check("keys.telescope: preview_toggle unbound (telescope absent)", tm.i["<M-p>"] == nil)
  end

  -- fzf-lua and snacks already ship this natively -- must not appear in either.
  local fk = keys.fzf_keymap(cfg1)
  check("keys.fzf: excludes preview_toggle", fk["<M-p>"] == nil)
  local win = keys.snacks_win(cfg1)
  check("keys.snacks: excludes preview_toggle (input)", win.input.keys["<M-p>"] == nil)
  check("keys.snacks: excludes preview_toggle (list)", win.list.keys["<M-p>"] == nil)
  check("keys.snacks: excludes preview_toggle (preview)", win.preview.keys["<M-p>"] == nil)

  -- Restore default (opt-in, off).
  config.apply({ keys = { preview_toggle = false } })
end

-- ── pickers.keys — split/vsplit/tab: on by default, native in all 3 engines ─
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check("keys: default split lhs", cfg0.keys.split == "<C-s>")
  check("keys: default vsplit lhs", cfg0.keys.vsplit == "<C-v>")
  check("keys: default tab lhs", cfg0.keys.tab == "<C-t>")

  local r = keys.resolve(cfg0)
  check("keys.resolve: split lhs", has(r.split.lhs, "<C-s>"))
  check("keys.resolve: vsplit lhs", has(r.vsplit.lhs, "<C-v>"))
  check("keys.resolve: tab lhs", has(r.tab.lhs, "<C-t>"))
  check("keys.resolve: split modes i+n", has(r.split.modes, "i") and has(r.split.modes, "n"))

  -- telescope adapter: select_horizontal/select_vertical/select_tab
  local tm = keys.telescope_mappings(cfg0)
  if pcall(require, "telescope.actions") then
    check("keys.telescope: split bound (i)", tm.i["<C-s>"] ~= nil)
    check("keys.telescope: vsplit bound (n)", tm.n["<C-v>"] ~= nil)
    check("keys.telescope: tab bound (i)", tm.i["<C-t>"] ~= nil)
  else
    check("keys.telescope: split unbound (telescope absent)", tm.i["<C-s>"] == nil)
  end

  -- fzf-lua ships ctrl-s/ctrl-v/ctrl-t natively/fixed -- must not appear in
  -- keymap.builtin or fzf_skipped() (not a capability gap).
  local fk = keys.fzf_keymap(cfg0)
  check(
    "keys.fzf: excludes split/vsplit/tab",
    fk["<C-s>"] == nil and fk["<C-v>"] == nil and fk["<C-t>"] == nil
  )
  local skipped = keys.fzf_skipped(cfg0)
  check(
    "keys.fzf_skipped: excludes split/vsplit/tab",
    not has(skipped, "split") and not has(skipped, "vsplit")
  )

  -- snacks adapter: action names match 1:1, so they pass through the default
  -- (non-history, non-skip) branch onto input+list+preview.
  local win = keys.snacks_win(cfg0)
  check("keys.snacks: input has split", win.input.keys["<C-s>"] ~= nil)
  check("keys.snacks: list has vsplit", win.list.keys["<C-v>"] == "vsplit")
  check("keys.snacks: preview has tab", win.preview.keys["<C-t>"] == "tab")

  -- Unbinding via false
  config.apply({ keys = { split = false } })
  check("keys: split unbind", #keys.resolve(config.get()).split.lhs == 0)

  -- Restore defaults for any later blocks relying on them.
  config.apply({ keys = { split = "<C-s>", vsplit = "<C-v>", tab = "<C-t>" } })
end

-- ── pickers.keys — mouse_confirm: double-click opens, on by default ─────────
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check("keys: default mouse_confirm lhs", cfg0.keys.mouse_confirm == "<2-LeftMouse>")

  local r = keys.resolve(cfg0)
  check("keys.resolve: mouse_confirm lhs", has(r.mouse_confirm.lhs, "<2-LeftMouse>"))
  check(
    "keys.resolve: mouse_confirm mode n only",
    has(r.mouse_confirm.modes, "n") and not has(r.mouse_confirm.modes, "i")
  )

  -- telescope adapter: actions.select_default, bound in mappings.n only
  -- (telescope has no default mouse mapping at all -- the actual gap).
  local tm = keys.telescope_mappings(cfg0)
  if pcall(require, "telescope.actions") then
    check("keys.telescope: mouse_confirm bound (n)", tm.n["<2-LeftMouse>"] ~= nil)
    check("keys.telescope: mouse_confirm not in insert map", tm.i["<2-LeftMouse>"] == nil)
  else
    check("keys.telescope: mouse_confirm unbound (telescope absent)", tm.n["<2-LeftMouse>"] == nil)
  end

  -- fzf-lua: real fzf binary handles mouse clicks itself -- capability gap,
  -- same class as history; must be reported by fzf_skipped().
  local fk = keys.fzf_keymap(cfg0)
  check("keys.fzf: excludes mouse_confirm", fk["<2-LeftMouse>"] == nil)
  local skipped = keys.fzf_skipped(cfg0)
  check("keys.fzf_skipped: lists mouse_confirm", has(skipped, "mouse_confirm"))

  -- snacks adapter: translates to its own "confirm" action, list window only.
  local win = keys.snacks_win(cfg0)
  check("keys.snacks: list mouse_confirm → confirm", win.list.keys["<2-LeftMouse>"] == "confirm")
  check("keys.snacks: input excludes mouse_confirm", win.input.keys["<2-LeftMouse>"] == nil)
  check("keys.snacks: preview excludes mouse_confirm", win.preview.keys["<2-LeftMouse>"] == nil)

  -- Unbinding via false
  config.apply({ keys = { mouse_confirm = false } })
  check("keys: mouse_confirm unbind", #keys.resolve(config.get()).mouse_confirm.lhs == 0)

  -- Restore default for any later blocks relying on it.
  config.apply({ keys = { mouse_confirm = "<2-LeftMouse>" } })
end

-- ── pickers.keys — cheatsheet: <C-/> default, in-picker keymap panel ───────
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check("keys: default cheatsheet lhs", vim.deep_equal(cfg0.keys.cheatsheet, { "<C-/>", "<M-?>" }))

  local r = keys.resolve(cfg0)
  check(
    "keys.resolve: cheatsheet lhs",
    has(r.cheatsheet.lhs, "<C-/>") and has(r.cheatsheet.lhs, "<M-?>")
  )
  check(
    "keys.resolve: cheatsheet modes i+n",
    has(r.cheatsheet.modes, "i") and has(r.cheatsheet.modes, "n")
  )

  -- <C-?> was rejected as the default lhs: Neovim's own key-notation
  -- translation resolves it to the literal DEL byte (0x7F), the same byte
  -- terminals commonly send for the physical Backspace key (classic Unix
  -- `stty erase=^?` default) -- verify the resolvable half of that claim
  -- (the byte itself) so a future Neovim change would fail this, not just
  -- take the DEFAULTS.lua comment on faith.
  local c_question = vim.api.nvim_replace_termcodes("<C-?>", true, true, true)
  check("keys: <C-?> resolves to the DEL byte (0x7F)", c_question == "\127")
  local c_slash = vim.api.nvim_replace_termcodes("<C-/>", true, true, true)
  check("keys: <C-/> does NOT resolve to that same byte", c_slash ~= "\127")

  -- telescope adapter degrades to empty mappings when telescope is absent
  local tm = keys.telescope_mappings(cfg0)
  if pcall(require, "telescope.actions") then
    check("keys.telescope: cheatsheet bound (i)", tm.i["<C-/>"] ~= nil)
    check("keys.telescope: cheatsheet bound (n)", tm.n["<C-/>"] ~= nil)
  else
    check("keys.telescope: cheatsheet unbound (telescope absent)", tm.i["<C-/>"] == nil)
  end

  -- fzf-lua: cheatsheet is custom pickers.nvim logic, same class as
  -- create_file/open_background -- must NOT appear in keymap.builtin.
  local fk = keys.fzf_keymap(cfg0)
  check("keys.fzf: excludes cheatsheet", fk["<C-/>"] == nil)

  -- snacks adapter: also not part of the generic win() translation (own
  -- entry_actions concern, same as create_file/open_background).
  local win = keys.snacks_win(cfg0)
  check("keys.snacks: win() excludes cheatsheet", win.input.keys["<C-/>"] == nil)

  -- Unbinding via false
  config.apply({ keys = { cheatsheet = false } })
  check("keys: cheatsheet unbind", #keys.resolve(config.get()).cheatsheet.lhs == 0)

  -- Restore default for any later blocks relying on it.
  config.apply({ keys = { cheatsheet = "<C-/>" } })
end

-- ── pickers.entry_actions — absorbed into pickers.keys, adapters read resolve() ─
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  -- create_file/open_background are part of the same unified `keys` config.
  local cfg0 = config.get()
  check("keys: default create_file", cfg0.keys.create_file == "<C-a>")
  check(
    "keys: default open_background",
    has(cfg0.keys.open_background, "<S-CR>") and has(cfg0.keys.open_background, "<C-o>")
  )

  local r = keys.resolve(cfg0)
  check("keys.resolve: create_file lhs", has(r.create_file.lhs, "<C-a>"))
  check(
    "keys.resolve: open_background lhs",
    has(r.open_background.lhs, "<S-CR>") and has(r.open_background.lhs, "<C-o>")
  )

  -- telescope adapter: get_mappings() reads keys.resolve(), not a separate config.
  local ts = require("pickers.entry_actions.adapters.telescope")
  local tm = ts.get_mappings()
  check("entry_actions.telescope: create_file bound (i)", tm.i["<C-a>"] ~= nil)
  check("entry_actions.telescope: create_file bound (n)", tm.n["<C-a>"] ~= nil)
  check("entry_actions.telescope: open_background bound", tm.i["<S-CR>"] ~= nil)
  check("entry_actions.telescope: cheatsheet bound (i)", tm.i["<C-/>"] ~= nil)
  check("entry_actions.telescope: cheatsheet bound (n)", tm.n["<C-/>"] ~= nil)

  -- snacks adapter: get_keys()/get_input_keys()/get_actions() read
  -- keys.resolve() too.
  local snacks_adapter = require("pickers.entry_actions.adapters.snacks")
  local sk = snacks_adapter.get_keys()
  check("entry_actions.snacks: create_file key", sk["<C-a>"] == "create_file")
  check("entry_actions.snacks: open_background key", sk["<S-CR>"] == "open_background")
  check("entry_actions.snacks: cheatsheet key", sk["<C-/>"] == "cheatsheet")
  local sik = snacks_adapter.get_input_keys()
  check(
    "entry_actions.snacks: cheatsheet input key",
    sik["<C-/>"] ~= nil and sik["<C-/>"][1] == "cheatsheet"
  )
  local sa = snacks_adapter.get_actions()
  check(
    "entry_actions.snacks: cheatsheet action fn",
    type(sa.cheatsheet) == "table" and type(sa.cheatsheet.action) == "function"
  )
  check(
    "entry_actions.snacks: cheatsheet desc reused from pickers.cheatsheet.DESCRIPTIONS",
    sa.cheatsheet.desc == require("pickers.cheatsheet").DESCRIPTIONS.cheatsheet
  )
  check(
    "entry_actions.snacks: create_file/open_background also carry desc",
    type(sa.create_file.desc) == "string" and type(sa.open_background.desc) == "string"
  )

  -- fzf adapter: fixed ctrl-a/ctrl-o/f1, gated only by keys.enable
  -- (cheatsheet's OWN lhs config has no effect on this engine -- see
  -- pickers.entry_actions.adapters.fzf's @description).
  local fzf_adapter = require("pickers.entry_actions.adapters.fzf")
  local fa = fzf_adapter.get_actions()
  check("entry_actions.fzf: ctrl-a present when enabled", type(fa["ctrl-a"]) == "function")
  check("entry_actions.fzf: f1 present when enabled", type(fa["f1"]) == "function")
  -- Every key of the table is one fzf accepts: fzf exits 2 at once on a key it does not know (`shift-enter`, fzf
  -- 0.73), so the picker that carries these actions never shows up.
  if vim.fn.executable("fzf") == 1 then
    local fzf_keys = vim.tbl_keys(fa)
    table.sort(fzf_keys)
    local res = vim
      .system(
        { "fzf", "--filter", "x", "--expect", table.concat(fzf_keys, ",") },
        { stdin = "x", text = true }
      )
      :wait()
    check(
      "entry_actions.fzf: fzf accepts every key of the actions",
      res.code ~= 2,
      table.concat(fzf_keys, ",") .. ": " .. tostring(res.stderr)
    )
  else
    print("  n/a  entry_actions.fzf keys: fzf is not installed")
  end

  config.apply({ keys = { cheatsheet = false } })
  check(
    "entry_actions.fzf: f1 present even when keys.cheatsheet=false (fixed, not config-driven)",
    type(fzf_adapter.get_actions()["f1"]) == "function"
  )
  check(
    "entry_actions.telescope: cheatsheet unbound when keys.cheatsheet=false",
    ts.get_mappings().i["<C-/>"] == nil
  )
  config.apply({ keys = { cheatsheet = "<C-/>" } })

  config.apply({ keys = { enable = false } })
  check(
    "entry_actions.telescope: empty when keys.enable=false",
    vim.tbl_isempty(ts.get_mappings().i)
  )
  check(
    "entry_actions.fzf: empty when keys.enable=false",
    vim.tbl_isempty(fzf_adapter.get_actions())
  )
  check(
    "entry_actions.snacks: empty when keys.enable=false",
    vim.tbl_isempty(snacks_adapter.get_keys())
  )

  -- Restore defaults for any later blocks relying on them.
  config.apply({
    keys = {
      enable = true,
      preview_scroll_down = "<PageDown>",
      history_back = "<C-p>",
      create_file = "<C-a>",
      open_background = { "<S-CR>", "<C-o>" },
      cheatsheet = "<C-/>",
    },
  })
  config.apply({ keys = { history_back = "<C-p>" } })
end

-- ── pickers.entry_actions.path_copy — pure formats + register/notify side ──
do
  local path_copy = require("pickers.entry_actions.path_copy")
  local config = require("pickers.config")

  -- Absolute fixtures rooted at the real cwd, NOT a hand-typed "/tmp/..."
  -- literal: a bare POSIX-style path with no drive letter resolves
  -- inconsistently through Windows' fnamemodify(":p") depending on how
  -- many path segments follow it (verified directly -- fnamemodify(
  -- "/tmp/sub", ":p") and fnamemodify("/tmp/sub/foo.lua", ":p") do NOT
  -- agree on the same drive-root guess). A real, already-absolute cwd has
  -- no such ambiguity on either platform.
  local cwd = (vim.fn.getcwd():gsub("\\", "/"))
  local function join(rel)
    return cwd .. "/" .. rel
  end
  local repos_root = join("pc_test_repos")
  local under_root = repos_root .. "/foo.nvim/x.lua"
  local outside_root = join("pc_test_elsewhere/x.lua")

  -- build(): pure, no register/notify side effects.
  check(
    "path_copy.build: absolute matches fnamemodify(':p')",
    path_copy.build("absolute", join("pc_test_foo.lua")) == join("pc_test_foo.lua")
  )
  check(
    "path_copy.build: dirname is the parent directory",
    path_copy.build("dirname", join("pc_test_sub/foo.lua")) == join("pc_test_sub")
  )
  check(
    "path_copy.build: markdown_link wraps as [name](relative-path)",
    (function()
      local text = path_copy.build("markdown_link", join("pc_test_sub/foo.lua"))
      return text:match("^%[foo%.lua%]%(") ~= nil
    end)()
  )
  check(
    "path_copy.build: unknown format returns nil",
    path_copy.build("bogus", join("pc_test_x")) == nil
  )
  check("path_copy.build: empty path returns nil", path_copy.build("absolute", "") == nil)

  -- env_rooted: folds $REPOS_DIR back in when the path is under it (reads
  -- pickers.config's resolved repos_dir, not vim.env.REPOS_DIR directly).
  config.apply({ repos_dir = repos_root })
  check(
    "path_copy.build: env_rooted folds a path under repos_dir",
    path_copy.build("env_rooted", under_root) == "$REPOS_DIR/foo.nvim/x.lua"
  )
  check(
    "path_copy.build: env_rooted falls back to absolute when outside repos_dir",
    path_copy.build("env_rooted", outside_root) == outside_root
  )
  check(
    "path_copy.build: env_rooted at repos_dir itself yields bare $REPOS_DIR",
    path_copy.build("env_rooted", repos_root) == "$REPOS_DIR"
  )

  -- Unset repos_dir: falls back to absolute, same as "outside" -- never an
  -- error (unlike buffer-ctx.nvim's own "repos" filepath mode -- a
  -- deliberate difference documented in path_copy.lua's module doc: this
  -- mirrors filetree.nvim's env_rooted, not buffer-ctx.nvim's stricter
  -- "repos" mode). config.apply() only ever sets repos_dir from a string
  -- (see its own type guard), so simulating "unset" needs a direct write
  -- to the live config table (M.get() always returns the same table).
  config.get().repos_dir = nil
  check(
    "path_copy.build: env_rooted falls back to absolute when repos_dir is unset",
    path_copy.build("env_rooted", under_root) == under_root
  )
  config.apply({ repos_dir = repos_root })

  -- The folding goes through lib.nvim's named-roots registry: a root that a
  -- plugin or the user registered folds although pickers knows nothing about
  -- it, and the deepest root wins over repos_dir (a fold hard-wired to
  -- repos_dir can do neither).
  local roots = require("lib.nvim.fs.roots")
  local unregister = roots.register("PC_TEST_NOTES", join("pc_test_notes"))
  local unregister_deep = roots.register("PC_TEST_DEEP", repos_root .. "/foo.nvim")
  local reg_notes = path_copy.build("env_rooted", join("pc_test_notes/a/b.md"))
  local reg_deep = path_copy.build("env_rooted", under_root)
  unregister()
  unregister_deep()
  check(
    "path_copy.build: env_rooted folds a root registered in the lib.nvim registry",
    reg_notes == "$PC_TEST_NOTES/a/b.md",
    tostring(reg_notes)
  )
  check(
    "path_copy.build: env_rooted takes the deepest registered root",
    reg_deep == "$PC_TEST_DEEP/x.lua",
    tostring(reg_deep)
  )
  check(
    "path_copy.build: a registered root is gone after unregister",
    path_copy.build("env_rooted", join("pc_test_notes/a/b.md")) == join("pc_test_notes/a/b.md")
      and path_copy.build("env_rooted", under_root) == "$REPOS_DIR/foo.nvim/x.lua"
  )

  -- run(): register + notify side effects, and the guard branches.
  check(
    "path_copy.run: unknown format returns false",
    path_copy.run("bogus", join("pc_test_x")) == false
  )
  check("path_copy.run: nil path returns false", path_copy.run("absolute", nil) == false)
  check("path_copy.run: empty path returns false", path_copy.run("absolute", "") == false)

  vim.fn.setreg("+", "")
  vim.fn.setreg('"', "")
  local expected = join("pc_test_foo.lua")
  local ok_run = path_copy.run("absolute", expected)
  check("path_copy.run: absolute returns true", ok_run == true)
  check("path_copy.run: writes the '+' register", vim.fn.getreg("+") == expected)
  check("path_copy.run: writes the unnamed register", vim.fn.getreg('"') == expected)
end

-- ── pickers.keys — path_copy actions: [a/]a/[e/ML, results/normal-mode only ─
do
  local config = require("pickers.config")
  local keys = require("pickers.keys")

  local cfg0 = config.get()
  check(
    "keys: default copy_absolute",
    has(cfg0.keys.copy_absolute, "<C-y>") and has(cfg0.keys.copy_absolute, "[a")
  )
  check(
    "keys: default copy_dirname",
    has(cfg0.keys.copy_dirname, "<M-y>") and has(cfg0.keys.copy_dirname, "]a")
  )
  check("keys: default copy_env_rooted", has(cfg0.keys.copy_env_rooted, "[e"))
  check(
    "keys: default markdown_link",
    has(cfg0.keys.markdown_link, "<M-l>") and has(cfg0.keys.markdown_link, "MM")
  )

  local r = keys.resolve(cfg0)
  check("keys.resolve: copy_absolute lhs", has(r.copy_absolute.lhs, "[a"))
  check("keys.resolve: markdown_link lhs", has(r.markdown_link.lhs, "ML"))
  -- Direct keys work in the prompt (insert) too; the filetree chords are
  -- normal-mode only (they would swallow typed characters in insert mode).
  check(
    "keys.modes_for: direct <C-y> binds in insert + normal",
    has(keys.modes_for(r.copy_absolute, "<C-y>"), "i")
      and has(keys.modes_for(r.copy_absolute, "<C-y>"), "n")
  )
  check(
    "keys.modes_for: chord [a is normal mode only",
    vim.deep_equal(keys.modes_for(r.copy_absolute, "[a"), { "n" })
  )
  check(
    "keys.modes_for: <leader>sm chord is normal mode only",
    vim.deep_equal(keys.modes_for(r.open_system, "<leader>sm"), { "n" })
  )
  check(
    "keys.modes_for: an action without chord_modes keeps its modes for any lhs",
    vim.deep_equal(keys.modes_for(r.create_file, "gx"), r.create_file.modes)
  )
  check(
    "keys.is_direct: <S-a> types a character, so it is a chord",
    not keys.is_direct("<S-a>") and keys.is_direct("<S-CR>") and keys.is_direct("<C-a>")
  )
  check(
    "keys.is_direct: <M-l> yes, <Space>/<leader>/[a/ML no",
    keys.is_direct("<M-l>")
      and keys.is_direct("<S-CR>")
      and not keys.is_direct("<Space>")
      and not keys.is_direct("<leader>")
      and not keys.is_direct("[a")
      and not keys.is_direct("ML")
      and not keys.is_direct("<leader>sm")
  )

  -- NESTED_OPTS round-trip: a custom lhs must not be silently dropped as an
  -- "unknown config key" (ERR-50) -- pins the config/init.lua wiring, not
  -- just DEFAULTS.lua.
  config.apply({ keys = { copy_absolute = "<leader>ya" } })
  check(
    "keys: copy_absolute custom lhs round-trips through config.apply",
    config.get().keys.copy_absolute == "<leader>ya"
  )

  -- telescope/snacks adapters honour keys.resolve() directly (Neovim
  -- notation); fzf-lua's are fixed regardless of this config (see its own
  -- suite below) since fzf has no multi-keystroke chord like "[a".
  local tm = keys.telescope_mappings(config.get())
  if pcall(require, "telescope.actions") then
    check("keys.telescope: copy_absolute reflects custom lhs (n)", tm.n["<leader>ya"] ~= nil)
    check("keys.telescope: copy_absolute NOT bound in insert mode", tm.i["<leader>ya"] == nil)
  else
    check("keys.telescope: degrades to empty (telescope absent)", vim.tbl_isempty(tm.n))
  end

  config.apply({ keys = { copy_absolute = { "<C-y>", "[a", "[f" } } })

  -- snacks' generic keys.adapters.snacks.win() must exclude these four --
  -- they are entry_actions concerns (bound only via
  -- pickers.entry_actions.adapters.snacks' get_keys(), list window), same
  -- as create_file/open_background/cheatsheet.
  local win = keys.snacks_win(config.get())
  check("keys.snacks: win() excludes copy_absolute", win.input.keys["[a"] == nil)
  check("keys.snacks: win() excludes copy_absolute (list)", win.list.keys["[a"] == nil)
  check("keys.snacks: win() excludes markdown_link", win.input.keys["ML"] == nil)
end

-- ── pickers.entry_actions — path_copy adapters (telescope/fzf/snacks) ──────
do
  local config = require("pickers.config")

  -- telescope: get_mappings() binds path_copy in mappings.n only. Unlike
  -- pickers.keys.adapters.telescope's mappings() (which resolves concrete
  -- telescope.actions.* function values and so degrades to empty when
  -- telescope is absent), entry_actions' get_mappings() builds its OWN
  -- closures (do_copy(fmt), requiring telescope lazily only when actually
  -- invoked) -- so this table is always fully populated regardless of
  -- whether telescope.nvim is installed on this runtimepath (same as the
  -- pre-existing create_file/open_background/cheatsheet checks above,
  -- which assert unconditionally for the same reason).
  local ts = require("pickers.entry_actions.adapters.telescope")
  local tm = ts.get_mappings()
  check("entry_actions.telescope: copy_absolute bound (n)", tm.n["[a"] ~= nil)
  check("entry_actions.telescope: chord [a NOT bound (i)", tm.i["[a"] == nil)
  check(
    "entry_actions.telescope: direct <C-y> bound in the prompt (i) and normal (n)",
    tm.i["<C-y>"] ~= nil and tm.n["<C-y>"] ~= nil
  )
  check("entry_actions.telescope: markdown_link direct <M-l> in (i)", tm.i["<M-l>"] ~= nil)
  check(
    "entry_actions.telescope: project root [R (n) / <M-t> (i)",
    tm.n["[R"] ~= nil and tm.i["<M-t>"] ~= nil
  )
  check("entry_actions.telescope: ]R and ]b bound", tm.n["]R"] ~= nil and tm.n["]b"] ~= nil)
  check(
    "entry_actions.telescope: MM and [f are chords too",
    tm.n["MM"] ~= nil and tm.n["[f"] ~= nil
  )
  check(
    "entry_actions.telescope: system keys: <M-o>/<M-x> (i), <leader>sm/<leader>fm (n only)",
    tm.i["<M-o>"] ~= nil
      and tm.i["<M-x>"] ~= nil
      and tm.n["<leader>sm"] ~= nil
      and tm.n["<leader>fm"] ~= nil
      and tm.i["<leader>sm"] == nil
  )
  -- (earlier suites reset keys.cheatsheet to the single "<C-/>"; the default
  -- is the list below)
  config.apply({ keys = { cheatsheet = { "<C-/>", "<M-?>" } } })
  local tm_sheet = ts.get_mappings()
  check(
    "entry_actions.telescope: <M-?> also opens the cheatsheet, in the prompt",
    tm_sheet.i["<M-?>"] ~= nil and tm_sheet.i["<C-/>"] ~= nil
  )
  check("entry_actions.telescope: copy_dirname bound (n)", tm.n["]a"] ~= nil)
  check("entry_actions.telescope: copy_env_rooted bound (n)", tm.n["[e"] ~= nil)
  check("entry_actions.telescope: markdown_link bound (n)", tm.n["ML"] ~= nil)

  -- fzf: fixed physical keys, unrelated to keys.resolve()'s Neovim notation.
  local fzf_adapter = require("pickers.entry_actions.adapters.fzf")
  local fa = fzf_adapter.get_actions()
  check("entry_actions.fzf: ctrl-y (copy_absolute) present", type(fa["ctrl-y"]) == "function")
  check("entry_actions.fzf: alt-y (copy_dirname) present", type(fa["alt-y"]) == "function")
  check("entry_actions.fzf: alt-v (copy_env_rooted) present", type(fa["alt-v"]) == "function")
  check("entry_actions.fzf: alt-l (markdown_link) present", type(fa["alt-l"]) == "function")
  check("entry_actions.fzf: alt-m (snacks toggle_maximize key) left alone", fa["alt-m"] == nil)
  for _, key in ipairs({ "alt-t", "alt-e", "alt-j", "alt-o", "alt-x" }) do
    check("entry_actions.fzf: " .. key .. " present", type(fa[key]) == "function")
  end

  -- snacks: get_keys() (list window, normal mode) carries them; get_actions()
  -- carries a desc; get_input_keys() must ALSO carry them, mode "n" only
  -- (never "i") -- otherwise pressing <Esc> in the input window (which
  -- stays IN that window/buffer, just drops it into ITS OWN normal mode --
  -- unlike telescope's single prompt buffer, snacks' input and list windows
  -- are separate key tables) leaves these actions unreachable. See
  -- pickers.entry_actions.adapters.snacks' get_input_keys() doc.
  local snacks_adapter = require("pickers.entry_actions.adapters.snacks")
  local sk = snacks_adapter.get_keys()
  check("entry_actions.snacks: copy_absolute key", sk["[a"] == "copy_absolute")
  check("entry_actions.snacks: markdown_link key", sk["ML"] == "markdown_link")
  local sik = snacks_adapter.get_input_keys()
  check(
    "entry_actions.snacks: direct <C-y> in input keys for insert AND normal",
    sik["<C-y>"] ~= nil
      and sik["<C-y>"][1] == "copy_absolute"
      and has(sik["<C-y>"].mode, "i")
      and has(sik["<C-y>"].mode, "n")
  )
  check(
    "entry_actions.snacks: <leader>sm chord is normal-mode only",
    sik["<leader>sm"] ~= nil
      and sik["<leader>sm"][1] == "open_system"
      and vim.deep_equal(sik["<leader>sm"].mode, { "n" })
  )
  check(
    "entry_actions.snacks: chord [a in input keys, normal-mode only",
    sik["[a"] ~= nil
      and sik["[a"][1] == "copy_absolute"
      and has(sik["[a"].mode, "n")
      and not has(sik["[a"].mode, "i")
  )
  check(
    "entry_actions.snacks: markdown_link in input keys, normal-mode only",
    sik["ML"] ~= nil
      and sik["ML"][1] == "markdown_link"
      and has(sik["ML"].mode, "n")
      and not has(sik["ML"].mode, "i")
  )
  local sa = snacks_adapter.get_actions()
  check(
    "entry_actions.snacks: copy_absolute carries desc",
    type(sa.copy_absolute) == "table" and type(sa.copy_absolute.desc) == "string"
  )
  check(
    "entry_actions.snacks: copy_absolute desc reused from pickers.cheatsheet.DESCRIPTIONS",
    sa.copy_absolute.desc == require("pickers.cheatsheet").DESCRIPTIONS.copy_absolute
  )

  -- keys.enable=false empties every adapter, path_copy included.
  config.apply({ keys = { enable = false } })
  check(
    "entry_actions.telescope: path_copy empty when keys.enable=false",
    vim.tbl_isempty(ts.get_mappings().n)
  )
  check(
    "entry_actions.fzf: path_copy empty when keys.enable=false",
    vim.tbl_isempty(fzf_adapter.get_actions())
  )
  check(
    "entry_actions.snacks: path_copy empty when keys.enable=false",
    vim.tbl_isempty(snacks_adapter.get_keys())
  )
  config.apply({
    keys = {
      enable = true,
      preview_scroll_down = "<PageDown>",
      history_back = "<C-p>",
      create_file = "<C-a>",
      open_background = { "<S-CR>", "<C-o>" },
      cheatsheet = "<C-/>",
      copy_absolute = { "<C-y>", "[a", "[f" },
      copy_dirname = { "<M-y>", "]a" },
      copy_env_rooted = { "<M-v>", "[e" },
      markdown_link = { "<M-l>", "ML", "MM" },
    },
  })

  -- cheatsheet lines(): path_copy rows appear, fzf overrides show the fixed
  -- physical keys rather than the Neovim-notation defaults.
  local cheatsheet = require("pickers.cheatsheet")
  local lines = table.concat(cheatsheet.lines(), "\n")
  check("cheatsheet: lists copy_absolute's default lhs", lines:find("[a", 1, true) ~= nil)
  local fzf_lines = table.concat(
    cheatsheet.lines({ create_file = "ctrl-a", cheatsheet = "f1", copy_absolute = "ctrl-y" }),
    "\n"
  )
  check("cheatsheet: fzf override shows ctrl-y, not [a", fzf_lines:find("ctrl%-y") ~= nil)
end

-- ── pickers.entry_actions.path_copy — project/buffer-relative, multi-select ─
do
  local path_copy = require("pickers.entry_actions.path_copy")

  -- A real temp repo: <tmp>/proj/.git + <tmp>/proj/src/a.lua, b.lua
  local tmp = vim.fn.tempname()
  local proj = tmp .. "/proj"
  vim.fn.mkdir(proj .. "/.git", "p")
  vim.fn.mkdir(proj .. "/src/deep", "p")
  vim.fn.mkdir(proj .. "/docs", "p")
  -- Resolved: a buffer's name is the real path (macOS: /private/var/..., not /var/...), and
  -- buffer_relative is computed against it.
  proj = vim.uv.fs_realpath(proj) or proj
  local a = proj .. "/src/a.lua"
  local b = proj .. "/src/deep/b.lua"
  vim.fn.writefile({ "" }, a)
  vim.fn.writefile({ "" }, b)
  local function slash(p)
    return (p:gsub("\\", "/"))
  end
  proj = slash(vim.fn.fnamemodify(proj, ":p")):gsub("/$", "")
  a, b = slash(vim.fn.fnamemodify(a, ":p")), slash(vim.fn.fnamemodify(b, ":p"))

  check(
    "path_copy.build: project_root is the .git ancestor",
    path_copy.build("project_root", a) == proj
  )
  check(
    "path_copy.build: project_relative is relative to that root",
    path_copy.build("project_relative", b) == "src/deep/b.lua",
    tostring(path_copy.build("project_relative", b))
  )

  -- Several entries: one line each, and the same root is not repeated.
  check(
    "path_copy.build: several entries -> one project_root line (deduped)",
    path_copy.build("project_root", { a, b }) == proj
  )
  check(
    "path_copy.build: several entries -> one absolute line each (the file list, [f)",
    path_copy.build("absolute", { a, b }) == a .. "\n" .. b
  )
  check(
    "path_copy.build: blank paths are skipped inside a list",
    path_copy.build("absolute", { "", a }) == a
  )
  check(
    "path_copy.build: an empty list has nothing to copy",
    path_copy.build("absolute", {}) == nil
  )

  -- buffer_relative: relative to the window behind the picker.
  -- (a normal file buffer: scratch buffers are `nofile`, see the special case below)
  local win_buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(win_buf, proj .. "/docs/note.md")
  local win = vim.api.nvim_open_win(win_buf, false, {
    relative = "editor",
    width = 10,
    height = 2,
    row = 0,
    col = 0,
  })
  check(
    "path_copy.build: buffer_relative climbs out of the buffer's directory",
    path_copy.build("buffer_relative", a, { win = win }) == "../src/a.lua",
    tostring(path_copy.build("buffer_relative", a, { win = win }))
  )
  local sibling = proj .. "/docs/other.md"
  check(
    "path_copy.build: buffer_relative marks a sibling with ./",
    path_copy.build("buffer_relative", sibling, { win = win }) == "./other.md",
    tostring(path_copy.build("buffer_relative", sibling, { win = win }))
  )
  check(
    "path_copy.build: buffer_relative marks a descendant with ./",
    path_copy.build("buffer_relative", proj .. "/docs/sub/x.md", { win = win }) == "./sub/x.md"
  )
  vim.api.nvim_win_close(win, true)
  vim.api.nvim_buf_delete(win_buf, { force = true })

  -- A special buffer (terminal, nofile scratch, oil://) has a name but no
  -- directory: it must not become the base of a relative link.
  local special_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(special_buf, proj .. "/docs/scratch.md")
  vim.api.nvim_set_option_value("buftype", "nofile", { buf = special_buf })
  local special_win = vim.api.nvim_open_win(special_buf, false, {
    relative = "editor",
    width = 10,
    height = 2,
    row = 0,
    col = 0,
  })
  check(
    "path_copy.build: a nofile buffer is not the base (same as no window)",
    path_copy.build("buffer_relative", a, { win = special_win })
      == path_copy.build("buffer_relative", a, {}),
    tostring(path_copy.build("buffer_relative", a, { win = special_win }))
  )
  vim.api.nvim_win_close(special_win, true)
  vim.api.nvim_buf_delete(special_buf, { force = true })

  -- run(): a list writes one line per entry, and both registers get it.
  vim.fn.setreg("+", "")
  vim.fn.setreg('"', "")
  check("path_copy.run: a list returns true", path_copy.run("absolute", { a, b }) == true)
  check(
    "path_copy.run: both registers hold the joined lines",
    vim.fn.getreg("+") == a .. "\n" .. b and vim.fn.getreg('"') == a .. "\n" .. b
  )
  check("path_copy.run: an empty list returns false", path_copy.run("absolute", {}) == false)

  -- Every format has a keys action, every one of them declared in keys.ACTIONS.
  local keys = require("pickers.keys")
  local all_bound = true
  for _, fmt in ipairs(path_copy.FORMAT_ORDER) do
    if not keys.ACTIONS[path_copy.ACTION_FOR[fmt]] then all_bound = false end
  end
  check("path_copy: every format maps to a declared keys action", all_bound)

  vim.fn.delete(tmp, "rf")
end

-- ── pickers.entry_actions.system — open / reveal via lib.nvim ────────────────
do
  local system = require("pickers.entry_actions.system")
  local calls = {}
  local prev_open = package.loaded["lib.nvim.cross.open_default"]
  local prev_reveal = package.loaded["lib.nvim.cross.reveal_in_fm"]
  package.loaded["lib.nvim.cross.open_default"] = function(path)
    calls[#calls + 1] = { "open", path }
    return true
  end
  package.loaded["lib.nvim.cross.reveal_in_fm"] = function(path, opts)
    calls[#calls + 1] = { "reveal", path, opts }
    return true
  end

  local real = vim.fn.tempname() .. "_sys_test_file.txt"
  vim.fn.writefile({ "x" }, real)
  local target = vim.fn.fnamemodify(real, ":p")
  check("system.run: open returns true", system.run("open", real) == true)
  check(
    "system.run: open hands lib.nvim the absolute path",
    calls[1] and calls[1][1] == "open" and calls[1][2] == target,
    calls[1] and tostring(calls[1][2])
  )
  check("system.run: reveal returns true", system.run("reveal", real) == true)
  check(
    "system.run: reveal asks for the file to be selected in its folder",
    calls[2] and calls[2][1] == "reveal" and calls[2][3].reveal == true
  )
  check(
    "system.run: empty path -> false, no launch",
    system.run("open", "") == false and #calls == 2
  )
  check("system.run: nil path -> false", system.run("reveal", nil) == false and #calls == 2)
  check(
    "system.run: a path that does not exist -> false, nothing is launched",
    system.run("open", real .. ".missing") == false
      and system.run("reveal", "Some Display Label") == false
      and #calls == 2
  )
  check("system.run: unknown action -> false", system.run("bogus", "x") == false)

  package.loaded["lib.nvim.cross.open_default"] = function()
    return false, "no handler"
  end
  check("system.run: a launcher failure -> false", system.run("open", real) == false)
  vim.fn.delete(real)

  package.loaded["lib.nvim.cross.open_default"] = prev_open
  package.loaded["lib.nvim.cross.reveal_in_fm"] = prev_reveal

  -- Every system action maps to a declared keys action, bound in i+n (direct) /
  -- n (chord) and defaulting to the filetree keys.
  local keys = require("pickers.keys")
  local r = keys.resolve(require("pickers.config").get())
  check(
    "keys.resolve: open_system carries <M-o> and filetree's <leader>sm",
    has(r.open_system.lhs, "<M-o>") and has(r.open_system.lhs, "<leader>sm")
  )
  check(
    "keys.resolve: reveal_in_manager carries <M-x> and filetree's <leader>fm",
    has(r.reveal_in_manager.lhs, "<M-x>") and has(r.reveal_in_manager.lhs, "<leader>fm")
  )
end

-- ── pickers.entry_actions.tree_reveal — show the entry in the file tree ─────
-- The tree is asked through lib.nvim.explorer; a stand-in takes its place, so
-- nothing here depends on a tree plugin (or on how new the lib.nvim beside the
-- repo is).
do
  local tree_reveal = require("pickers.entry_actions.tree_reveal")
  local prev_explorer = package.loaded["lib.nvim.explorer"]
  local asked = {}
  local can, answer = true, true
  local function stand_in()
    package.loaded["lib.nvim.explorer"] = {
      can_reveal = function()
        return can
      end,
      reveal = function(path)
        asked[#asked + 1] = path
        if answer == "raise" then error("tree broke") end
        return answer, "filetree"
      end,
    }
  end

  local real = vim.fn.tempname() .. "_tree_reveal.txt"
  vim.fn.writefile({ "x" }, real)
  local target = vim.fn.fnamemodify(real, ":p")

  -- a lib.nvim whose explorer cannot reveal yet: not offered
  package.loaded["lib.nvim.explorer"] = { current_path = function() end }
  check("tree_reveal.available: an explorer without reveal -> false", not tree_reveal.available())
  check("tree_reveal.target: no tree -> nil", tree_reveal.target(real) == nil)

  stand_in()
  can = false
  check("tree_reveal.available: no tree can reveal -> false", not tree_reveal.available())
  can = true
  check("tree_reveal.available: a tree can reveal -> true", tree_reveal.available())
  check(
    "tree_reveal.target: an existing file -> its absolute path",
    tree_reveal.target(real) == target
  )
  check(
    "tree_reveal.target: nil, empty, a display label -> nil",
    tree_reveal.target(nil) == nil
      and tree_reveal.target("") == nil
      and tree_reveal.target("Some Display Label") == nil
  )
  check("tree_reveal.target: asking does not reveal", #asked == 0)
  check(
    "tree_reveal.run: hands the tree the path",
    tree_reveal.run(target) == true and asked[1] == target,
    tostring(asked[1])
  )
  answer = false
  check("tree_reveal.run: the tree says no -> false", tree_reveal.run(target) == false)
  answer = "raise"
  check("tree_reveal.run: a tree that raises -> false", tree_reveal.run(target) == false)
  answer = true

  local keys = require("pickers.keys")
  local r = keys.resolve(require("pickers.config").get())
  check(
    "keys.resolve: reveal_in_tree carries <M-s> and the chord <leader>ft",
    has(r.reveal_in_tree.lhs, "<M-s>") and has(r.reveal_in_tree.lhs, "<leader>ft")
  )

  ---Let the scheduled/deferred reveal run; true when the tree was asked `n` times.
  local function asked_n(n)
    vim.wait(1000, function()
      return #asked >= n
    end, 10)
    return #asked == n
  end

  -- telescope: closes the picker only when the action can run
  local prev_state = package.loaded["telescope.actions.state"]
  local prev_actions = package.loaded["telescope.actions"]
  local entry, closed = { path = real }, 0
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_selection = function()
          return entry
        end,
      }
    end,
  }
  package.loaded["telescope.actions"] = {
    close = function()
      closed = closed + 1
    end,
  }
  local tm = require("pickers.entry_actions.adapters.telescope").get_mappings()
  check(
    "entry_actions.telescope: reveal_in_tree <M-s> (i, n), <leader>ft (n only)",
    tm.i["<M-s>"] ~= nil
      and tm.n["<M-s>"] ~= nil
      and tm.n["<leader>ft"] ~= nil
      and tm.i["<leader>ft"] == nil
  )
  asked = {}
  tm.i["<M-s>"](1)
  check(
    "entry_actions.telescope: reveal closes the picker, then asks the tree",
    closed == 1 and asked_n(1) and asked[1] == target
  )
  can = false
  tm.i["<M-s>"](1)
  check("entry_actions.telescope: no tree -> the picker stays open", closed == 1)
  can = true
  entry = { path = real .. ".missing" }
  tm.i["<M-s>"](1)
  check(
    "entry_actions.telescope: an entry that is no file -> stays open, tree not asked",
    closed == 1 and asked_n(1)
  )
  package.loaded["telescope.actions.state"] = prev_state
  package.loaded["telescope.actions"] = prev_actions

  -- snacks
  local snacks_adapter = require("pickers.entry_actions.adapters.snacks")
  local sa = snacks_adapter.get_actions()
  local sik = snacks_adapter.get_input_keys()
  check(
    "entry_actions.snacks: reveal_in_tree is a named action with a desc, keyed in both windows",
    type(sa.reveal_in_tree) == "table"
      and type(sa.reveal_in_tree.desc) == "string"
      and snacks_adapter.get_keys()["<leader>ft"] == "reveal_in_tree"
      and sik["<M-s>"][1] == "reveal_in_tree"
      and has(sik["<M-s>"].mode, "i")
      and vim.deep_equal(sik["<leader>ft"].mode, { "n" })
  )
  local snacks_closed = 0
  local picker = {
    close = function()
      snacks_closed = snacks_closed + 1
    end,
  }
  asked = {}
  sa.reveal_in_tree.action(picker, { file = real })
  check(
    "entry_actions.snacks: reveal closes the picker, then asks the tree",
    snacks_closed == 1 and asked_n(1) and asked[1] == target
  )
  can = false
  sa.reveal_in_tree.action(picker, { file = real })
  check("entry_actions.snacks: no tree -> the picker stays open", snacks_closed == 1)
  can = true

  -- fzf-lua: its process is closed already; a refusal resumes it, a reveal does not
  local prev_fzf = package.loaded["fzf-lua"]
  local resumed = 0
  package.loaded["fzf-lua"] = {
    resume = function()
      resumed = resumed + 1
    end,
  }
  local fa = require("pickers.entry_actions.adapters.fzf").get_actions()
  check("entry_actions.fzf: alt-s (reveal_in_tree) present", type(fa["alt-s"]) == "function")
  asked = {}
  fa["alt-s"]({ path = real })
  check("entry_actions.fzf: reveal asks the tree", asked_n(1) and asked[1] == target)
  vim.wait(150)
  check("entry_actions.fzf: a reveal does not resume the picker", resumed == 0)
  can = false
  fa["alt-s"]({ path = real })
  vim.wait(1000, function()
    return resumed > 0
  end, 10)
  check("entry_actions.fzf: no tree -> the picker is resumed", resumed == 1 and #asked == 1)
  can = true
  package.loaded["fzf-lua"] = prev_fzf

  -- cheatsheet: the row is there only while a tree can reveal
  local cheatsheet = require("pickers.cheatsheet")
  local with = table.concat(cheatsheet.lines(), "\n")
  check(
    "cheatsheet: reveal_in_tree is listed with its keys while a tree can reveal",
    with:find("<M-s> / <leader>ft", 1, true) ~= nil
      and with:find("Show in the file tree", 1, true) ~= nil
  )
  can = false
  local without = table.concat(cheatsheet.lines(), "\n")
  local without_fzf = table.concat(cheatsheet.lines({ reveal_in_tree = "alt-s" }), "\n")
  check(
    "cheatsheet: without such a tree the row is left out, on fzf-lua too",
    without:find("Show in the file tree", 1, true) == nil
      and without:find(" Tree", 1, true) == nil
      and without_fzf:find("Show in the file tree", 1, true) == nil
  )

  package.loaded["lib.nvim.explorer"] = prev_explorer

  -- The contract itself, on the real lib.nvim.explorer: a tree that signs in
  -- with `reveal` is asked, with the path, and its name comes back. A change
  -- of that signature in lib.nvim shows here, not in a picker.
  do
    local explorer = require("lib.nvim.explorer")
    local before = tree_reveal.available()
    local got = {}
    explorer.register({
      name = "pickers_spec_tree",
      filetypes = { "pickers_spec_tree" },
      reveal = function(path)
        got[#got + 1] = path
        return true
      end,
    })
    check(
      "tree_reveal on the real lib.nvim.explorer: no tree signed in -> not offered, one -> offered",
      before == false and tree_reveal.available() == true
    )
    check(
      "tree_reveal on the real lib.nvim.explorer: the tree gets the path",
      tree_reveal.run(target) == true and got[1] == target,
      vim.inspect(got)
    )
    explorer.unregister("pickers_spec_tree")
    check(
      "tree_reveal on the real lib.nvim.explorer: gone again once the tree signs out",
      tree_reveal.available() == false
    )
  end
  vim.fn.delete(real)
end

-- ── pickers.entry_actions.ocr_image — read the text of an image entry ──────
-- images.nvim and tesseract are stood in for (`images.ocr`, `images`,
-- `pickers.integrations.images`), so nothing depends on either being installed.
do
  local ocr_image = require("pickers.entry_actions.ocr_image")
  local prev = {
    ocr = package.loaded["images.ocr"],
    images = package.loaded["images"],
    integ = package.loaded["pickers.integrations.images"],
    state = package.loaded["telescope.actions.state"],
    actions = package.loaded["telescope.actions"],
    fzf = package.loaded["fzf-lua"],
  }
  local have_tesseract, started = true, {}
  package.loaded["images.ocr"] = {
    available = function()
      return have_tesseract
    end,
  }
  package.loaded["images"] = {
    ocr = function(path)
      started[#started + 1] = path
      return true
    end,
  }
  local integ = require("pickers.integrations.images")
  package.loaded["pickers.integrations.images"] = setmetatable({
    is_image = function(path)
      return path:lower():match("%.png$") ~= nil
    end,
  }, { __index = integ })

  local img = vim.fn.tempname() .. "_ocr.png"
  local txt = vim.fn.tempname() .. "_ocr.txt"
  vim.fn.writefile({ "x" }, img)
  vim.fn.writefile({ "x" }, txt)
  local target = vim.fn.fnamemodify(img, ":p")
  local function started_n(n)
    vim.wait(1000, function()
      return #started >= n
    end, 10)
    return #started == n
  end

  check("ocr_image.available: images.nvim and tesseract there -> true", ocr_image.available())
  have_tesseract = false
  check("ocr_image.available: no tesseract -> false", not ocr_image.available())
  check("ocr_image.target: no tesseract -> nil", ocr_image.target(img) == nil)
  have_tesseract = true
  check("ocr_image.target: an image -> its absolute path", ocr_image.target(img) == target)
  check(
    "ocr_image.target: nil, empty, a missing file, a non-image -> nil",
    ocr_image.target(nil) == nil
      and ocr_image.target("") == nil
      and ocr_image.target(img .. ".missing") == nil
      and ocr_image.target(txt) == nil
  )
  check("ocr_image.target: asking does not start the OCR", #started == 0)
  check(
    "ocr_image.run: hands images.nvim the path",
    ocr_image.run(target) == true and started[1] == target
  )

  local r = require("pickers.keys").resolve(require("pickers.config").get())
  check(
    "keys.resolve: ocr_image carries <M-u> and the chord <leader>io",
    has(r.ocr_image.lhs, "<M-u>") and has(r.ocr_image.lhs, "<leader>io")
  )

  -- telescope: closes the picker only when the action can run
  local entry, closed = { path = img }, 0
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_selection = function()
          return entry
        end,
      }
    end,
  }
  package.loaded["telescope.actions"] = {
    close = function()
      closed = closed + 1
    end,
  }
  local tm = require("pickers.entry_actions.adapters.telescope").get_mappings()
  check(
    "entry_actions.telescope: ocr_image <M-u> (i, n), <leader>io (n only)",
    tm.i["<M-u>"] ~= nil
      and tm.n["<M-u>"] ~= nil
      and tm.n["<leader>io"] ~= nil
      and tm.i["<leader>io"] == nil
  )
  started = {}
  tm.i["<M-u>"](1)
  check(
    "entry_actions.telescope: ocr closes the picker, then reads the image",
    closed == 1 and started_n(1) and started[1] == target
  )
  entry = { path = txt }
  tm.i["<M-u>"](1)
  check(
    "entry_actions.telescope: a non-image -> the picker stays open",
    closed == 1 and started_n(1)
  )

  -- snacks
  local snacks_adapter = require("pickers.entry_actions.adapters.snacks")
  local sa = snacks_adapter.get_actions()
  check(
    "entry_actions.snacks: ocr_image is a named action with a desc, keyed",
    type(sa.ocr_image) == "table"
      and type(sa.ocr_image.desc) == "string"
      and snacks_adapter.get_keys()["<leader>io"] == "ocr_image"
  )
  local snacks_closed = 0
  local picker = {
    close = function()
      snacks_closed = snacks_closed + 1
    end,
  }
  started = {}
  sa.ocr_image.action(picker, { file = img })
  check(
    "entry_actions.snacks: ocr closes the picker, then reads the image",
    snacks_closed == 1 and started_n(1) and started[1] == target
  )
  sa.ocr_image.action(picker, { file = txt })
  check("entry_actions.snacks: a non-image -> the picker stays open", snacks_closed == 1)

  -- fzf-lua: its process is closed already; a refusal resumes it, a read does not
  local resumed = 0
  package.loaded["fzf-lua"] = {
    resume = function()
      resumed = resumed + 1
    end,
  }
  local fa = require("pickers.entry_actions.adapters.fzf").get_actions()
  check("entry_actions.fzf: alt-u (ocr_image) present", type(fa["alt-u"]) == "function")
  started = {}
  fa["alt-u"]({ path = img })
  check("entry_actions.fzf: ocr reads the image", started_n(1) and started[1] == target)
  vim.wait(150)
  check("entry_actions.fzf: a read does not resume the picker", resumed == 0)
  fa["alt-u"]({ path = txt })
  vim.wait(150, function()
    return resumed > 0
  end, 10)
  check("entry_actions.fzf: a non-image resumes the picker", resumed == 1)

  -- the cheatsheet offers the row only while it can work
  local cheatsheet = require("pickers.cheatsheet")
  check(
    "cheatsheet: ocr_image is listed while OCR can run",
    table.concat(cheatsheet.lines(), "\n"):find("OCR", 1, true) ~= nil
  )
  have_tesseract = false
  check(
    "cheatsheet: ocr_image is left out without tesseract",
    table.concat(cheatsheet.lines(), "\n"):find("OCR", 1, true) == nil
  )

  package.loaded["images.ocr"] = prev.ocr
  package.loaded["images"] = prev.images
  package.loaded["pickers.integrations.images"] = prev.integ
  package.loaded["telescope.actions.state"] = prev.state
  package.loaded["telescope.actions"] = prev.actions
  package.loaded["fzf-lua"] = prev.fzf
  vim.fn.delete(img)
  vim.fn.delete(txt)
end

-- ── default direct keys must not shadow an engine's own default ─────────────
-- Read off the installed engines' defaults (snacks picker/config/defaults.lua,
-- telescope mappings.lua, fzf-lua defaults.lua keymap.fzf/actions.files) plus
-- fzf's native word-motion keys. A default that takes one of these silently
-- removes an engine feature (snacks <A-r> is toggle_regex, fzf-lua alt-g is
-- "first"), so a new default has to be picked from the free letters.
do
  local RESERVED = {
    ["<m-d>"] = "snacks inspect / fzf kill-word",
    ["<m-f>"] = "snacks toggle_follow / telescope scroll / fzf-lua toggle_follow",
    ["<m-h>"] = "snacks/fzf-lua toggle_hidden",
    ["<m-i>"] = "snacks/fzf-lua toggle_ignored",
    ["<m-r>"] = "snacks toggle_regex",
    ["<m-m>"] = "snacks toggle_maximize",
    ["<m-p>"] = "snacks toggle_preview",
    ["<m-w>"] = "snacks cycle_win",
    ["<m-b>"] = "snacks gh_browse / fzf backward-word",
    ["<m-k>"] = "telescope results_scrolling_right",
    ["<m-q>"] = "telescope/snacks/fzf-lua send to quickfix",
    ["<m-a>"] = "fzf-lua toggle-all",
    ["<m-g>"] = "fzf-lua first / snacks toggle_global",
  }
  local keys = require("pickers.keys")
  local offenders = {}
  for action, spec in pairs(keys.ACTIONS) do
    local default = spec.default
    if type(default) == "string" then default = { default } end
    for _, lhs in ipairs(default or {}) do
      if RESERVED[lhs:lower()] then
        offenders[#offenders + 1] = action .. " " .. lhs .. " (" .. RESERVED[lhs:lower()] .. ")"
      end
    end
  end
  check(
    "keys: no default direct lhs shadows an engine default",
    #offenders == 0,
    table.concat(offenders, "; ")
  )

  -- The same for fzf-lua, whose bindings are fixed (fzf bind syntax).
  local fzf_reserved = { ["alt-a"] = true, ["alt-g"] = true, ["alt-b"] = true, ["alt-f"] = true }
  fzf_reserved["alt-d"], fzf_reserved["alt-h"], fzf_reserved["alt-i"] = true, true, true
  fzf_reserved["alt-q"] = true
  local shadowed = {}
  for key in pairs(require("pickers.entry_actions.adapters.fzf").get_actions()) do
    if fzf_reserved[key] then shadowed[#shadowed + 1] = key end
  end
  table.sort(shadowed)
  check(
    "entry_actions.fzf: no fixed key shadows an fzf/fzf-lua default",
    #shadowed == 0,
    table.concat(shadowed, ",")
  )

  -- fzf hands the action a LIST of lines, or (other providers) a metadata table.
  local fzf_actions = require("pickers.entry_actions.adapters.fzf").get_actions()
  local prev_fzf = package.loaded["fzf-lua"]
  local resumed = false
  package.loaded["fzf-lua"] = {
    resume = function()
      resumed = true
    end,
  }
  local target = vim.fn.fnamemodify("fzf_shape.lua", ":p"):gsub("\\", "/")
  vim.fn.setreg("+", "")
  fzf_actions["ctrl-y"]({ path = target })
  check("entry_actions.fzf: a { path = ... } table is one entry", vim.fn.getreg("+") == target)
  -- the action resumes the picker on a deferred timer: let it fire against the stub, not
  -- against whatever is (not) installed once the stub is gone
  vim.wait(1000, function()
    return resumed
  end, 10)
  check("entry_actions.fzf: the copy action resumes the picker", resumed)
  package.loaded["fzf-lua"] = prev_fzf
end

-- ── entry_actions — copy handlers use the multi-selection, else the entry ───
do
  local config = require("pickers.config")
  config.apply({
    keys = { enable = true, copy_absolute = { "<C-y>", "[a", "[f" } },
  })
  local x, y = vim.fn.fnamemodify("ms_x.lua", ":p"), vim.fn.fnamemodify("ms_y.lua", ":p")
  local function slash(p)
    return (p:gsub("\\", "/"))
  end
  x, y = slash(x), slash(y)

  -- telescope: stub the state module the handler reads lazily.
  local prev_state = package.loaded["telescope.actions.state"]
  local multi, current = {}, { path = x }
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_multi_selection = function()
          return multi
        end,
        get_selection = function()
          return current
        end,
        original_win_id = nil,
      }
    end,
    -- one global for all pickers: the entry of the last one
    get_selected_entry = function()
      return { path = y }
    end,
  }
  local ts = require("pickers.entry_actions.adapters.telescope").get_mappings()
  vim.fn.setreg("+", "")
  ts.i["<C-y>"](1)
  check("entry_actions.telescope: no multi-selection -> the current entry", vim.fn.getreg("+") == x)
  multi = { { path = x }, { path = y } }
  ts.i["<C-y>"](1)
  check(
    "entry_actions.telescope: multi-selection -> every selected entry, one per line",
    vim.fn.getreg("+") == x .. "\n" .. y,
    vim.fn.getreg("+")
  )
  -- a key before the list is there: nothing is selected yet
  multi, current = {}, nil
  local prev_notify = vim.notify
  vim.notify = function() end
  vim.fn.setreg("+", "before")
  ts.i["<C-y>"](1)
  local acted = {}
  local system = require("pickers.entry_actions.system")
  local prev_run = system.run
  system.run = function(_, path)
    acted[#acted + 1] = path or "nothing"
  end
  local open_system = config.get().keys.open_system
  for lhs, fn in pairs(ts.n) do
    if vim.tbl_contains(open_system or {}, lhs) then fn(1) end
  end
  system.run = prev_run
  vim.notify = prev_notify
  check(
    "entry_actions.telescope: an early key does not copy the entry of the last picker",
    vim.fn.getreg("+") == "before",
    vim.fn.getreg("+")
  )
  check(
    "entry_actions.telescope: an early key does not open the entry of the last picker",
    #acted > 0 and not vim.tbl_contains(acted, y),
    vim.inspect(acted)
  )
  package.loaded["telescope.actions.state"] = prev_state

  -- snacks: `picker:selected({ fallback = true })` already folds "selection or current".
  local sn = require("pickers.entry_actions.adapters.snacks").get_actions()
  local picker = {
    selected = function()
      return { { file = x }, { file = y } }
    end,
  }
  vim.fn.setreg("+", "")
  sn.copy_absolute.action(picker, { file = x })
  check(
    "entry_actions.snacks: selected items -> one line each",
    vim.fn.getreg("+") == x .. "\n" .. y,
    vim.fn.getreg("+")
  )
  sn.copy_absolute.action({
    selected = function()
      return {}
    end,
  }, { file = y })
  check("entry_actions.snacks: nothing selected -> the item itself", vim.fn.getreg("+") == y)
end

-- ── pickers.cheatsheet — grouped, Essentials first ──────────────────────────
do
  local config = require("pickers.config")
  config.apply({
    keys = {
      enable = true,
      cheatsheet = { "<C-/>", "<M-?>" },
      open_background = { "<S-CR>", "<C-o>" },
    },
  })
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet = require("pickers.cheatsheet")
  local lines = cheatsheet.lines()
  local text = table.concat(lines, "\n")

  local function index_of(needle)
    for i, l in ipairs(lines) do
      if l:find(needle, 1, true) then return i end
    end
  end

  local essentials, copy = index_of(" Essentials"), index_of(" Copy path")
  check("cheatsheet: has an Essentials section", essentials ~= nil)
  check(
    "cheatsheet: Essentials comes before every other section",
    essentials ~= nil and copy ~= nil and essentials < copy and essentials <= 2
  )
  local sheet_row, bg_row =
    index_of("Show this cheatsheet"), index_of("Add entry to the buffer list")
  check(
    "cheatsheet: the cheatsheet key and <S-CR> are the first two rows",
    sheet_row == essentials + 1 and bg_row == essentials + 2,
    tostring(sheet_row) .. "/" .. tostring(bg_row)
  )
  check("cheatsheet: <S-CR> is listed", text:find("<S-CR> / <C-o>", 1, true) ~= nil)
  check(
    "cheatsheet: the new copy/system rows are listed",
    text:find("Copy absolute project root", 1, true) ~= nil
      and text:find("Copy path relative to the open buffer", 1, true) ~= nil
      and text:find("Reveal in the system file manager", 1, true) ~= nil
  )
  check(
    "cheatsheet: explains the insert/normal-mode split",
    text:find("only fire in normal mode", 1, true) ~= nil
  )

  -- An unbound action leaves its row out, and an empty group its title.
  config.apply({ keys = { open_system = false, reveal_in_manager = false } })
  local without = table.concat(cheatsheet.lines(), "\n")
  check("cheatsheet: an empty System group is not printed", without:find(" System", 1, true) == nil)

  config.apply({
    keys = {
      open_system = { "<M-o>", "<leader>sm" },
      reveal_in_manager = { "<M-x>", "<leader>fm" },
    },
  })
  package.loaded["pickers.cheatsheet"] = nil
end

-- ── pickers.entry_actions.extract.fzf — clean fields vs raw display line ────
do
  local extract = require("pickers.entry_actions.extract.fzf")

  -- Clean .path/.filename fields (fzf-lua-populated metadata, never carry an
  -- icon prefix) must survive untouched even when they contain a space --
  -- the icon-strip regex must not fire on them. Regression test: it used to
  -- unconditionally strip "first token + space" off *any* string reaching
  -- this point, corrupting e.g. Windows' "C:\Program Files\..." into
  -- "Files\...".
  check(
    "extract.fzf: clean .path with space survives",
    extract({ path = "C:/Program Files/foo.txt" }):find("Program Files", 1, true) ~= nil
  )
  check(
    "extract.fzf: clean .filename with space survives",
    extract({ filename = "/home/user/John Doe/notes.md" }):find("John Doe", 1, true) ~= nil
  )

  -- The raw display-line fallback (selected[1], no .path/.filename) DOES
  -- carry fzf's own icon/ANSI formatting and must still be stripped.
  local icon_line = "\239\130\156 /home/user/project/main.lua"
  local stripped = extract({ icon_line })
  check(
    "extract.fzf: icon-prefixed [1] fallback still stripped",
    stripped:find("main.lua", 1, true) ~= nil
  )
  check("extract.fzf: icon glyph removed", not stripped:find("239", 1, true))

  -- pickers.engines.fzf's own pick_item() hides the real absolute path after
  -- a tab on any row it attaches a previewer to ("<text>\t<file>", see its
  -- preview()) -- extract() must prefer that clean field over the icon-strip
  -- heuristic above, which assumes a single-field "icon path" line and would
  -- otherwise mangle both the tab and the path embedded after it. Regression
  -- test: a "[XY] repo/relative.lua"-style display text (pickers.
  -- git_status_filtered's own row format) has no icon prefix for the heuristic
  -- to strip, so this used to come back as an unusable, tab-and-bracket-laden
  -- string instead of the hidden absolute path.
  local cwd_fzf = (vim.fn.getcwd():gsub("\\", "/"))
  local abs_file = cwd_fzf .. "/pc_test_fzf_tab/src/foo.lua"
  local tabbed_line = "[ M] pc_test_fzf_tab/src/foo.lua\t" .. abs_file
  check(
    "extract.fzf: has_preview '<text>\\t<file>' row resolves the hidden file field",
    extract({ tabbed_line }) == abs_file
  )
end

-- ── quickfix: preview float + refine filter over a real :copen ──────────────
do
  local quickfix = require("pickers.quickfix")
  local config = require("pickers.config")

  -- Defaults and the deep-merge that keeps a `false` key.
  local cfg = config.get()
  check("quickfix: on by default", cfg.quickfix and cfg.quickfix.enabled == true)
  check(
    "quickfix: default keys",
    cfg.quickfix.keys.filter == "zf" and cfg.quickfix.keys.restore == "zF"
  )
  config.apply({ quickfix = { keys = { toggle_preview = false }, preview = { height = 6 } } })
  check("quickfix: apply merges preview.height", config.get().quickfix.preview.height == 6)
  check("quickfix: apply keeps a false key", config.get().quickfix.keys.toggle_preview == false)
  config.apply({
    quickfix = { keys = { toggle_preview = "p" }, preview = { height = 12, delay_ms = 0 } },
  })

  -- A temp file with known lines, a quickfix list pointing into it.
  local path = vim.fn.tempname() .. ".lua"
  local lines = {}
  for i = 1, 40 do
    lines[i] = ("local line_%d = %d"):format(i, i)
  end
  vim.fn.writefile(lines, path)
  vim.fn.setqflist({}, "r", {
    title = "Spec",
    items = {
      { filename = path, lnum = 20, text = "local line_20 = 20" },
      { filename = path, lnum = 5, text = "local line_5 = 5" },
      { filename = path, lnum = 33, text = "other text" },
    },
  })
  quickfix.setup(config.get())
  vim.cmd("copen")
  local qfwin = vim.api.nvim_get_current_win()
  local qfbuf = vim.api.nvim_get_current_buf()
  check("quickfix: attached on FileType qf", vim.b[qfbuf].pickers_quickfix_attached == true)
  check("quickfix: zf bound in the list", vim.fn.maparg("zf", "n", false, true).buffer == 1)

  -- Preview for the entry under the cursor: file lines around lnum, target highlighted.
  vim.api.nvim_win_set_cursor(qfwin, { 1, 0 })
  check("quickfix: preview drawn", quickfix.preview(qfwin) == true)
  local pwin = quickfix.preview_win(qfbuf)
  check("quickfix: preview window exists", pwin ~= nil and vim.api.nvim_win_is_valid(pwin))
  local pbuf = vim.api.nvim_win_get_buf(pwin)
  local plines = vim.api.nvim_buf_get_lines(pbuf, 0, -1, false)
  check(
    "quickfix: preview starts `context` lines above",
    plines[1] == "local line_16 = 16",
    plines[1]
  )
  check("quickfix: preview has `height` lines", #plines == 12, tostring(#plines))
  local marks = vim.api.nvim_buf_get_extmarks(
    pbuf,
    vim.api.nvim_create_namespace("pickers_quickfix"),
    0,
    -1,
    { details = true }
  )
  check("quickfix: target line highlighted", #marks == 1 and marks[1][2] == 4, vim.inspect(marks))
  local pcfg = vim.api.nvim_win_get_config(pwin)
  check(
    "quickfix: preview anchored to the list window",
    pcfg.relative == "win" and pcfg.focusable == false
  )

  -- Second entry: lnum 5 -> first shown line is 1.
  vim.api.nvim_win_set_cursor(qfwin, { 2, 0 })
  quickfix.preview(qfwin)
  plines = vim.api.nvim_buf_get_lines(pbuf, 0, -1, false)
  check("quickfix: preview clamps to the file start", plines[1] == "local line_1 = 1", plines[1])

  -- Toggle off closes, toggle on redraws.
  check("quickfix: toggle_preview off", quickfix.toggle_preview() == false)
  check("quickfix: preview closed", quickfix.preview_win(qfbuf) == nil)
  check("quickfix: toggle_preview on", quickfix.toggle_preview() == true)
  check("quickfix: preview back", quickfix.preview_win(qfbuf) ~= nil)

  -- Filter through the refine handle, non-destructively, then restore.
  quickfix.apply(qfwin) -- empty stack: remembers the original, keeps all three
  local h = quickfix.handle(qfbuf)
  check("quickfix: refine handle created", h ~= nil)
  h.stack[#h.stack + 1] = { field = "text", term = "line_", mode = "substr", negate = false }
  local shown, total = quickfix.apply(qfwin)
  check("quickfix: apply filters the list", shown == 2 and total == 3, shown .. "/" .. total)
  local q = vim.fn.getqflist({ items = 1, title = 1 })
  check("quickfix: list replaced", #q.items == 2 and q.items[2].lnum == 5)
  check(
    "quickfix: title shows the stack",
    q.title:find("text~line_", 1, true) ~= nil and q.title:find("(2/3)", 1, true) ~= nil,
    q.title
  )
  h.stack[#h.stack + 1] = { field = "text", term = "20", mode = "substr", negate = false }
  shown = quickfix.apply(qfwin)
  check("quickfix: a second clause filters the ORIGINAL list", shown == 1)
  quickfix.restore(qfwin)
  q = vim.fn.getqflist({ items = 1, title = 1 })
  check("quickfix: restore puts the full list back", #q.items == 3 and q.title == "Spec", q.title)
  check("quickfix: restore clears the stack", not h:is_active())

  -- Leaving the list closes the preview; disabling stops attaching.
  vim.cmd("wincmd p")
  vim.api.nvim_exec_autocmds("WinLeave", { buffer = qfbuf })
  check("quickfix: preview closed on WinLeave", quickfix.preview_win(qfbuf) == nil)
  vim.cmd("cclose")
  -- The qf buffer is reused across :cclose/:copen, so attach() is asked
  -- directly, with the per-buffer marker cleared and the feature off.
  config.apply({ quickfix = { enabled = false } })
  quickfix.setup(config.get())
  vim.api.nvim_buf_del_var(qfbuf, "pickers_quickfix_attached")
  quickfix.attach(qfbuf)
  check("quickfix: disabled -> not attached", vim.b[qfbuf].pickers_quickfix_attached ~= true)
  config.apply({ quickfix = { enabled = true } })
  vim.cmd("copen")
  qfwin = vim.api.nvim_get_current_win()

  -- Fix: an external replacement of the list (a fresh :grep, an LSP
  -- references list, ...) must not be clobbered by a stale remembered
  -- "original", and apply()/restore() must be able to tell the two apart.
  vim.fn.setqflist({}, "r", {
    title = "Spec2",
    items = {
      { filename = path, lnum = 20, text = "local line_20 = 20" },
      { filename = path, lnum = 5, text = "local line_5 = 5" },
      { filename = path, lnum = 33, text = "other text" },
    },
  })
  quickfix.apply(qfwin) -- reseed the original
  h.stack[#h.stack + 1] = { field = "text", term = "line_", mode = "substr", negate = false }
  quickfix.apply(qfwin)
  check("quickfix: filter active before an external replace", h:is_active())
  vim.fn.setqflist({}, "r", {
    title = "External",
    items = { { filename = path, lnum = 33, text = "other text" } },
  })
  quickfix.restore(qfwin)
  local ext = vim.fn.getqflist({ items = 1, title = 1 })
  check(
    "quickfix: restore does not clobber an externally-replaced list",
    #ext.items == 1 and ext.title == "External",
    ext.title
  )
  check("quickfix: restore still clears the stack", not h:is_active())
  h.stack[#h.stack + 1] = { field = "text", term = "other", mode = "substr", negate = false }
  local shown2, total2 = quickfix.apply(qfwin)
  check(
    "quickfix: apply after an external replace starts from the NEW list",
    shown2 == 1 and total2 == 1,
    shown2 .. "/" .. total2
  )
  quickfix.restore(qfwin)

  -- Fix: a stale bufnr on an item CACHED in `originals[qfbuf]` (a plain Lua
  -- table snapshot -- unlike getqflist()'s own bufnr field, Neovim does not
  -- retroactively fix it up when the buffer is later wiped) must fall back
  -- to item.filename when the refine handle filters it, not throw from
  -- nvim_buf_get_name on an invalid buffer id. This is exactly what
  -- handle_for()'s `path` field does on every apply()/filter().
  local scratch = vim.fn.bufadd(path)
  vim.fn.bufload(scratch)
  vim.api.nvim_buf_delete(scratch, { force = true })
  h.stack[#h.stack + 1] = { field = "path", term = ".lua", mode = "substr", negate = false }
  local ok_apply, kept = pcall(h.apply, h, { { bufnr = scratch, filename = path, text = "x" } })
  h:clear()
  check("quickfix: refine's path field survives a stale item bufnr", ok_apply, tostring(kept))

  -- Disk-read path (no loaded buffer): correct window, and a read that
  -- would run past EOF returns fewer lines instead of erroring.
  vim.fn.setqflist({}, "r", {
    title = "Disk read",
    items = { { filename = path, lnum = 33, text = "other text" } },
  })
  quickfix.preview(qfwin)
  local dbuf = vim.api.nvim_win_get_buf(quickfix.preview_win(qfbuf))
  local dlines = vim.api.nvim_buf_get_lines(dbuf, 0, -1, false)
  check(
    "quickfix: disk-read preview starts at context lines above lnum",
    dlines[1] == "local line_29 = 29",
    dlines[1]
  )
  vim.fn.setqflist({}, "r", {
    title = "Disk read near EOF",
    items = { { filename = path, lnum = 40, text = "local line_40 = 40" } },
  })
  quickfix.preview(qfwin)
  local ebuf = vim.api.nvim_win_get_buf(quickfix.preview_win(qfbuf))
  local elines = vim.api.nvim_buf_get_lines(ebuf, 0, -1, false)
  check(
    "quickfix: disk read near EOF returns fewer lines instead of erroring",
    #elines == 5 and elines[#elines] == "local line_40 = 40",
    #elines .. " " .. tostring(elines[#elines])
  )

  -- Fix: the debounce timer is closed (not left for GC) when the qf buffer
  -- is wiped while a preview is still pending.
  config.apply({ quickfix = { preview = { delay_ms = 1000 } } })
  quickfix.attach(qfbuf)
  check("quickfix: re-attached with the new config", vim.b[qfbuf].pickers_quickfix_attached == true)
  local closed, started = false, false
  local real_new_timer = vim.uv.new_timer
  vim.uv.new_timer = function()
    return {
      start = function()
        started = true
      end,
      stop = function() end,
      close = function()
        closed = true
      end,
    }
  end
  vim.api.nvim_exec_autocmds("CursorMoved", { buffer = qfbuf })
  vim.uv.new_timer = real_new_timer
  check("quickfix: CursorMoved armed the debounce timer", started)
  vim.api.nvim_exec_autocmds("BufWipeout", { buffer = qfbuf })
  check("quickfix: pending debounce timer is closed on BufWipeout", closed)
  config.apply({ quickfix = { preview = { delay_ms = 0 } } })

  vim.fn.delete(path)
end

-- ── pickers.sources.github — gh argv + JSON -> items (pure) ─────────────────
do
  local gh = require("pickers.sources.github")
  local argv = gh.command("issue", "all", 5)
  check(
    "github.command: gh issue list",
    argv[1] == "gh" and argv[2] == "issue" and argv[3] == "list"
  )
  check("github.command: state + limit", has(argv, "all") and has(argv, "5"))
  check("github.command: pr", gh.command("pr")[2] == "pr")
  local json = vim.json.encode({
    {
      number = 12,
      title = "Broken thing",
      state = "OPEN",
      url = "https://x/12",
      author = { login = "ann" },
    },
    { number = 7, title = "Old", state = "CLOSED", url = "https://x/7" },
    { title = "no number, skipped" },
  })
  local items, err = gh.parse(json, "issue")
  check("github.parse: two items", items ~= nil and #items == 2 and err == nil)
  check(
    "github.parse: text carries number/state/title/author",
    items[1].text:find("#12", 1, true) ~= nil
      and items[1].text:find("open", 1, true) ~= nil
      and items[1].text:find("@ann", 1, true) ~= nil,
    items[1].text
  )
  check(
    "github.parse: fields",
    items[2].number == 7 and items[2].url == "https://x/7" and items[2].kind == "issue"
  )
  local bad, bad_err = gh.parse("not json", "pr")
  check("github.parse: bad JSON reported", bad == nil and bad_err ~= nil)

  -- pick() hands the items to the given engine's pick_item.
  local got
  local fake_engine = {
    pick_item = function(opts)
      got = opts
    end,
  }
  local orig_fetch = gh.fetch
  gh.fetch = function(_, _, cb)
    cb(items, nil)
  end
  gh.pick("issue", "open", fake_engine)
  gh.fetch = orig_fetch
  check(
    "github.pick: prompt + items to pick_item",
    got ~= nil and got.prompt:find("Issues", 1, true) ~= nil and #got.items == 2
  )
end

-- ── pickers.browse — directory entries + the picker flow on a fake engine ───
do
  local browse = require("pickers.browse")
  local broot = vim.fn.tempname()
  -- macOS: tempname() says "/var/folders/..." while buffer names resolve to
  -- "/private/var/folders/...". Resolve both sides before comparing paths.
  ---@param path string
  ---@return string
  local function real(path)
    return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
  end
  vim.fn.mkdir(broot .. "/sub", "p")
  vim.fn.writefile({ "x" }, broot .. "/b.txt")
  vim.fn.writefile({ "y" }, broot .. "/A.lua")
  vim.fn.writefile({ "z" }, broot .. "/.hidden")

  local entries = browse.entries(broot)
  local texts = vim.tbl_map(function(e)
    return e.text
  end, entries)
  check(
    "browse.entries: .. first, dirs, files (case-insensitive), actions last",
    texts[1] == "../"
      and texts[2] == "sub/"
      and texts[3] == ".hidden"
      and texts[4] == "A.lua"
      and texts[5] == "b.txt"
      and texts[6] == "[+] new file…",
    vim.inspect(texts)
  )
  check(
    "browse.entries: file entries carry `file` for the preview",
    entries[5].file == entries[5].path
  )
  check(
    "browse.entries: hidden = false drops dotfiles",
    #browse.entries(broot, { hidden = false, actions = false }) == 4
  )
  check("browse.entries: unreadable dir -> empty", #browse.entries(broot .. "/nope") == 0)

  -- The order of filetree.nvim's own tree: by name, not by the row text (whose
  -- trailing `/` would sort `foo-x/` and `foo.bar/` before `foo/`), and a link
  -- to a directory is a directory.
  do
    local oroot = vim.fn.tempname()
    for _, name in ipairs({ "foo", "foo.bar", "Foo-x", "target" }) do
      vim.fn.mkdir(oroot .. "/" .. name, "p")
    end
    for _, name in ipairs({ "a", "a.txt", "B.md" }) do
      vim.fn.writefile({ "x" }, oroot .. "/" .. name)
    end
    -- a junction on Windows (needs no privilege), a symlink elsewhere
    local linked = vim.uv.fs_symlink(oroot .. "/target", oroot .. "/zlink", { junction = true })
    local got = vim.tbl_map(function(e)
      return e.text
    end, browse.entries(oroot, { actions = false }))
    table.remove(got, 1) -- `../`
    local want = { "foo/", "Foo-x/", "foo.bar/", "target/" }
    if linked then want[#want + 1] = "zlink/" end
    vim.list_extend(want, { "a", "a.txt", "B.md" })
    check(
      "browse.entries: sorted by name like the tree, a link to a directory is a directory",
      vim.deep_equal(got, want),
      vim.inspect(got)
    )
    vim.fn.delete(oroot, "rf")
  end

  -- The flow: pick a dir -> reopened there; pick a file -> edited.
  local prompts, last_opts = {}, nil
  local fake_engine = {
    pick_item = function(opts)
      prompts[#prompts + 1] = opts.prompt
      last_opts = opts
    end,
  }
  browse.open(broot, { engine_mod = fake_engine })
  check(
    "browse.open: prompt names the dir",
    #prompts == 1 and prompts[1]:find("Browse", 1, true) ~= nil
  )
  local sub
  for _, e in ipairs(last_opts.items) do
    if e.text == "sub/" then sub = e end
  end
  last_opts.on_select(sub)
  check(
    "browse.open: picking a dir reopens there",
    #prompts == 2 and last_opts.items[1].text == "../"
  )
  last_opts.on_select(last_opts.items[1])
  check("browse.open: .. goes back up", #prompts == 3)
  local file
  for _, e in ipairs(last_opts.items) do
    if e.text == "b.txt" then file = e end
  end
  last_opts.on_select(file)
  check(
    "browse.open: picking a file edits it",
    real(vim.api.nvim_buf_get_name(0)) == real(broot .. "/b.txt")
  )

  -- Fix: a name typed into "New file/directory in <dir>:"/"Rename to:"
  -- must not escape `dir` via a path separator or `..` -- these used to be
  -- joined onto `dir` with no validation at all.
  local orig_input = vim.ui.input
  local before_buf = vim.api.nvim_buf_get_name(0)
  browse.open(broot, { engine_mod = fake_engine })
  local new_file_action, new_dir_action
  for _, e in ipairs(last_opts.items) do
    if e.action == "new_file" then new_file_action = e end
    if e.action == "new_dir" then new_dir_action = e end
  end

  vim.ui.input = function(_, cb)
    cb("../escaped.txt")
  end
  last_opts.on_select(new_file_action)
  check(
    "browse: new_file rejects a name that would escape the directory",
    vim.api.nvim_buf_get_name(0) == before_buf
  )

  vim.ui.input = function(_, cb)
    cb("../escaped_dir")
  end
  last_opts.on_select(new_dir_action)
  check(
    "browse: new_dir rejects a name that would escape the directory",
    vim.fn.isdirectory(vim.fs.normalize(broot .. "/../escaped_dir")) == 0
  )

  vim.ui.input = function(_, cb)
    cb("gooddir")
  end
  last_opts.on_select(new_dir_action)
  check("browse: new_dir still allows a plain name", vim.fn.isdirectory(broot .. "/gooddir") == 1)
  vim.fn.delete(broot .. "/gooddir", "rf")
  vim.ui.input = orig_input

  -- Operations.
  check(
    "browse.new_dir",
    browse.new_dir(broot .. "/made") and vim.fn.isdirectory(broot .. "/made") == 1
  )
  local ok_r = browse.rename(broot .. "/b.txt", broot .. "/c.txt")
  check(
    "browse.rename",
    ok_r
      and vim.fn.filereadable(broot .. "/c.txt") == 1
      and vim.fn.filereadable(broot .. "/b.txt") == 0
  )
  check(
    "browse.rename: buffer follows",
    real(vim.api.nvim_buf_get_name(0)) == real(broot .. "/c.txt")
  )
  local ok_r2, err_r2 = browse.rename(broot .. "/c.txt", broot .. "/A.lua")
  check("browse.rename: refuses to overwrite", ok_r2 == false and err_r2 ~= nil)
  vim.cmd("enew!")
  check(
    "browse.delete: file",
    browse.delete(broot .. "/c.txt") and vim.fn.filereadable(broot .. "/c.txt") == 0
  )
  check(
    "browse.delete: dir",
    browse.delete(broot .. "/made") and vim.fn.isdirectory(broot .. "/made") == 0
  )

  -- The delete action asks through the shared dialog: declining keeps the file, accepting removes it.
  do
    local dialog = require("lib.nvim.ui.dialog")
    local real_yesno = dialog.yesno
    vim.fn.writefile({ "z" }, broot .. "/victim.txt")
    browse.open(broot, { engine_mod = fake_engine })
    local delete_action
    for _, e in ipairs(last_opts.items) do
      if e.action == "delete" then delete_action = e end
    end
    local asked
    for _, accept in ipairs({ false, true }) do
      dialog.yesno = function(question, label, cb, opts)
        asked = { question = question, label = label, kind = opts and opts.kind }
        cb(accept)
      end
      last_opts.on_select(delete_action) -- picks the entry to delete
      local victim
      for _, e in ipairs(last_opts.items) do
        if e.text == "victim.txt" then victim = e end
      end
      last_opts.on_select(victim)
      check(
        "browse: delete " .. (accept and "accepted" or "declined") .. " via dialog.yesno",
        asked ~= nil
          and asked.label == "delete"
          and asked.kind == "danger"
          and (vim.fn.filereadable(broot .. "/victim.txt") == 1) == not accept
      )
      if not accept then
        browse.open(broot, { engine_mod = fake_engine })
        for _, e in ipairs(last_opts.items) do
          if e.action == "delete" then delete_action = e end
        end
      end
    end
    -- answered later than the pick (the dialog answers on a later loop turn): nothing is deleted before, then as sync
    for _, accept in ipairs({ false, true }) do
      vim.fn.writefile({ "z" }, broot .. "/late.txt")
      local pending
      dialog.yesno = function(_, _, cb)
        pending = cb
      end
      browse.open(broot, { engine_mod = fake_engine })
      for _, e in ipairs(last_opts.items) do
        if e.action == "delete" then delete_action = e end
      end
      last_opts.on_select(delete_action)
      local late
      for _, e in ipairs(last_opts.items) do
        if e.text == "late.txt" then late = e end
      end
      last_opts.on_select(late)
      check(
        "browse: delete asked, file still there before the late answer (" .. tostring(accept) .. ")",
        pending ~= nil and vim.fn.filereadable(broot .. "/late.txt") == 1
      )
      pending(accept)
      check(
        "browse: a late " .. (accept and "yes deletes" or "no keeps") .. " the file",
        (vim.fn.filereadable(broot .. "/late.txt") == 1) == not accept
      )
      vim.fn.delete(broot .. "/late.txt")
    end
    dialog.yesno = real_yesno
  end
  vim.fn.delete(broot, "rf")
end

-- ── pickers.git_status_filtered — filter classification + row/item building ────
do
  local gsf = require("pickers.git_status_filtered")

  -- Pure classification, straight off the two-char porcelain code -- no git
  -- process, no repo, matches lib.nvim.git's own @class Lib.Git.StatusEntry.
  check("git_status_filtered.is_staged: 'M ' (staged modify)", gsf.is_staged("M "))
  check(
    "git_status_filtered.is_staged: ' M' (unstaged modify) is not staged",
    not gsf.is_staged(" M")
  )
  check("git_status_filtered.is_staged: '??' (untracked) is not staged", not gsf.is_staged("??"))
  check("git_status_filtered.is_staged: 'A ' (staged add)", gsf.is_staged("A "))
  check("git_status_filtered.is_staged: 'MM' (staged+unstaged modify)", gsf.is_staged("MM"))

  check("git_status_filtered.is_unstaged: ' M' (unstaged modify)", gsf.is_unstaged(" M"))
  check(
    "git_status_filtered.is_unstaged: 'M ' (staged only) is not unstaged",
    not gsf.is_unstaged("M ")
  )
  check(
    "git_status_filtered.is_unstaged: '??' (untracked) counts as unstaged",
    gsf.is_unstaged("??")
  )
  check("git_status_filtered.is_unstaged: 'MM' (staged+unstaged modify)", gsf.is_unstaged("MM"))

  check("git_status_filtered.matches_filter: 'all' never excludes", gsf.matches_filter("M ", "all"))
  check(
    "git_status_filtered.matches_filter: unknown filter defaults to 'all' behaviour",
    gsf.matches_filter("M ", "not_a_real_filter")
  )
  check("git_status_filtered.matches_filter: staged/'M '", gsf.matches_filter("M ", "staged"))
  check(
    "git_status_filtered.matches_filter: staged/'??' excluded",
    not gsf.matches_filter("??", "staged")
  )
  check("git_status_filtered.matches_filter: unstaged/' M'", gsf.matches_filter(" M", "unstaged"))
  check(
    "git_status_filtered.matches_filter: unstaged/'M ' excluded",
    not gsf.matches_filter("M ", "unstaged")
  )

  -- build_rows: filtering + sorting a fixture status map, no git involved.
  local fixture_map = {
    ["b/staged_add.lua"] = { code = "A ", orig_path = nil },
    ["a/unstaged_modify.lua"] = { code = " M", orig_path = nil },
    ["c/untracked.lua"] = { code = "??", orig_path = nil },
    ["both.lua"] = { code = "MM", orig_path = nil },
  }
  local rows_all = gsf.build_rows(fixture_map, "all")
  check("git_status_filtered.build_rows: 'all' keeps every entry", #rows_all == 4)
  local paths_all = vim.tbl_map(function(r)
    return r.path
  end, rows_all)
  check(
    "git_status_filtered.build_rows: sorted by path",
    vim.deep_equal(
      paths_all,
      { "a/unstaged_modify.lua", "b/staged_add.lua", "both.lua", "c/untracked.lua" }
    ),
    vim.inspect(paths_all)
  )

  local rows_staged = gsf.build_rows(fixture_map, "staged")
  local paths_staged = vim.tbl_map(function(r)
    return r.path
  end, rows_staged)
  check(
    "git_status_filtered.build_rows: 'staged' drops the untracked+unstaged-only entries",
    vim.deep_equal(paths_staged, { "b/staged_add.lua", "both.lua" }),
    vim.inspect(paths_staged)
  )

  local rows_unstaged = gsf.build_rows(fixture_map, "unstaged")
  local paths_unstaged = vim.tbl_map(function(r)
    return r.path
  end, rows_unstaged)
  check(
    "git_status_filtered.build_rows: 'unstaged' drops the staged-only entry, keeps untracked",
    vim.deep_equal(paths_unstaged, { "a/unstaged_modify.lua", "both.lua", "c/untracked.lua" }),
    vim.inspect(paths_unstaged)
  )

  -- `git rm --cached`: git lists the path twice, lib.nvim keeps the staged code in `index_code`.
  local function codes(entry, filter)
    return vim.tbl_map(function(r)
      return r.path .. ":" .. r.code
    end, gsf.build_rows({ ["kept.lua"] = entry }, filter))
  end
  local uncached = { code = "??", index_code = "D " }
  local staged_codes = codes(uncached, "staged")
  check(
    "git_status_filtered.build_rows: 'staged' lists a file after git rm --cached, as D",
    vim.deep_equal(staged_codes, { "kept.lua:D " }),
    vim.inspect(staged_codes)
  )
  check(
    "git_status_filtered.build_rows: ... 'all' and 'unstaged' list it once, as untracked",
    vim.deep_equal(codes(uncached, "all"), { "kept.lua:??" })
      and vim.deep_equal(codes(uncached, "unstaged"), { "kept.lua:??" })
  )
  check(
    "git_status_filtered.build_rows: without index_code (older lib.nvim) 'staged' leaves it out",
    #codes({ code = "??" }, "staged") == 0 and #codes({ code = "??" }, "all") == 1
  )

  check("git_status_filtered.build_rows: nil map -> empty", #gsf.build_rows(nil, "all") == 0)

  -- to_items: pure string joins, no filesystem access.
  local items = gsf.to_items(rows_staged, "/repo")
  check(
    "git_status_filtered.to_items: text is '[code] path'",
    items[1].text == "[A ] b/staged_add.lua" and items[2].text == "[MM] both.lua"
  )
  check(
    "git_status_filtered.to_items: file is repo_root/path, for the picker's preview",
    items[1].file == "/repo/b/staged_add.lua"
  )
  check("git_status_filtered.to_items: kind is 'file'", items[1].kind == "file")

  -- toggle_rows: three rows, current one marked, rest not.
  local toggles = gsf.toggle_rows("staged")
  check("git_status_filtered.toggle_rows: three rows", #toggles == 3)
  check(
    "git_status_filtered.toggle_rows: current filter marked '[x]', others '[ ]'",
    toggles[1].text:find("^%[ %]")
      and toggles[2].text:find("^%[x%]")
      and toggles[3].text:find("^%[ %]")
  )
  check(
    "git_status_filtered.toggle_rows: each row carries its own filter + kind",
    toggles[1].filter == "all"
      and toggles[2].filter == "staged"
      and toggles[3].filter == "unstaged"
      and toggles[1].kind == "toggle"
  )
  check(
    "git_status_filtered.toggle_rows: omitted root -> no path field (pure-classification callers)",
    toggles[1].path == nil
  )

  -- toggle_rows(current, root): carries a real path (repo root) -- without
  -- this, pickers.entry_actions fired on a toggle row falls through
  -- extract.snacks' `item.text` fallback and copies/creates against this
  -- row's DISPLAY LABEL instead of warning "No valid path found" (see
  -- pickers.entry_actions.extract.snacks and pickers.browse's own `path =
  -- dir` precedent for the same "give every row an own path" idea).
  local toggles_rooted = gsf.toggle_rows("all", "/repo")
  check(
    "git_status_filtered.toggle_rows: root -> every row carries path = root",
    toggles_rooted[1].path == "/repo"
      and toggles_rooted[2].path == "/repo"
      and toggles_rooted[3].path == "/repo"
  )

  -- open(): the flow on a fake engine + a stubbed lib.nvim.git, same
  -- fake-engine technique pickers.browse's own suite above uses. No real git
  -- process, no real repo.
  local prev_git = package.loaded["lib.nvim.git"]
  -- A real absolute directory (nothing written into it — `:edit` never
  -- requires the target file to exist), not a literal "/fake/repo" string:
  -- Windows only treats a path as absolute with a drive letter, so a bare
  -- leading "/" would silently resolve relative to the cwd instead and the
  -- edit-opens-the-right-buffer assertion below would compare the wrong path.
  -- Resolved: the edited buffer's name is the real path (macOS: /private/var/..., not /var/...).
  local tmp_dir = vim.fn.fnamemodify(vim.fn.tempname(), ":h")
  local fake_root = vim.uv.fs_realpath(tmp_dir) or tmp_dir
  local fake_map = {
    ["x.lua"] = { code = "M ", orig_path = nil },
    ["y.lua"] = { code = " M", orig_path = nil },
  }
  -- answers at once: the order and the staleness of the two calls are git_status_async_spec.lua's subject
  package.loaded["lib.nvim.git"] = {
    run_async = function(_, _, on_done)
      on_done({ ok = true, stdout = fake_root .. "\n" })
    end,
    status_porcelain_async = function(_, on_done)
      on_done(fake_map, nil)
    end,
  }

  local last_opts
  local fake_engine = {
    pick_item = function(o)
      last_opts = o
    end,
  }
  gsf.open({ engine_mod = fake_engine })
  check(
    "git_status_filtered.open: prompt names the active filter",
    last_opts.prompt:find("both", 1, true) ~= nil
  )
  check(
    "git_status_filtered.open: toggle rows first, then both file rows",
    last_opts.items[1].kind == "toggle"
      and last_opts.items[2].kind == "toggle"
      and last_opts.items[3].kind == "toggle"
      and last_opts.items[4].kind == "file"
      and last_opts.items[5].kind == "file"
  )
  check(
    "git_status_filtered.open: toggle rows carry the real repo root as path",
    last_opts.items[1].path == fake_root
      and last_opts.items[2].path == fake_root
      and last_opts.items[3].path == fake_root
  )

  -- Selecting the "staged only" toggle row reopens the list, filtered.
  local staged_toggle
  for _, it in ipairs(last_opts.items) do
    if it.kind == "toggle" and it.filter == "staged" then staged_toggle = it end
  end
  last_opts.on_select(staged_toggle)
  -- the list is reopened on the next turn
  vim.wait(1000, function()
    return last_opts.prompt:find("staged only", 1, true) ~= nil
  end)
  check(
    "git_status_filtered.open: toggling to 'staged' reopens with only the staged row",
    last_opts.prompt:find("staged only", 1, true) ~= nil
      and #last_opts.items == 4 -- 3 toggle rows + 1 staged file row
      and last_opts.items[4].path == "x.lua"
  )

  -- Selecting a file row edits it.
  local file_row = last_opts.items[4]
  last_opts.on_select(file_row)
  check(
    "git_status_filtered.open: picking a file row edits repo_root/path",
    vim.fs.normalize(vim.api.nvim_buf_get_name(0)) == vim.fs.normalize(fake_root .. "/x.lua")
  )
  vim.cmd("enew!")

  package.loaded["lib.nvim.git"] = prev_git
end

-- ── pickers.tabs — groups, switch, query carry-over, title suffix ────────────
do
  local tabs = require("pickers.tabs")
  local config = require("pickers.config")
  check("tabs: default groups", has(tabs.names(), "default") and has(tabs.names(), "git"))
  config.apply({ tabs = { groups = { mine = { "cwd files", "builtin buffers" }, git = false } } })
  check(
    "tabs: apply adds a group and drops one",
    has(tabs.names(), "mine") and not has(tabs.names(), "git")
  )
  check("tabs: unknown group -> nil", tabs.targets("nope") == nil)

  -- command.handle stubbed: record the fargs + query each run gets.
  local command = require("pickers.command")
  local orig_handle = command.handle
  local runs = {}
  command.handle = function(opts)
    runs[#runs + 1] = { fargs = opts.fargs, query = opts.query }
  end
  -- A `builtin` target goes to pickers.builtins directly (command.handle does not
  -- know it); it has no query slot, so the query is dropped.
  local builtins_mod = require("pickers.builtins")
  local orig_builtins_run = builtins_mod.run
  builtins_mod.run = function(name)
    runs[#runs + 1] = { fargs = { "builtin", name } }
  end
  check("tabs: no state before open", tabs.current() == nil and tabs.title_suffix() == "")
  tabs.open("mine")
  check(
    "tabs.open: runs the first target",
    #runs == 1 and table.concat(runs[1].fargs, " ") == "cwd files" and runs[1].query == nil
  )
  check("tabs: title suffix", tabs.title_suffix() == " [1/2 cwd files]", tabs.title_suffix())
  check("tabs.next: switches", tabs.next("foo") == true)
  vim.wait(50, function()
    return #runs == 2
  end)
  check(
    "tabs.next: next target with the query",
    #runs == 2 and table.concat(runs[2].fargs, " ") == "builtin buffers" and runs[2].query == nil,
    vim.inspect(runs[2])
  )
  tabs.next("bar")
  vim.wait(50, function()
    return #runs == 3
  end)
  check("tabs.next: wraps around", #runs == 3 and table.concat(runs[3].fargs, " ") == "cwd files")
  tabs.prev()
  vim.wait(50, function()
    return #runs == 4
  end)
  check(
    "tabs.prev: back to the last target",
    #runs == 4 and table.concat(runs[4].fargs, " ") == "builtin buffers"
  )
  tabs.reset()
  check("tabs.switch: nothing active -> false", tabs.switch(1) == false)
  builtins_mod.run = orig_builtins_run
  command.handle = orig_handle
  config.apply({
    tabs = {
      groups = {
        git = { "builtin git_branches", "builtin git_log", "builtin git_stash" },
        mine = false,
      },
    },
  })

  -- The query reaches the files action through command.handle.
  local files = require("pickers.actions.files")
  local orig_run = files.run
  local seen_source
  files.run = function(source)
    seen_source = source
  end
  local orig_load = require("pickers.engines").load
  require("pickers.engines").load = function()
    return { pick_files = function() end }
  end
  command.handle({ fargs = { "cwd", "files" }, query = "carried" })
  require("pickers.engines").load = orig_load
  files.run = orig_run
  check(
    "command.handle: query lands on the source",
    seen_source ~= nil and seen_source.query == "carried"
  )

  -- Fix: a picker opened outside the tab machinery forgets a group left
  -- active by some other closing path (Esc, :q, ...) than tab_next/prev --
  -- command.handle is the one entry point every launcher funnels through.
  do
    command.handle = function() end
    tabs.open("git")
    check("tabs: state set by open()", tabs.current() ~= nil)
    command.handle = orig_handle
    require("pickers.engines").load = function()
      return { pick_files = function() end }
    end
    files.run = function() end
    command.handle({ fargs = { "cwd", "files" } })
    check("command.handle: forgets a stale tab group opened by other means", tabs.current() == nil)

    command.handle = function() end
    tabs.open("git")
    command.handle = orig_handle
    command.handle({ fargs = { "builtin", "buffers" }, from_tabs = true })
    check(
      "command.handle: from_tabs=true does not reset the group it is continuing",
      tabs.current() ~= nil
    )
    require("pickers.engines").load = orig_load
    files.run = orig_run
    tabs.reset()
  end

  -- keys: the new opt-in actions resolve unbound by default and bind when set.
  local keys = require("pickers.keys")
  local r = keys.resolve(config.get())
  check("keys: tab_next unbound by default", r.tab_next ~= nil and #r.tab_next.lhs == 0)
  config.apply({ keys = { tab_next = "<Tab>", tab_prev = "<S-Tab>" } })
  r = keys.resolve(config.get())
  check("keys: tab_next bound", has(r.tab_next.lhs, "<Tab>"))
  local ts = require("pickers.keys.adapters.telescope").mappings(r)
  local sw = require("pickers.keys.adapters.snacks").win(r)
  local acts = keys.snacks_actions()
  check(
    "keys/snacks: tab_next in win keys + actions",
    sw.input.keys["<Tab>"] ~= nil and type(acts.tab_next) == "function"
  )
  check(
    "keys/fzf: tab_next reported as skipped",
    has(require("pickers.keys.adapters.fzf").skipped(r), "tab_next")
  )
  check(
    "keys/telescope: tab_next maps to a function (or telescope absent)",
    ts.i["<Tab>"] == nil or type(ts.i["<Tab>"]) == "function"
  )
  -- Outside a tab group the key must not close the picker; on <Tab>/<S-Tab> it
  -- falls back to the engine's own select-and-step so multi-select keeps working.
  do
    check(
      "keys/snacks: <Tab> routes to the select-fallback variant",
      sw.input.keys["<Tab>"][1] == "tab_next_select_next"
        and sw.list.keys["<S-Tab>"] == "tab_prev_select_prev"
        and type(acts.tab_next_select_next) == "function"
    )
    config.apply({ keys = { tab_next = "<C-l>", tab_prev = "<C-h>" } })
    local sw2 = require("pickers.keys.adapters.snacks").win(keys.resolve(config.get()))
    check("keys/snacks: other lhs keeps the plain action", sw2.input.keys["<C-l>"][1] == "tab_next")
    config.apply({ keys = { tab_next = "<Tab>", tab_prev = "<S-Tab>" } })

    tabs.reset()
    local ran, closed, notified = {}, false, false
    local plain_buf = vim.api.nvim_create_buf(false, true)
    local tab_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_var(tab_buf, "pickers_tab_picker", true)
    ---@param buf integer
    local function fake(buf)
      return {
        input = {
          filter = { pattern = "q" },
          win = { buf = buf },
          get = function()
            return "q"
          end,
        },
        action = function(_, name)
          ran[#ran + 1] = name
        end,
        close = function()
          closed = true
        end,
      }
    end
    local orig_switch, orig_not_tab = tabs.switch, tabs.not_a_tab_picker
    tabs.switch = function(delta, query)
      ran[#ran + 1] = ("switch:%d:%s"):format(delta, tostring(query))
      return true
    end
    tabs.not_a_tab_picker = function()
      notified = true
    end

    -- No group at all: <Tab> keeps multi-select, another key only says so.
    acts.tab_next_select_next(fake(plain_buf))
    check(
      "tabs/snacks: no group, <Tab> -> select_and_next, nothing closed",
      ran[1] == "select_and_next" and not closed and not notified
    )
    acts.tab_next(fake(plain_buf))
    check(
      "tabs/snacks: no group, other key -> only notifies, nothing closed",
      notified and not closed
    )

    -- A group left active by Esc must not hijack <Tab> in an unrelated picker.
    ran = {}
    local builtin_calls = {}
    local builtins = require("pickers.builtins")
    local orig_builtin_run = builtins.run
    builtins.run = function(name)
      builtin_calls[#builtin_calls + 1] = name
    end
    command.handle = function() end
    tabs.switch = orig_switch
    tabs.open("git") -- all builtin targets
    tabs.switch = function(delta, query)
      ran[#ran + 1] = ("switch:%d:%s"):format(delta, tostring(query))
      return true
    end
    check(
      "tabs.open: a `builtin` target runs pickers.builtins, not command.handle",
      builtin_calls[1] == "git_branches"
    )
    acts.tab_next_select_next(fake(plain_buf))
    check(
      "tabs/snacks: stale group, untagged picker -> select_and_next, nothing closed",
      ran[1] == "select_and_next" and not closed
    )
    ran = {}
    acts.tab_prev_select_prev(fake(tab_buf))
    check(
      "tabs/snacks: tagged picker of the active group -> closes, switch carries the query",
      closed and ran[1] == "switch:-1:q"
    )
    builtins.run = orig_builtin_run
    command.handle = orig_handle
    tabs.switch, tabs.not_a_tab_picker = orig_switch, orig_not_tab
    tabs.reset()
    check("tabs.is_tab_buffer: false without a group", tabs.is_tab_buffer(tab_buf) == false)

    -- Regression: the native fallback follows the PHYSICAL lhs, not which of
    -- tab_next/tab_prev it happens to be bound to -- a swapped config must not
    -- invert the step direction of the key the user actually pressed.
    config.apply({ keys = { tab_next = "<S-Tab>", tab_prev = "<Tab>" } })
    local sw_swapped = require("pickers.keys.adapters.snacks").win(keys.resolve(config.get()))
    check(
      "keys/snacks: swapped lhs, action_name still keyed by the physical key",
      sw_swapped.input.keys["<S-Tab>"][1] == "tab_next_select_prev"
        and sw_swapped.input.keys["<Tab>"][1] == "tab_prev_select_next"
    )
    ran, closed, notified = {}, false, false
    acts.tab_next_select_prev(fake(plain_buf))
    check(
      "tabs/snacks: swapped lhs, <S-Tab> pressed -> select_and_prev (its own default)",
      ran[1] == "select_and_prev" and not closed and not notified
    )
    ran = {}
    acts.tab_prev_select_next(fake(plain_buf))
    check(
      "tabs/snacks: swapped lhs, <Tab> pressed -> select_and_next (its own default)",
      ran[1] == "select_and_next" and not closed and not notified
    )
    config.apply({ keys = { tab_next = "<Tab>", tab_prev = "<S-Tab>" } })

    -- telescope adapter: same split (needs telescope; skipped when absent)
    local ok_ts, ts_actions = pcall(require, "telescope.actions")
    if ok_ts then
      local calls = {}
      local saved = {}
      for _, name in ipairs({
        "toggle_selection",
        "move_selection_worse",
        "move_selection_better",
        "close",
      }) do
        saved[name] = ts_actions[name]
        ts_actions[name] = function()
          calls[#calls + 1] = name
        end
      end
      local tsm = require("pickers.keys.adapters.telescope").mappings(keys.resolve(config.get()))
      tsm.i["<Tab>"](plain_buf)
      check(
        "tabs/telescope: untagged picker, <Tab> toggles selection and steps, nothing closed",
        table.concat(calls, ",") == "toggle_selection,move_selection_worse"
      )

      -- Regression: swapped lhs -- the native step still follows <Tab>'s own meaning
      -- (toggle + worse) even though <Tab> is now bound to tab_prev (delta -1), not
      -- the "move_selection_better" the old delta-keyed logic would have run.
      calls = {}
      config.apply({ keys = { tab_next = "<S-Tab>", tab_prev = "<Tab>" } })
      local tsm_swapped =
        require("pickers.keys.adapters.telescope").mappings(keys.resolve(config.get()))
      tsm_swapped.i["<Tab>"](plain_buf)
      check(
        "tabs/telescope: swapped lhs, <Tab> pressed -> still toggle + worse",
        table.concat(calls, ",") == "toggle_selection,move_selection_worse"
      )
      config.apply({ keys = { tab_next = "<Tab>", tab_prev = "<S-Tab>" } })

      for name, fn in pairs(saved) do
        ts_actions[name] = fn
      end
    end
    pcall(vim.api.nvim_buf_delete, plain_buf, { force = true })
    pcall(vim.api.nvim_buf_delete, tab_buf, { force = true })
  end
  config.apply({ keys = { tab_next = false, tab_prev = false } })

  -- Regression: the FileType autocmd used to be `once = true`, so only the FIRST
  -- matching buffer got tagged -- wrong whenever the target goes through an
  -- interactive selector (`dir`, `repos`, a collection with `prefix`) before the
  -- real action picker opens, since the selector's own prompt buffer consumed the
  -- tag and the real target picker never got it. Now every matching buffer that
  -- appears while armed gets tagged (each one also refreshes the disarm window).
  do
    command.handle = function() end
    tabs.reset()
    tabs.open("default")
    local selector_buf = vim.api.nvim_create_buf(false, true)
    local real_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_option_value("filetype", "snacks_picker_input", { buf = selector_buf })
    vim.api.nvim_set_option_value("filetype", "TelescopePrompt", { buf = real_buf })
    check(
      "tabs: arm_tag tags every matching buffer while armed, not only the first",
      tabs.is_tab_buffer(selector_buf) and tabs.is_tab_buffer(real_buf)
    )
    pcall(vim.api.nvim_buf_delete, selector_buf, { force = true })
    pcall(vim.api.nvim_buf_delete, real_buf, { force = true })
    tabs.reset()
    command.handle = orig_handle
  end
end

-- ── :Pickers completion (composer) — needs lib.nvim; skip cleanly if absent ─
-- Registers the real :Pickers command (as plugin/pickers.lua would) and drives
-- its actual completion via getcompletion(), exercising the composer route
-- tree end-to-end rather than a since-removed pure-function shim.
do
  local ok, cmp = pcall(require, "pickers.command.composer")
  if not ok then
    print("  skip :Pickers completion tests (lib.nvim not on runtimepath)")
  else
    -- This block's own collection, not leftover state from an earlier one --
    -- config.reset() above (LUA-87 block) wipes any collection a prior block
    -- applied, so "notes" has to be configured here to be asserted below.
    require("pickers.config").apply({ collections = { { name = "notes", dir = "/tmp/notes" } } })
    cmp.register(require("pickers.config").get())

    local scopes = vim.fn.getcompletion("Pickers ", "cmdline")
    check("complete: built-in cwd", has(scopes, "cwd"))
    check("complete: built-in config", has(scopes, "config"))
    check("complete: collection notes", has(scopes, "notes"))

    local acts = vim.fn.getcompletion("Pickers cwd ", "cmdline")
    check("complete: action files", has(acts, "files"))
    check("complete: action grep", has(acts, "grep"))

    local filtered = vim.fn.getcompletion("Pickers co", "cmdline")
    check("complete: filter 'co' includes config", has(filtered, "config"))
    check("complete: filter 'co' excludes cwd", not has(filtered, "cwd"))

    check("complete: built-in builtin", has(scopes, "builtin"))
    local builtin_names = vim.fn.getcompletion("Pickers builtin ", "cmdline")
    check("complete: builtin git_branches", has(builtin_names, "git_branches"))
    check("complete: builtin lsp_definitions", has(builtin_names, "lsp_definitions"))

    -- UI-05: `:Pickers builtin <unknown>` asks which builtin to run instead of
    -- only printing the "<Tab> to list them" hint.
    local kit = require("lib.nvim.ui.kit")
    local orig_select = kit.select
    local offered
    kit.select = function(o)
      offered = o.items
    end
    pcall(vim.cmd, "Pickers builtin git_brnches")
    kit.select = orig_select
    check(
      ":Pickers builtin <unknown> offers the builtins, closest first",
      offered ~= nil and offered[1] == "git_branches"
    )

    -- dir's nav slot: aliases, numeric depths, and the "path=" prefix.
    local nav_completion = vim.fn.getcompletion("Pickers dir ", "cmdline")
    check("complete: dir nav offers action words too", has(nav_completion, "files"))
    check("complete: dir nav offers depth_aliases (git)", has(nav_completion, "git"))
    check("complete: dir nav offers numeric depth 3", has(nav_completion, "3"))
    check("complete: dir nav offers path=", has(nav_completion, "path="))

    -- A collection named "cwd" collides with a built-in scope: M.register's
    -- `used` guard must skip it (first-match-wins) rather than ask the
    -- composer to register the same route path twice.
    require("pickers.config").apply({
      collections = {
        { name = "cwd", dir = vim.fn.getcwd() },
        { name = "notes", dir = "/tmp/notes" },
      },
    })
    local ok_reregister = pcall(cmp.register, require("pickers.config").get())
    check("complete: re-register with a colliding collection name does not throw", ok_reregister)

    local scopes2 = vim.fn.getcompletion("Pickers ", "cmdline")
    local cwd_count = 0
    for _, s in ipairs(scopes2) do
      if s == "cwd" then cwd_count = cwd_count + 1 end
    end
    check("complete: colliding collection name does not appear twice", cwd_count == 1)

    local acts2 = vim.fn.getcompletion("Pickers cwd ", "cmdline")
    check(
      "complete: built-in cwd route still resolves actions after collision",
      has(acts2, "files")
    )

    require("pickers.config").apply({ collections = {} })
  end
end

-- ── :Pickers option float — every positional argument has a one-line text ───
-- lib.nvim's help float (<M-h> on the command line) shows one line per positional argument,
-- taken from the argument's `desc`, the text of its type (`register_type`) or, for a closed set,
-- `enum_desc`. Pins that no route of :Pickers ships an argument without one, and that the lines
-- keep the float's house style: one short line, no trailing full stop. A lib.nvim
-- without `help.undocumented` / `arg_desc` fails the case by name (NEW-43).
do
  local okc, composer = pcall(require, "lib.nvim.bindings.usercmd.composer")
  local oke, entries = pcall(require, "lib.nvim.bindings.usercmd.composer.help.entries")
  if
    not (
      okc
      and oke
      and type(composer.help) == "table"
      and type(composer.help.undocumented) == "function"
      and type(entries.arg_desc) == "function"
    )
  then
    check(
      "option float: lib.nvim lacks composer.help.undocumented / entries.arg_desc: update lib.nvim",
      false,
      ""
    )
  else
    -- A collection route is generated per collection, so one is configured to cover it too.
    require("pickers.config").apply({ collections = { { name = "notes", dir = "/tmp/notes" } } })
    require("pickers.command.composer").register(require("pickers.config").get())

    local missing = {}
    for _, m in ipairs(composer.help.undocumented("Pickers", { args = true })) do
      missing[#missing + 1] = ("%s %s %s"):format(m.route, m.kind, m.name)
    end
    check(
      "option float: every :Pickers flag and argument has a text",
      #missing == 0,
      table.concat(missing, ", ")
    )

    local function house_style(text)
      return type(text) == "string"
        and text ~= ""
        and not text:find("\n", 1, true)
        and #text <= 80
        and not text:find("%.$")
    end

    local handle = composer.registry().Pickers
    local walked, bad = 0, {}
    for _, route in ipairs(handle and handle:spec().routes or {}) do
      for _, arg in ipairs(route.args or {}) do
        walked = walked + 1
        local label = table.concat(route.path, " ") .. " " .. arg.name
        if not house_style(entries.arg_desc(arg)) then bad[#bad + 1] = label end
        for value, text in pairs(arg.enum_desc or {}) do
          if not house_style(text) then bad[#bad + 1] = label .. "=" .. value end
          -- A text for a value the argument does not offer is a typo that shows nowhere.
          if not has(arg.enum or arg.values or {}, value) then
            bad[#bad + 1] = label .. "=" .. value .. " (not a value)"
          end
        end
      end
    end
    check("option float: the routes' arguments were walked", walked > 0)
    check(
      "option float: every :Pickers argument text is one short line, no full stop",
      #bad == 0,
      table.concat(bad, ", ")
    )

    require("pickers.config").apply({ collections = {} })
  end
end

-- ── pickers.builtins — registry shape, names(), run() dispatch ──────────────
do
  local builtins = require("pickers.builtins")

  -- names(): sorted, matches REGISTRY keys 1:1
  local names = builtins.names()
  local sorted_copy = vim.deepcopy(names)
  table.sort(sorted_copy)
  check("builtins.names: sorted", vim.deep_equal(names, sorted_copy))

  local registry_count = 0
  for _ in pairs(builtins.REGISTRY) do
    registry_count = registry_count + 1
  end
  check("builtins.names: matches REGISTRY size", #names == registry_count, tostring(#names))
  check("builtins.names: includes git_branches", has(names, "git_branches"))
  check("builtins.names: includes lsp_workspace_symbols", has(names, "lsp_workspace_symbols"))
  check("builtins.names: includes notifications", has(names, "notifications"))

  -- Registry shape: every entry has desc + at least one real (non-false)
  -- engine implementation, and every impl has a non-empty fn.
  local shape_ok = true
  local zero_impl = nil
  for name, entry in pairs(builtins.REGISTRY) do
    if type(entry.desc) ~= "string" or entry.desc == "" then shape_ok = false end
    local any_impl = false
    for _, engine in ipairs({ "snacks", "telescope", "fzf" }) do
      local impl = entry[engine]
      if impl then
        any_impl = true
        -- Exactly one of `fn` (flat mod[fn] dispatch) or `run` (custom
        -- invoker, e.g. telescope's file_browser extension) must be present.
        local has_fn = type(impl.fn) == "string" and impl.fn ~= ""
        local has_run = type(impl.run) == "function"
        if has_fn == has_run then shape_ok = false end
      elseif impl ~= false then
        shape_ok = false -- must be exactly `false`, not nil, to mark a gap
      end
    end
    if not any_impl then zero_impl = name end
  end
  check("builtins.REGISTRY: every entry has desc + valid impl shape", shape_ok)
  check("builtins.REGISTRY: no entry is all-gap", zero_impl == nil, tostring(zero_impl))

  -- Regression: snacks picker functions live on `snacks.picker`, not the
  -- top-level `Snacks` table (whose metatable turns Snacks.command_history
  -- into a failing require("snacks.command_history")). This guards the whole
  -- snacks builtin path — the user's default engine.
  check(
    "builtins.engine_module: snacks → snacks.picker",
    builtins.engine_module("snacks") == "snacks.picker"
  )
  check(
    "builtins.engine_module: telescope → telescope.builtin",
    builtins.engine_module("telescope") == "telescope.builtin"
  )
  check("builtins.engine_module: fzf → fzf-lua", builtins.engine_module("fzf") == "fzf-lua")

  -- Dispatch actually calls the right function on the right module (stubbed,
  -- so it works headless without a real snacks/telescope install).
  do
    local prev = package.loaded["snacks.picker"]
    local called_with
    package.loaded["snacks.picker"] = {
      command_history = function(o)
        called_with = o
      end,
    }
    builtins.run("command_history", { marker = 1 }, "snacks")
    package.loaded["snacks.picker"] = prev
    check(
      "builtins.run: snacks dispatches to snacks.picker[fn]",
      type(called_with) == "table" and called_with.marker == 1
    )
  end

  -- explorer: snacks fn, telescope custom run-invoker, fzf documented gap.
  local explorer = builtins.REGISTRY.explorer
  check(
    "builtins: explorer snacks uses fn=explorer",
    explorer.snacks and explorer.snacks.fn == "explorer"
  )
  check(
    "builtins: explorer telescope uses a run-invoker",
    type(explorer.telescope.run) == "function"
  )
  check(
    "builtins: explorer on fzf is the in-house browser",
    type(explorer.fzf) == "table" and type(explorer.fzf.run) == "function"
  )
  check(
    "builtins.run: explorer run-invoker path does not throw",
    pcall(builtins.run, "explorer", nil, "telescope")
  )

  -- Documented gaps match what was verified against the real plugin sources.
  local git_diff = builtins.REGISTRY.git_diff
  local git_log_line = builtins.REGISTRY.git_log_line
  local lsp_decl = builtins.REGISTRY.lsp_declarations
  local gh_issue = builtins.REGISTRY.gh_issue
  check("builtins: git_diff has no telescope impl", git_diff.telescope == false)
  check(
    "builtins: git_log_line is snacks-only",
    git_log_line.telescope == false and git_log_line.fzf == false
  )
  check("builtins: lsp_declarations has no telescope impl", lsp_decl.telescope == false)
  check(
    "builtins: gh_issue runs on every engine",
    type(gh_issue.telescope.run) == "function" and type(gh_issue.fzf.run) == "function"
  )

  -- supported_engines()
  local gd_engines = builtins.supported_engines("git_diff")
  local gd_ok = has(gd_engines, "snacks")
    and has(gd_engines, "fzf")
    and not has(gd_engines, "telescope")
  check("builtins.supported_engines: git_diff has snacks+fzf, not telescope", gd_ok)
  check(
    "builtins.supported_engines: unknown name → empty",
    #builtins.supported_engines("nope") == 0
  )

  -- run(): unknown name doesn't throw; explicit engine_name with no impl
  -- doesn't throw (gap path); explicit engine_name with impl but engine module
  -- absent doesn't throw (require() failure path).
  check("builtins.run: unknown name does not throw", pcall(builtins.run, "nope_not_real"))
  check(
    "builtins.run: gap engine does not throw",
    pcall(builtins.run, "git_diff", nil, "telescope")
  )
  check(
    "builtins.run: missing engine module does not throw",
    pcall(builtins.run, "git_branches", nil, "telescope")
  )

  -- UI-05: an unknown name from `:Pickers builtin` offers the registry
  -- (closest first) instead of only pointing at <Tab>; a Lua call of run()
  -- keeps reporting the error without asking.
  local ranked = builtins.ranked_names("git_brnches")
  check("builtins.ranked_names: closest name first", ranked[1] == "git_branches")
  -- "branch" is closer to "browse" (distance 4) than to "git_branches" (6), so
  -- only the substring rule puts git_branches first. (An exact name such as
  -- "diagnostics" would lead on distance 0 alone and prove nothing.)
  check(
    "builtins.ranked_names: substring matches lead",
    builtins.ranked_names("branch")[1] == "git_branches"
  )
  check("builtins.ranked_names: every builtin is offered", #ranked == #builtins.names())

  local kit_ok, kit = pcall(require, "lib.nvim.ui.kit")
  if not kit_ok then
    print("  skip builtins.run_interactive tests (lib.nvim not on runtimepath)")
  else
    local orig_select, orig_run = kit.select, builtins.run
    local select_calls, run_calls = {}, {}
    kit.select = function(o)
      select_calls[#select_calls + 1] = o
    end
    builtins.run = function(name, ...)
      -- tostring: a nil name (a cancel leaking through) must still count.
      run_calls[#run_calls + 1] = tostring(name)
      if not builtins.REGISTRY[name] then return orig_run(name, ...) end
    end

    builtins.run("nope_not_real")
    check("builtins.run (Lua): unknown name does not prompt", #select_calls == 0)

    run_calls = {}
    builtins.run_interactive("git_brnches")
    local sel = select_calls[1]
    check(
      "builtins.run_interactive: unknown name opens a choice, closest first",
      sel ~= nil and sel.items[1] == "git_branches" and #run_calls == 0
    )
    if sel then
      sel.on_select(nil)
      check("builtins.run_interactive: cancelling runs nothing", #run_calls == 0)
      sel.on_select("git_branches")
      check(
        "builtins.run_interactive: the choice runs that builtin",
        run_calls[1] == "git_branches"
      )
    end

    -- No name at all (`:Pickers builtin`): the same choice, every builtin in
    -- alphabetical order, with a title that does not call nil a name.
    for _, none in ipairs({ { nil }, { "" } }) do
      select_calls, run_calls = {}, {}
      builtins.run_interactive(none[1])
      local all = select_calls[1]
      check(
        "builtins.run_interactive: no name offers every builtin, alphabetical ("
          .. vim.inspect(none[1])
          .. ")",
        all ~= nil and vim.deep_equal(all.items, builtins.names()) and #run_calls == 0
      )
      check(
        "builtins.run_interactive: no name is not called unknown",
        all ~= nil and not all.title:find("Unknown", 1, true)
      )
      if all then
        all.on_select("git_status")
        check(
          "builtins.run_interactive: a choice without a name runs it",
          run_calls[1] == "git_status"
        )
      end
    end

    select_calls, run_calls = {}, {}
    builtins.run_interactive("git_status")
    check(
      "builtins.run_interactive: a known name runs without asking",
      #select_calls == 0 and run_calls[1] == "git_status"
    )

    kit.select, builtins.run = orig_select, orig_run
  end
end

-- ── sources.repos — list_names / resolve / complete; needs lib.nvim ─────────
do
  local ok, repos = pcall(require, "pickers.sources.repos")
  if not ok then
    print("  skip sources.repos tests (lib.nvim not on runtimepath)")
  else
    local config = require("pickers.config")

    local base = vim.fn.tempname()
    vim.fn.mkdir(base, "p")
    vim.fn.mkdir(base .. "/lib.nvim/.git", "p")
    vim.fn.mkdir(base .. "/markdown.nvim/.git", "p")
    vim.fn.mkdir(base .. "/not_a_repo", "p") -- no .git → excluded

    config.apply({ repos_dir = base })
    local cfg = config.get()

    local names = repos.list_names(cfg)
    check("repos.list_names: finds lib.nvim", has(names, "lib.nvim"))
    check("repos.list_names: finds markdown.nvim", has(names, "markdown.nvim"))
    check("repos.list_names: excludes non-git dirs", not has(names, "not_a_repo"))

    check("repos.resolve: known repo", repos.resolve(cfg, "lib.nvim") ~= nil)
    check("repos.resolve: unknown repo", repos.resolve(cfg, "nope") == nil)
    check("repos.resolve: non-git dir", repos.resolve(cfg, "not_a_repo") == nil)

    local completed = repos.complete("lib")
    check("repos.complete: prefix match", has(completed, "lib.nvim"))
    check("repos.complete: prefix excludes non-match", not has(completed, "markdown.nvim"))

    vim.fn.delete(base, "rf")
  end
end

-- ── pickers.history — dir / telescope_opts / fzf_path / fzf_opts ────────────
do
  local config = require("pickers.config")
  local history = require("pickers.history")

  local base = vim.fn.tempname()
  config.apply({ history = { enabled = true, dir = base, limit = 42 } })
  local cfg = config.get()

  local dir = history.dir(cfg)
  check("history.dir: uses override", dir == vim.fs.normalize(base), dir)
  check("history.dir: creates the directory", vim.fn.isdirectory(dir) == 1)

  -- ERR-01: an mkdir failure (e.g. history.dir on a read-only mount) must
  -- not raise E739 out of every picker open -- it now warns and still
  -- returns the path instead.
  local orig_mkdir = vim.fn.mkdir
  vim.fn.mkdir = function(_dir, _flags)
    error("E739: Cannot create directory: simulated failure")
  end
  local ok_dir, dir_or_err = pcall(history.dir, cfg)
  check("history.dir: an mkdir failure does not throw", ok_dir, tostring(dir_or_err))
  vim.fn.mkdir = orig_mkdir

  local topts = history.telescope_opts(cfg)
  check("history.telescope_opts: path under dir", topts.path == dir .. "/telescope.txt", topts.path)
  check("history.telescope_opts: limit passed through", topts.limit == 42)

  check(
    "history.fzf_path: per-kind file",
    history.fzf_path(cfg, "files") == dir .. "/fzf_files.txt"
  )
  check(
    "history.fzf_path: differs per kind",
    history.fzf_path(cfg, "grep") ~= history.fzf_path(cfg, "files")
  )

  local fopts = history.fzf_opts(cfg)
  check("history.fzf_opts: unified history file", fopts["--history"] == dir .. "/fzf_global.txt")

  vim.fn.delete(base, "rf")
end

-- ── pickers.smart.search — fd_args/rg_args exclude-glob wiring ──────────────
do
  local search = require("pickers.smart.search")

  local fd = search.fd_args({ exclude = { "*.log", "node_modules" } }, "foo")
  local function count_pairs(list, flag, value)
    local n = 0
    for i, v in ipairs(list) do
      if v == flag and list[i + 1] == value then n = n + 1 end
    end
    return n
  end
  check("search.fd_args: --exclude *.log", count_pairs(fd, "--exclude", "*.log") == 1)
  check("search.fd_args: --exclude node_modules", count_pairs(fd, "--exclude", "node_modules") == 1)

  local rg = search.rg_args({ exclude = { "*.log", "node_modules" } }, nil, "foo")
  check("search.rg_args: -g !*.log", count_pairs(rg, "-g", "!*.log") == 1)
  check("search.rg_args: -g !node_modules", count_pairs(rg, "-g", "!node_modules") == 1)
  check("search.rg_args: still ends in -- query", rg[#rg - 1] == "--" and rg[#rg] == "foo")

  local rg_none = search.rg_args({}, nil, "foo")
  check("search.rg_args: no exclude → no extra -g beyond .git", not has(rg_none, "!*.log"))
end

-- ── pickers.smart.search — M.collect: broken run vs. real zero matches (ERR-11) ─
do
  package.loaded["pickers.smart.search"] = nil
  local search = require("pickers.smart.search")

  local orig_system = vim.system
  local orig_executable = vim.fn.executable
  -- rg absent on purpose: keeps this test to the fd/files half only.
  vim.fn.executable = function(name)
    return (name == "fd") and 1 or 0
  end
  -- lib.nvim memoises PATH lookups: drop what the real machine put there.
  require("lib.nvim.cross.executable").clear()

  local next_result
  vim.system = function(_cmd, _opts, on_exit)
    return exited(next_result, on_exit)
  end

  next_result = { code = 0, signal = 0, stdout = "" }
  local files, _, problems = search.collect({ roots = { "/r" }, query = "nomatch" })
  check("search.collect: a clean empty run reports no problems", #problems == 0)
  check("search.collect: and returns no files", #files == 0)

  -- A killed/errored run looks just as empty to a caller that only checks
  -- #files/#greps -- `problems` is what tells the two apart (ERR-11).
  next_result = { code = 1, signal = 9, stdout = "" }
  local files2, _, problems2 = search.collect({ roots = { "/r" }, query = "nomatch" })
  check("search.collect: a killed run is reported as a problem", #problems2 == 1)
  check("search.collect: files stays empty either way", #files2 == 0)

  -- a drive root ("C:/") must not turn into "C://x.lua"
  next_result = { code = 0, signal = 0, stdout = "x.lua\n" }
  local drive_files = search.collect({ roots = { "C:/" }, query = "x" })
  check(
    "search.collect: abspath under a drive root has a single slash",
    drive_files[1] ~= nil and drive_files[1].abspath == "C:/x.lua"
  )

  vim.system = orig_system
  vim.fn.executable = orig_executable
  require("lib.nvim.cross.executable").clear()
  package.loaded["pickers.smart.search"] = nil
end

-- ── pickers.smart.search — unify_path / join_root ───────────────────────────
do
  local search = require("pickers.smart.search")
  check(
    "search.unify_path: ~ and $VAR in a name are literal",
    search.unify_path("~$report.docx") == "~$report.docx"
      and search.unify_path("a/$HOME.txt") == "a/$HOME.txt"
  )
  check("search.unify_path: a leading ./ is stripped", search.unify_path("./a/b.lua") == "a/b.lua")
  check(
    "search.unify_path: .github is not a ./ prefix",
    search.unify_path(".github/x.yml") == ".github/x.yml"
  )
  local sep = require("lib.nvim.cross.platform.is_windows")() and "a/b" or "a\\b"
  check(
    "search.unify_path: backslash is a separator on Windows only",
    search.unify_path("a\\b") == sep
  )
  check("search.join_root: plain root", search.join_root("/r", "x/y.lua") == "/r/x/y.lua")
  check(
    "search.join_root: a drive root does not double the slash",
    search.join_root("C:/", "x.lua") == "C:/x.lua"
  )
  check("search.join_root: the filesystem root", search.join_root("/", "etc/x") == "/etc/x")
end

-- ── pickers.filegrep — prompt parser, path scoring, query orchestration ─────
do
  local filegrep = require("pickers.filegrep")

  local p1 = filegrep.parse("akronyms grep=NWBC")
  check("filegrep.parse: path word", #p1.path == 1 and p1.path[1] == "akronyms")
  check("filegrep.parse: grep pattern", #p1.grep == 1 and p1.grep[1] == "NWBC")

  local p2 = filegrep.parse('grep="foo bar" cfg grep=TODO')
  check("filegrep.parse: quoted value keeps the space", p2.grep[1] == "foo bar")
  check("filegrep.parse: several grep tokens", #p2.grep == 2 and p2.grep[2] == "TODO")
  check("filegrep.parse: path word beside quotes", #p2.path == 1 and p2.path[1] == "cfg")

  local p3 = filegrep.parse("grep=N")
  check("filegrep.parse: too-short grep is pending, not run", #p3.grep == 0 and p3.pending)
  local p4 = filegrep.parse("")
  check("filegrep.parse: empty prompt", #p4.path == 0 and #p4.grep == 0 and not p4.pending)

  local w = { filename = 1.0, content = 1.0, both = 25 }
  check(
    "filegrep.score_path: no words matches anything",
    filegrep.score_path({}, "a/b.lua", w) == 0
  )
  check(
    "filegrep.score_path: a non-matching word drops the path",
    filegrep.score_path({ "zzz" }, "a/b.lua", w) == nil
  )
  check(
    "filegrep.score_path: every word must match",
    filegrep.score_path({ "docs", "zzz" }, "docs/a.md", w) == nil
      and filegrep.score_path({ "docs", "a.md" }, "docs/a.md", w) ~= nil
  )

  -- query(): stub the process layer; branch on which tool/mode was spawned.
  local orig_system = vim.system
  local orig_executable = vim.fn.executable
  vim.fn.executable = function(name)
    return (name == "fd" or name == "rg") and 1 or 0
  end
  -- lib.nvim memoises PATH lookups: drop what an earlier test (or the real
  -- machine) put there so the stub above is what filegrep sees.
  require("lib.nvim.cross.executable").clear()
  local spawned = 0
  vim.system = function(cmd, _, on_exit)
    spawned = spawned + 1
    local out
    if program(cmd) == "fd" then
      out = "docs/akronyms.md\nsrc/a.lua\n"
    elseif vim.tbl_contains(cmd, "--files-with-matches") then
      out = "src/b.lua\n"
    else
      out = "docs/akronyms.md:3:1:  NWBC here\nsrc/b.lua:1:1:NWBC\n"
    end
    return exited({ code = 0, signal = 0, stdout = out }, on_exit)
  end

  local opts = { roots = { "/r" }, find = {} }

  filegrep.clear_cache()
  local items = filegrep.query("akronyms", opts)
  check(
    "filegrep.query: no grep= lists files filtered by path",
    #items == 1 and items[1].path == "docs/akronyms.md" and items[1].kind == "file"
  )

  filegrep.clear_cache()
  local g = filegrep.query("akronyms grep=NWBC", opts)
  check("filegrep.query: path AND content", #g == 1 and g[1].path == "docs/akronyms.md")
  check(
    "filegrep.query: content row carries position and display",
    g[1].kind == "grep" and g[1].lnum == 3 and g[1].display == "docs/akronyms.md:3: NWBC here"
  )

  filegrep.clear_cache()
  local both = filegrep.query("grep=NWBC grep=TODO", opts)
  check("filegrep.query: second grep= narrows the set", #both == 1 and both[1].path == "src/b.lua")

  filegrep.clear_cache()
  local pend = filegrep.query("akronyms grep=N", opts)
  check("filegrep.query: pending grep= falls back to the files listing", pend[1].kind == "file")

  filegrep.clear_cache()
  spawned = 0
  filegrep.query("grep=NWBC", opts)
  local first_spawns = spawned
  filegrep.query("grep=NWBC src", opts)
  check("filegrep.query: typing in the path part does not respawn rg", spawned == first_spawns)

  -- rg --vimgrep prints one row per match on the first matching line.
  local rg_rows = "a.txt:1:1:foo and foo\na.txt:1:9:foo and foo\nb.txt:2:1:foo\n"
  vim.system = function(_, _o, on_exit)
    return exited({ code = 0, signal = 0, stdout = rg_rows }, on_exit)
  end
  filegrep.clear_cache()
  local dup = filegrep.query("grep=foo", opts)
  check("filegrep.query: one row per file even with repeated hits", #dup == 2)

  -- A run that could not be spawned must be retried, not replayed from the cache.
  local fail = true
  local fail_spawns = 0
  vim.system = function(_, _o, on_exit)
    fail_spawns = fail_spawns + 1
    if fail then error("spawn failed") end
    return exited({ code = 0, signal = 0, stdout = rg_rows }, on_exit)
  end
  filegrep.clear_cache()
  local _, probs = filegrep.query("grep=foo", opts)
  check("filegrep.query: a failed spawn is reported", #probs == 1)
  fail = false
  local retry = filegrep.query("grep=foo", opts)
  check("filegrep.query: a failed spawn is not cached", #retry == 2 and fail_spawns == 2)

  vim.system = orig_system
  vim.fn.executable = orig_executable
  require("lib.nvim.cross.executable").clear()
  filegrep.clear_cache()

  check(
    "mappings.classify: <scope>_filegrep is a scope action",
    select(3, require("pickers.mappings").classify("cwd_filegrep")) == "filegrep"
  )
  check(
    "smart.core: filegrep resolves to its own module, default to smart",
    require("pickers.smart").core("filegrep") == filegrep
      and require("pickers.smart").core() == require("pickers.smart")
  )
end

-- ── pickers.filegrep — parser details, scorer equivalence, argv, caps ───────
do
  local filegrep = require("pickers.filegrep")

  local q1 = filegrep.parse([[grep="say \"hi\"" x]])
  check('filegrep.parse: \\" inside quotes is a literal quote', q1.grep[1] == 'say "hi"')
  check("filegrep.parse: the word after the quoted value is a path word", q1.path[1] == "x")
  check(
    "filegrep.parse: \\<space> is a literal space",
    filegrep.parse([[grep=foo\ bar]]).grep[1] == "foo bar"
  )
  check(
    "filegrep.parse: other backslashes (regex escapes) are kept",
    filegrep.parse([[grep=\bfoo\b]]).grep[1] == [[\bfoo\b]]
  )
  check(
    "filegrep.parse: identical grep= tokens are merged",
    #filegrep.parse("grep=aa grep=aa").grep == 1
  )
  check(
    "filegrep.parse: at most MAX_GREP_TOKENS patterns",
    #filegrep.parse("grep=aa grep=bb grep=cc grep=dd grep=ee grep=ff").grep
      == filegrep.MAX_GREP_TOKENS
  )
  check("filegrep.parse: one multibyte char is still too short", filegrep.parse("grep=é").pending)
  check("filegrep.parse: two multibyte chars run", #filegrep.parse("grep=éé").grep == 1)

  local sc = require("pickers.smart.score")
  local w = { filename = 1.0, content = 1.0, both = 25 }
  for _, c in ipairs({
    { "doc", "Docs/akronyms.md" },
    { "zz", "a/b.lua" },
    { "a.md", "docs/a.md" },
    { "mdx", "Docs/akronyms.md" },
    { "KRN", "docs/akronyms.md" },
  }) do
    check(
      "score_file_lc == score_file for '" .. c[1] .. "' in " .. c[2],
      sc.score_file_lc(c[1]:lower(), c[2]:lower(), w) == sc.score_file(c[1], c[2], w)
    )
  end

  -- argv + orchestration, with the process layer stubbed and every call recorded.
  local orig_system, orig_executable = vim.system, vim.fn.executable
  local orig_exepath = vim.fn.exepath
  vim.fn.executable = function(name)
    return (name == "fd" or name == "rg") and 1 or 0
  end
  -- exepath decides the .cmd/.bat shim check: do not depend on where rg lives here
  vim.fn.exepath = function(name)
    return "/bin/" .. name
  end
  require("lib.nvim.cross.executable").clear()

  local calls, rg_rows, narrow_out = {}, "a.txt:1:1:x\nb.txt:2:1:y\n", "b.txt\n"
  vim.system = function(cmd, _o, on_exit)
    calls[#calls + 1] = vim.deepcopy(cmd)
    local out
    if program(cmd) == "fd" then
      out = "z/b.lua\nz/a.lua\nq.md\n"
    elseif vim.tbl_contains(cmd, "--files-with-matches") then
      out = narrow_out
    else
      out = rg_rows
    end
    return exited({ code = 0, signal = 0, stdout = out }, on_exit)
  end
  local function index_of(list, val)
    for i, v in ipairs(list) do
      if v == val then return i end
    end
  end
  local opts = { roots = { "/r" }, find = { hidden = false, no_ignore = false, follow = true } }

  filegrep.clear_cache()
  local its = filegrep.query("grep=aa grep=bb", opts)
  check("filegrep.argv: two spawns for two patterns", #calls == 2)
  check(
    "filegrep.argv: first pattern is one vimgrep row per file",
    index_of(calls[1], "--vimgrep") and index_of(calls[1], "--max-count")
  )
  check(
    "filegrep.argv: find.* flags come AFTER the hardcoded ones (the later flag wins)",
    index_of(calls[1], "--ignore-vcs") > index_of(calls[1], "--no-ignore-vcs")
      and index_of(calls[1], "--no-hidden") > index_of(calls[1], "--hidden")
      and index_of(calls[1], "--follow") ~= nil
  )
  local dd = index_of(calls[2], "--")
  check(
    "filegrep.argv: later pattern narrows to the survivors after '-- <pattern>'",
    index_of(calls[2], "--files-with-matches")
      and calls[2][dd + 1] == "bb"
      and calls[2][dd + 2] == "./a.txt" -- ./ so a file named "-" is not read as stdin
      and calls[2][dd + 3] == "./b.txt"
  )
  check("filegrep.argv: only the surviving file is listed", #its == 1 and its[1].path == "b.txt")

  -- many survivors: split over several command lines, each within the budget,
  -- together covering every survivor
  local budget = require("lib.nvim.cross.platform.is_windows")() and 24000 or 100000
  local many = {}
  for i = 1, 3001 do
    many[i] = string.format("f%04d.txt:1:1:x", i)
  end
  rg_rows = table.concat(many, "\n") .. "\n"
  calls = {}
  filegrep.clear_cache()
  filegrep.query("grep=aa grep=bb", opts)
  local listed, within = 0, true
  for i = 2, #calls do
    -- the arguments; the folder of rg in front of them fits into what the budget leaves of the 32767 of Windows
    if #table.concat(calls[i], " ", 2) > budget then within = false end
    for _, a in ipairs(calls[i]) do
      if a:sub(1, 3) == "./f" then listed = listed + 1 end
    end
  end
  check(
    "filegrep.argv: every survivor is passed on exactly one narrowing command line",
    listed == 3001
  )
  check(
    "filegrep.argv: each narrowing command line stays within the budget",
    within and #calls >= 2
  )

  -- so many that they would need more than MAX_CHUNKS spawns -> one whole-tree scan
  local huge = {}
  for i = 1, 120 do
    huge[i] = string.rep("d", 9000) .. string.format("%04d.txt:1:1:x", i)
  end
  rg_rows = table.concat(huge, "\n") .. "\n"
  calls = {}
  filegrep.clear_cache()
  filegrep.query("grep=aa grep=bb", opts)
  check(
    "filegrep.argv: more chunks than MAX_CHUNKS -> a single whole-tree scan, no path arguments",
    #calls == 2 and calls[2][#calls[2]] == "bb"
  )
  rg_rows = "a.txt:1:1:x\nb.txt:2:1:y\n"

  -- editing a LATER grep= token reuses the first pattern's run: only the narrowing respawns
  calls = {}
  filegrep.clear_cache()
  filegrep.query("grep=aa grep=bb", opts)
  local after_first = #calls
  filegrep.query("grep=aa grep=cc", opts)
  check(
    "filegrep.cache: a changed later token respawns only the narrowing, not the first scan",
    #calls == after_first + 1 and index_of(calls[#calls], "--files-with-matches") ~= nil
  )

  -- find.no_ignore / hidden flip the other way
  calls = {}
  filegrep.clear_cache()
  filegrep.query("grep=aa", { roots = { "/r" }, find = { hidden = true, no_ignore = true } })
  check(
    "filegrep.argv: no_ignore -> --no-ignore, hidden -> no --no-hidden",
    index_of(calls[1], "--no-ignore") and not index_of(calls[1], "--no-hidden")
  )

  -- limit, ordering and several roots
  local config = require("pickers.config")
  config.apply({ smart = { limit = 1 } })
  filegrep.clear_cache()
  local lim = filegrep.query("", opts)
  check("filegrep.query: smart.limit truncates the plain listing", #lim == 1)
  local lim2 = filegrep.query("a", opts)
  check(
    "filegrep.query: the best-scoring row survives the limit",
    #lim2 == 1 and lim2[1].path == "z/a.lua"
  )
  config.apply({ smart = { limit = 2000 } })
  filegrep.clear_cache()
  local two = filegrep.query("", { roots = { "/r1", "/r2" }, find = opts.find })
  check(
    "filegrep.query: two roots keep distinct abspaths for the same relative path",
    #two == 6 and two[1].abspath ~= two[2].abspath
  )

  -- the memo is bounded: pushing more than CACHE_MAX keys evicts the oldest
  filegrep.clear_cache()
  calls = {}
  for i = 1, 140 do
    filegrep.query("grep=pat" .. i, opts)
  end
  local before = #calls
  filegrep.query("grep=pat1", opts)
  check("filegrep.cache: an evicted key is recomputed", #calls == before + 1)
  filegrep.query("grep=pat140", opts)
  check("filegrep.cache: a recent key is served from the memo", #calls == before + 1)

  -- LRU, not FIFO: a key that is read again outlives older untouched ones
  filegrep.clear_cache()
  calls = {}
  for i = 1, 128 do
    filegrep.query("grep=lru" .. i, opts)
  end
  filegrep.query("grep=lru1", opts) -- a hit: now the most recently used
  for i = 129, 133 do
    filegrep.query("grep=lru" .. i, opts)
  end
  local mark = #calls
  filegrep.query("grep=lru1", opts)
  check("filegrep.cache: a recently read key survives eviction (LRU)", #calls == mark)
  filegrep.query("grep=lru2", opts)
  check("filegrep.cache: an untouched older key was evicted", #calls == mark + 1)

  vim.system = orig_system
  vim.fn.executable = orig_executable
  vim.fn.exepath = orig_exepath
  require("lib.nvim.cross.executable").clear()
  filegrep.clear_cache()
end

-- ── pickers.filegrep — real fd/rg against a temp tree (skipped without them) ─
do
  local filegrep = require("pickers.filegrep")
  local exe = require("lib.nvim.cross.executable")
  exe.clear()
  if not (exe.find({ "fd", "fdfind" }) and exe.find("rg")) then
    -- CI installs both and sets PICKERS_REQUIRE_TOOLS=1, so the real-tool checks
    -- cannot silently turn into a no-op there.
    if vim.env.PICKERS_REQUIRE_TOOLS == "1" then
      check("filegrep.real: fd and rg are installed (PICKERS_REQUIRE_TOOLS=1)", false)
    else
      print("  skip filegrep integration: fd/rg not installed")
    end
  else
    local base = vim.fn.tempname()
    local function write(rel, lines)
      vim.fn.mkdir(vim.fn.fnamemodify(base .. "/" .. rel, ":h"), "p")
      vim.fn.writefile(lines, base .. "/" .. rel)
    end
    vim.fn.mkdir(base .. "/.git", "p") -- a repo root, so .gitignore applies
    write(".gitignore", { "ignored/" })
    write("~tilde.txt", { "NWBC tilde" })
    write("plain.txt", { "NWBC TODO" })
    write("other.txt", { "NWBC" })
    write("opt.txt", { "--pre=cmd" })
    write("ignored/gi.txt", { "NWBC" })
    write(".hid/h.txt", { "NWBC" })
    -- names that every layer has to keep byte-exact (also through the
    -- narrowing step, where they travel on rg's command line)
    write("~both.txt", { "NWBC TODO" })
    write("$HOME.txt", { "NWBC TODO" })
    write("-", { "NWBC TODO" }) -- a bare "-" argument means stdin to rg
    local is_win = require("lib.nvim.cross.platform.is_windows")()
    if not is_win then write("back\\slash.txt", { "NWBC TODO" }) end
    base = vim.fs.normalize(base)

    local function paths(items)
      local out = {}
      for _, it in ipairs(items) do
        out[#out + 1] = it.path
      end
      table.sort(out)
      return out
    end
    local function q(prompt, find)
      return filegrep.query(prompt, { roots = { base }, find = find })
    end
    local find = { hidden = true, no_ignore = false, follow = true }
    filegrep.clear_cache()

    local t = q("tilde", find)
    check(
      "filegrep.real: a '~' file name is not rewritten (path and abspath)",
      #t == 1 and t[1].path == "~tilde.txt" and vim.uv.fs_stat(t[1].abspath) ~= nil
    )
    local tg = q("tilde grep=NWBC", find)
    check(
      "filegrep.real: ...also through the content half",
      #tg == 1 and tg[1].path == "~tilde.txt"
    )

    local pre, pre_problems = q("grep=--pre=cmd", find)
    check(
      "filegrep.real: a pattern that looks like an rg flag is searched literally",
      #pre == 1 and pre[1].path == "opt.txt" and #pre_problems == 0
    )

    -- (a path word also matches by subsequence, so assert on the one file, not a count)
    local function has_path(items, p)
      return vim.tbl_contains(paths(items), p)
    end
    check(
      "filegrep.real: gitignored dir hidden in the listing AND with grep=",
      not has_path(q("gi.txt", find), "ignored/gi.txt")
        and not has_path(q("gi.txt grep=NWBC", find), "ignored/gi.txt")
    )
    local all = { hidden = true, no_ignore = true, follow = true }
    check(
      "filegrep.real: find.no_ignore shows it in both",
      has_path(q("gi.txt", all), "ignored/gi.txt")
        and has_path(q("gi.txt grep=NWBC", all), "ignored/gi.txt")
    )
    local nohid = { hidden = false, no_ignore = false, follow = true }
    check(
      "filegrep.real: find.hidden=false hides dotfiles in both",
      not has_path(q("h.txt", nohid), ".hid/h.txt")
        and not has_path(q("h.txt grep=NWBC", nohid), ".hid/h.txt")
    )
    check(
      "filegrep.real: find.hidden=true shows them in both",
      has_path(q("h.txt", find), ".hid/h.txt")
        and has_path(q("h.txt grep=NWBC", find), ".hid/h.txt")
    )

    local both = q("grep=NWBC grep=TODO", find)
    local expected = { "$HOME.txt", "-", "plain.txt", "~both.txt" }
    if not is_win then
      expected = { "$HOME.txt", "-", "back\\slash.txt", "plain.txt", "~both.txt" }
    end
    table.sort(expected)
    check(
      "filegrep.real: two patterns narrow to the files with both (odd names intact)",
      vim.deep_equal(paths(both), expected)
    )
    for _, it in ipairs(both) do
      if vim.uv.fs_stat(it.abspath) == nil then
        check("filegrep.real: abspath exists for " .. it.path, false)
      end
    end
    check(
      "filegrep.real: every row of the narrowed result points at a real file",
      #both == #expected
    )

    if not is_win then
      local bs = q("back", find)
      check(
        "filegrep.real: a backslash in a POSIX file name is kept",
        bs[1] and bs[1].path == "back\\slash.txt" and vim.uv.fs_stat(bs[1].abspath) ~= nil
      )
    end

    check("filegrep.real: path words are case-insensitive", has_path(q("PLAIN", find), "plain.txt"))
    local none, none_problems = q("grep=zzzqqq", find)
    check(
      "filegrep.real: a clean zero-hit grep is not a problem (rg exit 1)",
      #none == 0 and #none_problems == 0
    )

    local bad, bad_problems = q("grep=(a", find)
    check(
      "filegrep.real: an invalid regex yields no rows and a reported problem",
      #bad == 0 and #bad_problems >= 1
    )

    vim.fn.delete(base, "rf")
    filegrep.clear_cache()
  end
end

-- ── engines: smart() seeds the prompt and routes through the chosen core ────
do
  local fake_item = {
    kind = "grep",
    path = "a.txt",
    root = "/r",
    abspath = "/r/a.txt",
    lnum = 3,
    col = 2,
    text = "hit",
    score = 1,
    display = "a.txt:3: hit",
  }
  local queries = {}
  local prev = {
    ["pickers.filegrep"] = package.loaded["pickers.filegrep"],
    ["telescope.finders"] = package.loaded["telescope.finders"],
    ["telescope.pickers"] = package.loaded["telescope.pickers"],
    ["telescope.sorters"] = package.loaded["telescope.sorters"],
    ["telescope.config"] = package.loaded["telescope.config"],
    ["fzf-lua"] = package.loaded["fzf-lua"],
    ["fzf-lua.actions"] = package.loaded["fzf-lua.actions"],
    ["snacks.picker"] = package.loaded["snacks.picker"],
    ["pickers.engines.telescope"] = package.loaded["pickers.engines.telescope"],
    ["pickers.engines.fzf"] = package.loaded["pickers.engines.fzf"],
    ["pickers.engines.snacks"] = package.loaded["pickers.engines.snacks"],
  }
  package.loaded["pickers.filegrep"] = {
    query = function()
      error("an engine ran the core synchronously (it blocks the editor)")
    end,
    query_async = function(prompt, o, on_done)
      queries[#queries + 1] = { prompt = prompt, opts = o }
      vim.schedule(function()
        on_done({ fake_item }, {})
      end)
      return { cancel = function() end }
    end,
  }
  local eopts = {
    core = "filegrep",
    query = "seed grep=zz",
    roots = { "/r" },
    prompt = "P> ",
    find = {},
  }

  -- telescope
  local tcap
  package.loaded["telescope.finders"] = {
    new_dynamic = function(o)
      return o
    end,
  }
  package.loaded["telescope.pickers"] = {
    new = function(_, o)
      tcap = o
      return {
        find = function() end,
      }
    end,
  }
  package.loaded["telescope.sorters"] = {
    empty = function()
      return "empty"
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      grep_previewer = function()
        return "gp"
      end,
    },
  }
  package.loaded["pickers.engines.telescope"] = nil
  require("pickers.engines.telescope").smart(eopts)
  check("engines.telescope.smart: the query seeds the prompt", tcap.default_text == "seed grep=zz")
  local tres, tdone = {}, false
  tcap.finder("typed", function(entry)
    tres[#tres + 1] = entry
  end, function()
    tdone = true
  end)
  check("engines.telescope.smart: the finder returns before the search is done", not tdone)
  vim.wait(2000, function()
    return tdone
  end, 5)
  check(
    "engines.telescope.smart: opts.core picks the query core",
    queries[#queries].prompt == "typed" and tres[1] ~= nil and tres[1].value == fake_item
  )

  -- fzf-lua
  local fcap, fcontents
  package.loaded["fzf-lua"] = {
    fzf_live = function(contents, o)
      fcontents, fcap = contents, o
    end,
  }
  package.loaded["fzf-lua.actions"] = {
    file_edit_or_qf = function() end,
  }
  package.loaded["pickers.engines.fzf"] = nil
  require("pickers.engines.fzf").smart(eopts)
  check("engines.fzf.smart: the query seeds the prompt", fcap.query == "seed grep=zz")
  local flines, fclosed = {}, false
  fcontents({ "typed" })(function(line)
    if line == nil then
      fclosed = true
    else
      flines[#flines + 1] = line
    end
  end)
  check("engines.fzf.smart: the writer returns before the search is done", not fclosed)
  vim.wait(2000, function()
    return fclosed
  end, 5)
  check(
    "engines.fzf.smart: content rows are path:line:col:text via the chosen core",
    flines[1] == "a.txt:3:2:hit" and queries[#queries].prompt == "typed"
  )
  check(
    "engines.fzf.smart: the reload path (rg_glob off: transform takes no writer)",
    fcap.rg_glob == nil
  )

  -- snacks
  local scap
  package.loaded["snacks.picker"] = {
    pick = function(o)
      scap = o
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  require("pickers.engines.snacks").smart(eopts)
  check("engines.snacks.smart: the query seeds the prompt", scap.search == "seed grep=zz")
  -- snacks' task, as far as the finder uses it: suspend yields its coroutine, resume continues it.
  local task = { handlers = {} }
  function task:on(event, fn)
    self.handlers[event] = fn
    return self
  end
  function task:suspend()
    self.suspended = true
    coroutine.yield()
  end
  function task:resume()
    if not self.suspended then return end
    self.suspended = false
    assert(coroutine.resume(self.co))
  end
  local sres = {}
  local find = scap.finder(nil, { filter = { search = "typed" }, async = task })
  task.co = coroutine.create(function()
    find(function(item)
      sres[#sres + 1] = item
    end)
    task.finished = true
  end)
  assert(coroutine.resume(task.co))
  check("engines.snacks.smart: the finder suspends while the search runs", task.suspended == true)
  vim.wait(2000, function()
    return task.finished == true
  end, 5)
  check(
    "engines.snacks.smart: rows carry file and position from the chosen core",
    sres[1] ~= nil
      and sres[1].file == "/r/a.txt"
      and sres[1].pos[1] == 3
      and queries[#queries].prompt == "typed"
  )

  -- snacks emits a task's abort a step later: by then the next prompt's search runs and must go on
  ---@return table task, table rows
  local function start_task(search)
    local t = { handlers = {} }
    t.on, t.suspend, t.resume = task.on, task.suspend, task.resume
    local rows = {}
    local f = scap.finder(nil, { filter = { search = search }, async = t })
    t.co = coroutine.create(function()
      f(function(item)
        rows[#rows + 1] = item
      end)
      t.finished = true
    end)
    assert(coroutine.resume(t.co))
    return t, rows
  end
  local t1, rows1 = start_task("one")
  local t2, rows2 = start_task("two")
  check("engines.snacks.smart: the older task ends without rows", t1.finished and #rows1 == 0)
  t1.handlers.abort()
  vim.wait(2000, function()
    return t2.finished == true
  end, 5)
  check(
    "engines.snacks.smart: a late abort of the older task leaves the newer search running",
    t2.finished == true and #rows2 == 1
  )

  for name, mod in pairs(prev) do
    package.loaded[name] = mod
  end
end

-- ── pickers.filegrep — failure semantics, throttle, shims, ties, tool retry ─
do
  local filegrep = require("pickers.filegrep")
  local exe = require("lib.nvim.cross.executable")
  local orig_system, orig_executable = vim.system, vim.fn.executable
  local orig_exepath, orig_notify = vim.fn.exepath, vim.notify

  local have = { fd = true, rg = true }
  local execs = {} -- how often each name was looked up natively
  vim.fn.executable = function(name)
    execs[name] = (execs[name] or 0) + 1
    return have[name] and 1 or 0
  end
  vim.fn.exepath = function(name)
    return have[name] and ("/bin/" .. name) or ""
  end
  exe.clear()
  local search = require("pickers.smart.search")
  search.reset_tool_retry()

  local calls, reply = {}, { code = 0, signal = 0, stdout = "" }
  vim.system = function(cmd, _o, on_exit)
    calls[#calls + 1] = vim.deepcopy(cmd)
    local r = type(reply) == "function" and reply(cmd) or reply
    return exited(r, on_exit)
  end
  local notes = {}
  vim.notify = function(msg)
    notes[#notes + 1] = msg
  end

  local opts = { roots = { "/r" }, find = { hidden = true } }
  local function reset()
    -- report() notifies through vim.schedule: let a previous case's pending
    -- message land (and be discarded) before counting this case's.
    vim.wait(30, function()
      return false
    end)
    calls = {}
    notes = {}
    filegrep.clear_cache()
  end

  -- rg exit 2 WITH hits (an unreadable file): the hits stand, nothing to report,
  -- and the result is memoised so typing in the path part respawns nothing.
  reset()
  reply = { code = 2, signal = 0, stdout = "a.txt:1:1:x\nb.txt:2:1:y\n", stderr = "perm denied" }
  local r1, p1 = filegrep.query("grep=aa", opts)
  filegrep.query("grep=aa a", opts)
  check(
    "filegrep.fail: rg exit 2 with hits keeps the hits and reports no problem",
    #r1 == 2 and #p1 == 0
  )
  check("filegrep.fail: ...and is memoised (one spawn)", #calls == 1)

  -- rg exit 2 with NO hits (a regex error): the problem carries rg's first
  -- stderr line, and the empty result is memoised too (the same prompt would
  -- fail the same way).
  reset()
  reply = { code = 2, signal = 0, stdout = "", stderr = "rg: regex parse error:\n  (a" }
  local r2, p2 = filegrep.query("grep=(a", opts)
  filegrep.query("grep=(a b", opts)
  check(
    "filegrep.fail: a regex error is reported with rg's own words",
    #r2 == 0 and p2[1] and p2[1]:find("regex parse error", 1, true) ~= nil
  )
  check("filegrep.fail: ...and not respawned while typing the path part", #calls == 1)

  -- killed at the timeout: the partial hits and the problem are kept AND memoised
  -- (a retry would block the main thread for the whole timeout on every keystroke);
  -- the problem is shown once per throttle window
  reset()
  reply = { code = 1, signal = 9, stdout = "a.txt:1:1:x\n" }
  local k1, kp = filegrep.query("grep=aa", opts)
  filegrep.query("grep=aa x", opts)
  filegrep.query("grep=aa xy", opts)
  vim.wait(200, function()
    return #notes >= 1
  end)
  check("filegrep.fail: a killed run keeps its partial hits and its problem", #k1 == 1 and #kp == 1)
  check("filegrep.fail: ...and is not respawned per keystroke", #calls == 1)
  check(
    "filegrep.fail: the same problem is shown once, not per keystroke",
    #notes == 1 and notes[1]:find("killed", 1, true) ~= nil
  )
  -- clear_cache() resets the throttle: the same problem is shown again
  filegrep.clear_cache()
  filegrep.query("grep=aa z", opts)
  vim.wait(200, function()
    return #notes >= 2
  end)
  check("filegrep.fail: clear_cache() resets the notification throttle", #notes == 2)

  -- a spawn that fails outright IS retried: the fd listing, and the narrowing
  -- step (whose first-pattern result stays memoised)
  reset()
  local boom = true
  reply = function()
    if boom then error("spawn failed") end
    return { code = 0, signal = 0, stdout = "x.lua\n" }
  end
  filegrep.query("", opts)
  filegrep.query("", opts)
  check("filegrep.fail: a failed fd spawn is retried", #calls == 2)
  boom = false
  filegrep.query("", opts)
  filegrep.query("", opts)
  check("filegrep.fail: ...and memoised once it worked", #calls == 3)

  reset()
  reply = function(cmd)
    if vim.tbl_contains(cmd, "--files-with-matches") then error("spawn failed") end
    return { code = 0, signal = 0, stdout = "a.txt:1:1:x\nb.txt:2:1:y\n" }
  end
  filegrep.query("grep=aa grep=bb", opts)
  filegrep.query("grep=aa grep=bb", opts)
  check(
    "filegrep.fail: a failed narrowing spawn is retried, the first run is not repeated",
    #calls == 3
  )

  -- rg's stderr: the `error:` line carries the cause; control characters (ASCII
  -- and C1) never reach the message; the cut is on a character boundary
  reset()
  reply = {
    code = 2,
    signal = 0,
    stdout = "",
    stderr = "rg: regex parse error:\n    (a\n    ^\nerror: unclosed group\n",
  }
  local _, pr = filegrep.query("grep=(a", opts)
  check(
    "filegrep.fail: a regex error names its cause",
    pr[1] and pr[1]:find("unclosed group", 1, true) ~= nil
  )
  reset()
  reply = { code = 2, signal = 0, stdout = "", stderr = "bad\27[31mred\27[0m\194\133 thing" }
  local _, p3 = filegrep.query("grep=zz", opts)
  check(
    "filegrep.fail: stderr is stripped of control characters",
    p3[1] and not p3[1]:find("\27", 1, true) and not p3[1]:find("\194\133", 1, true)
  )
  reset()
  reply = { code = 2, signal = 0, stdout = "", stderr = "x" .. string.rep("ü", 400) }
  local _, pm = filegrep.query("grep=yy", opts)
  check(
    "filegrep.fail: a long stderr line is cut on a character boundary",
    pm[1] and not pm[1]:match("[\192-\255]$") and #pm[1] < 700
  )

  -- explicit survivor paths: never when rg is a .cmd/.bat shim (cmd.exe would
  -- interpret file names and patterns), after "--" otherwise
  local function two_pattern_calls()
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 0, signal = 0, stdout = "b.txt\n" }
      end
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\nb.txt:2:1:y\n" }
    end
    filegrep.query("grep=aa grep=bb", opts)
    return calls[2]
  end
  exe.clear()
  local plain = two_pattern_calls()
  check(
    "filegrep.shim: a real executable gets explicit paths",
    plain and plain[#plain] == "./b.txt"
  )
  for _, shim_path in ipairs({ "C:\\tools\\rg.cmd", "C:\\tools\\RG.CMD", "C:\\tools\\rg.bat" }) do
    vim.fn.exepath = function()
      return shim_path
    end
    exe.clear()
    local shim = two_pattern_calls()
    check(
      "filegrep.shim: " .. shim_path .. " gets a whole-tree scan, no file names",
      shim and shim[#shim] == "bb"
    )
  end
  -- ...and a pattern cmd.exe would interpret is refused instead of passed on
  vim.fn.exepath = function()
    return "C:\\tools\\rg.cmd"
  end
  exe.clear()
  for _, bad in ipairs({ "a&b", "ab|cd", "a^b", "a%PATH%", [[a\"b]], "a<b", "a>b", "a!b" }) do
    reset()
    local rr, rp = filegrep.query("grep=" .. bad, opts)
    check(
      "filegrep.shim: pattern " .. bad .. " is refused for a .cmd shim",
      #rr == 0 and #calls == 0 and rp[1] and rp[1]:find(".cmd/.bat shim", 1, true) ~= nil
    )
  end
  -- the refusal is SHOWN (the adapters only read items), through the shared reporter
  reset()
  filegrep.query("grep=a&b", opts)
  vim.wait(200, function()
    return #notes >= 1
  end)
  check(
    "filegrep.shim: the refusal is notified through the shared reporter",
    #notes == 1 and notes[1]:find("[pickers.search]", 1, true) ~= nil
  )
  vim.fn.exepath = function(name)
    return have[name] and ("/bin/" .. name) or ""
  end
  exe.clear()

  -- best `limit` rows with ties at the cut-off, in path order
  local config = require("pickers.config")
  config.apply({ smart = { limit = 2 } })
  reset()
  reply = { code = 0, signal = 0, stdout = "a3.lua\nb.lua\na1.lua\na2.lua\n" }
  local lim = filegrep.query("a", opts)
  check(
    "filegrep.limit: the two best rows survive, ties broken by path",
    #lim == 2 and lim[1].path == "a1.lua" and lim[2].path == "a2.lua"
  )
  config.apply({ smart = { limit = 2000 } })

  -- fd listing: one case-insensitive path word
  reset()
  reply = { code = 0, signal = 0, stdout = "docs/Akronyms.md\nsrc/x.lua\n" }
  local ci = filegrep.query("AKRONYMS", opts)
  check(
    "filegrep.query: path words are case-insensitive",
    #ci == 1 and ci[1].path == "docs/Akronyms.md"
  )

  -- multi-root, empty prompt: merged by path, later roots are not starved
  config.apply({ smart = { limit = 3 } })
  reset()
  reply = function(cmd)
    return { code = 0, signal = 0, stdout = "m.lua\nn.lua\nz.lua\n" }
  end
  local mr = filegrep.query("", { roots = { "/r1", "/r2" }, find = opts.find })
  check(
    "filegrep.query: an empty prompt over two roots merges by path under the limit",
    #mr == 3 and mr[1].path == "m.lua" and mr[2].path == "m.lua" and mr[3].path == "n.lua"
  )
  config.apply({ smart = { limit = 2000 } })

  -- a drive root does not double the slash in abspath
  reset()
  reply = { code = 0, signal = 0, stdout = "x.lua\n" }
  local dr = filegrep.query("", { roots = { "C:/" }, find = opts.find })
  check(
    "filegrep.query: abspath under a drive root has a single slash",
    dr[1].abspath == "C:/x.lua"
  )

  -- a tool installed while nvim runs is found again (lib.nvim memoises "missing")
  have.rg = false
  exe.clear()
  reset()
  local _, miss = filegrep.query("grep=aa", opts)
  check("filegrep.tool: a missing rg is reported", miss[1] == "rg not found on PATH")
  have.rg = true
  -- right after the miss the answer is throttled (a PATH walk per keystroke would cost more)
  reply = { code = 0, signal = 0, stdout = "a.txt:1:1:x\n" }
  local _, still = filegrep.query("grep=aa x", opts)
  check(
    "filegrep.tool: a miss is not re-checked on every keystroke",
    still[1] == "rg not found on PATH"
  )
  filegrep.clear_cache() -- also resets the re-lookup throttle
  local found = filegrep.query("grep=aa", opts)
  check("filegrep.tool: ...and found again once it is installed", #found == 1)

  -- the throttle stamp is per tool: one tool's re-check does not spend another's
  have.toolA, have.toolB = false, false
  exe.clear()
  search.reset_tool_retry()
  check("search.find_tool: a missing tool is nil", search.find_tool("toolA") == nil)
  check("search.find_tool: ...after one lookup and one from-scratch re-check", execs.toolA == 2)
  search.find_tool("toolA")
  check("search.find_tool: ...then throttled (no further lookups)", execs.toolA == 2)
  search.find_tool("toolB")
  check("search.find_tool: another tool has its own budget", execs.toolB == 2)
  have.toolB = true
  search.reset_tool_retry()
  check(
    "search.find_tool: a tool installed meanwhile is found after a reset",
    search.find_tool("toolB") == "toolB"
  )
  have.toolA, have.toolB = nil, nil
  exe.clear()

  -- the deferred sweep drops expired entries and re-arms only while some are live
  local real_defer, real_hrtime = vim.defer_fn, vim.uv.hrtime
  local deferred, skew = {}, 0
  vim.defer_fn = function(fn)
    deferred[#deferred + 1] = fn
  end
  vim.uv.hrtime = function()
    return real_hrtime() + skew
  end
  reset()
  reply = { code = 0, signal = 0, stdout = "a.txt:1:1:x\n" }
  filegrep.query("grep=sweep", opts)
  check("filegrep.sweep: a memoised result arms one deferred sweep", #deferred == 1)
  if deferred[1] then deferred[1]() end
  check("filegrep.sweep: a live entry keeps the sweep armed", #deferred == 2)
  skew = 60 * 1e9
  if deferred[2] then deferred[2]() end
  check("filegrep.sweep: once everything expired the sweep stops", #deferred == 2)
  vim.defer_fn, vim.uv.hrtime = real_defer, real_hrtime
  reset()

  -- parser: an escaped backslash does not escape the following space/quote
  local pe = filegrep.parse([[grep=foo\\ bar]])
  check(
    "filegrep.parse: \\\\ before a space ends the value",
    pe.grep[1] == [[foo\\]] and pe.path[1] == "bar"
  )
  local pq = filegrep.parse([[grep="C:\\temp\\" src]])
  check(
    "filegrep.parse: a quoted value can end in an escaped backslash",
    pq.grep[1] == [[C:\\temp\\]] and pq.path[1] == "src"
  )

  -- a message scheduled by the last case must not land in a later suite
  vim.wait(30, function()
    return false
  end)
  vim.system = orig_system
  vim.fn.executable = orig_executable
  vim.fn.exepath = orig_exepath
  vim.notify = orig_notify
  exe.clear()
  search.reset_tool_retry()
  filegrep.clear_cache()
end

-- ── pickers.filegrep — chunked narrowing, abort rules, memo order, timers ───
do
  local filegrep = require("pickers.filegrep")
  local search = require("pickers.smart.search")
  local exe = require("lib.nvim.cross.executable")
  local is_win = require("lib.nvim.cross.platform.is_windows")()
  local orig_system, orig_executable = vim.system, vim.fn.executable
  local orig_exepath, orig_defer, orig_hrtime = vim.fn.exepath, vim.defer_fn, vim.uv.hrtime
  local orig_notify = vim.notify
  vim.notify = function() end -- the reporter's warnings are not what this block checks

  local have = { fd = true, rg = true, toolT = false }
  local execs = {}
  vim.fn.executable = function(name)
    execs[name] = (execs[name] or 0) + 1
    return have[name] and 1 or 0
  end
  vim.fn.exepath = function(name)
    return have[name] and ("/bin/" .. name) or ""
  end
  exe.clear()
  search.reset_tool_retry()

  local calls, reply = {}, nil
  vim.system = function(cmd, _o, on_exit)
    calls[#calls + 1] = vim.deepcopy(cmd)
    local r = reply(cmd)
    return exited(r, on_exit)
  end
  local deferred, skew = {}, 0
  vim.defer_fn = function(fn)
    deferred[#deferred + 1] = fn
  end
  vim.uv.hrtime = function()
    return orig_hrtime() + skew
  end

  local opts = { roots = { "/r" }, find = { hidden = true } }
  local function reset()
    calls, deferred, skew = {}, {}, 0
    filegrep.clear_cache()
  end
  local function narrowing_calls()
    local out = {}
    for _, c in ipairs(calls) do
      if vim.tbl_contains(c, "--files-with-matches") then out[#out + 1] = c end
    end
    return out
  end
  local function first_path_arg(cmd)
    for i = #cmd, 1, -1 do
      if cmd[i] == "--" then return cmd[i + 2] end
    end
  end

  local ok_all, err_all = pcall(function()
    -- scale the survivor list to the platform budget so there are always >= 2 chunks
    local budget = is_win and 24000 or 100000
    local n = math.ceil(1.5 * budget / 58)
    local rows = {}
    for i = 1, n do
      rows[i] = string.format("%050d.txt:1:1:x", i)
    end
    local first_rows = table.concat(rows, "\n") .. "\n"
    local function two_patterns()
      return filegrep.query("grep=aa grep=bb", opts)
    end

    -- the union of the chunk results is returned
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 0, signal = 0, stdout = first_path_arg(cmd) .. "\n" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    local its = two_patterns()
    local nc = #narrowing_calls()
    check("filegrep.chunk: the survivors need several command lines", nc >= 2)
    check("filegrep.chunk: the chunk results are unioned", #its == nc)

    -- a killed chunk stops the loop and says the result is incomplete
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 1, signal = 9, stdout = "" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    local _, kp = two_patterns()
    check("filegrep.chunk: a killed chunk stops the remaining ones", #narrowing_calls() == 1)
    check(
      "filegrep.chunk: ...and the kill says the result may be truncated (no stacked suffix)",
      kp[1]
        and kp[1]:find("may be truncated", 1, true) ~= nil
        and kp[1]:find("results incomplete", 1, true) == nil
    )

    -- a survivor that vanished since the first scan is chunk-specific: the other
    -- chunks are still searched (only a pattern error / kill / spawn failure stops)
    reset()
    local narrow_runs = 0
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        narrow_runs = narrow_runs + 1
        if narrow_runs == 1 then
          return {
            code = 2,
            signal = 0,
            stdout = "",
            stderr = "rg: ./gone.txt: No such file or directory (os error 2)\n",
          }
        end
        return { code = 0, signal = 0, stdout = first_path_arg(cmd) .. "\n" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    local vr = two_patterns()
    check(
      "filegrep.chunk: a missing file in one chunk does not stop the later chunks",
      narrow_runs >= 2 and #vr == narrow_runs - 1
    )

    -- ...also when the path of the missing file contains the word "regex": the
    -- discriminator is rg's "(os error N)" suffix, not a word in stderr
    reset()
    narrow_runs = 0
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        narrow_runs = narrow_runs + 1
        if narrow_runs == 1 then
          return {
            code = 2,
            signal = 0,
            stdout = "",
            stderr = "rg: ./regex/gone.txt: No such file or directory (os error 2)\n",
          }
        end
        return { code = 0, signal = 0, stdout = first_path_arg(cmd) .. "\n" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    two_patterns()
    check("filegrep.chunk: a missing file named 'regex...' is still not an abort", narrow_runs >= 2)

    -- pattern/flag errors WITHOUT the word "regex" (PCRE2, bad flag) abort too
    for _, msg in ipairs({
      "rg: PCRE2: error compiling pattern at offset 6: missing closing parenthesis\n",
      "error: pattern given is not valid UTF-8\n",
      "rg: error parsing flag --bogus: no such flag\n",
    }) do
      reset()
      reply = function(cmd)
        if vim.tbl_contains(cmd, "--files-with-matches") then
          return { code = 2, signal = 0, stdout = "", stderr = msg }
        end
        return { code = 0, signal = 0, stdout = first_rows }
      end
      two_patterns()
      check("filegrep.chunk: abort on '" .. msg:sub(1, 28) .. "'", #narrowing_calls() == 1)
    end

    -- a killed token that found partial hits stops the later TOKENS, and the rows
    -- left over are flagged as not checked against them
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 1, signal = 9, stdout = "a.txt\n" }
      end
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\nb.txt:2:1:y\n" }
    end
    local tk, tkp = filegrep.query("grep=aa grep=bb grep=cc grep=dd", opts)
    check("filegrep.chunk: a killed token stops the later tokens", #narrowing_calls() == 1)
    check(
      "filegrep.chunk: ...and says the later patterns were not applied",
      #tk == 1 and tkp[1] and tkp[1]:find("later patterns not applied", 1, true) ~= nil
    )

    -- a regex error in a later token reads the same for every chunk: one spawn
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 2, signal = 0, stdout = "", stderr = "rg: regex parse error:\nerror: x" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    local er, ep = two_patterns()
    check("filegrep.chunk: a regex error stops after the first chunk", #narrowing_calls() == 1)
    check(
      "filegrep.chunk: ...and is reported once, memoised",
      #er == 0 and ep[1] and #calls == 2 and (two_patterns()) and #calls == 2
    )

    -- a chunk that cannot be spawned: reported, never memoised
    reset()
    local boom = true
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        if boom then error("spawn failed") end
        return { code = 0, signal = 0, stdout = "" }
      end
      return { code = 0, signal = 0, stdout = first_rows }
    end
    local _, sp = two_patterns()
    check(
      "filegrep.chunk: a failed chunk spawn is reported as incomplete",
      sp[1]
        and sp[1]:find("failed to run", 1, true) ~= nil
        and sp[1]:find("results incomplete", 1, true) ~= nil
    )
    local before = #narrowing_calls()
    two_patterns()
    check("filegrep.chunk: ...and retried on the next keystroke", #narrowing_calls() > before)

    -- POSIX allows long command lines: a short survivor list is ONE spawn there
    if not is_win then
      local short = {}
      for i = 1, 5000 do
        short[i] = string.format("f%04d.txt:1:1:x", i)
      end
      reset()
      reply = function(cmd)
        if vim.tbl_contains(cmd, "--files-with-matches") then
          return { code = 0, signal = 0, stdout = "" }
        end
        return { code = 0, signal = 0, stdout = table.concat(short, "\n") .. "\n" }
      end
      two_patterns()
      check(
        "filegrep.chunk: POSIX budget keeps 5000 short survivors on one line",
        #narrowing_calls() == 1
      )
    end

    -- a wait() that comes back empty after the kill is a run that DID spawn: memoised
    reset()
    reply = function()
      return nil
    end
    local _, np = filegrep.query("grep=nilres", opts)
    filegrep.query("grep=nilres x", opts)
    check(
      "filegrep.fail: an empty wait() result is reported and memoised, not retried",
      np[1] and #calls == 1
    )

    -- stderr: a blank first line is skipped
    reset()
    reply = function()
      return { code = 2, signal = 0, stdout = "", stderr = "   \nrg: IO error for operation on x\n" }
    end
    local _, bp = filegrep.query("grep=blank", opts)
    check(
      "filegrep.fail: a blank stderr line does not hide rg's reason",
      bp[1] and bp[1]:match(": rg: IO error for operation on x$") ~= nil
    )

    -- the FIRST run of a multi-token query failing to spawn is retried, then memoised
    reset()
    local first_boom = true
    reply = function(cmd)
      if not vim.tbl_contains(cmd, "--files-with-matches") and first_boom then
        error("spawn failed")
      end
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 0, signal = 0, stdout = "a.txt\n" }
      end
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\n" }
    end
    two_patterns()
    local c_first = #calls
    two_patterns()
    check("filegrep.fail: a failed first-run spawn is retried", #calls > c_first)
    first_boom = false
    two_patterns()
    local c_ok = #calls
    two_patterns()
    check("filegrep.fail: ...and memoised once it worked", #calls == c_ok)

    -- the narrowed memo is consulted BEFORE the first run: rg1 expired, rgN live
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 0, signal = 0, stdout = "a.txt\n" }
      end
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\nb.txt:2:1:y\n" }
    end
    filegrep.query("grep=oo", opts) -- rg1 for "oo" at t=0
    skew = 4 * 1e9
    filegrep.query("grep=oo grep=pp", opts) -- rg1 reused, rgN created at t=4
    skew = 6 * 1e9 -- rg1 (t=0 + 5 s) expired, rgN (t=4 + 5 s) still live
    local c0 = #calls
    filegrep.query("grep=oo grep=pp x", opts)
    check(
      "filegrep.cache: a live narrowed result does not re-run the expired first scan",
      #calls == c0
    )

    -- 20 roots x (first run + narrowing) = 40 memo keys: all stay cached
    reset()
    reply = function(cmd)
      if vim.tbl_contains(cmd, "--files-with-matches") then
        return { code = 0, signal = 0, stdout = "a.txt\n" }
      end
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\n" }
    end
    local roots20 = {}
    for i = 1, 20 do
      roots20[i] = "/root" .. i
    end
    filegrep.query("grep=aa grep=bb", { roots = roots20, find = opts.find })
    local c1 = #calls
    filegrep.query("grep=aa grep=bb x", { roots = roots20, find = opts.find })
    check("filegrep.cache: a many-root scope stays memoised (CACHE_MAX)", #calls == c1)

    -- sweep timers: clear_cache() must not leave two chains alive
    reset()
    reply = function()
      return { code = 0, signal = 0, stdout = "a.txt:1:1:x\n" }
    end
    filegrep.query("grep=t1", opts)
    check("filegrep.sweep: one timer armed", #deferred == 1)
    filegrep.clear_cache()
    filegrep.query("grep=t2", opts)
    check("filegrep.sweep: a new generation arms its own timer", #deferred == 2)
    deferred[1]() -- the stale timer ends without re-arming
    check("filegrep.sweep: a stale timer does not start a second chain", #deferred == 2)
    filegrep.query("grep=t3", opts)
    check(
      "filegrep.sweep: ...and leaves the current generation's armed state alone",
      #deferred == 2
    )
    deferred[2]()
    check("filegrep.sweep: the current timer re-arms while entries are live", #deferred == 3)

    -- the 30 s tool re-check is time based and per tool
    reset()
    exe.clear()
    search.reset_tool_retry()
    have.toolT = false
    execs.toolT = 0
    search.find_tool("toolT")
    local base_execs = execs.toolT
    have.toolT = true
    check(
      "search.find_tool: within the window a miss stays a miss",
      search.find_tool("toolT") == nil
    )
    skew = 31 * 1e9
    check(
      "search.find_tool: after 30 s the tool is looked up again and found",
      search.find_tool("toolT") == "toolT" and execs.toolT > base_execs
    )

    -- the smart action refuses a pattern cmd.exe would interpret, like filegrep
    vim.fn.exepath = function(name)
      return "C:\\tools\\" .. name .. ".cmd"
    end
    exe.clear()
    search.reset_tool_retry()
    reset()
    reply = function()
      return { code = 0, signal = 0, stdout = "" }
    end
    local sf, sg, sprobs = search.collect({ roots = { "/r" }, query = "a&b", find = opts.find })
    check(
      "search.collect: a .cmd shim gets no cmd.exe metacharacters (fd and rg)",
      #sf == 0 and #sg == 0 and #calls == 0 and #sprobs == 2
    )
    search.collect({ roots = { "/r" }, query = "plain", find = opts.find })
    check("search.collect: a plain query still runs on a shim", #calls >= 1)

    -- the advice for the Debian alias names a binary that exists on Windows
    have.fd, have.fdfind = false, true
    exe.clear()
    search.reset_tool_retry()
    reset()
    local _, _, fdp = search.collect({ roots = { "/r" }, query = "a%b", find = opts.find })
    check(
      "search.collect: the fdfind alias is advised as fd.exe",
      fdp[1] ~= nil and fdp[1]:find("install fd.exe", 1, true) ~= nil
    )
    have.fd, have.fdfind = true, nil

    -- rg exit 2 WITH hits (one unreadable file) is not a problem for smart either
    vim.fn.exepath = function(name)
      return "/bin/" .. name
    end
    exe.clear()
    search.reset_tool_retry()
    reset()
    reply = function(cmd)
      if program(cmd) == "rg" then
        return { code = 2, signal = 0, stdout = "a.txt:1:1:x\n", stderr = "rg: ./b: denied" }
      end
      return { code = 0, signal = 0, stdout = "" }
    end
    local _, sgr, sgp = search.collect({ roots = { "/r" }, query = "x", find = opts.find })
    check(
      "search.collect: rg exit 2 with hits keeps the hits and warns about nothing",
      #sgr == 1 and #sgp == 0
    )
  end)

  vim.system, vim.fn.executable, vim.fn.exepath = orig_system, orig_executable, orig_exepath
  vim.defer_fn, vim.uv.hrtime = orig_defer, orig_hrtime
  -- messages scheduled by the last cases land in the muted notify, not in a later suite
  vim.wait(30, function()
    return false
  end)
  vim.notify = orig_notify
  exe.clear()
  search.reset_tool_retry()
  filegrep.clear_cache()
  if not ok_all then check("filegrep round-4 block ran without error", false, tostring(err_all)) end
end

-- ── actions.filegrep / actions.dir: forwarded fields ────────────────────────
do
  local afg = require("pickers.actions.filegrep")
  local got
  local engine = {
    smart = function(o)
      got = o
    end,
  }
  afg.run(
    { roots = { "/r" }, prompt = "CWD> ", query = "q", additional_args = { "-w" } },
    engine,
    { hidden = false }
  )
  check(
    "actions.filegrep: core, roots, query and additional_args are forwarded",
    got.core == "filegrep"
      and got.roots[1] == "/r"
      and got.query == "q"
      and got.additional_args[1] == "-w"
  )
  check("actions.filegrep: the find-all override is merged into find", got.find.hidden == false)
  check(
    "actions.filegrep: the scope label stays in the prompt",
    got.prompt:find("^CWD grep=> ") ~= nil
  )
  local ok = pcall(afg.run, { roots = { "/r" }, prompt = "x> " }, {})
  check("actions.filegrep: an engine without smart() is reported, not thrown", ok)

  local prev_command = package.loaded["pickers.command"]
  local seen
  package.loaded["pickers.command"] = {
    dispatch = function(_, source)
      seen = source
    end,
  }
  require("pickers.actions.dir").run("cwd", "filegrep", {}, "akronyms grep=NWBC")
  check(
    "actions.dir: the query reaches the dispatched source",
    seen and seen.query == "akronyms grep=NWBC"
  )
  package.loaded["pickers.command"] = prev_command

  -- command.handle wiring: find_all and the query reach the filegrep action,
  -- including through the dir scope.
  local prev_engines, prev_last = package.loaded["pickers.engines"], package.loaded["pickers.last"]
  local smart_opts
  package.loaded["pickers.engines"] = {
    load = function()
      return {
        smart = function(o)
          smart_opts = o
        end,
      }
    end,
  }
  package.loaded["pickers.last"] = { set = function() end }
  local command = require("pickers.command")
  command.handle({ fargs = { "cwd", "filegrep", "all" }, query = "q grep=zz" })
  check(
    "command.handle: 'cwd filegrep all' forces the find-all flags and seeds the query",
    smart_opts
      and smart_opts.core == "filegrep"
      and smart_opts.find.no_ignore == true
      and smart_opts.query == "q grep=zz"
  )
  smart_opts = nil
  command.handle({ fargs = { "dir", "cwd", "filegrep" }, query = "q grep=zz" })
  check(
    "command.handle: the dir scope forwards the query to filegrep",
    smart_opts and smart_opts.core == "filegrep" and smart_opts.query == "q grep=zz"
  )
  package.loaded["pickers.engines"], package.loaded["pickers.last"] = prev_engines, prev_last
end

-- ── pickers.smart.search — rg_files_args ────────────────────────────────────
do
  local search = require("pickers.smart.search")
  local a = search.rg_files_args({ exclude = { "*.log" } }, { "-w" }, "foo")
  check("search.rg_files_args: lists files only", a[1] == "--files-with-matches")
  check("search.rg_files_args: exclude + extra + -- pattern", has(a, "!*.log") and has(a, "-w"))
  check("search.rg_files_args: ends in -- pattern", a[#a - 1] == "--" and a[#a] == "foo")
end

-- ── pickers.smart.frecency — opt-in recency/frequency ranking boost ─────────
do
  local frecency = require("pickers.smart.frecency")
  local config = require("pickers.config")

  local tmp_dir = vim.fn.tempname()
  vim.fn.mkdir(tmp_dir, "p")
  local cfg = vim.tbl_deep_extend(
    "force",
    config.get(),
    { smart = { frecency = { enabled = true, weight = 1.0, dir = tmp_dir } } }
  )

  frecency._reset_cache()
  check("frecency: unrecorded path scores 0", frecency.score(cfg, "/never/visited.lua") == 0)

  frecency.record(cfg, "/tmp/a.lua")
  check("frecency: recorded path scores > 0", frecency.score(cfg, "/tmp/a.lua") > 0)

  frecency.record(cfg, "/tmp/a.lua")
  frecency.record(cfg, "/tmp/b.lua")
  check(
    "frecency: more visits score higher (same recency)",
    frecency.score(cfg, "/tmp/a.lua") > frecency.score(cfg, "/tmp/b.lua")
  )

  -- lookup(): only returns entries for the requested abspaths, weighted.
  local lk = frecency.lookup(cfg, { "/tmp/a.lua", "/tmp/never.lua" })
  check("frecency.lookup: includes visited path", lk["/tmp/a.lua"] and lk["/tmp/a.lua"] > 0)
  check("frecency.lookup: excludes unvisited path", lk["/tmp/never.lua"] == nil)

  -- Disabled → lookup() always empty, regardless of recorded visits.
  local cfg_off =
    vim.tbl_deep_extend("force", config.get(), { smart = { frecency = { enabled = false } } })
  check(
    "frecency.lookup: disabled → empty",
    vim.tbl_isempty(frecency.lookup(cfg_off, { "/tmp/a.lua" }))
  )

  -- flush()/persistence round-trip: reset the in-memory cache and re-load
  -- from the dir we just wrote to.
  frecency.flush(cfg)
  frecency._reset_cache()
  check("frecency: score survives a flush + cache reset", frecency.score(cfg, "/tmp/a.lua") > 0)

  frecency._reset_cache()
  vim.fn.delete(tmp_dir, "rf")

  -- Legacy adoption: a store written before the heuristic moved to lib.nvim
  -- is a flat `path -> { count, last }` map at the same path, with none of
  -- cache.disk's envelope around it. It must be adopted, not silently
  -- restarted -- these counts are months of real use.
  local legacy_dir = vim.fn.tempname()
  vim.fn.mkdir(legacy_dir, "p")
  local legacy_cfg = vim.tbl_deep_extend(
    "force",
    config.get(),
    { smart = { frecency = { enabled = true, weight = 1.0, dir = legacy_dir } } }
  )

  local legacy = assert(io.open(legacy_dir .. "/frecency.json", "w"))
  legacy:write(vim.json.encode({ ["/legacy/kept.lua"] = { count = 4, last = os.time() } }))
  legacy:close()

  frecency._reset_cache()
  check(
    "frecency: a pre-extraction store is adopted, not restarted",
    frecency.score(legacy_cfg, "/legacy/kept.lua") > 0
  )

  -- Written back in the new shape, so the migration path is not reachable a
  -- second time -- and the counts are still there when it is not.
  frecency._reset_cache()
  check(
    "frecency: the adopted store persists in the new shape",
    frecency.score(legacy_cfg, "/legacy/kept.lua") > 0
  )

  local converted = assert(io.open(legacy_dir .. "/frecency.json", "r"))
  local decoded = vim.json.decode(converted:read("*a"))
  converted:close()
  check("frecency: the file was rewritten in cache.disk's shape", decoded.data ~= nil)

  frecency._reset_cache()
  vim.fn.delete(legacy_dir, "rf")
end

-- ── pickers.smart.frecency — M.patch() autocmd registration ─────────────────
-- BufReadPost/VimLeavePre are only ever created here, so this suite is free
-- to clean them up itself afterwards without touching any other test.
do
  package.loaded["pickers.smart.frecency"] = nil
  local frecency = require("pickers.smart.frecency")
  local config = require("pickers.config")

  local tmp_dir = vim.fn.tempname()
  vim.fn.mkdir(tmp_dir, "p")
  local cfg = vim.tbl_deep_extend(
    "force",
    config.get(),
    { smart = { frecency = { enabled = true, weight = 1.0, dir = tmp_dir } } }
  )

  -- `nvim_get_autocmds` raises for a group that does not exist yet (this is
  -- the first real -- non-stubbed -- autocmd this file registers), so the
  -- lookup is pcall'd, same as lib.nvim's own internal `group_exists()`.
  ---@param event string
  local function count(event)
    local ok, acs = pcall(vim.api.nvim_get_autocmds, { group = "pickers.nvim", event = event })
    return ok and #acs or 0
  end

  local before_read, before_leave = count("BufReadPost"), count("VimLeavePre")

  frecency.patch(cfg)
  check(
    "frecency.patch: registers one BufReadPost visit-recorder",
    count("BufReadPost") == before_read + 1
  )
  check("frecency.patch: registers one VimLeavePre flush", count("VimLeavePre") == before_leave + 1)

  -- BUG: `M.patch()` has no idempotency guard of its own, and the shared
  -- "pickers.nvim" augroup it registers into is resolved by NAME through
  -- `lib.nvim.bindings.autocmd.group()`, which memoizes the id and hands it
  -- back WITHOUT clearing unless the caller explicitly passes `clear=true`
  -- -- which frecency.lua never does. So calling `pickers.setup()` a second
  -- time with `smart.frecency.enabled=true` both times (a config reload,
  -- or a second plugin-manager `config()` run) does not replace the
  -- handler, it ADDS a second one: every buffer read gets recorded twice
  -- and `VimLeavePre` flushes twice, permanently, for the rest of the
  -- session -- the same "string augroup resolved without clearing" family
  -- already found in other repos in this campaign.
  frecency.patch(cfg)
  check(
    "BUG: frecency.patch() called twice registers a SECOND BufReadPost "
      .. "handler instead of staying at one",
    count("BufReadPost") == before_read + 2,
    "count=" .. count("BufReadPost")
  )
  check(
    "BUG: ...and a second VimLeavePre flush handler too",
    count("VimLeavePre") == before_leave + 2,
    "count=" .. count("VimLeavePre")
  )

  vim.api.nvim_clear_autocmds({ group = "pickers.nvim", event = { "BufReadPost", "VimLeavePre" } })
  vim.fn.delete(tmp_dir, "rf")
  package.loaded["pickers.smart.frecency"] = nil
end

-- ── pickers.smart.score — pure scorer + merge/rank ──────────────────────────
do
  local score = require("pickers.smart.score")
  local w = { filename = 1.0, content = 1.0, both = 25 }

  -- match(): substring beats subsequence; no-match is nil; empty needle = 0
  check("score.match: empty needle → 0", score.match("anything", "") == 0)
  check("score.match: no match → nil", score.match("abc", "xyz") == nil)
  local prefix = score.match("config.lua", "config")
  local mid = score.match("my_config.lua", "config")
  check(
    "score.match: prefix beats mid",
    prefix and mid and prefix > mid,
    tostring(prefix) .. " vs " .. tostring(mid)
  )
  local sub = score.match("cfg", "config") -- subsequence only? "config" not subseq of "cfg" → nil
  check("score.match: non-subsequence → nil", sub == nil)
  check("score.match: subsequence weak match", (score.match("configuration", "cfg") or 0) > 0)

  -- score_file: filename hit outranks a path-only hit
  local name_hit = score.score_file("init", "lua/init.lua", w)
  local path_hit = score.score_file("lua", "lua/deep/nested.lua", w)
  check("score.score_file: name hit > path hit", name_hit and path_hit and name_hit > path_hit)
  check("score.score_file: no match → nil", score.score_file("zzz", "a/b/c.lua", w) == nil)

  -- rank: merges files + greps into ONE list, both_bonus floats the dual hit
  local files = {
    { path = "smart.lua", root = "/r", abspath = "/r/smart.lua" },
    { path = "smarty.lua", root = "/r", abspath = "/r/smarty.lua" },
  }
  local greps = {
    {
      path = "smart.lua",
      root = "/r",
      abspath = "/r/smart.lua",
      lnum = 3,
      col = 1,
      text = "local smart = true",
    },
  }
  local ranked = score.rank("smart", files, greps, w, 100)
  check("score.rank: merged length", #ranked == 3, "#=" .. #ranked)
  check(
    "score.rank: has file + grep kinds",
    ranked[1] and (ranked[1].kind == "file" or ranked[1].kind == "grep")
  )
  -- the file that also has grep hits (smart.lua) should be the top file
  local top = ranked[1]
  check("score.rank: dual-hit file floats to top", top.abspath == "/r/smart.lua", top.abspath)
  check("score.rank: _rank assigned", ranked[1]._rank == 1 and ranked[#ranked]._rank == #ranked)

  -- a regex query: fd matched the file, the literal matcher cannot read `.*`; the file stays in the list
  local regex_ranked = score.rank(
    "needle.*",
    { { path = "src/needle_file.lua", root = "/r", abspath = "/r/src/needle_file.lua" } },
    {},
    w,
    100
  )
  check(
    "score.rank: a file fd found for a regex query is kept",
    #regex_ranked == 1 and regex_ranked[1].abspath == "/r/src/needle_file.lua",
    "#=" .. #regex_ranked
  )

  -- limit trims
  local trimmed = score.rank("smart", files, greps, w, 2)
  check("score.rank: limit trims", #trimmed == 2, "#=" .. #trimmed)

  -- optional 6th `frecency` param: additive bonus by abspath, nil-safe when
  -- omitted (already covered by every check above, all called without it).
  local ranked_plain = score.rank("smart", files, greps, w, 100)
  local ranked_boosted = score.rank("smart", files, greps, w, 100, { ["/r/smarty.lua"] = 1000 })
  local plain_top = ranked_plain[1].abspath
  local boosted_top = ranked_boosted[1].abspath
  check("score.rank: frecency bonus changes ranking", plain_top ~= boosted_top, boosted_top)
  check("score.rank: frecency bonus floats boosted path to top", boosted_top == "/r/smarty.lua")

  -- optional 7th `dedup_grep_rows` param: collapses multiple grep hits for
  -- the SAME file down to its single best-scoring line.
  local multi_greps = {
    { path = "dup.lua", root = "/r", abspath = "/r/dup.lua", lnum = 1, col = 1, text = "smart" },
    {
      path = "dup.lua",
      root = "/r",
      abspath = "/r/dup.lua",
      lnum = 5,
      col = 1,
      text = "not a match at all",
    },
    {
      path = "dup.lua",
      root = "/r",
      abspath = "/r/dup.lua",
      lnum = 9,
      col = 1,
      text = "smart smart smart",
    },
  }
  local no_dedup = score.rank("smart", {}, multi_greps, w, 100)
  check("score.rank: no dedup keeps every grep row", #no_dedup == 3, "#=" .. #no_dedup)

  local deduped = score.rank("smart", {}, multi_greps, w, 100, nil, true)
  check("score.rank: dedup collapses to one row per file", #deduped == 1, "#=" .. #deduped)
  -- "smart" (lnum 1) is an exact whole-line match to the query and outscores
  -- "smart smart smart" (lnum 9, longer, no exact-match bonus) and the
  -- non-matching line (lnum 5) -- dedup keeps that highest-scoring row.
  local kept_score = score.score_grep("smart", "dup.lua", "smart", w)
  local other_score = score.score_grep("smart", "dup.lua", "smart smart smart", w)
  check("score.rank: dedup keeps the best-scoring line", deduped[1].lnum == 1, deduped[1].lnum)
  check("score.rank: kept line does outscore the other candidate", kept_score > other_score)
end

-- ── sources.system: fd-search prompt routes through kit.input ───────────────
-- luacheck: push ignore 122
do
  local orig_executable = vim.fn.executable
  -- A test double over a typed module surface: replacing the field is the
  -- point of the case, not a second definition of it.
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.fn.executable = function(name)
    if name == "fd" then return 1 end
    return 0
  end

  local captured_title
  package.loaded["ui.kit"] = {
    input = function(opts)
      captured_title = opts.title
      opts.on_submit(".lua /home/user")
    end,
  }
  package.loaded["pickers.sources.system"] = nil
  local system = require("pickers.sources.system")

  local got_source
  system.get({}, function(source)
    got_source = source
  end)

  check("sources.system: kit.input was asked", captured_title ~= nil, tostring(captured_title))
  check(
    "sources.system: fd argv built from the submitted input",
    got_source ~= nil and vim.tbl_contains(got_source.find_command, "/home/user"),
    got_source and vim.inspect(got_source.find_command)
  )

  vim.fn.executable = orig_executable
  package.loaded["ui.kit"] = nil
  package.loaded["pickers.sources.system"] = nil
end
-- luacheck: pop

-- ── entry_actions.create_file: name prompt routes through kit.input ────────
do
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")

  local captured_title
  package.loaded["ui.kit"] = {
    input = function(opts)
      captured_title = opts.title
      opts.on_submit("newfile.txt")
    end,
  }
  package.loaded["pickers.entry_actions.create_file"] = nil
  local create_file = require("pickers.entry_actions.create_file")

  create_file.run(dir)
  -- M.run schedules the prompt; wait for it to have been asked rather than
  -- for a stopwatch, the way when_loaded's scheduled fallback below does.
  vim.wait(500, function()
    return captured_title ~= nil
  end)

  check(
    "entry_actions.create_file: kit.input was asked",
    captured_title ~= nil,
    tostring(captured_title)
  )
  check(
    "entry_actions.create_file: file created from the submitted name",
    vim.fn.filereadable(dir .. "/newfile.txt") == 1
  )

  package.loaded["ui.kit"] = nil
  package.loaded["pickers.entry_actions.create_file"] = nil
end

-- ── ui.dir_nav_picker: "path=…" entry routes through kit.input ──────────────
do
  local captured_title
  package.loaded["ui.kit"] = {
    select = function(opts)
      opts.on_select("path=…")
    end,
    input = function(opts)
      captured_title = opts.title
      opts.on_submit("/some/dir")
    end,
  }
  package.loaded["pickers.ui.dir_nav_picker"] = nil
  local dir_nav_picker = require("pickers.ui.dir_nav_picker")

  local got_result
  dir_nav_picker.open({ depth_aliases = {} }, function(result)
    got_result = result
  end)

  check(
    "dir_nav_picker: kit.input was asked for the explicit path",
    captured_title ~= nil,
    tostring(captured_title)
  )
  check(
    "dir_nav_picker: submitted path is prefixed with 'path='",
    got_result == "path=/some/dir",
    tostring(got_result)
  )

  package.loaded["ui.kit"] = nil
  package.loaded["pickers.ui.dir_nav_picker"] = nil
end

-- ── pickers.cheatsheet: lines() reads keys.resolve(), show() drives kit.viewer ─
do
  local config = require("pickers.config")
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet = require("pickers.cheatsheet")

  config.apply({ keys = { enable = true, cheatsheet = "<C-/>", history_back = "<C-p>" } })

  local lines = cheatsheet.lines()
  local text = table.concat(lines, "\n")
  check("cheatsheet.lines: shows the bound cheatsheet key", text:find("<C-/>", 1, true) ~= nil)
  check(
    "cheatsheet.lines: shows its description",
    text:find("Show this cheatsheet", 1, true) ~= nil
  )
  check(
    "cheatsheet.lines: shows another bound action (history_back)",
    text:find("<C-p>", 1, true) ~= nil
  )
  check("cheatsheet.lines: footer names q/<Esc>", text:find("q / <Esc>  close", 1, true) ~= nil)

  config.apply({ keys = { history_back = false } })
  local lines_unbound = cheatsheet.lines()
  check(
    "cheatsheet.lines: an unbound action's lhs does not appear",
    table.concat(lines_unbound, "\n"):find("<C-p>", 1, true) == nil
  )
  config.apply({ keys = { history_back = "<C-p>" } })

  local overridden = cheatsheet.lines({ cheatsheet = "f1" })
  local overridden_text = table.concat(overridden, "\n")
  check(
    "cheatsheet.lines: an override wins over keys.resolve()'s lhs (fzf-lua's f1)",
    overridden_text:find("f1", 1, true) ~= nil and overridden_text:find("<C-/>", 1, true) == nil
  )

  -- show(): drives ui.kit.viewer and wires on_close through the returned surface.
  local captured_opts
  local captured_on_close
  package.loaded["ui.kit"] = {
    viewer = function(opts)
      captured_opts = opts
      return {
        on_close = function(_self, fn)
          captured_on_close = fn
        end,
      }
    end,
  }
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet2 = require("pickers.cheatsheet")

  local closed = false
  cheatsheet2.show({
    on_close = function()
      closed = true
    end,
  })
  check("cheatsheet.show: opened kit.viewer", captured_opts ~= nil)
  check("cheatsheet.show: title", captured_opts and captured_opts.title == "pickers.nvim keymaps")
  check(
    "cheatsheet.show: lines match lines()",
    captured_opts
      and table.concat(captured_opts.lines, "\n"):find("Show this cheatsheet", 1, true) ~= nil
  )
  check(
    "cheatsheet.show: on_close wired through the surface",
    type(captured_on_close) == "function"
  )
  if captured_on_close then captured_on_close() end
  check("cheatsheet.show: on_close fires", closed)

  -- Fallback when ui.kit has no viewer(): must not throw, and must wire
  -- on_close through lib.nvim.output.viewer's surface (lib.nvim is a hard
  -- dependency, unlike ui.nvim) the same way the primary path wires it
  -- through ui.kit's -- on_close fires when the panel actually closes, not
  -- eagerly.
  package.loaded["ui.kit"] = nil
  local fallback_captured_on_close
  package.loaded["lib.nvim.output.viewer"] = {
    show_lines = function(_title, _lines)
      return {
        on_close = function(_self, fn)
          fallback_captured_on_close = fn
        end,
      }
    end,
  }
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet3 = require("pickers.cheatsheet")
  local fallback_closed = false
  local ok_fallback = pcall(cheatsheet3.show, {
    on_close = function()
      fallback_closed = true
    end,
  })
  check("cheatsheet.show: fallback path does not throw", ok_fallback)
  check(
    "cheatsheet.show: fallback path wires on_close through lib.nvim.output.viewer",
    type(fallback_captured_on_close) == "function"
  )
  if fallback_captured_on_close then fallback_captured_on_close() end
  check("cheatsheet.show: fallback path fires on_close once the panel closes", fallback_closed)

  -- Regression: if the fallback panel itself fails to open (show_lines
  -- returns nil -- e.g. nvim_open_win rejected the geometry), on_close must
  -- still fire. A caller like entry_actions/adapters/fzf.lua's do_cheatsheet()
  -- uses it to resume the fzf-lua session; silently dropping it would leave
  -- that session stuck forever.
  package.loaded["lib.nvim.output.viewer"] = {
    show_lines = function(_title, _lines)
      return nil
    end,
  }
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet4 = require("pickers.cheatsheet")
  local open_failed_closed = false
  local ok_open_failed = pcall(cheatsheet4.show, {
    on_close = function()
      open_failed_closed = true
    end,
  })
  check("cheatsheet.show: a failed fallback open does not throw", ok_open_failed)
  check(
    "cheatsheet.show: on_close still fires when the fallback panel fails to open",
    open_failed_closed
  )

  package.loaded["ui.kit"] = nil
  package.loaded["lib.nvim.output.viewer"] = nil
  package.loaded["pickers.cheatsheet"] = nil
end

-- ── pickers.cheatsheet.hint(): title/header text for telescope/fzf-lua ──────
do
  local config = require("pickers.config")
  package.loaded["pickers.cheatsheet"] = nil
  local cheatsheet = require("pickers.cheatsheet")

  config.apply({
    keys = { enable = true, cheatsheet = "<C-/>", open_background = { "<S-CR>", "<C-o>" } },
  })
  check(
    "cheatsheet.hint: telescope legend names the cheatsheet key and <S-CR>",
    cheatsheet.hint("telescope") == "<C-/> cheatsheet, <S-CR> add to buffers",
    cheatsheet.hint("telescope")
  )
  check(
    "cheatsheet.hint: snacks gets the same legend",
    cheatsheet.hint("snacks") == "<C-/> cheatsheet, <S-CR> add to buffers"
  )
  check(
    "cheatsheet.hint: fzf-lua always says f1/ctrl-o (fixed, ignores keys.* lhs)",
    cheatsheet.hint("fzf-lua") == "f1 cheatsheet, ctrl-o add to buffers"
  )

  config.apply({ keys = { cheatsheet = false } })
  check(
    "cheatsheet.hint: unbound cheatsheet drops that part of the legend",
    cheatsheet.hint("telescope") == "<S-CR> add to buffers"
  )
  config.apply({ keys = { open_background = false } })
  check(
    "cheatsheet.hint: telescope is empty when both are unbound",
    cheatsheet.hint("telescope") == ""
  )
  check(
    "cheatsheet.hint: fzf-lua still says f1 when unbound (fixed binding)",
    cheatsheet.hint("fzf-lua") == "f1 cheatsheet, ctrl-o add to buffers"
  )

  config.apply({ keys = { enable = false } })
  check(
    "cheatsheet.hint: telescope empty when keys.enable=false",
    cheatsheet.hint("telescope") == ""
  )
  check("cheatsheet.hint: fzf-lua empty when keys.enable=false", cheatsheet.hint("fzf-lua") == "")

  config.apply({
    keys = { enable = true, cheatsheet = "<C-/>", open_background = { "<S-CR>", "<C-o>" } },
  })
  package.loaded["pickers.cheatsheet"] = nil
end
-- (the actual results_title/--header wiring into engines.telescope/engines.fzf
-- is exercised further down, in the "engine live_grep option tests" block,
-- alongside the other stubbed fzf-lua/telescope live_grep checks)

-- ── pick_item(): Pickers.Item preview extension, all three engines ─────────
-- Items may be plain strings (unchanged behaviour — repos/collection sources
-- still pass those) or `Pickers.Item` tables `{ text, file? }`. When at least
-- one item carries `file`, each engine attaches its own native preview;
-- `on_select` always receives back the EXACT original entry, never a
-- re-parsed copy. Stubbed so this runs without telescope/fzf-lua/snacks
-- installed — see engines/@types/init.lua for the Pickers.Item contract.

-- telescope ───────────────────────────────────────────────────────────────
do
  local prev = {
    ["telescope.builtin"] = package.loaded["telescope.builtin"],
    ["telescope.pickers"] = package.loaded["telescope.pickers"],
    ["telescope.finders"] = package.loaded["telescope.finders"],
    ["telescope.config"] = package.loaded["telescope.config"],
    ["telescope.actions"] = package.loaded["telescope.actions"],
    ["telescope.actions.state"] = package.loaded["telescope.actions.state"],
  }

  local captured, fake_entry_maker, fake_results
  package.loaded["telescope.builtin"] = {}
  package.loaded["telescope.pickers"] = {
    new = function(_, opts)
      captured = opts
      fake_entry_maker = opts.finder.entry_maker
      fake_results = opts.finder.results
      return {
        find = function()
          local entry = fake_entry_maker(fake_results[1])
          opts.attach_mappings(nil, nil)
          _G.__pickers_test_telescope_entry = entry
          _G.__pickers_test_telescope_select_default()
        end,
      }
    end,
  }
  package.loaded["telescope.finders"] = {
    new_table = function(o)
      return o
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      generic_sorter = function()
        return "sorter"
      end,
      file_previewer = function()
        return "file_previewer"
      end,
    },
  }
  package.loaded["telescope.actions"] = {
    select_default = {
      replace = function(_self, fn)
        _G.__pickers_test_telescope_select_default = function()
          fn(0)
        end
      end,
    },
    close = function() end,
  }
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        get_selection = function()
          return _G.__pickers_test_telescope_entry
        end,
      }
    end,
  }
  package.loaded["pickers.engines.telescope"] = nil
  local telescope_engine = require("pickers.engines.telescope")

  local got
  telescope_engine.pick_item({
    items = { "alpha", "beta" },
    prompt = "Test",
    on_select = function(item)
      got = item
    end,
  })
  -- told in the step after the close
  vim.wait(1000, function()
    return got ~= nil
  end, 1)
  check("pick_item/telescope: plain strings — on_select gets the string back", got == "alpha")
  check("pick_item/telescope: plain strings — no previewer attached", captured.previewer == false)

  local items = { { text = "Tmpl A", file = "/tmp/a.lua" }, { text = "Tmpl B" } }
  local got_item
  telescope_engine.pick_item({
    items = items,
    prompt = "Templates",
    on_select = function(item)
      got_item = item
    end,
  })
  vim.wait(1000, function()
    return got_item ~= nil
  end, 1)
  check(
    "pick_item/telescope: file-carrying items — previewer attached",
    captured.previewer == "file_previewer"
  )
  check("pick_item/telescope: on_select gets back the EXACT original table", got_item == items[1])

  _G.__pickers_test_telescope_entry = nil
  _G.__pickers_test_telescope_select_default = nil
  package.loaded["pickers.engines.telescope"] = nil
  for k, v in pairs(prev) do
    package.loaded[k] = v
  end
end

-- fzf-lua ─────────────────────────────────────────────────────────────────
do
  local prev_fzf = package.loaded["fzf-lua"]
  local captured
  package.loaded["fzf-lua"] = {
    fzf_exec = function(items, opts)
      captured = { items = items, opts = opts }
    end,
  }
  package.loaded["pickers.engines.fzf"] = nil
  local fzf_engine = require("pickers.engines.fzf")

  local got
  fzf_engine.pick_item({
    items = { "alpha", "beta" },
    prompt = "Test",
    on_select = function(item)
      got = item
    end,
  })
  check(
    "pick_item/fzf: plain strings — items passed through untouched",
    captured.items[1] == "alpha"
  )
  check(
    "pick_item/fzf: plain strings — no --delimiter set",
    captured.opts.fzf_opts["--delimiter"] == nil
  )
  check("pick_item/fzf: plain strings — no preview function set", captured.opts.preview == nil)
  captured.opts.actions["default"]({ "alpha" })
  check("pick_item/fzf: plain strings — on_select gets the raw string", got == "alpha")

  -- No item anywhere in this call carries `file` (legal -- see Pickers.Item's
  -- own doc), so this stays on the no-preview path -- PRIN-25: fzf-lua's
  -- contents table must still get plain strings, and on_select must still
  -- get back the EXACT original table, not fzf's raw selected line.
  local table_items_no_file = { { text = "Tmpl A" }, { text = "Tmpl B" } }
  local got_table_item
  fzf_engine.pick_item({
    items = table_items_no_file,
    prompt = "Templates",
    on_select = function(item)
      got_table_item = item
    end,
  })
  check(
    "pick_item/fzf: table items without file — fzf sees plain display text",
    captured.items[1] == "Tmpl A" and captured.items[2] == "Tmpl B"
  )
  captured.opts.actions["default"]({ "Tmpl B" })
  check(
    "pick_item/fzf: table items without file — on_select gets back the EXACT original table",
    got_table_item == table_items_no_file[2]
  )

  local items = { { text = "Tmpl A", file = "/tmp/a.lua" }, { text = "Tmpl B" } }
  fzf_engine.pick_item({ items = items, prompt = "Templates", on_select = function() end })
  check(
    "pick_item/fzf: file item — hidden tab-delimited file field",
    captured.items[1] == "Tmpl A\t/tmp/a.lua"
  )
  check(
    "pick_item/fzf: file item — item without `file` has no tab field",
    captured.items[2] == "Tmpl B"
  )
  check(
    "pick_item/fzf: file item — --with-nth hides the hidden field",
    captured.opts.fzf_opts["--with-nth"] == "1"
  )
  check(
    "pick_item/fzf: file item — preview is a Lua function (no shell `cat` dependency)",
    type(captured.opts.preview) == "function"
  )

  local tmpfile = vim.fn.tempname()
  vim.fn.writefile({ "line one", "line two" }, tmpfile)
  local preview_text = captured.opts.preview({ "Tmpl A\t" .. tmpfile })
  check(
    "pick_item/fzf: preview function reads the real file content",
    preview_text == "line one\nline two"
  )
  check(
    "pick_item/fzf: preview function returns empty for a no-file item",
    captured.opts.preview({ "Tmpl B" }) == ""
  )
  vim.fn.delete(tmpfile)

  local got_item
  fzf_engine.pick_item({
    items = items,
    prompt = "Templates",
    on_select = function(item)
      got_item = item
    end,
  })
  captured.opts.actions["default"]({ "Tmpl A\t/tmp/a.lua" })
  check(
    "pick_item/fzf: on_select gets back the EXACT original table via by_line",
    got_item == items[1]
  )

  package.loaded["pickers.engines.fzf"] = nil
  package.loaded["fzf-lua"] = prev_fzf
end

-- snacks ──────────────────────────────────────────────────────────────────
do
  local prev_snacks = package.loaded["snacks.picker"]
  local captured
  package.loaded["snacks.picker"] = {
    get = function()
      return {}
    end,
    select = function(items, opts, on_choice)
      captured = { items = items, opts = opts, on_choice = on_choice }
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  local snacks_engine = require("pickers.engines.snacks")

  snacks_engine.pick_item({ items = { "alpha" }, prompt = "Test", on_select = function() end })
  check(
    "pick_item/snacks: plain string — format_item uses tostring",
    captured.opts.format_item("alpha") == "alpha"
  )

  local items = { { text = "Tmpl A", file = "/tmp/a.lua" } }
  local got_item
  snacks_engine.pick_item({
    items = items,
    prompt = "Templates",
    on_select = function(item)
      got_item = item
    end,
  })
  check(
    "pick_item/snacks: table item — format_item reads .text",
    captured.opts.format_item(items[1]) == "Tmpl A"
  )
  captured.on_choice(items[1])
  check("pick_item/snacks: on_select receives the exact original table", got_item == items[1])

  -- pickers.tabs carries the typed query into the next picker: files keep it in
  -- `pattern`, live pickers (grep, smart) in `search`; empty/nil leaves both unset.
  local seen = {}
  package.loaded["snacks.picker"] = {
    files = function(o)
      seen.files = o
    end,
    grep = function(o)
      seen.grep = o
    end,
    pick = function(o)
      seen.pick = o
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  local engine2 = require("pickers.engines.snacks")
  local base = { roots = { "/tmp" }, prompt = "P> ", find = {} }
  engine2.pick_files(vim.tbl_extend("force", base, { query = "foo" }))
  engine2.live_grep(vim.tbl_extend("force", base, { query = "bar" }))
  engine2.smart(vim.tbl_extend("force", base, { query = "baz" }))
  check("snacks.pick_files: query -> pattern", seen.files.pattern == "foo")
  check("snacks.live_grep: query -> search", seen.grep.search == "bar")
  check("snacks.smart: query -> search", seen.pick.search == "baz")
  -- Not snacks' own `smart` source (frecency by sqlite, the preview of several sources): its own name and the
  -- inherited behaviour switched off explicitly.
  check("snacks.smart: own source name", seen.pick.source == "pickers_smart")
  check("snacks.smart: no frecency", seen.pick.matcher.frecency == false)
  check("snacks.smart: not a multi source", seen.pick.multi == false)
  check("snacks.smart: always a preview", seen.pick.preview ~= nil)
  engine2.pick_files(vim.tbl_extend("force", base, { query = "" }))
  engine2.live_grep(base)
  check(
    "snacks: empty/nil query leaves the prompt alone",
    seen.files.pattern == nil and seen.grep.search == nil
  )

  package.loaded["pickers.engines.snacks"] = nil
  package.loaded["snacks.picker"] = prev_snacks
end

-- ── pickers.engines.snacks — pick_dir() hands Picker.select() { text, file }
-- table items, not bare directory strings ────────────────────────────────
-- Regression pin: a bare string here is indistinguishable, once wrapped by
-- Snacks.picker.select(), from pickers.sources.collection's non-path
-- display-label lists -- see pickers.entry_actions.extract.snacks' own
-- @description for the bug this caused and the fix (table items resolve via
-- item.file, no ambiguous bare-string case needed).
do
  local prev_snacks = package.loaded["snacks.picker"]
  local captured
  package.loaded["snacks.picker"] = {
    get = function()
      return {}
    end,
    select = function(items, opts, on_choice)
      captured = { items = items, opts = opts, on_choice = on_choice }
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  local snacks_engine = require("pickers.engines.snacks")

  local orig_system = vim.system
  local orig_executable = vim.fn.executable
  vim.fn.executable = function(name)
    return (name == "fd") and 1 or 0
  end
  vim.system = function(_cmd, _opts, cb)
    vim.schedule(function()
      cb({ code = 0, stdout = "sub_a\nsub_b\n" })
    end)
  end

  local got_path
  snacks_engine.pick_dir({
    cwd = "/repo",
    prompt = "Folder> ",
    on_select = function(p)
      got_path = p
    end,
  })
  vim.wait(2000, function()
    return captured ~= nil
  end)

  check(
    "pick_dir/snacks: Picker.select() receives table items",
    captured ~= nil and type(captured.items) == "table"
  )
  local first = captured and captured.items[1]
  check(
    "pick_dir/snacks: each item is a { text, file } table, not a bare string",
    type(first) == "table" and type(first.file) == "string" and type(first.text) == "string"
  )
  check(
    "pick_dir/snacks: .file/.text agree and are the normalized absolute dir",
    first and first.file == first.text
  )

  check(
    "pick_dir/snacks: the row shows the path, not the table (format_item)",
    first
      and type(captured.opts.format_item) == "function"
      and captured.opts.format_item(first) == first.text
  )

  -- on_select must receive a plain path STRING, unwrapped from the table --
  -- the folder source's `opts.on_select: fun(path: string)` contract.
  captured.on_choice(first)
  check(
    "pick_dir/snacks: on_select receives the unwrapped path string, not the table",
    type(got_path) == "string" and got_path == first.file
  )

  -- fd prints absolute paths for an absolute search path (pick_dir passes the cwd): they are taken as they are,
  -- not joined onto the cwd a second time
  local abs_cwd = vim.fs.normalize(vim.fn.getcwd())
  captured = nil
  vim.system = function(_cmd, _opts, cb)
    vim.schedule(function()
      cb({ code = 0, stdout = abs_cwd .. "/sub_a/\n" })
    end)
  end
  snacks_engine.pick_dir({ cwd = abs_cwd, prompt = "Folder> ", on_select = function() end })
  vim.wait(2000, function()
    return captured ~= nil
  end)
  check(
    "pick_dir/snacks: an absolute line from fd is not joined onto the cwd again",
    captured and captured.items[1] and captured.items[1].file == abs_cwd .. "/sub_a",
    captured and captured.items[1] and captured.items[1].file
  )

  -- A real process ended by a signal is `code = 0` with a part of the output: half the folders
  -- must not open as if they were all of them.
  if vim.fn.has("win32") == 0 then
    captured = nil
    local gone
    vim.system = function(_cmd, opts, cb)
      return orig_system({ "sh", "-c", "echo sub_a; kill -9 $$" }, opts, function(res)
        cb(res)
        vim.schedule(function()
          gone = true
        end)
      end)
    end
    snacks_engine.pick_dir({ cwd = abs_cwd, prompt = "Folder> ", on_select = function() end })
    vim.wait(5000, function()
      return gone == true
    end)
    check("pick_dir/snacks: a killed fd opens no picker", gone == true and captured == nil)
  end

  vim.system = orig_system
  vim.fn.executable = orig_executable
  package.loaded["pickers.engines.snacks"] = nil
  package.loaded["snacks.picker"] = prev_snacks
end

-- ── search-flag escalation ──────────────────────────────────────────────────
--
-- `all` was the only accepted token, forcing hidden+no_ignore+follow together.
-- The three do different things — hidden reaches dotfiles, no_ignore reaches
-- ignored ones, follow crosses symlinks — so all-or-nothing meant walking
-- node_modules just to see a .env. What matters here is that `all` still
-- means all three, that each name works alone, that they combine, and that a
-- typo is reported rather than silently dropping the escalation.
do
  local files = require("pickers.actions.files")
  local real_run = files.run
  local seen
  files.run = function(_, _, override)
    seen = override
  end

  local function escalate(token)
    seen = nil
    require("pickers.command").handle({ fargs = { "cwd", "files", token } })
    return seen
  end

  local all = escalate("all")
  check(
    "find_all: `all` still means all three",
    type(all) == "table" and all.hidden and all.no_ignore and all.follow,
    vim.inspect(all)
  )

  local hidden = escalate("hidden")
  check(
    "find_all: a single flag sets only itself",
    type(hidden) == "table" and hidden.hidden and not hidden.no_ignore and not hidden.follow,
    vim.inspect(hidden)
  )

  local combo = escalate("hidden+follow")
  check(
    "find_all: `+` combines without pulling in the third",
    type(combo) == "table" and combo.hidden and combo.follow and not combo.no_ignore,
    vim.inspect(combo)
  )

  check("find_all: no token means no override", escalate(nil) == nil)
  check("find_all: an unknown flag yields no override", escalate("bogus") == nil)

  files.run = real_run
end

-- ── pickers.integrations.images — image previews via images.nvim ────────────
-- images.nvim is a soft dependency and is deliberately NOT on the test
-- runtimepath, so the "not installed" half below is the real behaviour, not a
-- simulation of it. The "installed" half runs against a stub injected into
-- package.loaded — the only way to check the branch logic without a terminal
-- that can actually draw, which is also why the drawing itself is images.nvim's
-- own test suite's problem and not this one's.
do
  local images = require("pickers.integrations.images")

  -- ── images.nvim absent: every answer is a clean no ────────────────────────
  check(
    "integrations.images: available() is false without images.nvim",
    images.available() == false
  )
  check(
    "integrations.images: is_image() is false without images.nvim",
    images.is_image("/tmp/a.png") == false
  )
  check(
    "integrations.images: preview() refuses without images.nvim",
    images.preview(0, "/tmp/a.png") == false
  )
  images.clear() -- a no-op, not an error

  local cfg_mod = require("pickers.config")
  check("integrations.images: enabled() defaults to true", images.enabled() == true)
  cfg_mod.apply({ images = { enabled = false } })
  check("integrations.images: images.enabled = false is honoured", images.enabled() == false)
  cfg_mod.apply({ images = { enabled = true } })
  check("integrations.images: the opt-out is reversible", images.enabled() == true)

  -- ── images.nvim present (stubbed): the bridge forwards ────────────────────
  local prev_api = package.loaded["images.integrations.picker"]
  local drawn, cleared = {}, 0
  package.loaded["images.integrations.picker"] = {
    available = function()
      return true
    end,
    is_image = function(path)
      return type(path) == "string" and path:lower():match("%.png$") ~= nil
    end,
    preview = function(winid, file)
      drawn[#drawn + 1] = { winid = winid, file = file }
      return true
    end,
    clear = function()
      cleared = cleared + 1
    end,
  }

  check("integrations.images: available() follows images.nvim", images.available() == true)
  check("integrations.images: is_image() delegates", images.is_image("/x/a.png") == true)
  check("integrations.images: a non-image is still a no", images.is_image("/x/a.md") == false)
  -- This stub has no is_previewable/is_pdf -- an images.nvim that predates the
  -- PDF half. The integration has to keep working for images rather than go
  -- dark, which is the point of checking the surface by shape.
  check(
    "integrations.images: is_previewable() falls back to is_image() on an older images.nvim",
    images.is_previewable("/x/a.png") == true and images.is_previewable("/x/doc.pdf") == false
  )
  check(
    "integrations.images: is_pdf() is false on an older images.nvim",
    images.is_pdf("/x/doc.pdf") == false
  )
  check(
    "integrations.images: preview() forwards window + file",
    images.preview(7, "/x/a.png") == true and drawn[1].winid == 7 and drawn[1].file == "/x/a.png"
  )

  -- ── snacks adapter: image draws, everything else falls through ────────────
  local prev_snacks = package.loaded["snacks.picker.preview"]
  local fell_through = 0
  package.loaded["snacks.picker.preview"] = {
    file = function()
      fell_through = fell_through + 1
    end,
  }

  local preview_fn = require("pickers.integrations.images.adapters.snacks").preview_fn()
  check(
    "images/snacks: a preview function is returned when available",
    type(preview_fn) == "function"
  )

  local function ctx_for(file)
    return {
      win = 42,
      item = { file = file },
      preview = { reset = function() end, set_title = function() end },
    }
  end

  local before = #drawn
  preview_fn(ctx_for("/x/shot.png"))
  check(
    "images/snacks: an image entry is drawn into the preview window",
    #drawn == before + 1 and drawn[#drawn].winid == 42 and fell_through == 0
  )

  local cleared_before = cleared
  preview_fn(ctx_for("/x/notes.md"))
  check(
    "images/snacks: a text entry clears the overlay and falls through to snacks",
    cleared == cleared_before + 1 and fell_through == 1 and #drawn == before + 1
  )

  package.loaded["snacks.picker.preview"] = prev_snacks

  -- ── telescope adapter: same branch, telescope's own previewer behind it ───
  local prev_tele = {
    ["telescope.previewers"] = package.loaded["telescope.previewers"],
    ["telescope.from_entry"] = package.loaded["telescope.from_entry"],
    ["telescope.config"] = package.loaded["telescope.config"],
  }
  local maker_calls = 0
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(o)
      return o
    end,
  }
  package.loaded["telescope.from_entry"] = {
    path = function(entry)
      return entry.path
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      preview = {},
      buffer_previewer_maker = function()
        maker_calls = maker_calls + 1
      end,
    },
  }

  local tele = require("pickers.integrations.images.adapters.telescope")
  local previewer = tele.previewer()
  check("images/telescope: a previewer is built when available", type(previewer) == "table")

  local state = { state = { bufnr = vim.api.nvim_create_buf(false, true), winid = 0 } }
  before, cleared_before = #drawn, cleared
  previewer.define_preview(state, { path = "/x/shot.png" })
  check(
    "images/telescope: an image entry is drawn, telescope's maker untouched",
    #drawn == before + 1 and drawn[#drawn].file == "/x/shot.png" and maker_calls == 0
  )

  previewer.define_preview(state, { path = "/x/notes.md" })
  check(
    "images/telescope: a text entry clears the overlay and hands over to telescope",
    maker_calls == 1 and cleared == cleared_before + 1 and #drawn == before + 1
  )

  -- Previews switched off in telescope's own config: stay out of the way.
  package.loaded["telescope.config"] = { values = { preview = false } }
  check("images/telescope: `preview = false` yields no previewer", tele.previewer() == nil)

  for k, v in pairs(prev_tele) do
    package.loaded[k] = v
  end
  package.loaded["images.integrations.picker"] = prev_api
end

-- ── pickers.integrations.images — PDF entries ───────────────────────────────
-- The same bridge, asked the other half of its question. images.nvim is still
-- not on the runtimepath, so the surface is stubbed again -- this time with the
-- PDF half present, which is what lets the two adapters be checked against an
-- entry that is ACCEPTED BEFORE ITS PICTURE EXISTS. That is the whole
-- difference between a PDF and an image here, and everything below is one of
-- its two consequences: the line that says what the wait is for, and the
-- fall-through that has to survive the wait without landing on somebody else's
-- preview.
do
  local images = require("pickers.integrations.images")
  local prev_api = package.loaded["images.integrations.picker"]

  local drawn, cleared = {}, 0
  ---@type fun(ok: boolean, err: string|nil)|nil the last accepted draw's on_done, held back
  local pending
  ---@type fun()|nil …and its on_ready, so both can be fired out of turn
  local pending_ready
  local function matches(path, pattern)
    return type(path) == "string" and path:lower():match(pattern) ~= nil
  end
  package.loaded["images.integrations.picker"] = {
    available = function()
      return true
    end,
    is_image = function(path)
      return matches(path, "%.png$")
    end,
    is_pdf = function(path)
      return matches(path, "%.pdf$")
    end,
    is_previewable = function(path)
      return matches(path, "%.png$") or matches(path, "%.pdf$")
    end,
    preview = function(winid, file, opts)
      drawn[#drawn + 1] = { winid = winid, file = file }
      pending = opts and opts.on_done or nil
      pending_ready = opts and opts.on_ready or nil
      return true
    end,
    clear = function()
      cleared = cleared + 1
    end,
  }

  check("integrations.images: is_pdf() delegates", images.is_pdf("/x/doc.pdf") == true)
  check("integrations.images: a png is not a PDF", images.is_pdf("/x/a.png") == false)
  check(
    "integrations.images: is_previewable() covers both",
    images.is_previewable("/x/doc.pdf") == true and images.is_previewable("/x/a.png") == true
  )
  check(
    "integrations.images: a text file is not previewable",
    images.is_previewable("/x/a.md") == false
  )

  -- ── on_done: reaches the caller, but only while it is still the preview ───
  local reported = {}
  images.preview(3, "/x/doc.pdf", {
    on_done = function(ok, err)
      reported[#reported + 1] = { ok = ok, err = err }
    end,
  })
  assert(pending)
  pending(false, "pdftoppm exited 1")
  check(
    "integrations.images: on_done reaches the caller",
    #reported == 1 and reported[1].ok == false and reported[1].err == "pdftoppm exited 1"
  )

  reported = {}
  images.preview(3, "/x/doc.pdf", {
    on_done = function(ok)
      reported[#reported + 1] = ok
    end,
  })
  local stale = pending
  images.preview(3, "/x/other.pdf", { on_done = function() end })
  assert(stale)
  stale(false, "too late")
  check("integrations.images: a newer preview silences the older on_done", #reported == 0)

  reported = {}
  images.preview(3, "/x/doc.pdf", {
    on_done = function(ok)
      reported[#reported + 1] = ok
    end,
  })
  stale = pending
  images.clear()
  assert(stale)
  stale(false, "too late")
  check("integrations.images: clear() silences a pending on_done", #reported == 0)

  -- ── on_ready: forwarded, and under the same guard ─────────────────────────
  -- The placeholder removal rides on it, so a stale one firing would empty a
  -- buffer that already belongs to another entry.
  local readied = 0
  images.preview(3, "/x/doc.pdf", {
    on_ready = function()
      readied = readied + 1
    end,
  })
  assert(pending_ready)
  pending_ready()
  check("integrations.images: on_ready reaches the caller", readied == 1)

  readied = 0
  images.preview(3, "/x/doc.pdf", {
    on_ready = function()
      readied = readied + 1
    end,
  })
  local stale_ready = pending_ready
  images.preview(3, "/x/other.pdf", {})
  assert(stale_ready)
  stale_ready()
  check("integrations.images: a newer preview silences the older on_ready", readied == 0)

  -- ── snacks adapter ───────────────────────────────────────────────────────
  local prev_snacks = package.loaded["snacks.picker.preview"]
  local fell_through = 0
  package.loaded["snacks.picker.preview"] = {
    file = function()
      fell_through = fell_through + 1
    end,
  }

  local preview_fn = require("pickers.integrations.images.adapters.snacks").preview_fn()
  local lines_set
  local function ctx_for(file)
    return {
      win = 42,
      item = { file = file },
      preview = {
        reset = function() end,
        set_title = function() end,
        set_lines = function(_, lines)
          lines_set = lines
        end,
      },
    }
  end

  lines_set = nil
  local before = #drawn
  preview_fn(ctx_for("/x/doc.pdf"))
  check(
    "images/snacks: a PDF entry is drawn into the preview window",
    #drawn == before + 1 and drawn[#drawn].file == "/x/doc.pdf" and fell_through == 0
  )
  check(
    "images/snacks: and the window says what the wait is for",
    type(lines_set) == "table" and table.concat(lines_set, " "):match("rendering") ~= nil
  )

  -- …and stops saying it the moment the page exists. Left in place it would
  -- stay on screen BESIDE the picture, which covers only its own box.
  assert(pending_ready)
  pending_ready()
  check(
    "images/snacks: on_ready empties the window again before the draw",
    type(lines_set) == "table" and next(lines_set) == nil
  )

  assert(pending)
  pending(false, "pdftoppm exited 1")
  check("images/snacks: a page that will not rasterize falls through to snacks", fell_through == 1)

  lines_set = nil
  before = #drawn
  preview_fn(ctx_for("/x/shot.png"))
  check(
    "images/snacks: an image entry draws without a placeholder",
    #drawn == before + 1 and lines_set == nil
  )

  package.loaded["snacks.picker.preview"] = prev_snacks

  -- ── telescope adapter ────────────────────────────────────────────────────
  local prev_tele = {
    ["telescope.previewers"] = package.loaded["telescope.previewers"],
    ["telescope.from_entry"] = package.loaded["telescope.from_entry"],
    ["telescope.config"] = package.loaded["telescope.config"],
  }
  local maker_calls = 0
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(o)
      return o
    end,
  }
  package.loaded["telescope.from_entry"] = {
    path = function(entry)
      return entry.path
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      preview = {},
      buffer_previewer_maker = function()
        maker_calls = maker_calls + 1
      end,
    },
  }

  local previewer = require("pickers.integrations.images.adapters.telescope").previewer()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local state = { state = { bufnr = bufnr, winid = 0 } }

  before = #drawn
  previewer.define_preview(state, { path = "/x/doc.pdf" })
  check(
    "images/telescope: a PDF entry is drawn, telescope's maker untouched",
    #drawn == before + 1 and drawn[#drawn].file == "/x/doc.pdf" and maker_calls == 0
  )
  check(
    "images/telescope: and the emptied buffer says what the wait is for",
    table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), " "):match("rendering") ~= nil
  )

  assert(pending_ready)
  pending_ready()
  check(
    "images/telescope: on_ready empties the buffer again before the draw",
    table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "") == ""
  )

  assert(pending)
  pending(false, "pdftoppm exited 1")
  check(
    "images/telescope: a page that will not rasterize hands over to telescope",
    maker_calls == 1
  )

  before = #drawn
  previewer.define_preview(state, { path = "/x/shot.png" })
  check(
    "images/telescope: an image entry leaves the buffer empty",
    #drawn == before + 1 and table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "") == ""
  )

  for k, v in pairs(prev_tele) do
    package.loaded[k] = v
  end
  package.loaded["images.integrations.picker"] = prev_api
end

-- ── live_grep: each engine gets the option key ITS library reads ────────────
-- The bug this pins: the fzf-lua adapter passed `search_dirs` -- telescope's
-- spelling. fzf-lua never read it, and an unknown option is dropped in
-- silence, so every scoped grep through that engine ran over the CWD instead
-- of over `roots`. Nothing errored and results appeared; only their paths gave
-- it away. Three libraries, three names for the same idea (`search_dirs`,
-- `search_paths`, `dirs`), and no way to notice a wrong one at runtime -- so
-- the mapping is asserted here rather than trusted.
--
-- Needs lib.nvim: the engine modules require `lib.nvim.notify` at load.
do
  local ok = pcall(require, "lib.nvim.notify")
  if not ok then
    print("  skip engine live_grep option tests (lib.nvim not on runtimepath)")
  else
    local prev = {
      ["fzf-lua"] = package.loaded["fzf-lua"],
      ["telescope.builtin"] = package.loaded["telescope.builtin"],
      ["snacks.picker"] = package.loaded["snacks.picker"],
    }
    -- A directory and a single file: narrowing to a handful of files is what
    -- all three options support, and what a caller scoping a grep needs.
    local roots = { "/x/docs", "/x/notes/one.md" }
    local got

    package.loaded["fzf-lua"] = {
      live_grep = function(o)
        got = o
      end,
    }
    got = nil
    require("pickers.engines.fzf").live_grep({ roots = roots, prompt = "P" })
    check(
      "fzf live_grep: roots go to search_paths",
      got ~= nil and vim.deep_equal(got.search_paths, roots),
      got and vim.inspect(got.search_paths)
    )
    -- Deliberately probing a field fzf-lua's own opts type never declares --
    -- the assertion IS that it stays absent (the wrong-key bug this whole
    -- block guards against would set it).
    ---@diagnostic disable-next-line: undefined-field
    check("fzf live_grep: no search_dirs, which fzf-lua would ignore", got.search_dirs == nil)
    check(
      "fzf live_grep: --header names the cheatsheet key, visible on open",
      got.fzf_opts and got.fzf_opts["--header"] == "f1 cheatsheet, ctrl-o add to buffers",
      got.fzf_opts and vim.inspect(got.fzf_opts)
    )

    package.loaded["telescope.builtin"] = {
      live_grep = function(o)
        got = o
      end,
    }
    got = nil
    require("pickers.engines.telescope").live_grep({ roots = roots, prompt = "P" })
    check(
      "telescope live_grep: roots go to search_dirs",
      got ~= nil and vim.deep_equal(got.search_dirs, roots),
      got and vim.inspect(got.search_dirs)
    )
    check(
      "telescope live_grep: results_title names the cheatsheet key, visible on open",
      got.results_title == "<C-/> cheatsheet, <S-CR> add to buffers",
      tostring(got.results_title)
    )

    -- keys.enable = false: both hints disappear entirely (not just "").
    require("pickers.config").apply({ keys = { enable = false } })
    package.loaded["pickers.cheatsheet"] = nil
    got = nil
    require("pickers.engines.fzf").live_grep({ roots = roots, prompt = "P" })
    check(
      "fzf live_grep: no --header when keys.enable=false",
      got.fzf_opts["--header"] == nil,
      vim.inspect(got.fzf_opts)
    )
    got = nil
    require("pickers.engines.telescope").live_grep({ roots = roots, prompt = "P" })
    check(
      "telescope live_grep: no results_title when keys.enable=false",
      got.results_title == nil,
      tostring(got.results_title)
    )
    require("pickers.config").apply({ keys = { enable = true } })
    package.loaded["pickers.cheatsheet"] = nil

    package.loaded["snacks.picker"] = {
      grep = function(o)
        got = o
      end,
    }
    got = nil
    require("pickers.engines.snacks").live_grep({ roots = roots, prompt = "P" })
    check(
      "snacks live_grep: roots go to dirs",
      got ~= nil and vim.deep_equal(got.dirs, roots),
      got and vim.inspect(got.dirs)
    )
    check(
      "snacks live_grep: title = prompt + the cheatsheet/<S-CR> legend",
      got.title == "P  (<C-/> cheatsheet, <S-CR> add to buffers)",
      tostring(got.title)
    )

    for k, v in pairs(prev) do
      package.loaded[k] = v
    end
  end
end

-- ── pickers.refine — filter stack, predicate, title, prompt ─────────────────
do
  local refine = require("pickers.refine")

  local fields = {
    path = function(it)
      return it.path
    end,
    content = function(it)
      return it.line
    end,
  }
  local items = {
    { path = "src/app.lua", line = "local x = 1" },
    { path = "src/app_test.lua", line = "assert(x)" },
    { path = "docs/readme.md", line = "install" },
  }

  -- predicate: substring, case-insensitive, AND across clauses
  do
    local pred = refine.predicate(
      { { field = "path", mode = "substr", term = "SRC", negate = false } },
      fields
    )
    check("refine.predicate: substr is case-insensitive", pred(items[1]) and not pred(items[3]))

    local two = refine.predicate({
      { field = "path", mode = "substr", term = "src", negate = false },
      { field = "content", mode = "substr", term = "assert", negate = false },
    }, fields)
    check("refine.predicate: clauses AND", two(items[2]) and not two(items[1]))
  end

  -- negate, incl. nil field value
  do
    local pred = refine.predicate(
      { { field = "path", mode = "substr", term = "test", negate = true } },
      fields
    )
    check("refine.predicate: negate excludes matches", not pred(items[2]) and pred(items[1]))

    local nofield = refine.predicate(
      { { field = "author", mode = "substr", term = "x", negate = false } },
      fields
    )
    check("refine.predicate: unknown field passes", nofield(items[1]))

    local neg_nil = refine.predicate(
      { { field = "author", mode = "substr", term = "x", negate = true } },
      {}
    )
    check("refine.predicate: negated missing field passes", neg_nil(items[1]))
  end

  -- regex mode
  do
    local pred = refine.predicate(
      { { field = "path", mode = "regex", term = "%.md$", negate = false } },
      fields
    )
    check("refine.predicate: regex matches", pred(items[3]) and not pred(items[1]))
  end

  -- apply preserves order, does not mutate
  do
    local filtered = refine.apply(
      items,
      { { field = "path", mode = "substr", term = "src", negate = false } },
      fields
    )
    check(
      "refine.apply: filters and keeps order",
      #filtered == 2 and filtered[1].path == "src/app.lua"
    )
    check("refine.apply: empty stack returns input", refine.apply(items, {}, fields) == items)
  end

  -- summary / title
  do
    local stack = {
      { field = "path", mode = "substr", term = "src", negate = false },
      { field = "content", mode = "regex", term = "test", negate = true },
    }
    check("refine.summary", refine.summary(stack) == "path~src · ¬content=~test")
    check(
      "refine.title: with counts",
      refine.title("Matches", stack, 2, 10) == "Matches — path~src · ¬content=~test (2/10)"
    )
    check("refine.title: empty stack", refine.title("Matches", {}, nil, 10) == "Matches (10)")
  end

  -- stateful handle + prompt flow via a stubbed vim.ui
  do
    local h = refine.new({ fields = fields })
    check("refine handle: starts inactive", not h:is_active())

    local prev = vim.ui
    -- Menu order is sorted field names: content/contains, content/excludes,
    -- path/contains, path/excludes. Pick #3 (path contains) + input "src".
    vim.ui = {
      select = function(choices, _o, cb)
        cb(choices[3])
      end,
      input = function(_o, cb)
        cb("src")
      end,
    }
    local changed = 0
    h:prompt(function()
      changed = changed + 1
    end)
    check(
      "refine handle: prompt added a clause",
      h:is_active() and #h.stack == 1 and h.stack[1].field == "path"
    )
    check("refine handle: on_change fired once", changed == 1)
    check("refine handle: apply uses the stack", #h:apply(items) == 2)

    -- regex term via /.../  (choice #4 = path excludes)
    vim.ui = {
      select = function(choices, _o, cb)
        cb(choices[4])
      end,
      input = function(_o, cb)
        cb("/%.md$/")
      end,
    }
    h:prompt(function() end)
    check(
      "refine handle: /.../ becomes regex",
      h.stack[2].mode == "regex"
        and h.stack[2].term == "%.md$"
        and h.stack[2].negate
        and h.stack[2].field == "path"
    )

    -- cancelled prompt: no clause, no on_change — but on_done still fires
    vim.ui = {
      select = function(_c, _o, cb)
        cb(nil)
      end,
      input = function(_o, cb)
        cb(nil)
      end,
    }
    local n = #h.stack
    local changed_fired, done_fired = false, false
    h:prompt(function()
      changed_fired = true
    end, function()
      done_fired = true
    end)
    check(
      "refine handle: cancelled select does not fire on_change",
      #h.stack == n and not changed_fired
    )
    check("refine handle: on_done fires even on cancel", done_fired)

    -- clear
    vim.ui = {
      select = function(choices, _o, cb)
        for _, c in ipairs(choices) do
          if c.kind == "clear" then return cb(c) end
        end
      end,
    }
    h:prompt(function() end)
    check("refine handle: clear empties the stack", #h.stack == 0)

    vim.ui = prev
  end
end

-- ── pickers.error — typed Result wrapper ─────────────────────────────────────
do
  local perr = require("pickers.error")

  local err = perr.new("UnknownScopeError", "no such scope 'x'")
  check("error.new: kind", err.kind == "UnknownScopeError")
  check("error.new: message", err.message == "no such scope 'x'")
  check(
    "error.tostring: formats kind+message",
    perr.tostring(err) == "[UnknownScopeError] no such scope 'x'"
  )
  check("error.tostring: missing kind falls back", perr.tostring({ message = "m" }) == "[Error] m")
  check("error.tostring: missing message falls back", perr.tostring({ kind = "K" }) == "[K] ")

  local ok_res = perr.safe_call("InternalError", function(a, b)
    return a + b
  end, 2, 3)
  check(
    "error.safe_call: ok result",
    ok_res.ok == true and ok_res.result == 5 and ok_res.err == nil
  )

  local err_res = perr.safe_call("InternalError", function()
    error("boom")
  end)
  check("error.safe_call: failure ok=false", err_res.ok == false and err_res.result == nil)
  check("error.safe_call: failure tags kind", err_res.err and err_res.err.kind == "InternalError")
  check(
    "error.safe_call: failure message includes original",
    err_res.err and err_res.err.message:find("boom", 1, true) ~= nil
  )
end

-- ── pickers.config.DEFAULTS — depth_aliases resolvers ────────────────────────
-- cwd/home are one-liners; root and git are the two with actual walk-up
-- logic (dir_nav_picker and pickers.actions.dir only ever call these through
-- cfg.depth_aliases, so this is the only place they get exercised directly).
do
  local config = require("pickers.config")
  local aliases = config.get().depth_aliases

  check("depth_aliases: cwd resolver returns a string", type(aliases.cwd()) == "string")
  check("depth_aliases: home resolver returns a string", type(aliases.home()) == "string")
  check(
    "depth_aliases: root resolver returns an existing directory",
    vim.fn.isdirectory(aliases.root()) == 1
  )

  -- Both git-resolver branches derive their answer from `vim.uv.cwd()`, and
  -- `getcwd(3)` hands back the path with every symlink already resolved. On
  -- macOS the per-user temp dir sits behind the /var → /private/var symlink,
  -- so `tempname()` says "/var/folders/…" while the resolver — correctly and
  -- consistently — says "/private/var/folders/…". Two spellings of one
  -- directory: the resolver is stable, the comparison was the naive half.
  -- Resolve both sides before comparing; the assertion still tells `repo`
  -- apart from `repo/sub` and from `repo/.git`, which is what it is for.
  ---@param path string
  ---@return string
  local function real(path)
    return vim.fs.normalize(vim.uv.fs_realpath(path) or path)
  end

  local orig_cwd = vim.uv.cwd()
  local base = vim.fn.tempname()
  vim.fn.mkdir(base .. "/repo/.git", "p")
  vim.fn.mkdir(base .. "/repo/sub", "p")
  vim.uv.chdir(base .. "/repo/sub")
  local found = aliases.git()
  check(
    "depth_aliases: git resolver finds the upward .git",
    real(found) == real(base .. "/repo"),
    tostring(found)
  )

  local no_git = vim.fn.tempname()
  vim.fn.mkdir(no_git, "p")
  vim.uv.chdir(no_git)
  local fallback = aliases.git()
  check(
    "depth_aliases: git resolver falls back to cwd without a repo",
    real(fallback) == real(no_git),
    tostring(fallback)
  )

  vim.uv.chdir(orig_cwd)
  vim.fn.delete(base, "rf")
  vim.fn.delete(no_git, "rf")
end

-- ── pickers.actions.grep — per-source find override merges over cfg.find ────
-- Same merge contract as pickers.actions.files (see that suite), mirrored
-- here since grep has its own M.run rather than sharing files' code path.
do
  local config = require("pickers.config")
  local grep = require("pickers.actions.grep")

  config.apply({ find = { hidden = true, follow = true, no_ignore = false } })

  local captured
  local fake_engine = {
    live_grep = function(opts)
      captured = opts
    end,
  }

  grep.run({ roots = { "/tmp" }, prompt = "cwd> " }, fake_engine)
  check(
    "actions.grep: no override -> global find",
    vim.deep_equal(captured.find, config.get().find)
  )
  check("actions.grep: roots forwarded", captured.roots[1] == "/tmp")
  check("actions.grep: prompt forwarded", captured.prompt == "cwd> ")
  check(
    "actions.grep: additional_args defaults empty",
    vim.deep_equal(captured.additional_args, {})
  )

  grep.run({
    roots = { "/tmp" },
    prompt = "notes> ",
    find = { hidden = false },
    additional_args = { "-tlua" },
  }, fake_engine, { "--fixed-strings" })
  check("actions.grep: source find override applied", captured.find.hidden == false)
  check(
    "actions.grep: source additional_args + extra_args merged",
    has(captured.additional_args, "-tlua") and has(captured.additional_args, "--fixed-strings")
  )
  check("actions.grep: global cfg.find untouched by override", config.get().find.hidden == true)

  -- Fix: `source.query` (set by dispatch_action from tabs' query carry-over,
  -- same as files/smart) reaches the engine, seeding the prompt instead of
  -- being silently dropped.
  grep.run({ roots = { "/tmp" }, prompt = "cwd> ", query = "TODO" }, fake_engine)
  check("actions.grep: query forwarded to the engine", captured.query == "TODO")

  config.apply({ find = { hidden = true, no_ignore = false, follow = true } })
end

-- ── pickers.actions.smart — find override merge + missing-adapter guard ─────
do
  local config = require("pickers.config")
  local smart_action = require("pickers.actions.smart")

  config.apply({ find = { hidden = true, follow = true, no_ignore = false } })

  local captured
  local fake_engine = {
    smart = function(opts)
      captured = opts
    end,
  }
  smart_action.run(
    { roots = { "/tmp" }, prompt = "cwd> ", additional_args = { "-tlua" } },
    fake_engine
  )
  check(
    "actions.smart: no override -> global find",
    vim.deep_equal(captured.find, config.get().find)
  )
  check("actions.smart: roots forwarded", captured.roots[1] == "/tmp")
  check("actions.smart: additional_args passthrough", has(captured.additional_args, "-tlua"))

  -- Regression: source.query must reach the engine (pickers.tabs carries the typed
  -- query into the next target through it -- a "smart" tab target silently dropped
  -- it before query was added to the opts this call builds).
  smart_action.run({ roots = { "/tmp" }, prompt = "n> ", query = "needle" }, fake_engine)
  check("actions.smart: query forwarded to the engine", captured.query == "needle")

  smart_action.run({ roots = { "/tmp" }, prompt = "n> ", find = { hidden = false } }, fake_engine)
  check("actions.smart: source find override applied", captured.find.hidden == false)
  check("actions.smart: global cfg.find untouched", config.get().find.hidden == true)

  -- Engine with no smart() adapter: notify.error and bail out, never throws.
  local ok = pcall(smart_action.run, { roots = { "/tmp" }, prompt = "n> " }, {})
  check("actions.smart: missing adapter does not throw", ok)

  config.apply({ find = { hidden = true, no_ignore = false, follow = true } })
end

-- ── pickers.actions.dir — nav-arg resolution + dispatch ──────────────────────
-- resolve() itself is local; exercised here only through M.run's observable
-- effect (which engine call it produces, or that it produces none).
do
  local config = require("pickers.config")
  local dir_action = require("pickers.actions.dir")
  local last = require("pickers.last")

  local names = dir_action.alias_names()
  check(
    "actions.dir.alias_names: includes builtins",
    has(names, "cwd") and has(names, "home") and has(names, "root") and has(names, "git")
  )
  check("actions.dir.alias_names: sorted", names[1] <= names[#names])

  local calls
  local fake_engine = {
    pick_files = function(opts)
      calls = opts
    end,
  }
  local expect_cwd = vim.fs.normalize(vim.uv.cwd() or vim.fn.getcwd())

  -- Numeric depth "0" -> cwd itself, action given directly.
  calls = nil
  dir_action.run("0", "files", fake_engine)
  check("actions.dir: numeric 0 resolves to cwd", calls ~= nil and calls.roots[1] == expect_cwd)
  check("actions.dir: dispatch recorded in pickers.last", last.get().action == "files")

  -- "path=..." explicit path, quoted, keyword case-insensitive.
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp, "p")
  calls = nil
  dir_action.run('PATH="' .. tmp .. '"', "files", fake_engine)
  check(
    "actions.dir: path= (quoted, uppercase keyword) resolves",
    calls ~= nil and calls.roots[1] == vim.fs.normalize(tmp)
  )

  -- Named alias, case-insensitive.
  calls = nil
  dir_action.run("CWD", "files", fake_engine)
  check(
    "actions.dir: alias lookup is case-insensitive",
    calls ~= nil and calls.roots[1] == expect_cwd
  )

  -- Not an alias, not numeric, and not a real directory as a raw path: the
  -- after_path isdirectory guard bails before ever reaching the engine.
  calls = nil
  dir_action.run("this-is-not-a-real-directory-xyz", "files", fake_engine)
  check("actions.dir: unresolvable path does not dispatch", calls == nil)

  -- A depth_aliases resolver that errors: caught, notified, nil path -> no dispatch.
  config.apply({ depth_aliases = {
    boom = function()
      error("nope")
    end,
  } })
  calls = nil
  local ok = pcall(dir_action.run, "boom", "files", fake_engine)
  check("actions.dir: failing alias resolver does not throw", ok)
  check("actions.dir: failing alias resolver does not dispatch", calls == nil)

  -- nil nav_arg + nil action: interactive dir-nav picker, then action picker.
  package.loaded["pickers.ui.dir_nav_picker"] = {
    open = function(_cfg, cb)
      cb("0")
    end,
  }
  package.loaded["pickers.ui.action_picker"] = {
    open = function(cb)
      cb("files")
    end,
  }
  calls = nil
  dir_action.run(nil, nil, fake_engine)
  check(
    "actions.dir: interactive nav+action reaches dispatch",
    calls ~= nil and calls.roots[1] == expect_cwd
  )
  package.loaded["pickers.ui.dir_nav_picker"] = nil
  package.loaded["pickers.ui.action_picker"] = nil

  vim.fn.delete(tmp, "rf")
end

-- ── pickers.engines.when_loaded — run-now / schedule / lazy-load branches ───
do
  local when_loaded = require("pickers.engines.when_loaded")

  local prev_telescope = package.loaded["telescope"]
  local prev_lazy = package.loaded["lazy.core.config"]

  -- Already loaded: fn() runs synchronously, no autocmd involved.
  package.loaded["telescope"] = { some = "table" }
  local ran = false
  when_loaded.run("telescope", function()
    ran = true
  end)
  check("when_loaded: already-loaded module runs fn immediately", ran)

  -- Not loaded, no lazy.nvim: a one-shot hook on `require`. Registering must
  -- NOT load the engine (the old fallback was a vim.schedule that did), and fn
  -- only runs, scheduled, after the engine's first require returned.
  package.loaded["telescope"] = nil
  package.loaded["lazy.core.config"] = nil
  local engine_loads = 0
  package.preload["telescope"] = function()
    engine_loads = engine_loads + 1
    return { fake = true }
  end
  local searchers_before = #(rawget(package, "searchers") or package.loaders)
  local scheduled, scheduled2 = 0, 0
  when_loaded.run("telescope", function()
    scheduled = scheduled + 1
  end)
  when_loaded.run("telescope", function()
    scheduled2 = scheduled2 + 1
  end)
  check("when_loaded: registering does not load the engine", engine_loads == 0)
  vim.wait(50, function()
    return scheduled > 0
  end)
  check("when_loaded: without a require, fn never runs", scheduled == 0 and engine_loads == 0)
  local mod = require("telescope")
  check("when_loaded: require still hands back the engine's own module", mod.fake == true)
  check("when_loaded: the engine is loaded exactly once", engine_loads == 1)
  check("when_loaded: fn is not run synchronously inside require", scheduled == 0)
  vim.wait(200, function()
    return scheduled > 0 and scheduled2 > 0
  end)
  check("when_loaded: fn runs after the first require", scheduled == 1)
  check("when_loaded: two waiters on one module both fire", scheduled2 == 1)
  check(
    "when_loaded: the require hooks remove themselves",
    #(rawget(package, "searchers") or package.loaders) == searchers_before
  )
  require("telescope")
  vim.wait(50)
  check("when_loaded: a second require does not re-run fn", scheduled == 1)
  package.preload["telescope"] = nil
  package.loaded["telescope"] = nil

  -- Not loaded, lazy.nvim present: waits for a matching `User LazyLoad`,
  -- ignores a non-matching one, and fires exactly once.
  package.loaded["lazy.core.config"] = { fake = true }
  local fired = 0
  when_loaded.run("telescope", function()
    fired = fired + 1
  end)
  check("when_loaded: lazy.nvim path does not run fn synchronously", fired == 0)

  vim.api.nvim_exec_autocmds("User", { pattern = "LazyLoad", data = "some-other-plugin.nvim" })
  check("when_loaded: non-matching LazyLoad event is ignored", fired == 0)

  vim.api.nvim_exec_autocmds("User", { pattern = "LazyLoad", data = "telescope.nvim" })
  check("when_loaded: matching LazyLoad event runs fn", fired == 1)

  vim.api.nvim_exec_autocmds("User", { pattern = "LazyLoad", data = "telescope.nvim" })
  check("when_loaded: one-shot -- a second matching event does not re-run fn", fired == 1)

  package.loaded["telescope"] = prev_telescope
  package.loaded["lazy.core.config"] = prev_lazy
end

-- ── pickers.keys.adapters.telescope — M.patch() merges, never replaces ─────
-- (LUA-90) telescope's own setup() does NOT deep-merge defaults.mappings (it
-- is a plain first_non_null() pick, unlike layout_config/history/
-- cache_picker/preview -- see telescope.config's get()), so a naive second
-- setup() call from pickers.nvim would silently discard the user's entire
-- defaults.mappings block. Mocked end to end (no real telescope.nvim
-- required, same technique as the when_loaded suite above) so this pins the
-- contract on every CI platform, not just a dev box with telescope on the
-- runtimepath.
do
  local prev_telescope = package.loaded["telescope"]
  local prev_config = package.loaded["telescope.config"]
  local prev_actions = package.loaded["telescope.actions"]
  local prev_layout = package.loaded["telescope.actions.layout"]

  local user_fn = function() end
  local any_fn = function() end
  local captured

  -- Simulates telescope.config.values.mappings already reflecting the
  -- user's own prior `telescope.setup()` call (telescope merges scalar/
  -- table-of-tables config into `config.values` internally on every call).
  package.loaded["telescope.config"] = {
    values = { mappings = { i = { ["<C-x>"] = user_fn }, n = { ["<C-y>"] = user_fn } } },
  }
  package.loaded["telescope"] = {
    setup = function(opts)
      captured = opts
    end,
  }
  -- Any action/layout lookup resolves to a distinct stub function, so
  -- pickers' own bind() calls in M.mappings() succeed regardless of which
  -- action names it asks for.
  package.loaded["telescope.actions"] = setmetatable({}, {
    __index = function()
      return any_fn
    end,
  })
  package.loaded["telescope.actions.layout"] = setmetatable({}, {
    __index = function()
      return any_fn
    end,
  })

  local resolved = require("pickers.keys").resolve(require("pickers.config").get())
  require("pickers.keys.adapters.telescope").patch(resolved)

  check("keys.telescope.patch: called telescope.setup()", captured ~= nil)
  check(
    "keys.telescope.patch: user's own insert-mode mapping survives (LUA-90)",
    captured and captured.defaults.mappings.i["<C-x>"] == user_fn
  )
  check(
    "keys.telescope.patch: user's own normal-mode mapping survives (LUA-90)",
    captured and captured.defaults.mappings.n["<C-y>"] == user_fn
  )
  check(
    "keys.telescope.patch: pickers' own preview_scroll_down still bound",
    captured and captured.defaults.mappings.i["<PageDown>"] == any_fn
  )
  check(
    "keys.telescope.patch: pickers' own history_back still bound",
    captured and captured.defaults.mappings.i["<C-p>"] == any_fn
  )

  package.loaded["telescope"] = prev_telescope
  package.loaded["telescope.config"] = prev_config
  package.loaded["telescope.actions"] = prev_actions
  package.loaded["telescope.actions.layout"] = prev_layout
end

-- ── entry_actions.extract — telescope/snacks path-from-item fallback chains ─
-- Mirrors the existing entry_actions.extract.fzf suite for the other two
-- engines' extractors.
do
  local extract_ts = require("pickers.entry_actions.extract.telescope")

  check("extract.telescope: nil entry -> nil", extract_ts(nil) == nil)
  check(
    "extract.telescope: prefers entry.path",
    extract_ts({ path = "/a", filename = "/b" }) == "/a"
  )
  check("extract.telescope: falls back to filename", extract_ts({ filename = "/b" }) == "/b")
  check("extract.telescope: falls back to string value", extract_ts({ value = "/c" }) == "/c")
  check("extract.telescope: non-string value ignored", extract_ts({ value = { 1 } }) == nil)
  check("extract.telescope: empty-string path -> nil", extract_ts({ path = "" }) == nil)

  local extract_snacks = require("pickers.entry_actions.extract.snacks")

  check("extract.snacks: nil item -> nil", extract_snacks(nil) == nil)
  check("extract.snacks: item.path", extract_snacks({ path = "/a" }) == "/a")
  check("extract.snacks: item.filename", extract_snacks({ filename = "/b" }) == "/b")
  check("extract.snacks: nested item.item.path", extract_snacks({ item = { path = "/c" } }) == "/c")
  check(
    "extract.snacks: nested item.item.filename",
    extract_snacks({ item = { filename = "/d" } }) == "/d"
  )
  check("extract.snacks: text fallback", extract_snacks({ text = "/e" }) == "/e")
  check("extract.snacks: no matching field -> nil", extract_snacks({ other = 1 }) == nil)
  -- item.file set but snacks.picker.util is not on this runtimepath: the
  -- Snacks.picker.util.path branch's pcall fails, falls through to the same
  -- manual chain, which also reads item.file.
  check(
    "extract.snacks: item.file (util unavailable) still resolves",
    extract_snacks({ file = "/f" }) == "/f"
  )
  -- Regression: the nested item.item.* chain used to check .path before
  -- .file, the opposite order of the top-level chain two lines above --
  -- wrong, since .file is the one field Pickers.Item documents as
  -- guaranteed-absolute (pickers.engines.@types) while .path is informal and
  -- may be relative (pickers.git_status_filtered sets both: a repo-root-relative
  -- .path alongside an absolute .file on every file row). Snacks.picker.
  -- select() wraps a raw Pickers.Item as { item = <raw>, text = ... }, so
  -- this nested shape is exactly what a real file row looks like once
  -- entry_actions sees it.
  check(
    "extract.snacks: nested item.item prefers .file over a relative .path",
    extract_snacks({ item = { path = "src/foo.lua", file = "/repo/src/foo.lua" } })
      == "/repo/src/foo.lua"
  )
  -- pick_dir (pickers.engines.snacks) now calls Snacks.picker.select() over
  -- { text, file } tables, not bare directory strings -- so a pick_dir row
  -- reaches extract.snacks as a nested item.item.file, same shape as any
  -- other file row, and resolves through the existing table-shaped chain
  -- above with no dedicated case needed.
  check(
    "extract.snacks: pick_dir-shaped item (item.item is a { text, file } table)",
    extract_snacks({
      text = "3 /some/dir",
      item = { text = "/some/dir", file = "/some/dir" },
      idx = 3,
    }) == "/some/dir"
  )
  -- Regression pin: a bare-string item.item (e.g. pickers.sources.collection's
  -- subdir-label lists, reached via pick_item() for the built-in "repos"
  -- scope) must NOT be treated as a path -- it is a plain display label
  -- ("pickers.nvim"), not a filesystem path, and Snacks.picker.select() wraps
  -- it in the exact same { item = <string>, text = idx.." "..text } shape a
  -- real pick_dir row used to have. A version of this module briefly treated
  -- any bare-string item.item as a path to fix pick_dir, which silently
  -- turned a collection label into a plausible-but-wrong absolute path
  -- (resolved against the current cwd, not repos_dir) instead of the
  -- obviously-garbled index-prefixed .text fallback below -- worse, not
  -- better. Falls through to .text here, same as before that ever existed.
  check(
    "extract.snacks: bare-string item.item (a display label, not a path) is NOT treated as a path",
    extract_snacks({ text = "3 pickers.nvim", item = "pickers.nvim", idx = 3 }) == "3 pickers.nvim"
  )
end

-- ── entry_actions.open_background — empty-path guard, error path, show flag ─
do
  local config = require("pickers.config")

  local prev_core = package.loaded["lib.nvim.buffer.open_background"]
  local behavior
  package.loaded["lib.nvim.buffer.open_background"] = function(path)
    return behavior(path)
  end
  package.loaded["pickers.entry_actions.open_background"] = nil
  local open_bg = require("pickers.entry_actions.open_background")

  check("open_background: empty path -> false, no core call", open_bg.run("") == false)
  check("open_background: nil path -> false", open_bg.run(nil) == false)

  behavior = function()
    return false, "boom"
  end
  check("open_background: core failure -> false", open_bg.run("/some/file") == false)

  behavior = function()
    return true, 42
  end
  check("open_background: core success -> true", open_bg.run("/some/file") == true)

  -- keys.open_background_show default false: opts.win is never touched.
  local win = vim.api.nvim_get_current_win()
  local buf_before = vim.api.nvim_win_get_buf(win)
  open_bg.run("/some/file", { win = win })
  check(
    "open_background: show disabled by default -> window untouched",
    vim.api.nvim_win_get_buf(win) == buf_before
  )

  -- keys.open_background_show = true: the given window is pointed at the
  -- buffer, without moving focus there.
  local real_buf = vim.api.nvim_create_buf(false, true)
  behavior = function()
    return true, real_buf
  end
  config.apply({ keys = { open_background_show = true } })
  local cur_win_before = vim.api.nvim_get_current_win()
  open_bg.run("/some/file", { win = win })
  check(
    "open_background: show enabled -> window buffer switched",
    vim.api.nvim_win_get_buf(win) == real_buf
  )
  check("open_background: focus stays put", vim.api.nvim_get_current_win() == cur_win_before)

  vim.api.nvim_win_set_buf(win, buf_before)
  vim.api.nvim_buf_delete(real_buf, { force = true })
  config.apply({ keys = { open_background_show = false } })
  package.loaded["lib.nvim.buffer.open_background"] = prev_core
  package.loaded["pickers.entry_actions.open_background"] = nil
end

-- ── pickers.sources.folder — engine.pick_dir() wiring + validation ──────────
do
  local folder = require("pickers.sources.folder")

  local got
  local ok = pcall(folder.get, {}, function(source)
    got = { called = true, source = source }
  end, {})
  check("sources.folder: missing pick_dir does not throw", ok)
  check("sources.folder: missing pick_dir calls back with nil", got and got.source == nil)

  got = nil
  folder.get({}, function(source)
    got = { called = true, source = source }
  end, {
    pick_dir = function(opts)
      opts.on_select(nil)
    end,
  })
  check("sources.folder: cancelled pick_dir -> callback(nil)", got and got.source == nil)

  got = nil
  folder.get({}, function(source)
    got = { called = true, source = source }
  end, {
    pick_dir = function(opts)
      opts.on_select("")
    end,
  })
  check("sources.folder: empty-string selection -> callback(nil)", got and got.source == nil)

  got = nil
  folder.get({}, function(source)
    got = { called = true, source = source }
  end, {
    pick_dir = function(opts)
      opts.on_select("/definitely/not/a/real/directory/xyz")
    end,
  })
  check("sources.folder: nonexistent dir -> callback(nil)", got and got.source == nil)

  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/myproject", "p")
  got = nil
  folder.get({}, function(source)
    got = { called = true, source = source }
  end, {
    pick_dir = function(opts)
      opts.on_select(tmp .. "/myproject")
    end,
  })
  check(
    "sources.folder: valid dir -> roots set",
    got and got.source and got.source.roots[1] == vim.fs.normalize(tmp .. "/myproject")
  )
  check(
    "sources.folder: prompt uses basename",
    got and got.source and got.source.prompt == "myproject> "
  )

  vim.fn.delete(tmp, "rf")
end

-- ── pickers.sources.drives — cross-platform drives/mount-points source ──────
-- Round 1 skipped this file: "shells real Get-PSDrive/df via vim.system, no
-- stable mock surface without replacing the whole process layer". That no
-- longer holds -- `vim.system` is a plain global, not a `require()`-time
-- upvalue, so it can be monkey-patched directly around the call (the same
-- technique open.nvim's keywords_spec already uses for its own subprocess
-- calls), with no real PowerShell/df ever spawned.
do
  package.loaded["pickers.sources.drives"] = nil
  local drives = require("pickers.sources.drives")
  -- The cache now lives in lib.nvim.cache.memory's shared, cross-reload
  -- namespace store (PERF-42), not a plain module-local -- clear it so this
  -- block starts from a real cache miss regardless of what an earlier test
  -- run left behind.
  drives.clear()

  local is_win = drives.is_windows()
  check(
    "drives.is_windows: matches vim.fn.has",
    is_win == (vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1)
  )

  -- Branch on the REAL command the module builds (not on an assumed host),
  -- so this suite is correct whether it runs on the Windows dev box or the
  -- Ubuntu CI runner. The Windows stdout reuses the actual cwd's own drive
  -- letter and the POSIX one reuses "/" -- both are guaranteed to exist as
  -- real directories, since `isdirectory()` still runs for real against them.
  local win_drive = (vim.uv.cwd() or vim.fn.getcwd()):match("^(%a:)") or "C:"

  -- A third platform: on WSL the module reads `/mnt/<letter>` and starts no process at all. This
  -- block is about the two that shell out, so off Windows it pins "not WSL" (the suite ran red on a
  -- WSL host for years: four checks below expected `df` there). WSL has its own block after this one.
  local WSL_MODULE = "lib.nvim.cross.platform.is_wsl"
  local orig_is_wsl = package.loaded[WSL_MODULE]
  if not is_win then package.loaded[WSL_MODULE] = function()
    return false
  end end

  local orig_system = vim.system
  local seen_cmd
  local next_stdout = ""
  vim.system = function(cmd, _opts, cb)
    seen_cmd = cmd
    vim.schedule(function()
      cb({ stdout = next_stdout })
    end)
  end

  -- Deliberately messy: trailing whitespace and a duplicate entry, so the
  -- trim + dedup steps in windows_roots/posix_roots are actually exercised,
  -- not just given already-clean input.
  if is_win then
    next_stdout = win_drive .. "\\  \r\n" .. win_drive .. "\\\r\n"
  else
    next_stdout = "Type Mounted on\next4 /   \next4 /\n"
  end

  local got
  drives.roots(function(r)
    got = r
  end)
  vim.wait(2000, function()
    return got ~= nil
  end)

  check("drives.roots: shells out to the platform's own tool", seen_cmd ~= nil)
  check(
    "drives.roots: picks powershell on Windows, df elsewhere",
    seen_cmd ~= nil
      and (
        (is_win and program(seen_cmd) == "powershell") or (not is_win and program(seen_cmd) == "df")
      )
  )
  check("drives.roots: parses at least one root", got ~= nil and #got >= 1, vim.inspect(got))
  check(
    "drives.roots: a duplicate line collapses to one entry",
    got ~= nil and #got == 1,
    "#=" .. tostring(got and #got)
  )

  -- TTL cache (PERF-42): a second call within the TTL is served from the
  -- cache, not shelled out again.
  seen_cmd = nil
  local got2
  drives.roots(function(r)
    got2 = r
  end)
  check("drives.roots: second call is served synchronously (cached)", got2 ~= nil)
  check("drives.roots: a cache hit does not shell out again", seen_cmd == nil)
  check("drives.roots: cached result is the same table", got2 == got)

  -- M.clear() forces the next call to re-probe rather than wait out the TTL.
  drives.clear()
  next_stdout = is_win and (win_drive .. "\\\r\n") or "Type Mounted on\next4 /\n"
  seen_cmd = nil
  local got3
  drives.roots(function(r)
    got3 = r
  end)
  vim.wait(2000, function()
    return got3 ~= nil
  end)
  check("drives.clear: forces the next call to shell out again", seen_cmd ~= nil)

  -- A real process ended by a signal is `code = 0` with a part of the output: the mounts it got to
  -- are not all of them, and would stay cached as such.
  if not is_win then
    local stubbed = vim.system
    vim.system = function(_cmd, opts, cb)
      return orig_system(
        { "sh", "-c", "echo Type Mounted on; echo 'ext4 " .. vim.fn.getcwd() .. "'; kill -9 $$" },
        opts,
        cb
      )
    end
    drives.clear()
    local half
    drives.roots(function(r)
      half = r
    end)
    vim.wait(5000, function()
      return half ~= nil
    end)
    check(
      "drives.roots: a killed df gives the fixed list, not half of its own",
      half ~= nil and has(half, "/") and not has(half, vim.fn.getcwd()),
      vim.inspect(half)
    )
    vim.system = stubbed
    drives.clear()
    drives.roots(function() end)
    vim.wait(2000, function()
      return seen_cmd ~= nil
    end)
    vim.wait(50)
  end

  -- M.get(): the cached roots become a Pickers.Source with the expected
  -- prompt and noise-exclusion globs.
  local source
  drives.get({}, function(s)
    source = s
  end)
  check("drives.get: wraps the cached roots", source ~= nil and #source.roots == #got)
  check("drives.get: sets the All Drives prompt", source ~= nil and source.prompt == "All Drives> ")
  check(
    "drives.get: excludes .git via additional_args",
    source ~= nil and has(source.additional_args, "!.git/")
  )

  drives.clear()

  -- WSL: the mount points are the `/mnt/<letter>` folders that exist, read without a process. Run on
  -- every host: the platform and the two folders are pinned here.
  if not is_win then
    package.loaded[WSL_MODULE] = function()
      return true
    end
    local orig_isdirectory = vim.fn.isdirectory
    local asked = {}
    vim.fn.isdirectory = function(path)
      asked[#asked + 1] = path
      return (path == "/mnt/c" or path == "/mnt/e") and 1 or 0
    end
    seen_cmd = nil
    local wsl_ok, wsl_got = pcall(function()
      local answer
      drives.roots(function(r)
        answer = r
      end)
      return answer
    end)
    vim.fn.isdirectory = orig_isdirectory
    check(
      "drives.roots (WSL): answers at once, no process",
      wsl_ok and wsl_got ~= nil,
      tostring(wsl_got)
    )
    check("drives.roots (WSL): does not shell out", seen_cmd == nil, vim.inspect(seen_cmd))
    check(
      "drives.roots (WSL): the /mnt/<letter> folders that exist, in order",
      wsl_ok and vim.deep_equal(wsl_got, { "/mnt/c", "/mnt/e" }),
      vim.inspect(wsl_got)
    )
    check("drives.roots (WSL): every letter is asked for", #asked == 26, "#=" .. #asked)
    drives.clear()
  end

  package.loaded[WSL_MODULE] = orig_is_wsl
  vim.system = orig_system
  package.loaded["pickers.sources.drives"] = nil
end

-- ── pickers.ui.action_picker — ui.kit.select, vim.ui.select fallback ────────
-- Mirrors the ui.dir_nav_picker / entry_actions.create_file kit.input suites'
-- package.loaded["ui.kit"] stubbing convention.
do
  local captured
  package.loaded["ui.kit"] = {
    select = function(opts)
      captured = opts
      opts.on_select("grep")
    end,
  }
  package.loaded["pickers.ui.action_picker"] = nil
  local action_picker = require("pickers.ui.action_picker")

  local chosen
  action_picker.open(function(a)
    chosen = a
  end)
  check("action_picker: routes through ui.kit.select", captured ~= nil)
  check(
    "action_picker: offers files/grep/smart",
    has(captured.items, "files") and has(captured.items, "grep") and has(captured.items, "smart")
  )
  check("action_picker: forwards the chosen action", chosen == "grep")

  package.loaded["ui.kit"] = nil
  package.loaded["pickers.ui.action_picker"] = nil
  action_picker = require("pickers.ui.action_picker")

  local prev_select = vim.ui.select
  local select_items
  vim.ui.select = function(items, _opts, cb)
    select_items = items
    cb("smart")
  end
  chosen = nil
  action_picker.open(function(a)
    chosen = a
  end)
  check("action_picker: falls back to vim.ui.select without ui.kit", select_items ~= nil)
  check("action_picker: fallback forwards the chosen action", chosen == "smart")

  vim.ui.select = prev_select
  package.loaded["pickers.ui.action_picker"] = nil
end

-- ── pickers.smart — defaults()/config() merge, query() orchestration ────────
-- search.collect/score.rank/frecency.lookup are each already covered on
-- their own; this is the glue that decides whether frecency runs at all and
-- forwards the right shape to score.rank.
do
  local config = require("pickers.config")
  local smart = require("pickers.smart")

  local d = smart.defaults()
  check("smart.defaults: matches DEFAULTS.smart", d.limit == 2000 and d.timeout == 3000)
  check(
    "smart.defaults: is a copy, not the live DEFAULTS table",
    d ~= require("pickers.config.DEFAULTS").smart
  )

  config.apply({ smart = { limit = 500 } })
  local c = smart.config()
  check("smart.config: merges user config over defaults", c.limit == 500)
  check("smart.config: untouched sibling stays default", c.timeout == 3000)
  config.apply({ smart = { limit = 2000 } })

  local prev_search = package.loaded["pickers.smart.search"]
  local prev_score = package.loaded["pickers.smart.score"]
  local prev_frecency = package.loaded["pickers.smart.frecency"]

  local collect_args, rank_args, lookup_args
  local reported
  package.loaded["pickers.smart.search"] = {
    collect = function(opts)
      collect_args = opts
      return { { abspath = "/a" } }, { { abspath = "/b" } }, { "a problem" }
    end,
    report = function(problems)
      reported = problems
    end,
  }
  package.loaded["pickers.smart.score"] = {
    rank = function(...)
      rank_args = { ... }
      return { "ranked" }
    end,
  }
  package.loaded["pickers.smart.frecency"] = {
    lookup = function(_cfg, paths)
      lookup_args = paths
      return { ["/a"] = 1 }
    end,
  }

  config.apply({ smart = { frecency = { enabled = false } } })
  local result = smart.query("needle", { roots = { "/r" }, find = {} })
  check(
    "smart.query: shows the problems of a broken run (the adapters only read items)",
    reported and reported[1] == "a problem"
  )
  check("smart.query: forwards query to search.collect", collect_args.query == "needle")
  check("smart.query: forwards roots to search.collect", collect_args.roots[1] == "/r")
  check("smart.query: frecency disabled -> no lookup call", lookup_args == nil)
  check("smart.query: rank's frecency arg is nil when disabled", rank_args[6] == nil)
  check("smart.query: returns score.rank's result", vim.deep_equal(result, { "ranked" }))

  config.apply({ smart = { frecency = { enabled = true, weight = 1.0 } } })
  lookup_args = nil
  smart.query("needle2", { roots = { "/r" }, find = {} })
  check(
    "smart.query: frecency enabled -> lookup called with collected abspaths",
    lookup_args ~= nil and has(lookup_args, "/a") and has(lookup_args, "/b")
  )
  check("smart.query: rank receives the frecency table", rank_args[6] and rank_args[6]["/a"] == 1)

  config.apply({ smart = { frecency = { enabled = false, weight = 1.0 } } })
  package.loaded["pickers.smart.search"] = prev_search
  package.loaded["pickers.smart.score"] = prev_score
  package.loaded["pickers.smart.frecency"] = prev_frecency
end

-- ── pickers.bindings.collections — compat commands + optional keymaps ───────
do
  local collections = require("pickers.bindings.collections")

  local prev_command = package.loaded["pickers.command"]
  local captured
  package.loaded["pickers.command"] = {
    handle = function(opts)
      captured = opts
    end,
  }

  collections.register({
    name = "zzqux",
    dir = "/tmp/zzqux",
    keys = {
      files = "<leader>ZZqf",
      grep = "<leader>ZZqg",
      smart = "<leader>ZZqs",
      filegrep = "<leader>ZZqp",
    },
  })

  check("bindings.collections: :ZzquxFileGrep registered", vim.fn.exists(":ZzquxFileGrep") == 2)
  captured = nil
  vim.cmd("ZzquxFileGrep a grep=bb")
  check(
    "bindings.collections: :ZzquxFileGrep -> handle('zzqux','filegrep') with query",
    captured
      and vim.deep_equal(captured.fargs, { "zzqux", "filegrep" })
      and captured.query == "a grep=bb"
  )
  local kp = vim.fn.maparg("<leader>ZZqp", "n", false, true)
  check("bindings.collections: filegrep keymap registered", not vim.tbl_isempty(kp))

  check("bindings.collections: :ZzquxFiles registered", vim.fn.exists(":ZzquxFiles") == 2)
  check("bindings.collections: :ZzquxGrep registered", vim.fn.exists(":ZzquxGrep") == 2)
  check("bindings.collections: :ZzquxSmart registered", vim.fn.exists(":ZzquxSmart") == 2)

  -- the three ignore their argument: <Tab> has nothing to offer, and says so instead of typing a tab
  for _, action in ipairs({ "Files", "Grep", "Smart" }) do
    local cmd = "Zzqux" .. action
    local def = vim.api.nvim_get_commands({})[cmd]
    check("bindings.collections: :" .. cmd .. " has a completion", def and def.complete ~= nil)
    check(
      "bindings.collections: :" .. cmd .. " offers nothing it would ignore",
      #vim.fn.getcompletion(cmd .. " ", "cmdline") == 0
    )
    local typed
    vim.keymap.set("c", "<F9>", function()
      typed = vim.fn.getcmdline()
      return "<C-c>"
    end, { expr = true })
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes(":" .. cmd .. " <Tab><F9>", true, false, true),
      "mtx",
      false
    )
    vim.keymap.del("c", "<F9>")
    check("bindings.collections: <Tab> after :" .. cmd .. " types no tab", typed == cmd .. " ")
  end

  captured = nil
  vim.cmd("ZzquxFiles")
  check(
    "bindings.collections: :ZzquxFiles routes to command.handle('zzqux','files')",
    captured and vim.deep_equal(captured.fargs, { "zzqux", "files" })
  )

  captured = nil
  vim.cmd("ZzquxGrep")
  check(
    "bindings.collections: :ZzquxGrep routes to command.handle('zzqux','grep')",
    captured and vim.deep_equal(captured.fargs, { "zzqux", "grep" })
  )

  local kf = vim.fn.maparg("<leader>ZZqf", "n", false, true)
  check("bindings.collections: files keymap registered", not vim.tbl_isempty(kf))
  captured = nil
  if type(kf.callback) == "function" then kf.callback() end
  check(
    "bindings.collections: files keymap routes to command.handle",
    captured and vim.deep_equal(captured.fargs, { "zzqux", "files" })
  )

  -- Re-registering the same collection must not throw (vim.fn.exists guard
  -- skips re-creating the compat commands; force=true would allow it anyway).
  local ok = pcall(collections.register, { name = "zzqux", dir = "/tmp/zzqux" })
  check("bindings.collections: re-register does not throw", ok)

  package.loaded["pickers.command"] = prev_command
end

-- ── pickers.bindings.usrcmds — compat commands: direct dispatch + fallback ──
do
  local config = require("pickers.config")
  local usrcmds = require("pickers.bindings.usrcmds")
  usrcmds.register()

  for _, name in ipairs({
    "DirPicker",
    "FindConfig",
    "GrepConfig",
    "FindInFolder",
    "LiveGrep",
    "AllDrives",
    "AllDrivesGrep",
    "FindOnSystem",
    "RepoFiles",
    "RepoGrep",
    "FileGrep",
    "FileGrepConfig",
    "PickersRepeat",
    "PickersScopes",
    "PickersResume",
  }) do
    check("usrcmds: :" .. name .. " registered", vim.fn.exists(":" .. name) == 2)
  end

  local prev_command = package.loaded["pickers.command"]
  local captured
  package.loaded["pickers.command"] = {
    handle = function(opts)
      captured = opts
    end,
  }

  captured = nil
  vim.cmd("FindConfig")
  check(
    "usrcmds: :FindConfig -> handle({config, files})",
    captured and vim.deep_equal(captured.fargs, { "config", "files" })
  )

  captured = nil
  vim.cmd("GrepConfig")
  check(
    "usrcmds: :GrepConfig -> handle({config, grep})",
    captured and vim.deep_equal(captured.fargs, { "config", "grep" })
  )

  captured = nil
  vim.cmd("LiveGrep")
  check(
    "usrcmds: :LiveGrep -> handle({cwd, grep})",
    captured and vim.deep_equal(captured.fargs, { "cwd", "grep" })
  )

  captured = nil
  vim.cmd("FileGrep akronyms grep=NWBC")
  check(
    "usrcmds: :FileGrep -> handle({cwd, filegrep}, query seeded)",
    captured
      and vim.deep_equal(captured.fargs, { "cwd", "filegrep" })
      and captured.query == "akronyms grep=NWBC"
  )

  captured = nil
  vim.cmd("FileGrepConfig")
  check(
    "usrcmds: :FileGrepConfig -> handle({config, filegrep})",
    captured and vim.deep_equal(captured.fargs, { "config", "filegrep" })
  )

  captured = nil
  vim.cmd("DirPicker 2 files")
  check(
    "usrcmds: :DirPicker forwards fargs with a dir prefix",
    captured and vim.deep_equal(captured.fargs, { "dir", "2", "files" })
  )

  captured = nil
  vim.cmd("RepoFiles")
  check(
    "usrcmds: :RepoFiles (no arg) -> handle({repos, files})",
    captured and vim.deep_equal(captured.fargs, { "repos", "files" })
  )

  package.loaded["pickers.command"] = prev_command

  -- With a name argument, :RepoFiles/:RepoGrep resolve and dispatch straight
  -- to the engine, skipping pickers.command.handle.
  local prev_engines = package.loaded["pickers.engines"]
  local engine_calls
  package.loaded["pickers.engines"] = {
    load = function()
      return {
        pick_files = function(opts)
          engine_calls = { kind = "files", opts = opts }
        end,
        live_grep = function(opts)
          engine_calls = { kind = "grep", opts = opts }
        end,
      }
    end,
  }

  local base = vim.fn.tempname()
  vim.fn.mkdir(base .. "/lib.nvim/.git", "p")
  config.apply({ repos_dir = base })

  engine_calls = nil
  vim.cmd("RepoFiles lib.nvim")
  check(
    "usrcmds: :RepoFiles <name> resolves and dispatches directly",
    engine_calls
      and engine_calls.kind == "files"
      and engine_calls.opts.roots[1] == vim.fs.normalize(base .. "/lib.nvim")
  )

  engine_calls = nil
  vim.cmd("RepoGrep lib.nvim")
  check(
    "usrcmds: :RepoGrep <name> resolves and dispatches directly",
    engine_calls and engine_calls.kind == "grep"
  )

  -- Wrapped in pcall purely to keep this test process alive: an unresolved
  -- name's notify.error(...) surfaces as a real error through vim.cmd() in
  -- this headless harness (lib.nvim's usercmd pcall only guards a *thrown*
  -- callback, not an ERROR-level notification). What matters here is that
  -- resolution stopped before ever reaching the engine.
  engine_calls = nil
  pcall(vim.cmd, "RepoFiles does-not-exist")
  check("usrcmds: :RepoFiles <unknown name> does not dispatch", engine_calls == nil)

  local completed = vim.fn.getcompletion("RepoFiles lib", "cmdline")
  check("usrcmds: :RepoFiles completion resolves repo names", has(completed, "lib.nvim"))

  vim.fn.delete(base, "rf")
  package.loaded["pickers.engines"] = prev_engines

  local prev_last = package.loaded["pickers.last"]
  local last_ran = false
  package.loaded["pickers.last"] = {
    run = function()
      last_ran = true
    end,
  }
  vim.cmd("PickersRepeat")
  check("usrcmds: :PickersRepeat -> pickers.last.run()", last_ran)
  package.loaded["pickers.last"] = prev_last

  local prev_builtins = package.loaded["pickers.builtins"]
  local resume_name
  package.loaded["pickers.builtins"] = {
    run = function(name)
      resume_name = name
    end,
  }
  vim.cmd("PickersResume")
  check("usrcmds: :PickersResume -> builtins.run('resume')", resume_name == "resume")
  package.loaded["pickers.builtins"] = prev_builtins

  local ok_scopes = pcall(vim.cmd, "PickersScopes")
  check("usrcmds: :PickersScopes does not throw", ok_scopes)

  config.apply({ repos_dir = vim.fn.getcwd() })
end

-- ── pickers.bindings.autocmds — VimEnter fallback, guarded by setup_called ──
do
  local prev_setup_called = vim.g.pickers_nvim_setup_called
  local prev_bindings = package.loaded["pickers.bindings"]

  local setup_calls = 0
  package.loaded["pickers.bindings"] = {
    setup = function()
      setup_calls = setup_calls + 1
    end,
  }
  package.loaded["pickers.bindings.autocmds"] = nil
  local autocmds = require("pickers.bindings.autocmds")
  autocmds.register()

  -- setup() was already called: the fallback is a no-op.
  vim.g.pickers_nvim_setup_called = true
  vim.api.nvim_exec_autocmds("VimEnter", {})
  check("autocmds: setup_called=true -> fallback skips bindings.setup", setup_calls == 0)

  -- `once = true` already consumed that autocmd; register a fresh one to
  -- exercise the "setup() was never called" branch.
  package.loaded["pickers.bindings.autocmds"] = nil
  autocmds = require("pickers.bindings.autocmds")
  autocmds.register()
  vim.g.pickers_nvim_setup_called = false
  vim.api.nvim_exec_autocmds("VimEnter", {})
  check("autocmds: setup_called=false -> fallback runs bindings.setup once", setup_calls == 1)

  vim.api.nvim_exec_autocmds("VimEnter", {})
  check("autocmds: fallback is one-shot (once=true)", setup_calls == 1)

  vim.g.pickers_nvim_setup_called = prev_setup_called
  package.loaded["pickers.bindings"] = prev_bindings
  package.loaded["pickers.bindings.autocmds"] = nil
end

-- ── pickers.bindings — setup(): enable-flag gating of every sub-registrar ───
do
  local calls
  local function reset_calls()
    calls = { composer = 0, keymaps = 0, usrcmds = 0, collections = 0, mappings = 0, patcher = 0 }
  end

  local prev = {
    ["pickers.command.composer"] = package.loaded["pickers.command.composer"],
    ["pickers.bindings.keymaps"] = package.loaded["pickers.bindings.keymaps"],
    ["pickers.bindings.usrcmds"] = package.loaded["pickers.bindings.usrcmds"],
    ["pickers.bindings.collections"] = package.loaded["pickers.bindings.collections"],
    ["pickers.mappings"] = package.loaded["pickers.mappings"],
    ["pickers.engines.patcher"] = package.loaded["pickers.engines.patcher"],
  }

  package.loaded["pickers.command.composer"] = {
    register = function()
      calls.composer = calls.composer + 1
    end,
  }
  package.loaded["pickers.bindings.keymaps"] = {
    register = function()
      calls.keymaps = calls.keymaps + 1
    end,
  }
  package.loaded["pickers.bindings.usrcmds"] = {
    register = function()
      calls.usrcmds = calls.usrcmds + 1
    end,
  }
  package.loaded["pickers.bindings.collections"] = {
    register = function()
      calls.collections = calls.collections + 1
    end,
  }
  package.loaded["pickers.mappings"] = {
    apply = function()
      calls.mappings = calls.mappings + 1
    end,
  }
  package.loaded["pickers.engines.patcher"] = {
    install = function()
      calls.patcher = calls.patcher + 1
    end,
  }
  package.loaded["pickers.bindings"] = nil
  local bindings = require("pickers.bindings")

  reset_calls()
  bindings.setup({
    keymaps = { enable = true },
    usercmds = { enable = true },
    collections = { { name = "a", dir = "/a" }, { name = "b", dir = "/b" } },
    keys = { enable = true },
  })
  check("bindings.setup: composer always registers", calls.composer == 1)
  check("bindings.setup: keymaps.enable=true -> registered", calls.keymaps == 1)
  check("bindings.setup: usercmds.enable=true -> registered", calls.usrcmds == 1)
  check("bindings.setup: one collections.register() per collection", calls.collections == 2)
  check("bindings.setup: mappings.apply always runs", calls.mappings == 1)
  check("bindings.setup: installs the engine patcher once", calls.patcher == 1)

  reset_calls()
  bindings.setup({
    keymaps = { enable = false },
    usercmds = { enable = false },
    collections = {},
    keys = { enable = false },
  })
  check("bindings.setup: keymaps.enable=false -> skipped", calls.keymaps == 0)
  check("bindings.setup: usercmds.enable=false -> skipped", calls.usrcmds == 0)
  check(
    "bindings.setup: no collections -> collections.register never called",
    calls.collections == 0
  )
  -- keys.enable is decided inside the contributions now, not by the caller.
  check("bindings.setup: keys.enable=false still installs the patcher once", calls.patcher == 1)
  check("bindings.setup: composer still registers", calls.composer == 1)
  check("bindings.setup: mappings.apply still runs", calls.mappings == 1)

  reset_calls()
  bindings.setup({ keymaps = { enable = false }, usercmds = { enable = false }, collections = {} })
  check("bindings.setup: cfg.keys nil still installs the patcher", calls.patcher == 1)

  for name, mod in pairs(prev) do
    package.loaded[name] = mod
  end
  package.loaded["pickers.bindings"] = nil
end

-- ── pickers.health — :checkhealth pickers ────────────────────────────────────
-- Round 1 skipped this file outright ("a pure :checkhealth report, nothing
-- it returns to assert on") -- true for most of it, but `M.check()` is a
-- single unbroken function body, so a raised error partway through still
-- means the WHOLE report never finishes, which is something `pcall` can see
-- even with nothing returned. Real `vim.health.*` (Neovim 0.10+) is a plain
-- printer outside an actual `:checkhealth` buffer too, so it needs no stub.
do
  package.loaded["pickers.health"] = nil
  local health = require("pickers.health")

  -- Smoke test: with lib.nvim actually present (a real CI/dev sibling), the
  -- full report -- dependencies, engines, CLI tools, config, images,
  -- collections, declared tools -- runs to completion without raising. This
  -- is the path every real, correctly-installed user takes.
  local ok_smoke = pcall(health.check)
  check("health.check: does not raise when lib.nvim is fully present", ok_smoke)

  -- Regression test: the dependency section's "not found" branch for
  -- lib.nvim.bindings.usercmd.composer reports it missing via an ordinary
  -- `vim.health.error()` and carries on -- the same graceful pattern every
  -- other missing-dependency check in this function uses. `M.check()` now
  -- reuses that same pcall result for the final `checkhealth("Pickers")`
  -- call instead of requiring the module a second time outside any pcall,
  -- so a real "not found" no longer crashes the whole report a second time
  -- over the same, already-reported cause.
  local prev_loaded = package.loaded["lib.nvim.bindings.usercmd.composer"]
  package.loaded["lib.nvim.bindings.usercmd.composer"] = nil
  package.preload["lib.nvim.bindings.usercmd.composer"] = function()
    error("simulated: module not found")
  end

  local ok_missing = pcall(health.check)
  check(
    "health.check: finishes the report (does not raise) when "
      .. "lib.nvim.bindings.usercmd.composer is missing, after already "
      .. "reporting it as missing in the dependency section",
    ok_missing
  )

  package.preload["lib.nvim.bindings.usercmd.composer"] = nil
  package.loaded["lib.nvim.bindings.usercmd.composer"] = prev_loaded
  package.loaded["pickers.health"] = nil
end

-- ── pickers (init.lua) — setup(): sets the flag, wires opt-in patches ───────
do
  local prev_setup_called = vim.g.pickers_nvim_setup_called
  local prev = {
    ["pickers.config"] = package.loaded["pickers.config"],
    ["pickers.bindings"] = package.loaded["pickers.bindings"],
    ["pickers.history"] = package.loaded["pickers.history"],
    ["pickers.smart.frecency"] = package.loaded["pickers.smart.frecency"],
    ["pickers"] = package.loaded["pickers"],
  }

  local calls
  local function reset_calls()
    calls = { bindings_setup = 0, history_patch = 0, frecency_patch = 0 }
  end

  local fake_cfg
  package.loaded["pickers.config"] = {
    reset = function() end,
    apply = function() end,
    get = function()
      return fake_cfg
    end,
  }
  package.loaded["pickers.bindings"] = {
    setup = function()
      calls.bindings_setup = calls.bindings_setup + 1
    end,
  }
  package.loaded["pickers.history"] = {
    patch = function()
      calls.history_patch = calls.history_patch + 1
    end,
  }
  package.loaded["pickers.smart.frecency"] = {
    patch = function()
      calls.frecency_patch = calls.frecency_patch + 1
    end,
  }
  package.loaded["pickers"] = nil
  local pickers = require("pickers")

  vim.g.pickers_nvim_setup_called = nil
  reset_calls()
  fake_cfg = {
    history = { enabled = false },
    smart = { frecency = { enabled = false } },
    deps_popup = false,
  }
  pickers.setup({})
  check(
    "pickers.setup: marks vim.g.pickers_nvim_setup_called",
    vim.g.pickers_nvim_setup_called == true
  )
  check("pickers.setup: always calls bindings.setup", calls.bindings_setup == 1)
  check(
    "pickers.setup: frecency.enabled=false -> frecency.patch skipped",
    calls.frecency_patch == 0
  )

  reset_calls()
  fake_cfg =
    { history = { enabled = true }, smart = { frecency = { enabled = true } }, deps_popup = false }
  pickers.setup({})
  check("pickers.setup: frecency.enabled=true -> frecency.patch runs", calls.frecency_patch == 1)

  for name, mod in pairs(prev) do
    package.loaded[name] = mod
  end
  vim.g.pickers_nvim_setup_called = prev_setup_called
end

-- ── on_select: report the picked file after the engine opened it ────────────────
-- pick_files(opts.on_select) is for callers that pass a pick_root themselves
-- (filetree.nvim reveals the file in its tree). Each engine keeps its own default
-- action and reports the pick after it; the three are checked against stubs of
-- the plugin they wrap, which is where the hook points live.
do
  local prev = {
    ["fzf-lua"] = package.loaded["fzf-lua"],
    ["fzf-lua.path"] = package.loaded["fzf-lua.path"],
    ["telescope.builtin"] = package.loaded["telescope.builtin"],
    ["telescope.actions"] = package.loaded["telescope.actions"],
    ["telescope.actions.state"] = package.loaded["telescope.actions.state"],
    ["snacks.picker"] = package.loaded["snacks.picker"],
    ["snacks.picker.util"] = package.loaded["snacks.picker.util"],
    ["snacks.picker.actions"] = package.loaded["snacks.picker.actions"],
  }
  local pick_root = vim.fs.normalize(vim.fn.tempname())
  local reported

  local function on_select(path)
    reported = path
  end

  -- actions.files forwards the callback, and only that: the engine gets the
  -- same table a source carries.
  local engine_seen
  require("pickers.actions.files").run(
    { roots = { pick_root }, prompt = "P", on_select = on_select },
    {
      pick_files = function(o)
        engine_seen = o
      end,
    }
  )
  check("on_select/actions.files: forwarded to the engine", engine_seen.on_select == on_select)
  require("pickers.actions.files").run({ roots = { pick_root }, prompt = "P" }, {
    pick_files = function(o)
      engine_seen = o
    end,
  })
  check("on_select/actions.files: absent stays absent", engine_seen.on_select == nil)

  -- fzf-lua: the default action opens through fzf-lua's own, then reports.
  local opened
  local got
  package.loaded["fzf-lua"] = {
    files = function(o)
      got = o
    end,
    actions = {
      file_edit_or_qf = function(selected)
        opened = selected
      end,
    },
  }
  package.loaded["fzf-lua.path"] = {
    entry_to_file = function(entry)
      return { path = entry:gsub("^%S+ ", "") } -- drops the icon column
    end,
  }
  package.loaded["pickers.engines.fzf"] = nil
  local fzf_engine = require("pickers.engines.fzf")
  fzf_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {}, on_select = on_select })
  check("on_select/fzf: sets a default action", got and type(got.actions.default) == "function")
  reported = nil
  got.actions.default({ "X sub/a.lua" }, { cwd = pick_root })
  vim.wait(200, function()
    return reported ~= nil
  end)
  check("on_select/fzf: opens through fzf-lua's own action", opened and opened[1] == "X sub/a.lua")
  check("on_select/fzf: reports the absolute path", reported == pick_root .. "/sub/a.lua", reported)
  reported = nil
  got.actions.default({ "X a.lua", "X b.lua" }, { cwd = pick_root })
  vim.wait(50)
  check("on_select/fzf: a multi-selection is not reported", reported == nil)
  fzf_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {} })
  check("on_select/fzf: no callback -> no actions override", got.actions == nil)

  -- A <CR> the user configured (`actions.files.enter`) is the one that opens.
  local custom_opened
  local prev_fzf_cfg = package.loaded["fzf-lua.config"]
  package.loaded["fzf-lua.config"] = {
    globals = {
      ["actions.files"] = {
        enter = function(selected)
          custom_opened = selected
        end,
      },
    },
  }
  fzf_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {}, on_select = on_select })
  opened = nil
  got.actions.default({ "X sub/c.lua" }, { cwd = pick_root })
  vim.wait(200, function()
    return reported ~= nil
  end)
  check(
    "on_select/fzf: a configured <CR> action opens, fzf-lua's default does not",
    custom_opened ~= nil and opened == nil
  )
  package.loaded["fzf-lua.config"] = prev_fzf_cfg

  -- telescope: `select_default` is enhanced, the entry read in `pre`, reported in `post`.
  local enhanced
  local entry = { path = pick_root .. "/t.lua" }
  package.loaded["telescope.builtin"] = {
    find_files = function(o)
      got = o
    end,
  }
  package.loaded["telescope.actions"] = {
    select_default = {
      enhance = function(_, spec)
        enhanced = spec
      end,
    },
  }
  local marked = 0 -- how many entries the stub picker has multi-selected
  package.loaded["telescope.actions.state"] = {
    get_selected_entry = function()
      return entry
    end,
    get_current_picker = function()
      return {
        get_multi_selection = function()
          return vim.list_slice({ {}, {}, {} }, 1, marked)
        end,
      }
    end,
  }
  package.loaded["pickers.engines.telescope"] = nil
  local tel_engine = require("pickers.engines.telescope")
  tel_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {}, on_select = on_select })
  check("on_select/telescope: attach_mappings is set", type(got.attach_mappings) == "function")
  check(
    "on_select/telescope: attach_mappings keeps the picker open",
    got.attach_mappings(1, function() end) == true
  )
  reported = nil
  enhanced.pre()
  enhanced.post()
  vim.wait(200, function()
    return reported ~= nil
  end)
  check(
    "on_select/telescope: reports the entry's path",
    reported == pick_root .. "/t.lua",
    reported
  )
  entry = { value = "rel/x.lua" }
  reported = nil
  enhanced.pre()
  enhanced.post()
  vim.wait(200, function()
    return reported ~= nil
  end)
  check(
    "on_select/telescope: a relative entry is joined to the pick_root",
    reported == pick_root .. "/rel/x.lua",
    reported
  )
  reported = nil
  enhanced.post() -- nothing was chosen since: no report
  vim.wait(50)
  check("on_select/telescope: reports once per pick", reported == nil)

  -- Several marked entries: telescope opens them all, there is no picked file.
  entry = { path = pick_root .. "/m.lua" }
  marked = 2
  reported = nil
  enhanced.pre()
  enhanced.post()
  vim.wait(50)
  check("on_select/telescope: a multi-selection is not reported", reported == nil)
  marked = 1
  enhanced.pre()
  enhanced.post()
  vim.wait(200, function()
    return reported ~= nil
  end)
  check(
    "on_select/telescope: a single marked entry still is",
    reported == pick_root .. "/m.lua",
    reported
  )
  marked = 0

  -- snacks: `confirm` runs snacks' own jump, then reports.
  local jumped
  package.loaded["snacks.picker"] = {
    files = function(o)
      got = o
    end,
  }
  package.loaded["snacks.picker.util"] = {
    path = function(item)
      return item and item.file
    end,
  }
  package.loaded["snacks.picker.actions"] = {
    jump = function()
      jumped = true
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  local snacks_engine = require("pickers.engines.snacks")
  snacks_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {}, on_select = on_select })
  check("on_select/snacks: sets a confirm", type(got.confirm) == "function")
  reported = nil
  got.confirm({
    selected = function()
      return { { file = pick_root .. "/s.lua" } }
    end,
  }, nil, {})
  vim.wait(200, function()
    return reported ~= nil
  end)
  check("on_select/snacks: runs snacks' own jump first", jumped == true)
  -- Several selected items: jump opens them all, nothing is reported.
  reported = nil
  got.confirm({
    selected = function()
      return { { file = pick_root .. "/a.lua" }, { file = pick_root .. "/b.lua" } }
    end,
  }, nil, {})
  vim.wait(50)
  check("on_select/snacks: a multi-selection is not reported", reported == nil)
  reported = nil
  got.confirm({
    selected = function()
      return { { file = pick_root .. "/s.lua" } }
    end,
  }, nil, {})
  vim.wait(200, function()
    return reported ~= nil
  end)
  check(
    "on_select/snacks: reports the picked item's path",
    reported == pick_root .. "/s.lua",
    reported
  )
  snacks_engine.pick_files({ roots = { pick_root }, prompt = "P", find = {} })
  check("on_select/snacks: no callback -> snacks' own confirm stays", got.confirm == nil)

  -- A callback that throws is reported as a notification, not raised from the picker.
  local errors = {}
  local prev_notify_mod = package.loaded["lib.nvim.notify"]
  local prev_report = package.loaded["pickers.engines.report"]
  package.loaded["lib.nvim.notify"] = {
    create = function()
      return {
        error = function(msg)
          errors[#errors + 1] = msg
        end,
      }
    end,
  }
  package.loaded["pickers.engines.report"] = nil
  local report = require("pickers.engines.report")
  report.call(function()
    error("boom")
  end, "/x")
  vim.wait(100, function()
    return #errors > 0
  end)
  package.loaded["lib.nvim.notify"] = prev_notify_mod
  check(
    "on_select/report: a throwing callback is notified, not raised",
    #errors > 0 and tostring(errors[1]):find("boom", 1, true) ~= nil,
    vim.inspect(errors)
  )
  check(
    "on_select/report: absolute() keeps an absolute path",
    report.absolute("/a/b", "/r") == "/a/b"
  )
  check(
    "on_select/report: absolute() joins a relative one to the root",
    report.absolute("b/c", "/r") == "/r/b/c"
  )
  check(
    "on_select/report: a Windows drive is absolute",
    report.is_absolute("C:/x") and report.is_absolute("C:\\x")
  )
  check("on_select/report: a relative path is not", not report.is_absolute("x/y"))

  package.loaded["pickers.engines.report"] = prev_report
  for k, v in pairs(prev) do
    package.loaded[k] = v
  end
  package.loaded["pickers.engines.fzf"] = nil
  package.loaded["pickers.engines.telescope"] = nil
  package.loaded["pickers.engines.snacks"] = nil
end

-- ── pickers.integrations.filetree — dir-scoped files / grep for filetree.nvim ──
-- Engine and actions are stubbed: what is under test is the switch, the root the
-- source carries, and that a refusal is a clean `false` the caller can fall back on.
do
  local cfg_mod = require("pickers.config")
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local prev = {
    engines = package.loaded["pickers.engines"],
    files = package.loaded["pickers.actions.files"],
    grep = package.loaded["pickers.actions.grep"],
    last = package.loaded["pickers.last"],
    telescope = package.loaded["pickers.engines.telescope"],
    fzf = package.loaded["pickers.engines.fzf"],
    snacks = package.loaded["pickers.engines.snacks"],
  }
  local have_engine, load_empty, seen = true, false, {}
  -- `available()` asks the engine modules directly (no error notification).
  for _, name in ipairs({ "telescope", "fzf", "snacks" }) do
    package.loaded["pickers.engines." .. name] = {
      available = function()
        return have_engine
      end,
    }
  end
  package.loaded["pickers.engines"] = {
    load = function()
      return (have_engine and not load_empty) and { name = "stub" } or nil
    end,
  }
  package.loaded["pickers.actions.files"] = {
    run = function(source, eng)
      seen.files = { source = source, eng = eng }
    end,
  }
  package.loaded["pickers.actions.grep"] = {
    run = function(source, eng, extra)
      seen.grep = { source = source, eng = eng, extra = extra }
    end,
  }
  package.loaded["pickers.last"] = { set = function() end }
  package.loaded["pickers.integrations.filetree"] = nil
  local ft = require("pickers.integrations.filetree")

  check("integrations.filetree: available() by default", ft.available() == true)
  check("integrations.filetree: files() reports handled", ft.files(dir, { query = "q" }))
  check(
    "integrations.filetree: files() carries the dir as the one root",
    vim.deep_equal(seen.files.source.roots, { dir })
  )
  check("integrations.filetree: files() seeds the query", seen.files.source.query == "q")
  local cb = function() end
  ft.files(dir, { on_select = cb })
  check(
    "integrations.filetree: files() carries on_select on the source",
    seen.files.source.on_select == cb
  )
  ft.files(dir, {})
  check("integrations.filetree: no on_select stays absent", seen.files.source.on_select == nil)
  check(
    "integrations.filetree: grep() forwards extra args",
    ft.grep(dir, { extra_args = { "--glob=!x" } })
      and vim.deep_equal(seen.grep.extra, { "--glob=!x" })
  )

  seen = {}
  cfg_mod.apply({ filetree = { enabled = false } })
  check("integrations.filetree: filetree.enabled = false disables it", ft.available() == false)
  check("integrations.filetree: disabled files() answers false", ft.files(dir) == false)
  check("integrations.filetree: disabled grep() answers false", ft.grep(dir) == false)
  check("integrations.filetree: disabled runs nothing", seen.files == nil and seen.grep == nil)
  cfg_mod.apply({ filetree = { enabled = true } })
  check("integrations.filetree: the opt-out is reversible", ft.available() == true)

  have_engine = false
  check("integrations.filetree: no engine installed answers false", ft.files(dir) == false)
  have_engine = true

  -- An engine is installed but `load` (which honours the configured one) comes
  -- back empty: nothing to run, and no error from indexing a nil engine.
  load_empty = true
  seen = {}
  check("integrations.filetree: an empty engine load answers false", ft.files(dir) == false)
  check("integrations.filetree: an empty engine load runs nothing", seen.files == nil)
  load_empty = false

  -- Not a directory: refused, the caller falls back.
  check("integrations.filetree: a missing dir answers false", ft.files(dir .. "/nope") == false)
  check("integrations.filetree: a non-string dir answers false", ft.grep(nil) == false)
  check("integrations.filetree: an empty dir answers false", ft.grep("") == false)

  package.loaded["pickers.engines"] = prev.engines
  package.loaded["pickers.actions.files"] = prev.files
  package.loaded["pickers.actions.grep"] = prev.grep
  package.loaded["pickers.last"] = prev.last
  package.loaded["pickers.engines.telescope"] = prev.telescope
  package.loaded["pickers.engines.fzf"] = prev.fzf
  package.loaded["pickers.engines.snacks"] = prev.snacks
end

-- ── pickers.entry_actions.patch — engines patched, host config wins ────────
do
  local prev_snacks = package.loaded["snacks"]
  local prev_telescope = package.loaded["telescope"]
  local prev_fzf = package.loaded["fzf-lua"]

  -- snacks: Snacks.config.picker is read live by snacks, so it is patched in
  -- place; a key the host already bound is kept, the rest is filled in.
  local fake_snacks =
    { config = { picker = { win = { list = { keys = { ["<C-a>"] = "mine" } } } } } }
  package.loaded["snacks"] = fake_snacks
  package.loaded["telescope"] = { setup = function() end }
  local fzf_seen
  package.loaded["fzf-lua"] = {
    setup = function(o)
      fzf_seen = o
    end,
  }
  local prev_fzf_cfg = package.loaded["fzf-lua.config"]
  package.loaded["fzf-lua.config"] = {
    setup_opts = { actions = { files = { ["ctrl-a"] = "mine" } } },
  }
  local ok_patch =
    pcall(require("pickers.entry_actions.patch").patch, require("pickers.config").get())
  check("entry_actions.patch: does not throw", ok_patch)
  local picker = fake_snacks.config.picker
  check(
    "entry_actions.patch: snacks actions filled in",
    type(picker.actions) == "table" and picker.actions.create_file ~= nil
  )
  check("entry_actions.patch: snacks host-bound key wins", picker.win.list.keys["<C-a>"] == "mine")
  check(
    "entry_actions.patch: snacks input keys filled in",
    type(picker.win.input.keys) == "table" and next(picker.win.input.keys) ~= nil
  )

  -- fzf-lua: per-provider `actions.files`; the host's own ctrl-a is kept.
  local files_actions = fzf_seen and fzf_seen.actions and fzf_seen.actions.files
  check("entry_actions.patch: fzf targets actions.files", type(files_actions) == "table")
  check(
    "entry_actions.patch: fzf host action wins",
    files_actions and files_actions["ctrl-a"] == "mine"
  )
  check(
    "entry_actions.patch: fzf fills in ctrl-o",
    files_actions
      and type(files_actions["ctrl-o"]) == (vim.fn.has("win32") == 1 and "table" or "function")
  )
  -- No setup_opts.actions.files yet: fzf-lua's own defaults are the base,
  -- because a supplied table replaces them instead of merging.
  package.loaded["fzf-lua.config"] = { setup_opts = {} }
  local prev_fzf_defaults = package.loaded["fzf-lua.defaults"]
  package.loaded["fzf-lua.defaults"] = {
    defaults = { actions = { files = { enter = "edit", ["ctrl-s"] = "split" } } },
  }
  fzf_seen = nil
  require("pickers.entry_actions.patch").patch(require("pickers.config").get())
  files_actions = fzf_seen and fzf_seen.actions and fzf_seen.actions.files
  check(
    "entry_actions.patch: fzf keeps fzf-lua's default actions",
    files_actions and files_actions.enter == "edit" and files_actions["ctrl-s"] == "split"
  )
  check(
    "entry_actions.patch: fzf adds ours next to the defaults",
    files_actions
      and type(files_actions["ctrl-a"]) == (vim.fn.has("win32") == 1 and "table" or "function")
  )
  package.loaded["fzf-lua.defaults"] = prev_fzf_defaults
  package.loaded["fzf-lua.config"] = prev_fzf_cfg

  -- keys.enable = false: nothing is patched.
  local off = { config = { picker = {} } }
  package.loaded["snacks"] = off
  require("pickers.entry_actions.patch").patch({ keys = { enable = false } })
  check("entry_actions.patch: keys.enable=false patches nothing", next(off.config.picker) == nil)

  package.loaded["snacks"] = prev_snacks
  package.loaded["telescope"] = prev_telescope
  package.loaded["fzf-lua"] = prev_fzf
end

-- ── pickers.find_native — find.exclude onto the native pickers ──────────────
do
  local fn = require("pickers.find_native")

  -- with_ignore_list: lib.nvim's names + converted patterns + the host's own,
  -- deduplicated; a pattern using real Lua magic is dropped, not guessed.
  local merged = fn.with_ignore_list({ "node_modules", "mine" })
  local set = {}
  for _, g in ipairs(merged) do
    set[g] = (set[g] or 0) + 1
  end
  check("find_native.with_ignore_list: keeps the host's own entry", set["mine"] == 1)
  check("find_native.with_ignore_list: deduplicates", set["node_modules"] == 1)
  check("find_native.with_ignore_list: a %.ext pattern becomes *.ext", set["*.log"] == 1)
  check(
    "find_native.with_ignore_list: no raw %-escapes left",
    not vim.tbl_contains(merged, "%.log")
  )

  local prev = {
    snacks = package.loaded["snacks"],
    telescope = package.loaded["telescope"],
    fzf = package.loaded["fzf-lua"],
    fzf_cfg = package.loaded["fzf-lua.config"],
    tcfg = package.loaded["telescope.config"],
  }
  local ts_seen, fzf_seen
  package.loaded["telescope"] = {
    setup = function(o)
      ts_seen = o
    end,
  }
  package.loaded["telescope.config"] = { pickers = { find_files = { hidden = true } } }
  package.loaded["fzf-lua"] = {
    setup = function(o)
      fzf_seen = o
    end,
  }
  package.loaded["fzf-lua.config"] = {
    globals = { files = { fd_opts = "--type f" }, grep = { rg_opts = "--column -e" } },
  }
  local fake = { config = { picker = { sources = { files = { exclude = { "old" } } } } } }
  package.loaded["snacks"] = fake

  local real_executable = vim.fn.executable
  vim.fn.executable = function(name)
    return name == "rg" and 1 or 0
  end
  fn.patch({ find = { exclude = { "node_modules", "*.min.js", "old" }, native = true } })
  -- Snapshot: the later patch() calls below reuse the same fake snacks table.
  local snacks_files = vim.deepcopy(fake.config.picker.sources.files.exclude)
  local snacks_grep = vim.deepcopy(fake.config.picker.sources.grep.exclude)
  local tp = ts_seen and ts_seen.pickers
  check(
    "find_native: telescope find_files keeps the host's own options",
    tp and tp.find_files.hidden == true
  )
  check(
    "find_native: telescope find_command is a function (telescope appends flags to it)",
    tp and type(tp.find_files.find_command) == "function"
  )
  local cmd = tp and tp.find_files.find_command()
  check(
    "find_native: telescope rg command carries the excludes as negated globs",
    cmd
      and cmd[1] == require("pickers.start_argv")({ "rg" })[1]
      and vim.tbl_contains(cmd, "!node_modules")
      and vim.tbl_contains(cmd, "!*.min.js")
  )
  local cmd2 = tp and tp.find_files.find_command()
  check("find_native: each find_command call is a fresh table", cmd ~= cmd2)
  local gargs = tp and tp.live_grep.additional_args()
  check(
    "find_native: telescope live_grep additional_args",
    gargs and vim.tbl_contains(gargs, "!node_modules")
  )
  check(
    "find_native: telescope no longer touches file_ignore_patterns (substring match)",
    ts_seen and ts_seen.defaults == nil
  )

  -- fd fallback when rg is missing; nothing installed when neither exists.
  vim.fn.executable = function(name)
    return name == "fd" and 1 or 0
  end
  local fd_cmd = tp.find_files.find_command()
  check(
    "find_native: fd fallback uses --exclude",
    fd_cmd
      and fd_cmd[1] == require("pickers.start_argv")({ "fd" })[1]
      and vim.tbl_contains(fd_cmd, "--exclude")
  )
  vim.fn.executable = function()
    return 0
  end
  ts_seen = nil
  package.loaded["telescope.config"] = { pickers = {} }
  fn.patch({ find = { exclude = { "x" }, native = true } })
  check(
    "find_native: neither rg nor fd -> no find_command, grep args still set",
    ts_seen and ts_seen.pickers.find_files.find_command == nil
  )
  vim.fn.executable = real_executable

  -- A find_command / additional_args the host set is left alone.
  local mine = function()
    return { "mine" }
  end
  local mine_args = function()
    return { "--mine" }
  end
  package.loaded["telescope.config"] = {
    pickers = { find_files = { find_command = mine }, live_grep = { additional_args = mine_args } },
  }
  ts_seen = nil
  fn.patch({ find = { exclude = { "x" }, native = true } })
  check("find_native: host find_command / additional_args untouched", ts_seen == nil)

  check(
    "find_native: fzf fd_opts gets --exclude",
    fzf_seen and fzf_seen.files.fd_opts:find("--exclude", 1, true) ~= nil
  )
  check(
    "find_native: fzf rg_opts gets a negated -g",
    fzf_seen and fzf_seen.grep.rg_opts:find("!", 1, true) ~= nil
  )
  check(
    "find_native: fzf rg_opts keeps its trailing -e last",
    fzf_seen and fzf_seen.grep.rg_opts:match("%s%-e$") ~= nil
  )
  check(
    "find_native: snacks files.exclude appended without duplicates",
    #snacks_files == 3 and snacks_files[1] == "old"
  )
  check("find_native: snacks grep.exclude created", #snacks_grep == 3)

  -- native = false and an empty list both patch nothing.
  ts_seen = nil
  fn.patch({ find = { exclude = { "x" }, native = false } })
  fn.patch({ find = { exclude = {}, native = true } })
  check("find_native: native=false / empty exclude patch nothing", ts_seen == nil)

  package.loaded["snacks"] = prev.snacks
  package.loaded["telescope"] = prev.telescope
  package.loaded["fzf-lua"] = prev.fzf
  package.loaded["fzf-lua.config"] = prev.fzf_cfg
  package.loaded["telescope.config"] = prev.tcfg
end

-- ── pickers.display_native — cosmetic switches onto the engines ─────────────
do
  local dn = require("pickers.display_native")
  local prev = {
    snacks = package.loaded["snacks"],
    telescope = package.loaded["telescope"],
    fzf = package.loaded["fzf-lua"],
    tcfg = package.loaded["telescope.config"],
  }
  local ts_seen, fzf_seen
  package.loaded["telescope"] = {
    setup = function(o)
      ts_seen = o
    end,
  }
  package.loaded["telescope.config"] = { values = { layout_config = { width = 0.8 } } }
  package.loaded["fzf-lua"] = {
    setup = function(o)
      fzf_seen = o
    end,
  }
  local fake = { config = { picker = {} } }
  package.loaded["snacks"] = fake

  dn.patch({ display = { cycle = true, prompt_top = true, preview_wrap = false } })
  check("display_native: telescope cycle", ts_seen and ts_seen.defaults.scroll_strategy == "cycle")
  check(
    "display_native: telescope prompt on top, layout_config kept",
    ts_seen.defaults.sorting_strategy == "ascending"
      and ts_seen.defaults.layout_config.prompt_position == "top"
      and ts_seen.defaults.layout_config.width == 0.8
  )
  check(
    "display_native: fzf --cycle and --layout reverse",
    fzf_seen and fzf_seen.fzf_opts["--cycle"] == true and fzf_seen.fzf_opts["--layout"] == "reverse"
  )
  check("display_native: fzf preview wrap", fzf_seen.winopts.preview.wrap == false)
  check("display_native: snacks preview wrap", fake.config.picker.win.preview.wo.wrap == false)

  -- cycle = false must reach fzf as an explicit `false`, so a `--cycle` set
  -- earlier by the host is switched off (nil would be dropped by the merge).
  fzf_seen = nil
  dn.patch({ display = { cycle = false } })
  check(
    "display_native: cycle=false is an explicit false for fzf",
    fzf_seen and fzf_seen.fzf_opts["--cycle"] == false
  )
  check(
    "display_native: cycle=false -> telescope scroll_strategy limit",
    ts_seen and ts_seen.defaults.scroll_strategy == "limit"
  )

  dn.patch({ display = { path_adaptive = true } })
  local pd = ts_seen and ts_seen.defaults.path_display
  check("display_native: telescope path_display is a function", type(pd) == "function")
  local long = "/aaaaaaaaaa/bbbbbbbbbb/cccccccccc/dddddddddd/eeeeeeeeee/file.lua"
  check(
    "display_native: adaptive path fits the picker width",
    type(pd) == "function" and #pd({ winwidth = 40 }, long) <= 30
  )

  ts_seen, fzf_seen = nil, nil
  dn.patch({ display = { path_shorten = true } })
  check("display_native: nothing set patches nothing", ts_seen == nil and fzf_seen == nil)

  package.loaded["snacks"] = prev.snacks
  package.loaded["telescope"] = prev.telescope
  package.loaded["fzf-lua"] = prev.fzf
  package.loaded["telescope.config"] = prev.tcfg
end

-- ── pickers.integrations.pdf_text — telescope filetype_hook, chained ─────────
do
  local prev = {
    telescope = package.loaded["telescope"],
    tcfg = package.loaded["telescope.config"],
    pdf = package.loaded["pdfport.integrations.telescope"],
  }
  local seen
  local host_calls = 0
  package.loaded["telescope"] = {
    setup = function(o)
      seen = o
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      preview = {
        timeout = 250,
        -- telescope's reading: true = go on previewing, false = stop
        filetype_hook = function(path)
          host_calls = host_calls + 1
          return path ~= "host-stops.txt"
        end,
      },
    },
  }
  local pdf_calls = 0
  local pdf_draws = true
  package.loaded["pdfport.integrations.telescope"] = {
    -- telescope's reading, as pdfport answers since pdfport.nvim@2a02841: false = "I drew it"
    filetype_hook = function()
      pdf_calls = pdf_calls + 1
      return not pdf_draws
    end,
  }

  require("pickers.integrations.pdf_text").patch({ images = { pdf_text = true } })
  local hook = seen and seen.defaults.preview.filetype_hook
  check(
    "pdf_text: hook installed, other preview settings kept",
    hook and seen.defaults.preview.timeout == 250
  )
  check(
    "pdf_text: the host's own hook runs first and can stop the preview",
    hook("host-stops.txt") == false
  )
  check(
    "pdf_text: a non-PDF goes on to telescope's own preview, without asking pdfport",
    hook("a.lua") == true and pdf_calls == 0
  )
  check(
    "pdf_text: a PDF pdfport drew stops telescope's preview",
    hook("a.pdf") == false and pdf_calls == 1
  )
  pdf_draws = false
  check("pdf_text: a PDF pdfport did not take goes on to telescope", hook("b.pdf") == true)
  check("pdf_text: a non-string path goes on to telescope", hook(nil) == true)

  seen = nil
  require("pickers.integrations.pdf_text").patch({ images = { pdf_text = false } })
  check("pdf_text: pdf_text=false installs nothing", seen == nil)

  package.loaded["telescope"] = prev.telescope
  package.loaded["telescope.config"] = prev.tcfg
  package.loaded["pdfport.integrations.telescope"] = prev.pdf
end

-- ── pickers.engines.patcher — one setup() per engine, contributions merged ──
do
  local config = require("pickers.config")
  local patcher = require("pickers.engines.patcher")
  local prev = {
    telescope = package.loaded["telescope"],
    tcfg = package.loaded["telescope.config"],
    fzf = package.loaded["fzf-lua"],
    fzf_cfg = package.loaded["fzf-lua.config"],
    fzf_defaults = package.loaded["fzf-lua.defaults"],
    snacks = package.loaded["snacks"],
    lazy = package.loaded["lazy.core.config"],
  }
  package.loaded["lazy.core.config"] = nil

  local tel_calls, fzf_calls = {}, {}
  package.loaded["telescope"] = {
    setup = function(o)
      tel_calls[#tel_calls + 1] = o
    end,
  }
  package.loaded["telescope.config"] = {
    values = { mappings = { i = { ["<C-a>"] = "host" } } },
    pickers = {},
  }
  package.loaded["fzf-lua"] = {
    setup = function(o)
      fzf_calls[#fzf_calls + 1] = o
    end,
  }
  package.loaded["fzf-lua.config"] =
    { setup_opts = {}, globals = { files = { fd_opts = "--type f" } } }
  package.loaded["fzf-lua.defaults"] = { defaults = { actions = { files = { enter = "edit" } } } }
  local fake = { config = { picker = { win = { list = { keys = { ["<C-a>"] = "host" } } } } } }
  package.loaded["snacks"] = fake

  config.reset()
  config.apply({
    find = { exclude = { "node_modules" } },
    display = { cycle = true, preview_wrap = false },
    history = { enabled = true, fzf_scope = "patch", dir = vim.fn.tempname() },
  })
  local cfg = config.get()

  local real_executable = vim.fn.executable
  vim.fn.executable = function(name)
    return name == "rg" and 1 or 0
  end
  patcher.install(cfg)
  vim.fn.executable = real_executable

  -- The point: every feature landed in ONE setup() call per engine.
  check("patcher: telescope.setup() called exactly once", #tel_calls == 1)
  check("patcher: fzf-lua.setup() called exactly once", #fzf_calls == 1)
  local t = tel_calls[1] or {}
  check(
    "patcher: telescope call carries keys, display, history, find and pdf_text together",
    t.defaults
      and t.defaults.mappings
      and t.defaults.scroll_strategy == "cycle"
      and t.defaults.history ~= nil
      and t.defaults.preview
      and t.defaults.preview.filetype_hook ~= nil
      and t.pickers
      and t.pickers.find_files
      and t.pickers.find_files.find_command ~= nil
  )
  check(
    "patcher: telescope keeps the host's own mapping and adds ours",
    t.defaults.mappings.i["<C-a>"] == "host" and t.defaults.mappings.n ~= nil
  )
  local f = fzf_calls[1] or {}
  check(
    "patcher: fzf call carries keymap, actions.files, fzf_opts and files together",
    f.keymap
      and f.actions
      and f.actions.files
      and f.actions.files.enter == "edit"
      and f.fzf_opts
      and f.fzf_opts["--cycle"] == true
      and f.fzf_opts["--history"] ~= nil
      and f.files
      and f.files.fd_opts:find("--exclude", 1, true) ~= nil
  )
  check(
    "patcher: fzf preview wrap goes in the same call",
    f.winopts and f.winopts.preview.wrap == false
  )
  local picker = fake.config.picker
  check(
    "patcher: snacks got actions, keys, sources and wrap in one merge",
    picker.actions
      and picker.actions.create_file ~= nil
      and picker.win.list.keys["<C-a>"] == "host"
      and picker.win.input.keys ~= nil
      and picker.sources
      and picker.sources.files.exclude[1] == "node_modules"
      and picker.win.preview.wo.wrap == false
  )

  -- Re-installing patches again without stacking anything.
  patcher.install(cfg)
  check("patcher: a second install re-patches a loaded engine", #tel_calls == 2 and #fzf_calls == 2)

  -- Disabled features contribute nothing: keys off, no switches, no exclude
  -- (and the default-on PDF text preview off too).
  config.reset()
  config.apply({ keys = { enable = false }, images = { pdf_text = false } })
  tel_calls = {}
  patcher.install(config.get())
  check("patcher: nothing configured -> no setup() call at all", #tel_calls == 0)

  -- A failing contribution is skipped and reported; the others still land.
  package.loaded["fake.good"] = {
    contribute = function()
      return {
        telescope = function()
          return { defaults = { good = true } }
        end,
      }
    end,
  }
  package.loaded["fake.bad"] = {
    contribute = function()
      return {
        telescope = function()
          error("boom")
        end,
      }
    end,
  }
  package.loaded["fake.throws"] = {
    contribute = function()
      error("cannot even build")
    end,
  }
  tel_calls = {}
  patcher.install(nil, { "fake.bad", "fake.throws", "fake.good" })
  check(
    "patcher: a failing contribution does not stop the others",
    #tel_calls == 1 and tel_calls[1].defaults.good == true
  )

  -- Later contributions win on a key two of them touch.
  package.loaded["fake.a"] = {
    contribute = function()
      return {
        telescope = function()
          return { defaults = { shared = "a", only_a = 1 } }
        end,
      }
    end,
  }
  package.loaded["fake.b"] = {
    contribute = function()
      return {
        telescope = function()
          return { defaults = { shared = "b" } }
        end,
      }
    end,
  }
  tel_calls = {}
  patcher.install(nil, { "fake.a", "fake.b" })
  check(
    "patcher: merge order -- the later contribution wins, the rest is kept",
    tel_calls[1].defaults.shared == "b" and tel_calls[1].defaults.only_a == 1
  )

  -- Engine not loaded yet: ONE waiter however often install runs, the latest
  -- contributions win, and the engine is not loaded by installing.
  package.loaded["telescope"] = nil
  local engine_loads = 0
  package.preload["telescope"] = function()
    engine_loads = engine_loads + 1
    return package.loaded["fake.telescope.module"]
  end
  package.loaded["fake.telescope.module"] = {
    setup = function(o)
      tel_calls[#tel_calls + 1] = o
    end,
  }
  package.loaded["fake.late"] = {
    contribute = function(c)
      return {
        telescope = function()
          return { defaults = { value = c.value } }
        end,
      }
    end,
  }
  tel_calls = {}
  patcher.install({ value = 1 }, { "fake.late" })
  patcher.install({ value = 2 }, { "fake.late" })
  check("patcher: installing does not load a lazy engine", engine_loads == 0 and #tel_calls == 0)
  require("telescope")
  vim.wait(300, function()
    return #tel_calls > 0
  end)
  check("patcher: one setup() once the engine loads", #tel_calls == 1)
  check("patcher: the latest install wins while queued", tel_calls[1].defaults.value == 2)

  package.preload["telescope"] = nil
  package.loaded["fake.telescope.module"] = nil
  for _, m in ipairs({ "fake.good", "fake.bad", "fake.throws", "fake.a", "fake.b", "fake.late" }) do
    package.loaded[m] = nil
  end
  config.reset()
  package.loaded["telescope"] = prev.telescope
  package.loaded["telescope.config"] = prev.tcfg
  package.loaded["fzf-lua"] = prev.fzf
  package.loaded["fzf-lua.config"] = prev.fzf_cfg
  package.loaded["fzf-lua.defaults"] = prev.fzf_defaults
  package.loaded["snacks"] = prev.snacks
  package.loaded["lazy.core.config"] = prev.lazy
end

-- ── contributor gating — nothing contributes while its feature is off ───────
do
  local config = require("pickers.config")
  config.reset()
  local cfg = config.get()
  check(
    "history.contribute: disabled -> nothing",
    next(require("pickers.history").contribute(cfg)) == nil
  )
  check(
    "find_native.contribute: no exclude -> nothing",
    next(require("pickers.find_native").contribute(cfg)) == nil
  )
  check(
    "display_native.contribute: no switch set -> nothing",
    next(require("pickers.display_native").contribute(cfg)) == nil
  )
  config.apply({ keys = { enable = false } })
  local off = config.get()
  check(
    "keys.contribute: keys.enable=false -> nothing",
    next(require("pickers.keys").contribute(off)) == nil
  )
  check(
    "entry_actions.contribute: keys.enable=false -> nothing",
    next(require("pickers.entry_actions.patch").contribute(off)) == nil
  )
  config.reset()
  config.apply({ history = { enabled = true, fzf_scope = "plugin" } })
  local hc = require("pickers.history").contribute(config.get())
  check(
    "history.contribute: telescope always, fzf only for fzf_scope=patch",
    hc.telescope ~= nil and hc["fzf-lua"] == nil
  )
  config.reset()
end

-- ── link_insert — entry action that INSERTS links into the window behind ─────
do
  local config = require("pickers.config")
  local li = require("pickers.entry_actions.link_insert")
  config.reset()

  -- keys / config
  check(
    "link_insert: default keys",
    has(config.get().keys.markdown_link_insert, "<M-n>")
      and has(config.get().keys.markdown_link_insert, "MI")
  )
  check(
    "link_insert: key resolves, chord is normal-mode only",
    (function()
      local r = require("pickers.keys").resolve()
      local spec = r.markdown_link_insert
      return has(spec.lhs, "MI") and #require("pickers.keys").modes_for(spec, "MI") == 1
    end)()
  )
  check("link_insert: default path mode is buffer", config.get().link_insert.path == "buffer")
  config.apply({
    link_insert = { path = "bogus", cursor = { path_cursor = "sideways", startinsert = false } },
  })
  check(
    "link_insert: an invalid path mode keeps the default",
    config.get().link_insert.path == "buffer"
  )
  check(
    "link_insert: an invalid path_cursor is ignored, startinsert applies",
    config.get().link_insert.cursor.path_cursor == "end"
      and config.get().link_insert.cursor.startinsert == false
  )
  config.reset()
  config.apply({ link_insert = { path = "absolute" } })
  check("link_insert: a valid path mode is taken", config.get().link_insert.path == "absolute")
  config.reset()

  -- adapters carry the action
  check(
    "link_insert: telescope maps <M-n> in (i) and MI in (n)",
    (function()
      local m = require("pickers.entry_actions.adapters.telescope").get_mappings()
      return m.i["<M-n>"] ~= nil and m.n["MI"] ~= nil and m.i["MI"] == nil
    end)()
  )
  check(
    "link_insert: fzf alt-n present",
    type(require("pickers.entry_actions.adapters.fzf").get_actions()["alt-n"]) == "function"
  )
  check(
    "link_insert: snacks has the action and binds MI",
    (function()
      local sa = require("pickers.entry_actions.adapters.snacks")
      return sa.get_actions().markdown_link_insert ~= nil
        and sa.get_keys()["MI"] == "markdown_link_insert"
    end)()
  )
  check(
    "link_insert: cheatsheet describes it",
    require("pickers.cheatsheet").DESCRIPTIONS.markdown_link_insert ~= nil
  )

  -- target spelling, against a real named buffer
  local li_root = (vim.fn.tempname():gsub("\\", "/"))
  vim.fn.mkdir(li_root .. "/docs", "p")
  vim.fn.mkdir(li_root .. "/src", "p")
  -- Resolved: the edited buffer's name is the real path (macOS: /private/var/..., not /var/...).
  li_root = (vim.uv.fs_realpath(li_root) or li_root):gsub("\\", "/")
  vim.fn.writefile({ "x" }, li_root .. "/src/a.lua")
  vim.fn.writefile({ "intro" }, li_root .. "/docs/note.md")
  vim.cmd("only")
  vim.cmd("edit " .. vim.fn.fnameescape(li_root .. "/docs/note.md"))
  local buf = vim.api.nvim_get_current_buf()
  local abs = li_root .. "/src/a.lua"

  check("link_insert.target: buffer-relative", li.target(abs, buf, "buffer") == "../src/a.lua")
  check(
    "link_insert.target: a file below the buffer gets ./",
    li.target(li_root .. "/docs/img/x.png", buf, "buffer") == "./img/x.png"
  )
  check("link_insert.target: absolute", li.target(abs, buf, "absolute") == abs)
  check(
    "link_insert.target: env under $REPOS_DIR",
    (function()
      config.apply({ repos_dir = li_root })
      local saved = package.loaded["gopath.env_shorten"]
      package.loaded["gopath.env_shorten"] = false
      local got = li.target(abs, buf, "env")
      package.loaded["gopath.env_shorten"] = saved
      config.reset()
      return got == "$REPOS_DIR/src/a.lua"
    end)(),
    ""
  )
  check(
    "link_insert.target: env outside every li_root falls back to buffer-relative",
    (function()
      local saved = package.loaded["gopath.env_shorten"]
      package.loaded["gopath.env_shorten"] = false
      config.apply({ repos_dir = li_root .. "/elsewhere" })
      local got = li.target(abs, buf, "env")
      package.loaded["gopath.env_shorten"] = saved
      config.reset()
      return got == "../src/a.lua"
    end)()
  )
  check(
    "link_insert.target: env uses a root registered in the lib.nvim registry",
    (function()
      local saved = package.loaded["gopath.env_shorten"]
      package.loaded["gopath.env_shorten"] = false
      config.apply({ repos_dir = li_root .. "/elsewhere" })
      local unregister = require("lib.nvim.fs.roots").register("LI_TEST_SRC", li_root .. "/src")
      local got = li.target(abs, buf, "env")
      unregister()
      local after = li.target(abs, buf, "env")
      package.loaded["gopath.env_shorten"] = saved
      config.reset()
      return got == "$LI_TEST_SRC/a.lua" and after == "../src/a.lua"
    end)()
  )
  check(
    "link_insert.build: one link per distinct path",
    (function()
      local links = li.build({ abs, abs, li_root .. "/src/b.lua" }, buf, "buffer")
      return #links == 2
        and links[1] == "[a.lua](../src/a.lua)"
        and links[2] == "[b.lua](../src/b.lua)"
    end)()
  )

  -- run(): inserts into `win` and puts the cursor into the path of the first link
  config.apply({ link_insert = { cursor = { startinsert = false } } })
  local edit_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_cursor(edit_win, { 1, 4 })
  vim.cmd("vsplit")
  vim.cmd("enew")
  local ok = li.run({ abs }, { win = edit_win })
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  check(
    "link_insert.run: inserted inline at the cursor of the window behind the picker",
    ok == true and text == "intr[a.lua](../src/a.lua)o",
    text
  )
  check(
    "link_insert.run: cursor is in that window, inside the filled link's path",
    vim.api.nvim_get_current_win() == edit_win and vim.api.nvim_win_get_cursor(edit_win)[2] == 24,
    vim.inspect(vim.api.nvim_win_get_cursor(edit_win))
  )

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "intro", "tail" })
  vim.api.nvim_win_set_cursor(edit_win, { 1, 0 })
  li.run({ abs, li_root .. "/src/b.lua" }, { win = edit_win })
  check(
    "link_insert.run: several links go on lines below, prose is not split",
    table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "|")
      == "intro|[a.lua](../src/a.lua)|[b.lua](../src/b.lua)|tail"
  )

  -- snacks closes with `stopinsert` while the window behind is the current one already: its cursor goes one to the left
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "012345" })
  vim.api.nvim_win_set_cursor(edit_win, { 1, 3 })
  require("pickers.entry_actions.adapters.snacks").get_actions().markdown_link_insert.action({
    main = edit_win,
    selected = function()
      return { { file = abs } }
    end,
    close = function()
      vim.api.nvim_win_set_cursor(edit_win, { 1, 2 })
    end,
  })
  vim.wait(1000, function()
    return #vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] > 6
  end, 10)
  check(
    "link_insert on snacks: the link goes where the cursor was, not one to the left of it",
    vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == "012[a.lua](../src/a.lua)345",
    vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  )

  -- the window shows another buffer when the link is to be written, or is gone
  local other = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "012345" })
  local place = li.place(edit_win)
  vim.api.nvim_win_set_buf(edit_win, other)
  local late_ok, late_err = li.run({ abs }, place)
  check(
    "link_insert.run: another buffer in the window behind -> nothing written, neither there nor here",
    late_ok == false
      and late_err == "window changed"
      and vim.api.nvim_buf_get_lines(other, 0, -1, false)[1] == ""
      and vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "012345",
    tostring(late_err)
  )
  vim.api.nvim_win_set_buf(edit_win, buf)
  vim.cmd("split")
  local gone = li.place(vim.api.nvim_get_current_win())
  vim.cmd("close")
  check(
    "link_insert.run: the window behind is gone -> no other one is taken",
    select(2, li.run({ abs }, gone)) == "window changed"
  )

  vim.cmd("split")
  local closed_win = vim.api.nvim_get_current_win()
  vim.cmd("close")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "012345" })
  check(
    "link_insert.run: the window was gone when the key was pressed already -> no other one is taken",
    select(2, li.run({ abs }, li.place(closed_win))) == "window changed"
      and vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "012345",
    vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1]
  )

  -- a caller without a window, and one whose window is no place for text, still get one looked for
  for name, place_of in pairs({
    ["no window"] = function()
      return li.place(nil)
    end,
    ["a sidebar"] = function()
      vim.cmd("topleft vnew")
      vim.cmd("noautocmd setlocal buftype=nofile bufhidden=wipe filetype=filetree")
      return li.place(vim.api.nvim_get_current_win())
    end,
  }) do
    vim.api.nvim_set_current_win(edit_win)
    vim.cmd("only")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "012345" })
    vim.api.nvim_win_set_cursor(edit_win, { 1, 0 })
    local found = place_of()
    check(
      ("link_insert.run: %s behind the picker -> the window the user came from"):format(name),
      li.run({ abs }, found) == true
        and vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "[a.lua](../src/a.lua)012345",
      vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1]
    )
  end

  -- refuses: no paths, a non-editable target
  check("link_insert.run: no paths -> false", li.run({}, { win = edit_win }) == false)
  vim.api.nvim_set_option_value("modifiable", false, { buf = buf })
  check(
    "link_insert.run: a non-modifiable target -> false, nothing written",
    li.run({ abs }, { win = edit_win }) == false
  )
  vim.api.nvim_set_option_value("modifiable", true, { buf = buf })

  vim.cmd("only")
  config.reset()
end

-- ── feedback — a copy/insert action says what it did, also in :messages ─────
do
  local notify_mod = require("lib.nvim.notify")
  local popup = notify_mod.popup
  local saved_toast, saved_notify_ui = package.loaded["ui.kit.toast"], package.loaded["ui.notify"]
  local toasts = {}
  package.loaded["ui.notify"] = false
  package.loaded["ui.kit.toast"] = {
    open = function(o)
      toasts[#toasts + 1] = o
      return {}
    end,
  }
  notify_mod.setup({ popup = true })
  popup.clear()
  vim.cmd("messages clear")

  local file = vim.fn.fnamemodify("fb_test.lua", ":p")
  require("pickers.entry_actions.path_copy").run("absolute", { file })

  local entry = popup.history()[#popup.history()]
  check(
    "feedback: path_copy says WHAT it copied",
    entry ~= nil and entry.message:find("copied [absolute]", 1, true) ~= nil,
    entry and entry.message or "no history entry"
  )
  check("feedback: …and shows it as a toast", #toasts == 1)
  check(
    "feedback: …and leaves a trace in :messages (like filetree.nvim)",
    vim.fn.execute("messages"):find("copied [absolute]", 1, true) ~= nil
  )

  notify_mod.setup({ popup = false })
  package.loaded["ui.kit.toast"], package.loaded["ui.notify"] = saved_toast, saved_notify_ui
  popup.clear()
end

-- ── review fixes: link titles for directories, bounded feedback text ─────────
do
  local pc = require("pickers.entry_actions.path_copy")
  local li = require("pickers.entry_actions.link_insert")
  check("link_name: last segment", pc.link_name("/a/b/c.lua") == "c.lua")
  check(
    "link_name: a trailing separator does not leave the title empty",
    pc.link_name("/a/b/dir/") == "dir"
  )
  check("link_name: backslash separators too", pc.link_name([[C:\a\b\dir\]]) == "dir")
  check("link_name: a bare root keeps something", pc.link_name("/") ~= "")
  check(
    "markdown_link of a directory has a title",
    (pc.build("markdown_link", vim.fn.getcwd()) or ""):match("^%[[^%]]+%]%(") ~= nil
  )
  check(
    "link_insert.build of a directory has a title",
    (function()
      local buf = vim.api.nvim_create_buf(false, true)
      local links = li.build({ vim.fn.getcwd() .. "/" }, buf, "absolute")
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
      return links[1] and links[1]:match("^%[[^%]]+%]%(") ~= nil
    end)()
  )

  check("shorten_for_echo: short text is untouched", pc.shorten_for_echo("abc", 20) == "abc")
  local long = string.rep("x", 80) .. "/tail.lua"
  local short = pc.shorten_for_echo(long, 30)
  check(
    "shorten_for_echo: long text keeps its tail behind an ellipsis, within the budget",
    vim.fn.strdisplaywidth(short) <= 30
      and short:sub(1, 3) == "…"
      and short:sub(-9) == "/tail.lua",
    short
  )
  check(
    "shorten_for_echo: multibyte text is cut on character boundaries",
    vim.fn.strchars(pc.shorten_for_echo(string.rep("ä", 100), 20))
      == vim.fn.strchars(pc.shorten_for_echo(string.rep("ä", 100), 20), 1)
  )

  -- the feedback line never exceeds the command line
  local notify_mod = require("lib.nvim.notify")
  local popup = notify_mod.popup
  local saved_toast, saved_ui = package.loaded["ui.kit.toast"], package.loaded["ui.notify"]
  package.loaded["ui.notify"] = false
  package.loaded["ui.kit.toast"] = {
    open = function()
      return {}
    end,
  }
  notify_mod.setup({ popup = true })
  popup.clear()
  pc.run("absolute", { vim.fn.getcwd() .. "/" .. string.rep("long_dir_name/", 20) .. "file.lua" })
  local entry = popup.history()[#popup.history()]
  check(
    "feedback: a very long path is shortened to fit the command line",
    entry ~= nil and vim.fn.strdisplaywidth(entry.message) <= vim.o.columns - 1,
    entry and (vim.fn.strdisplaywidth(entry.message) .. " cols") or "no entry"
  )
  notify_mod.setup({ popup = false })
  package.loaded["ui.kit.toast"], package.loaded["ui.notify"] = saved_toast, saved_ui
  popup.clear()
end

-- ── pick_item(): switchable previews (Pickers.Item.previews) ────────────────
-- An item may carry `previews = { <mode> = { file/line | lines/ft } }`; every
-- engine then previews the current mode and a key switches it. State lives in
-- pickers.preview_modes; the engines are stubbed like in the block above.
do
  local pm = require("pickers.preview_modes")
  local items = {
    {
      text = "A",
      previews = {
        normal = { file = "/tmp/a.md", line = 7 },
        table = { lines = { "| x |", "| - |" }, ft = "markdown" },
      },
    },
    { text = "B", file = "/tmp/b.md" },
  }

  check(
    "preview_modes: no previews anywhere -> no state",
    pm.new({ items = { "a", { text = "b" } } }) == nil
  )
  local st = pm.new({ items = items })
  check("preview_modes: modes found on the items, normal first", st:label() == "[normal] table")
  check("preview_modes: normal resolves to file + line", st:spec(items[1]).line == 7)
  check("preview_modes: a plain `file` stands in for normal", st:spec(items[2]).file == "/tmp/b.md")
  check(
    "preview_modes: toggle moves to the next mode",
    st:toggle() == "table" and st:label() == "normal [table]"
  )
  check("preview_modes: table mode gives the lines", st:spec(items[1]).lines[1] == "| x |")
  check("preview_modes: an item without the mode has no spec", st:spec(items[2]) == nil)
  check("preview_modes: toggle wraps around", st:toggle() == "normal")
  check(
    "preview_modes: explicit order wins",
    pm.new({ items = items, preview_modes = { "table", "normal" } }):current() == "table"
  )
  check("preview_modes: key default", st.key == "<M-c>", st.key)
  -- The preview switch must not shadow an in-picker key of its own plugin
  -- (it used to be <M-t>, copy_project_root's key).
  do
    local clash
    for action, lhs in pairs(require("pickers.config.DEFAULTS").keys) do
      for _, k in ipairs(type(lhs) == "table" and lhs or { lhs }) do
        if type(k) == "string" and k:lower() == pm.DEFAULT_KEY:lower() then clash = action end
      end
    end
    check("preview_modes: default key collides with no in-picker key", clash == nil, clash)
  end
  st:toggle()
  st:reset()
  check("preview_modes: reset goes back to the first mode", st:current() == "normal")
  -- fzf-lua: the line is put in view by cutting the text, centred in the rows
  -- under the mode line; fzf's own scroll offset is never used.
  do
    local hundred = {}
    for i = 1, 100 do
      hundred[i] = "L" .. i
    end
    local out = vim.split(pm.fzf_text("M", { lines = hundred, line = 40 }, 21), "\n")
    -- 21 rows - 1 mode line = 20 rows of text; line 40 in the middle of them
    check(
      "preview_modes: fzf_text centres the line under the mode line",
      out[1] == "M  (from line 31)" and out[2] == "L31" and out[11] == "L40",
      out[1] .. " / " .. tostring(out[2])
    )
    local near = vim.split(pm.fzf_text("M", { lines = hundred, line = 5 }, 21), "\n")
    check(
      "preview_modes: fzf_text shows a line near the top from the top",
      near[1] == "M" and near[2] == "L1" and #near == 101
    )
    local tail = vim.split(pm.fzf_text("M", { lines = hundred, line = 99 }, 21), "\n")
    check(
      "preview_modes: fzf_text never leaves rows empty at the end",
      tail[1] == "M  (from line 81)" and tail[#tail] == "L100" and #tail == 21,
      tail[1]
    )
    local past = vim.split(pm.fzf_text("M", { lines = { "a", "b" }, line = 120 }, 21), "\n")
    check(
      "preview_modes: fzf_text with a line past a short text shows all of it",
      vim.deep_equal(past, { "M", "a", "b" })
    )
    local dflt = vim.split(pm.fzf_text("M", { lines = hundred, line = 50 }), "\n")
    check(
      "preview_modes: fzf_text without a height assumes the default",
      dflt[1]
        == string.format(
          "M  (from line %d)",
          50 - math.floor((pm.FZF_DEFAULT_HEIGHT - pm.FZF_HEADER_LINES - 1) / 2)
        ),
      dflt[1]
    )
    check("preview_modes: fzf_text of nothing", pm.fzf_text("M", nil, 10) == "M\n")
  end
  -- telescope/snacks: put a line of the window's buffer in view, clamped
  do
    local b = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(b, 0, -1, false, { "1", "2", "3", "4", "5", "6" })
    local w = vim.api.nvim_get_current_win()
    local before = vim.api.nvim_win_get_buf(w)
    vim.api.nvim_win_set_buf(w, b)
    pm.show_line(w, 4)
    local at4 = vim.api.nvim_win_get_cursor(w)[1]
    pm.show_line(w, 120)
    local clamped = vim.api.nvim_win_get_cursor(w)[1]
    pm.show_line(w, nil)
    check(
      "preview_modes: show_line moves the cursor, past the end to the last line",
      at4 == 4 and clamped == 6 and vim.api.nvim_win_get_cursor(w)[1] == 6
    )
    vim.api.nvim_win_set_buf(w, before)
  end
  check(
    "preview_modes: snacks key",
    pm.snacks_key("<M-t>") == "<a-t>" and pm.snacks_key("<C-p>") == "<c-p>"
  )
  check(
    "preview_modes: fzf key",
    pm.fzf_key("<M-t>") == "alt-t" and pm.fzf_key("<C-p>") == "ctrl-p"
  )
  check(
    "preview_modes: fzf key names",
    pm.fzf_key("<CR>") == "enter"
      and pm.fzf_key("<S-Tab>") == "shift-tab"
      and pm.fzf_key("<M-CR>") == "alt-enter"
  )
  check("preview_modes: as_text of lines", pm.as_text({ lines = { "a", "b" } }) == "a\nb")
  check(
    "preview_modes: as_text tolerates non-strings",
    pm.as_text({ lines = { 1, "b" } }) == "1\nb"
  )
  check("preview_modes: as_text of nothing", pm.as_text(nil) == "")

  -- telescope: custom previewer + a key mapped on the prompt
  local prev = {}
  for _, k in ipairs({
    "telescope.builtin",
    "telescope.pickers",
    "telescope.finders",
    "telescope.config",
    "telescope.actions",
    "telescope.actions.state",
    "telescope.previewers",
    "telescope.previewers.utils",
  }) do
    prev[k] = package.loaded[k]
  end
  local captured, mapped, refreshed, made, highlighted = nil, {}, 0, {}, nil
  package.loaded["telescope.builtin"] = {}
  package.loaded["telescope.pickers"] = {
    new = function(_, o)
      captured = o
      return {
        find = function()
          o.attach_mappings(0, function(modes_, key, fn)
            mapped[key] = { modes = modes_, fn = fn }
          end)
        end,
      }
    end,
  }
  package.loaded["telescope.finders"] = {
    new_table = function(o)
      return o
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      generic_sorter = function()
        return "sorter"
      end,
      file_previewer = function()
        return "file_previewer"
      end,
      buffer_previewer_maker = function(path, bufnr, o)
        made = { path = path, bufnr = bufnr, o = o }
      end,
    },
  }
  package.loaded["telescope.actions"] =
    { select_default = { replace = function() end }, close = function() end }
  package.loaded["telescope.actions.state"] = {
    get_current_picker = function()
      return {
        refresh_previewer = function()
          refreshed = refreshed + 1
        end,
      }
    end,
    get_selected_entry = function()
      return nil
    end,
  }
  package.loaded["telescope.previewers"] = {
    new_buffer_previewer = function(o)
      return o
    end,
  }
  package.loaded["telescope.previewers.utils"] = {
    highlighter = function(_, ft)
      highlighted = ft
    end,
  }
  package.loaded["pickers.engines.telescope"] = nil
  local tel = require("pickers.engines.telescope")

  tel.pick_item({ items = items, prompt = "Tables", on_select = function() end })
  check(
    "pick_item/telescope: previews -> a custom previewer, not the file one",
    type(captured.previewer) == "table"
  )
  check(
    "pick_item/telescope: the toggle key is mapped in insert and normal",
    mapped["<M-c>"] and #mapped["<M-c>"].modes == 2
  )
  local previewer = captured.previewer
  check("pick_item/telescope: title shows the modes", previewer.dyn_title() == "[normal] table")
  check(
    "pick_item/telescope: buffer cache name contains the mode",
    previewer.get_buffer_by_name(nil, { value = items[1] })
      ~= (function()
        mapped["<M-c>"].fn(0)
        return previewer.get_buffer_by_name(nil, { value = items[1] })
      end)()
  )
  check("pick_item/telescope: the toggle refreshed the previewer", refreshed == 1)
  local fake =
    { state = { bufnr = vim.api.nvim_create_buf(false, true), winid = 0, bufname = "x" } }
  previewer.define_preview(fake, { value = items[1] })
  check(
    "pick_item/telescope: table mode writes the lines into the preview buffer",
    vim.api.nvim_buf_get_lines(fake.state.bufnr, 0, -1, false)[1] == "| x |"
      and highlighted == "markdown"
  )
  mapped["<M-c>"].fn(0)
  previewer.define_preview(fake, { value = items[1] })
  check(
    "pick_item/telescope: normal mode hands the file to telescope's buffer maker",
    made.path == "/tmp/a.md" and made.bufnr == fake.state.bufnr
  )
  -- a `lines` spec with a `line`: the preview window shows that line, not the top
  do
    local twin = vim.api.nvim_get_current_win()
    local tbuf = vim.api.nvim_create_buf(false, true)
    local before = vim.api.nvim_win_get_buf(twin)
    vim.api.nvim_win_set_buf(twin, tbuf)
    local lfake = { state = { bufnr = tbuf, winid = twin, bufname = "y" } }
    previewer.define_preview(lfake, {
      value = {
        text = "L",
        previews = { normal = { lines = { "a", "b", "c", "d", "e" }, line = 4 } },
      },
    })
    check(
      "pick_item/telescope: a `lines` spec puts its line in view",
      vim.api.nvim_win_get_cursor(twin)[1] == 4,
      vim.api.nvim_win_get_cursor(twin)[1]
    )
    vim.api.nvim_win_set_buf(twin, before)
  end

  package.loaded["pickers.engines.telescope"] = nil
  for k, v in pairs(prev) do
    package.loaded[k] = v
  end

  -- snacks: preview function + action + key
  local prev_snacks = package.loaded["snacks.picker"]
  local sel
  package.loaded["snacks.picker"] = {
    get = function()
      return {}
    end,
    select = function(_, o, _)
      sel = o
    end,
  }
  package.loaded["pickers.engines.snacks"] = nil
  local sn = require("pickers.engines.snacks")
  sn.pick_item({ items = items, prompt = "Tables", on_select = function() end })
  check(
    "pick_item/snacks: preview function + toggle action installed",
    type(sel.snacks.preview) == "function"
      and type(sel.snacks.actions.pickers_toggle_preview_mode) == "function"
  )
  check(
    "pick_item/snacks: key bound on input and list",
    sel.snacks.win.input.keys["<a-c>"] ~= nil and sel.snacks.win.list.keys["<a-c>"] ~= nil
  )
  local set, title, refreshed_snacks = nil, nil, 0
  local ctx = {
    item = { item = items[1] },
    preview = {
      reset = function() end,
      set_lines = function(_, lines)
        set = lines
      end,
      highlight = function() end,
      set_title = function(_, t)
        title = t
      end,
      refresh = function()
        refreshed_snacks = refreshed_snacks + 1
      end,
    },
  }
  sel.snacks.actions.pickers_toggle_preview_mode({ preview = ctx.preview })
  check("pick_item/snacks: toggling refreshes the preview", refreshed_snacks == 1)
  sel.snacks.preview(ctx)
  check(
    "pick_item/snacks: table mode sets the lines and the title",
    set[1] == "| x |" and title == "normal [table]"
  )
  -- file mode: the preview module shows the file, the line is put in view by the engine
  local prev_sp = package.loaded["snacks.picker.preview"]
  local file_shown
  package.loaded["snacks.picker.preview"] = {
    file = function(proxy)
      file_shown = proxy.item.file
    end,
  }
  local sbuf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(sbuf, 0, -1, false, { "1", "2", "3", "4", "5" })
  local swin = vim.api.nvim_get_current_win()
  local prev_sbuf = vim.api.nvim_win_get_buf(swin)
  vim.api.nvim_win_set_buf(swin, sbuf)
  sel.snacks.actions.pickers_toggle_preview_mode({ preview = ctx.preview }) -- back to "normal"
  ctx.preview.win = { win = swin }
  ctx.item = { item = { text = "F", previews = { normal = { file = "some/file.lua", line = 4 } } } }
  sel.snacks.preview(ctx)
  check(
    "pick_item/snacks: file mode shows the file and puts the line in view",
    file_shown == "some/file.lua" and vim.api.nvim_win_get_cursor(swin)[1] == 4
  )
  -- a `lines` spec with a `line` (the stub's set_lines leaves the 5-line buffer in place)
  vim.api.nvim_win_set_cursor(swin, { 1, 0 })
  ctx.item = { item = { text = "G", previews = { normal = { lines = { "x" }, line = 3 } } } }
  sel.snacks.preview(ctx)
  check(
    "pick_item/snacks: a `lines` spec puts its line in view",
    vim.api.nvim_win_get_cursor(swin)[1] == 3,
    vim.api.nvim_win_get_cursor(swin)[1]
  )
  check(
    "pick_item/snacks: the select layout shows the preview",
    sel.snacks.layout.preset == "select" and next(sel.snacks.layout.hidden) == nil
  )
  vim.api.nvim_win_set_buf(swin, prev_sbuf)
  package.loaded["snacks.picker.preview"] = prev_sp
  package.loaded["snacks.picker"] = prev_snacks
  package.loaded["pickers.engines.snacks"] = nil

  -- fzf-lua: index field, preview text, toggle action with a refresh
  local prev_fzf = package.loaded["fzf-lua"]
  local fz
  package.loaded["fzf-lua"] = {
    fzf_exec = function(lines, o)
      fz = { lines = lines, o = o }
    end,
  }
  package.loaded["pickers.engines.fzf"] = nil
  local fzf_engine = require("pickers.engines.fzf")
  local picked
  fzf_engine.pick_item({
    items = items,
    prompt = "Tables",
    on_select = function(i)
      picked = i
    end,
  })
  check(
    "pick_item/fzf: hidden index field after the text",
    fz.lines[1] == "A\t1" and fz.lines[2] == "B\t2",
    vim.inspect(fz.lines)
  )
  -- The mode lives in Lua only. fzf's scroll offset is fixed per process and
  -- fzf-lua's resize/flex/fullscreen handling resets it, so it must not carry
  -- the mode's line (no field reference, no change-preview-window on toggle):
  -- only the mode line is kept as a fixed header.
  check(
    "pick_item/fzf: the preview offset only pins the mode line",
    fz.o.preview_offset == "~1",
    tostring(fz.o.preview_offset)
  )
  check(
    "pick_item/fzf: a file that cannot be read says so under the mode line",
    vim.startswith(fz.o.preview({ "B\t2" }) or "", "[normal] table\ncould not read ")
  )
  local act = fz.o.actions["alt-c"]
  check(
    "pick_item/fzf: toggle is silent, refreshes and leaves fzf's preview window alone",
    act.exec_silent == true and act.postfix == "refresh-preview",
    tostring(act.postfix)
  )
  act.fn()
  check(
    "pick_item/fzf: after the toggle the preview shows the table lines",
    fz.o.preview({ "A\t1" }) == "normal [table]\n| x |\n| - |"
  )
  -- `:FzfLua resume` restarts fzf with the same closures; the new window starts in mode 1
  local on_create_buf = vim.api.nvim_get_current_buf()
  fz.o.winopts.on_create()
  pcall(vim.keymap.del, "t", "<Esc>", { buffer = on_create_buf })
  pcall(vim.keymap.del, "n", "<Esc>", { buffer = on_create_buf })
  check(
    "pick_item/fzf: a (re)started window starts in the first mode",
    vim.startswith(fz.o.preview({ "A\t1" }) or "", "[normal] table\n")
  )
  fz.o.actions["default"]({ "A\t1" })
  check("pick_item/fzf: on_select gets the exact original item", picked == items[1])

  -- the preview text starts near the spec's line; an item text may hold a TAB
  local long = {}
  for i = 1, 100 do
    long[i] = "L" .. i
  end
  fzf_engine.pick_item({
    items = { { text = "a\tb", previews = { normal = { lines = long, line = 40 } } } },
    prompt = "Tab",
    on_select = function() end,
  })
  check(
    "pick_item/fzf: the index is read from the end of the line",
    fz.lines[1] == "a\tb\t1",
    vim.inspect(fz.lines)
  )
  local shown = vim.split(fz.o.preview({ fz.lines[1] }, 21) or "", "\n")
  check(
    "pick_item/fzf: an item text with a TAB still previews, its line centred",
    shown[1] == "[normal]  (from line 31)" and shown[11] == "L40",
    shown[1] .. " / " .. tostring(shown[11])
  )
  package.loaded["fzf-lua"] = prev_fzf
  package.loaded["pickers.engines.fzf"] = nil
end

-- ── config — lib.lua.config.new: what the store guarantees ──────────────────
do
  local config = require("pickers.config")
  local DEFAULTS = require("pickers.config.DEFAULTS")
  local warned = {}
  local real_notify = vim.notify
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.notify = function(message)
    warned[#warned + 1] = tostring(message)
  end
  local function warned_text()
    return table.concat(warned, "\n")
  end

  config.reset()
  local cfg = config.get()
  check(
    "store: get() before apply() is the defaults",
    cfg.engine == "auto" and cfg.find.hidden == true
  )

  -- nothing of the live config is a table of DEFAULTS
  check("store: keys is a copy", cfg.keys ~= DEFAULTS.keys)
  check(
    "store: a list inside is a copy too",
    cfg.keys.open_background ~= DEFAULTS.keys.open_background
  )
  check("store: tab groups are copies", cfg.tabs.groups.default ~= DEFAULTS.tabs.groups.default)
  check("store: depth_aliases is a copy", cfg.depth_aliases ~= DEFAULTS.depth_aliases)

  -- a module that took a table once keeps seeing the current values (`stable`)
  local keys_before = cfg.keys
  config.apply({ keys = { split = "<C-x>" } })
  check("store: the config table stays the same table", config.get() == cfg)
  check(
    "store: so does a section of it, with the new value",
    config.get().keys == keys_before and keys_before.split == "<C-x>"
  )

  -- a later call replaces the whole collections list, and mappings
  config.apply({ collections = { { name = "one", dir = "/tmp/one" } } })
  config.apply({ collections = { { name = "two", dir = "/tmp/two" } } })
  check(
    "store: collections of a later call replace the earlier",
    #config.get().collections == 1 and config.get().collections[1].name == "two"
  )
  config.apply({ mappings = { a = { lhs = "<leader>a" } } })
  config.apply({ mappings = { b = { lhs = "<leader>b" } } })
  check(
    "store: mappings of a later call replace the earlier",
    config.get().mappings.a == nil and config.get().mappings.b ~= nil
  )

  -- the entries of tabs.groups and depth_aliases merge one by one
  config.apply({ tabs = { groups = { git = false } } })
  config.apply({ tabs = { groups = { mine = { "cwd files" } } } })
  check(
    "store: a group set to false stays removed after a later call, the new one is added",
    config.get().tabs.groups.git == nil
      and config.get().tabs.groups.mine ~= nil
      and config.get().tabs.groups.default ~= nil
  )
  local seen_alias = function() end
  config.apply({ depth_aliases = { mine = seen_alias, other = "not a function" } })
  check(
    "store: a function under a name is an alias and the defaults stay",
    config.get().depth_aliases.mine == seen_alias
      and type(config.get().depth_aliases.git) == "function"
  )
  check("store: a non-function entry is dropped", config.get().depth_aliases.other == nil)
  check(
    "store: and reported",
    vim.iter(config.issues()):any(function(line)
      return line:find("depth_aliases.other", 1, true) ~= nil
    end)
  )

  -- what is wrong is said, with a hint, and costs only that option
  warned = {}
  config.apply({
    smart = { limmit = 5, timeout = 10 },
    engien = "fzf",
    quickfix = { preview = { height = 0 } },
  })
  local text = warned_text()
  check(
    "store: an unknown nested key is reported with the nearest known one",
    text:find("smart.limmit", 1, true) and text:find("smart.limit", 1, true) ~= nil,
    text
  )
  check("store: an unknown top-level key is reported", text:find("engien", 1, true) ~= nil, text)
  check(
    "store: a value below its bound is reported",
    text:find("quickfix.preview.height", 1, true) ~= nil,
    text
  )
  check(
    "store: the valid sibling of a rejected key is applied",
    config.get().smart.timeout == 10 and config.get().quickfix.preview.height == 12
  )

  -- reset() is a fresh start
  config.reset()
  check(
    "store: reset() drops everything the calls added",
    config.get().collections[1] == nil
      and config.get().keys.split == "<C-s>"
      and config.get().tabs.groups.git ~= nil
  )
  check("store: and the issues", #config.issues() == 0)

  vim.notify = real_notify
  config.apply({ engine = "auto", find = { hidden = true } })
end

-- ── pickers.smart.search — one listing per root, filtered per keystroke ─────
do
  package.loaded["pickers.smart.search"] = nil
  vim.g.pickers_smart_listing = nil
  local search = require("pickers.smart.search")
  check("listing: on by default", search.LISTING == true)
  local fd_exe = search.find_tool({ "fd", "fdfind" })
  local helper = require("lib.nvim.fs.helper")
  helper.configure(false)

  -- the pattern: what fd matches, or nil when only a regex can answer
  check("fd_pattern: plain text, smart-case off", search.fd_pattern("init.l") == "init.l")
  local up, up_ci = search.fd_pattern("Init")
  check("fd_pattern: an upper-case letter is case-sensitive", up == "Init" and up_ci == false)
  check("fd_pattern: '-' and '%' are escaped", search.fd_pattern("a-b%") == "a%-b%%")
  for _, q in ipairs({ "a*", "[ab]", "x|y", "^a", "a$", "a/b", "a+", "(a)", "a?", "a{2}", "a\\d" }) do
    check("fd_pattern: '" .. q .. "' needs fd", search.fd_pattern(q) == nil)
  end

  local tmp = vim.fs.normalize(vim.fn.tempname()) .. "_pick"
  for _, rel in ipairs({
    "init.lua",
    "lua/mod/init.lua",
    "lua/mod/Init.md",
    "docs/a-b.txt",
    "docs/initial.txt",
    ".hidden/init.lua",
    "skip/init.lua",
    "deep/x/y/z/init-x.lua",
  }) do
    local path = tmp .. "/" .. rel
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    vim.fn.writefile({ "x" }, path, "b")
  end
  local function paths(list)
    local out = {}
    for _, f in ipairs(list) do
      out[#out + 1] = f.path
    end
    table.sort(out)
    return table.concat(out, ",")
  end

  if not fd_exe then
    print("  n/a  listing vs fd: fd not installed")
  else
    -- rg off: the files half alone
    local find_tool = search.find_tool
    search.find_tool = function(names)
      if names == "rg" then return nil end
      return find_tool(names)
    end
    for _, find in ipairs({
      {},
      { hidden = true },
      { hidden = true, exclude = { "skip" } },
      { no_ignore = true, exclude = { "*.txt" } },
    }) do
      for _, q in ipairs({ "", "init", "Init", "init.l", "a-b", "nothing", "init-x" }) do
        search.LISTING = false
        local by_fd = paths((search.collect({ roots = { tmp }, query = q, find = find })))
        search.LISTING = true
        local by_list, _, probs = search.collect({ roots = { tmp }, query = q, find = find })
        check(
          ("listing: %q %s gives what fd gives"):format(q, vim.inspect(find, { newline = "" })),
          paths(by_list) == by_fd and #probs == 0,
          paths(by_list) .. " vs " .. by_fd
        )
      end
    end
    -- a root reached through a link: fd may print the resolved path (macOS: /var is /private/var)
    local link = tmp .. "_link"
    if
      pcall(vim.uv.fs_symlink, tmp, link, { dir = true, junction = true }) and vim.uv.fs_lstat(link)
    then
      search.LISTING = false
      local via_fd = paths((search.collect({ roots = { link }, query = "init", find = {} })))
      search.LISTING = true
      search.clear_listings()
      local via_list = paths((search.collect({ roots = { link }, query = "init", find = {} })))
      check(
        "listing: a linked root gives what fd gives",
        via_list == via_fd and via_list ~= "",
        via_list .. " vs " .. via_fd
      )
      os.remove(link)
      vim.fn.delete(link, "d")
    else
      print("  n/a  listing through a linked root: no symlink or junction allowed")
    end

    -- a regex query still goes to fd
    search.LISTING = false
    local rx_fd = paths((search.collect({ roots = { tmp }, query = "^init\\.", find = {} })))
    search.LISTING = true
    local rx = paths((search.collect({ roots = { tmp }, query = "^init\\.", find = {} })))
    check(
      "listing: a regex query is answered by fd",
      rx == rx_fd and rx ~= "",
      rx .. " vs " .. rx_fd
    )
    search.find_tool = find_tool

    -- one listing serves every keystroke: a file made later is not seen until the list is old
    search.clear_listings()
    search.prefetch({ tmp }, {})
    search.collect({ roots = { tmp }, query = "", find = {} })
    vim.fn.writefile({ "x" }, tmp .. "/later_init.lua", "b")
    local again = search.collect({ roots = { tmp }, query = "later", find = {} })
    check("listing: reused while fresh", #again == 0)
    local ttl = search.LIST_TTL_MS
    search.LIST_TTL_MS = 0
    local fresh = search.collect({ roots = { tmp }, query = "later", find = {} })
    check("listing: listed again once old", #fresh == 1)
    search.LIST_TTL_MS = ttl
  end

  helper.configure(nil)
  search.clear_listings()
  vim.fn.delete(tmp, "rf")
  vim.g.pickers_smart_listing = false
  package.loaded["pickers.smart.search"] = nil
end

-- ── async search: the editor never waits for rg/fd, the newest search wins ──
do
  for _, name in ipairs({
    "pickers.smart.search",
    "pickers.filegrep",
    "pickers.smart",
    "pickers.smart.live",
  }) do
    package.loaded[name] = nil
  end
  local search = require("pickers.smart.search")
  local smart = require("pickers.smart")
  local filegrep = require("pickers.filegrep")
  local live_mod = require("pickers.smart.live")
  local orig_system, orig_find, orig_shim = vim.system, search.find_tool, search.is_cmd_shim
  local orig_listing, orig_collect = search.listing, search.collect
  search.find_tool = function(names)
    return type(names) == "table" and names[1] or names
  end
  search.is_cmd_shim = function()
    return false
  end
  search.LISTING = false -- fd per query: a process the test controls
  filegrep.clear_cache()

  -- Processes that exit only when the test says so; `wait()` raises.
  local procs = {}
  vim.system = function(cmd, _, on_exit)
    local p = { cmd = cmd, on_exit = on_exit, killed = false }
    p.wait = function()
      error("vim.system():wait() blocks the editor", 2)
    end
    p.kill = function(self)
      self.killed = true
    end
    procs[#procs + 1] = p
    return p
  end
  ---Let `p` exit with `stdout`; a killed one exits by signal, as libuv reports it.
  local function finish(p, stdout)
    if p.killed then
      p.on_exit({ code = 0, signal = 15, stdout = "" })
    else
      p.on_exit({ code = 0, signal = 0, stdout = stdout })
    end
  end
  local function drain(cond)
    vim.wait(2000, cond, 5)
  end
  local opts = { roots = { "/r" }, find = {} }

  -- query_async returns while fd/rg run; the result follows on the callback
  local got
  smart.query_async("needle", opts, function(items, problems)
    got = { items = items, problems = problems }
  end)
  check(
    "async: query_async returns before fd exits",
    got == nil and #procs == 1 and program(procs[1].cmd) == "fd"
  )
  finish(procs[1], "src/needle.lua\n")
  drain(function()
    return #procs == 2
  end)
  check(
    "async: rg starts once fd has exited",
    #procs == 2 and program(procs[2].cmd) == "rg" and got == nil
  )
  finish(procs[2], "a.txt:1:1:needle here\n")
  drain(function()
    return got ~= nil
  end)
  check(
    "async: the result arrives on the callback",
    got ~= nil and #got.items == 2 and #got.problems == 0
  )

  -- the newest search wins: an older one is cancelled, killed, and its late exit changes nothing
  procs = {}
  local runner = live_mod.new(nil, opts, 0)
  local first, second = "pending", "pending"
  runner:run("old", function(items)
    first = items
  end)
  runner:run("new", function(items)
    second = items
  end)
  check("live: a newer search hands the older one nil", first == nil)
  check("live: the older search's process is killed", procs[1] ~= nil and procs[1].killed)
  finish(procs[1], "old.lua\n")
  finish(procs[2], "new.lua\n")
  drain(function()
    return #procs == 3
  end)
  finish(procs[3], "")
  drain(function()
    return second ~= "pending"
  end)
  check(
    "live: only the newest search's result is shown",
    type(second) == "table" and #second == 1 and second[1].path == "new.lua",
    vim.inspect(second)
  )
  check("live: the cancelled search starts nothing after its kill", #procs == 3)
  check("live: the older callback is not called again", first == nil)

  -- a core that cannot stop its search: its late result is still dropped
  local late, shown = {}, {}
  local r2 = live_mod.new(nil, opts, 0)
  r2.core = {
    query_async = function(q, _, cb)
      late[q] = cb
      return { cancel = function() end }
    end,
  }
  for _, q in ipairs({ "a", "b" }) do
    r2:run(q, function(items)
      shown[#shown + 1] = q .. ":" .. (items and #items or "nil")
    end)
  end
  late.b({ {}, {} }, {})
  late.a({ {} }, {})
  check(
    "live: a late result of an older search is dropped",
    table.concat(shown, ",") == "a:nil,b:2",
    table.concat(shown, ",")
  )

  -- keystrokes inside the debounce start one search, for the last of them
  local started, last
  local r3 = live_mod.new(nil, opts, 20)
  r3.core = {
    query_async = function(q, _, cb)
      started = (started or 0) + 1
      vim.schedule(function()
        cb({ { path = q } }, {})
      end)
      return { cancel = function() end }
    end,
  }
  r3:run("a", function() end)
  r3:run("ab", function() end)
  r3:run("abc", function(items)
    last = items
  end)
  check("live: nothing starts before the debounce", started == nil)
  drain(function()
    return last ~= nil
  end)
  check(
    "live: keystrokes inside the debounce start one search",
    started == 1 and last ~= nil and last[1].path == "abc"
  )

  -- a cancelled filegrep run is not memoised: the next search runs rg again
  procs = {}
  filegrep.clear_cache()
  local answered = false
  local job = filegrep.query_async("grep=foo", opts, function()
    answered = true
  end)
  check("filegrep async: rg runs for grep=", #procs == 1 and program(procs[1].cmd) == "rg")
  job:cancel()
  check("filegrep async: cancel kills rg", procs[1].killed)
  finish(procs[1], "")
  vim.wait(50)
  check("filegrep async: a cancelled job does not answer", not answered)
  local fresh
  filegrep.query_async("grep=foo", opts, function(items)
    fresh = items
  end)
  check("filegrep async: a cancelled run is not memoised", #procs == 2)
  finish(procs[2], "b.txt:2:1:foo\n")
  drain(function()
    return fresh ~= nil
  end)
  check("filegrep async: the new run's result", fresh ~= nil and #fresh == 1)

  -- error paths reach the callback instead of leaving a picker waiting
  vim.system = function()
    error("ENOENT: no such program")
  end
  local res
  filegrep.query_async("grep=bar", opts, function(items, problems)
    res = { items = items, problems = problems }
  end)
  drain(function()
    return res ~= nil
  end)
  check(
    "async: a program that cannot start is reported",
    res ~= nil and #res.items == 0 and (res.problems[1] or ""):find("failed to run") ~= nil
  )
  search.collect = function()
    error("boom")
  end
  local crashed
  smart.query_async("x", opts, function(items, problems)
    crashed = { items = items, problems = problems }
  end)
  drain(function()
    return crashed ~= nil
  end)
  check(
    "async: an error in the core reaches the callback as a problem",
    crashed ~= nil and #crashed.items == 0 and (crashed.problems[1] or ""):find("boom") ~= nil
  )
  search.collect = orig_collect

  -- a listing still on its way suspends the job, not the editor
  vim.system = function(cmd, _, on_exit)
    local p = { cmd = cmd, on_exit = on_exit, killed = false }
    p.wait = function()
      error("vim.system():wait() blocks the editor", 2)
    end
    p.kill = function(self)
      self.killed = true
    end
    procs[#procs + 1] = p
    return p
  end
  procs = {}
  search.LISTING = true
  local entry = {
    root = "/r",
    rels = { "src/needle.lua" },
    names = { "needle.lua" },
    lower = { "needle.lua" },
    done = false,
    ok = false,
    waiters = {},
  }
  search.listing = function()
    return entry
  end
  local lgot
  smart.query_async("needle", opts, function(items)
    lgot = items
  end)
  check("async: a listing on its way suspends the job", lgot == nil and #procs == 0)
  entry.done, entry.ok = true, true
  for _, wake in ipairs(entry.waiters) do
    wake()
  end
  drain(function()
    return #procs == 1
  end)
  check("async: rg starts once the listing is done", #procs == 1 and program(procs[1].cmd) == "rg")
  finish(procs[1], "")
  drain(function()
    return lgot ~= nil
  end)
  check("async: the listed file is in the result", lgot ~= nil and #lgot == 1)

  -- An autocommand runs like this since Neovim 0.13. Before, it had a coroutine of its own; `gsub`
  -- calls its callback in the running one on every version.
  local smart_job = require("pickers.smart.job")
  local cgot
  smart_job.start(function()
    local value
    local ok, err = pcall(string.gsub, "x", "x", function()
      value = smart_job.await(function(done)
        vim.schedule(function()
          done("answer")
        end)
      end, 1000)
    end)
    return { ok = ok, err = err, value = value }
  end, function(result)
    cgot = result
  end)
  drain(function()
    return cgot ~= nil
  end)
  check(
    "async: a wait below a C function in a job blocks instead of raising",
    cgot ~= nil and cgot.ok and cgot.value == "answer",
    cgot and tostring(cgot.err)
  )

  vim.system = orig_system
  search.find_tool, search.is_cmd_shim = orig_find, orig_shim
  search.listing = orig_listing
  search.LISTING = false
  filegrep.clear_cache()
  for _, name in ipairs({
    "pickers.smart.search",
    "pickers.filegrep",
    "pickers.smart",
    "pickers.smart.live",
  }) do
    package.loaded[name] = nil
  end
end

-- ── Summary ─────────────────────────────────────────────────────────────────
print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
