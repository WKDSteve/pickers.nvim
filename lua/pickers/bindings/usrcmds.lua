---@module 'pickers.bindings.usrcmds'
---@brief Built-in compat user-commands (registered when usercmds.enable = true).
---@description
---   :DirPicker [nav]  :FindInFolder  :FindConfig  :GrepConfig
---   :LiveGrep  :AllDrives  :AllDrivesGrep  :FindOnSystem
---   :RepoFiles [repo]  :RepoGrep [repo]
---   :FileGrep [query]  :FileGrepConfig [query]
---   :PickersRepeat  :PickersScopes  :PickersResume
---
--- :RepoFiles/:RepoGrep accept an optional repo-name argument (tab-completed
--- from REPOS_DIR) that jumps straight into files/grep for that repo, skipping
--- the interactive repo picker.
---
--- A user-defined collection (pickers.bindings.collections) gets the same
--- arg-less :{PascalName}Files/Grep/Smart compat commands for free -- see
--- docs/collections.md. Add a `resolve`/`complete` pair like
--- pickers.sources.repos' own if a particular collection also wants a
--- direct-jump-by-name command.
---
--- :PickersRepeat reopens the most recently dispatched :Pickers action (same
--- resolved scope/root, same action) without re-resolving through any
--- interactive sub-picker in between -- see pickers.last.
---
--- :PickersScopes lists every scope :Pickers can resolve -- built-ins (with a
--- one-line description) plus every user-defined collection (with its root
--- dir) -- without opening the interactive scope picker.
---
--- :PickersResume reopens the last picker with its last query, i.e. the
--- engine's own native resume/history-of-open-pickers feature -- a thin
--- wrapper over pickers.builtins.run("resume"). Distinct from :PickersRepeat
--- (which replays pickers.nvim's own last resolved scope/action, not the
--- engine's session history). fzf-lua has no resume concept, so this is a
--- documented no-op notify.warn there -- see docs/builtins.md.

local util = require("pickers.bindings.util")
local usercmd, complete_none = util.usercmd, util.complete_none
local notify = require("lib.nvim.notify").create("[pickers]")

local M = {}

---Run :RepoFiles/:RepoGrep, resolving `name` directly when given, falling
---back to the interactive repo picker otherwise.
---@internal
---@param name   string|nil
---@param action  "files"|"grep"
local function run_repo_action(name, action)
  if not name or name == "" then
    require("pickers.command").handle({ fargs = { "repos", action } })
    return
  end

  local cfg = require("pickers.config").get()
  local path = require("pickers.sources.repos").resolve(cfg, name)
  if not path then
    notify.error("Repo not found under REPOS_DIR: " .. name)
    return
  end

  local engine_mod = require("pickers.engines").load()
  if not engine_mod then return end

  local action_mod = require("pickers.actions." .. action)
  action_mod.run({ roots = { path }, prompt = name .. "> " }, engine_mod)
end

---Completion for the repo-name argument of :RepoFiles / :RepoGrep.
---@internal
---@param arglead string
---@return string[]
local function complete_repo(arglead)
  return require("pickers.sources.repos").complete(arglead)
end

local BASE_SCOPE_DESC = {
  cwd = "vim.uv.cwd()",
  config = "stdpath('config')",
  folder = "interactively picked directory",
  repos = "one repo picked from repos_dir",
  system = "systemwide fd search (prompts for query)",
  drives = "all mount points / drive letters",
  dir = "depth / alias / explicit-path navigation",
}

---Print every scope :Pickers can resolve: built-ins (with a one-line
---description) plus every user-defined collection (with its root dir).
---@internal
local function list_scopes()
  local cfg = require("pickers.config").get()
  local lines = { "Built-in scopes:" }

  local scope_picker = require("pickers.ui.scope_picker")
  for _, name in ipairs(scope_picker.list()) do
    if BASE_SCOPE_DESC[name] then
      lines[#lines + 1] = string.format("  %-10s %s", name, BASE_SCOPE_DESC[name])
    end
  end

  if #cfg.collections > 0 then
    lines[#lines + 1] = "Collections:"
    for _, coll in ipairs(cfg.collections) do
      lines[#lines + 1] = string.format("  %-10s %s", coll.name, coll.dir)
    end
  end

  notify.info(table.concat(lines, "\n"))
end

---Register all built-in compat user-commands listed in the module @description.
function M.register()
  usercmd(
    "DirPicker",
    function(opts)
      local fargs = { "dir" }
      for _, a in ipairs(opts.fargs) do
        fargs[#fargs + 1] = a
      end
      require("pickers.command").handle({ fargs = fargs })
    end,
    "[pickers compat] :DirPicker [nav] → :Pickers dir [nav]",
    "*",
    require("pickers.command.composer").complete_dir_nav
  )

  usercmd("FindConfig", function(_)
    require("pickers.command").handle({ fargs = { "config", "files" } })
  end, "[pickers compat] :FindConfig → :Pickers config files", "?", complete_none)

  usercmd("GrepConfig", function(_)
    require("pickers.command").handle({ fargs = { "config", "grep" } })
  end, "[pickers compat] :GrepConfig → :Pickers config grep", "?", complete_none)

  usercmd("FindInFolder", function(_)
    require("pickers.command").handle({ fargs = { "folder", "files" } })
  end, "[pickers compat] :FindInFolder → :Pickers folder files", "*", complete_none)

  usercmd("LiveGrep", function(_)
    require("pickers.command").handle({ fargs = { "cwd", "grep" } })
  end, "[pickers compat] :LiveGrep → :Pickers cwd grep", "?", complete_none)

  usercmd("AllDrives", function(_)
    require("pickers.command").handle({ fargs = { "drives", "files" } })
  end, "[pickers compat] :AllDrives → :Pickers drives files", "?", complete_none)

  usercmd("AllDrivesGrep", function(_)
    require("pickers.command").handle({ fargs = { "drives", "grep" } })
  end, "[pickers compat] :AllDrivesGrep → :Pickers drives grep", "?", complete_none)

  usercmd("FindOnSystem", function(_)
    require("pickers.command").handle({ fargs = { "system", "files" } })
  end, "[pickers compat] :FindOnSystem → :Pickers system files", "?", complete_none)

  usercmd(
    "RepoFiles",
    function(opts)
      run_repo_action(opts.fargs[1], "files")
    end,
    "[pickers] :RepoFiles [repo] — pick repo (or jump to [repo]), then find files",
    "?",
    complete_repo
  )

  usercmd(
    "RepoGrep",
    function(opts)
      run_repo_action(opts.fargs[1], "grep")
    end,
    "[pickers] :RepoGrep [repo] — pick repo (or jump to [repo]), then live grep",
    "?",
    complete_repo
  )

  -- Files picker with a `grep=<pattern>` content filter; the optional argument
  -- seeds the prompt, e.g. `:FileGrep akronyms grep=NWBC`.
  -- `opts.args` (the text as typed), not `fargs`: f-args splitting collapses runs
  -- of spaces and eats backslashes, which would change a quoted grep= value.
  usercmd("FileGrep", function(opts)
    require("pickers.command").handle({
      fargs = { "cwd", "filegrep" },
      query = vim.trim(opts.args or ""),
    })
  end, "[pickers] :FileGrep [query] → :Pickers cwd filegrep (query seeds the prompt)", "*")

  usercmd("FileGrepConfig", function(opts)
    require("pickers.command").handle({
      fargs = { "config", "filegrep" },
      query = vim.trim(opts.args or ""),
    })
  end, "[pickers] :FileGrepConfig [query] → :Pickers config filegrep", "*")

  usercmd("PickersRepeat", function(_)
    require("pickers.last").run()
  end, "[pickers] :PickersRepeat — reopen the last :Pickers action", "?", complete_none)

  usercmd(
    "PickersScopes",
    function(_)
      list_scopes()
    end,
    "[pickers] :PickersScopes — list every resolvable scope (built-ins + collections)",
    "?",
    complete_none
  )

  usercmd(
    "PickersResume",
    function(_)
      require("pickers.builtins").run("resume")
    end,
    "[pickers] :PickersResume — reopen the last picker with its last query",
    "?",
    complete_none
  )
end

return M
