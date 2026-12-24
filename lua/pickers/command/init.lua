---@module 'pickers.command'
---@brief :Pickers command handler.
---@see pickers.command.composer for :Pickers registration + tab-completion
---@description
--- Command syntax:
---   :Pickers                              → interactive scope picker
---   :Pickers <scope>                      → interactive action picker
---   :Pickers <scope> <action>             → direct
---   :Pickers dir                          → interactive nav → action
---   :Pickers dir <nav>                    → nav resolved → interactive action
---   :Pickers dir <action>                 → nav=cwd, action direct   (files|grep)
---   :Pickers dir <nav> <action>           → fully specified
---   :Pickers <collection>                 → collection as root → action picker
---   :Pickers <collection> <action>        → collection root + direct action
---   :Pickers <scope|collection> files all → "find all" escape hatch: forces
---                                            hidden+no_ignore+follow for this
---                                            one search only (dir scope does
---                                            not support the "all" modifier)
---
--- Engine is always taken from config; it is never exposed in the command.
--- M.handle is the dispatch engine called both by the composer-registered
--- :Pickers command and every compat alias (usrcmds.lua, collections.lua,
--- keymaps.lua) via `{ fargs = {...} }`.
---
--- Every fully-resolved dispatch (concrete action + source, the point where
--- an engine picker actually opens) is recorded in `pickers.last`, so
--- `:PickersRepeat` can reopen the exact same scope/root/action without
--- re-resolving through any interactive sub-picker (folder/repo/collection
--- subdir) in between.

local notify = require("lib.nvim.notify").create("[pickers.command]")
local perr = require("pickers.error")

local M = {}

-- ── Constants ─────────────────────────────────────────────────────────────────

local BASE_SCOPES = { "cwd", "config", "folder", "repos", "system", "drives", "dir" }

local BASE_SCOPES_SET = {}
for _, s in ipairs(BASE_SCOPES) do
  BASE_SCOPES_SET[s] = true
end
local ACTIONS_SET = { files = true, grep = true, smart = true, filegrep = true }

-- ── Helpers ───────────────────────────────────────────────────────────────────

---Find a collection by name in the active config.
---@internal
---@param name string
---@return Pickers.Collection|nil
local function find_collection(name)
  local ok, cfg_mod = pcall(require, "pickers.config")
  if not ok then return nil end
  local cfg = cfg_mod.get()
  for _, coll in ipairs(cfg.collections or {}) do
    if coll.name == name then return coll end
  end
  return nil
end

-- ── Routing helpers ───────────────────────────────────────────────────────────

---@internal
---@param action          Pickers.Action
---@param source          Pickers.Source
---@param engine_mod      table
---@param find_all  table|nil  search-flag override (files and filegrep actions)
---@param query    string|nil  initial query for the picker (pickers.tabs carries it across a switch)
local function dispatch_action(action, source, engine_mod, find_all, query)
  if query and query ~= "" then source.query = query end
  local repeated = source
  if type(find_all) == "table" and (action == "files" or action == "filegrep") then
    -- the flags of this one call are part of what :PickersRepeat reopens
    local find = vim.tbl_deep_extend("force", source.find or {}, find_all)
    repeated = vim.tbl_extend("force", source, { find = find })
  end
  require("pickers.last").set(action, repeated)
  if action == "grep" then
    require("pickers.actions.grep").run(source, engine_mod)
  elseif action == "smart" then
    require("pickers.actions.smart").run(source, engine_mod)
  elseif action == "filegrep" then
    require("pickers.actions.filegrep").run(source, engine_mod, find_all)
  else
    require("pickers.actions.files").run(source, engine_mod, find_all)
  end
end

---Public entry point for `pickers.last.run()` to replay a previously
---recorded {action, source} pair without going through M.handle.
---@param action     Pickers.Action
---@param source     Pickers.Source
---@param engine_mod table
function M.dispatch(action, source, engine_mod)
  dispatch_action(action, source, engine_mod)
end

---@internal
---@param source          Pickers.Source|nil
---@param action          Pickers.Action|nil
---@param engine_mod      table
---@param force_find_all  table|nil
---@param query           string|nil
local function after_source(source, action, engine_mod, force_find_all, query)
  if not source then return end
  if action then
    dispatch_action(action, source, engine_mod, force_find_all, query)
  else
    require("pickers.ui.action_picker").open(function(chosen)
      if chosen then dispatch_action(chosen, source, engine_mod, force_find_all, query) end
    end)
  end
end

---Run a built-in (non-dir) scope.
---@internal
---@param scope           string
---@param action          Pickers.Action|nil
---@param engine_mod      table
---@param force_find_all  table|nil
---@param query           string|nil
local function run_standard_scope(scope, action, engine_mod, force_find_all, query)
  local cfg = require("pickers.config").get()
  local ok, src_mod = pcall(require, "pickers.sources." .. scope)
  if not ok or not src_mod then
    notify.error(
      perr.tostring(perr.new("SourceError", "no source module for scope '" .. scope .. "'"))
    )
    return
  end
  -- folder / repos need engine_mod for their sub-pickers
  if scope == "folder" or scope == "repos" then
    src_mod.get(cfg, function(source)
      after_source(source, action, engine_mod, force_find_all, query)
    end, engine_mod)
  else
    src_mod.get(cfg, function(source)
      after_source(source, action, engine_mod, force_find_all, query)
    end)
  end
end

---Run a user-defined collection as a scope.
---@internal
---@param coll            Pickers.Collection
---@param action          Pickers.Action|nil
---@param engine_mod      table
---@param force_find_all  table|nil
---@param query           string|nil
local function run_collection_scope(coll, action, engine_mod, force_find_all, query)
  local cfg = require("pickers.config").get()
  require("pickers.sources.collection").get(coll, cfg, function(source)
    after_source(source, action, engine_mod, force_find_all, query)
  end, engine_mod)
end

-- ── Public: handle ────────────────────────────────────────────────────────────

---Entry point called by the :Pickers user command.
---@param opts { fargs: string[], engine?: Pickers.Engine, query?: string, from_tabs?: boolean }
---`query` seeds the picker's prompt (files/grep/smart)  `engine` overrides
---the configured default for this call only (falls back to auto-detect if
---not installed, via `pickers.engines.load`'s own fallback logic) -- used by
---`pickers.mappings`' per-entry engine override; unset (the default) for
---every other caller, which resolves the engine normally. `from_tabs` is set
---only by `pickers.tabs`' own `run_current` -- every other caller opens a
---picker outside any tab group, which forgets one left active by a group
---that was closed some other way than `tab_next`/`tab_prev` (Esc, a plain
---`:q`, ...) -- otherwise it would keep answering `tab_next`/`tab_prev` (and
---showing the `[i/n ...]` prompt suffix) for pickers that were never part of
---that group.
function M.handle(opts)
  if not opts.from_tabs then require("pickers.tabs").reset() end
  local engine_mod = require("pickers.engines").load(opts.engine)
  if not engine_mod then return end

  local fargs = opts.fargs or {}
  local scope = fargs[1]
  local arg2 = fargs[2]
  local arg3 = fargs[3]

  ---Resolve the search-flag escalation token into the override table
  ---`actions.files` takes, or nil when none was given.
  ---
  --- `all` stays the shorthand for all three. The three names are also
  --- accepted individually and can be combined with `+`, because the flags do
  --- different things and wanting one is not wanting the others: `hidden`
  --- reaches dotfiles, `no_ignore` reaches ignored ones, `follow` crosses
  --- symlinks. All-or-nothing meant reaching into `node_modules` just to see
  --- a `.env`.
  ---@param token string|nil
  ---@return table|nil override
  local function find_all_override(token)
    if not token or token == "" then return nil end
    if token == "all" then return { hidden = true, no_ignore = true, follow = true } end

    local override, matched = {}, false
    for part in token:gmatch("[^+,]+") do
      part = vim.trim(part)
      if part == "hidden" or part == "no_ignore" or part == "follow" then
        override[part] = true
        matched = true
      elseif part ~= "" then
        notify.warn(
          ("Unknown search flag '%s'. Valid: all, hidden, no_ignore, follow (combine with +)"):format(
            part
          )
        )
      end
    end
    return matched and override or nil
  end

  -- :Pickers → interactive scope picker (built-ins + collections)
  if not scope or scope == "" then
    require("pickers.ui.scope_picker").open(function(chosen)
      if not chosen then return end
      if chosen == "dir" then
        require("pickers.actions.dir").run(nil, nil, engine_mod)
        return
      end
      if BASE_SCOPES_SET[chosen] then
        run_standard_scope(chosen, nil, engine_mod)
        return
      end
      local coll = find_collection(chosen)
      if coll then
        run_collection_scope(coll, nil, engine_mod)
        return
      end
      notify.error("Unknown scope from picker: '" .. chosen .. "'")
    end)
    return
  end

  -- dir scope — special: arg2 can be nav OR action
  if scope == "dir" then
    ---@type string?
    local nav_arg = arg2
    ---@type string?
    local action = arg3
    if arg2 and ACTIONS_SET[arg2] then
      nav_arg = nil
      action = arg2
    end
    require("pickers.actions.dir").run(nav_arg, action, engine_mod, opts.query)
    return
  end

  -- Built-in scopes
  if BASE_SCOPES_SET[scope] then
    ---@type string?
    local action = arg2
    if action and not ACTIONS_SET[action] then
      notify.warn(
        "Unknown action '"
          .. action
          .. "'. Valid: files, grep, smart, filegrep. Showing action picker."
      )
      action = nil
    end
    run_standard_scope(scope, action, engine_mod, find_all_override(arg3), opts.query)
    return
  end

  -- Collection scopes (user-defined)
  local coll = find_collection(scope)
  if coll then
    ---@type string?
    local action = arg2
    if action and not ACTIONS_SET[action] then
      notify.warn(
        "Unknown action '"
          .. action
          .. "'. Valid: files, grep, smart, filegrep. Showing action picker."
      )
      action = nil
    end
    run_collection_scope(coll, action, engine_mod, find_all_override(arg3), opts.query)
    return
  end

  notify.error(
    perr.tostring(
      perr.new(
        "UnknownScopeError",
        "Unknown scope '"
          .. scope
          .. "'. "
          .. "Built-in: "
          .. table.concat(BASE_SCOPES, ", ")
          .. ". "
          .. "Run :checkhealth pickers to see your collections."
      )
    )
  )
end

return M
