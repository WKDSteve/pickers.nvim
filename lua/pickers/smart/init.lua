---@module 'pickers.smart'
---@brief Public core of the smart action: query → ranked, merged items.
---@description
--- One call, `M.query(query, opts)`, is the single entry point every engine
--- adapter drives. It runs fd + rg for `query` (pickers.smart.search), then
--- merges and ranks both result sets on one scale (pickers.smart.score) so the
--- ranking is identical no matter which engine renders it.

local M = {}

---Default smart config, used when cfg.smart (or a field of it) is absent.
---
---Read out of `config.DEFAULTS` rather than restated here. It used to be a
---second copy of the same five values (weights, limit, timeout, frecency,
---dedup_grep_rows), which is one edit away from the two disagreeing with
---nobody noticing -- and the copy was the one that lost, since `M.config()`
---merges the *config* over it.
---
---`DEFAULTS` is plain data with no side effects, so requiring it is safe even
---on the path this function exists for: the one where `config.get()` itself
---is unavailable.
---@return Pickers.SmartConfig
function M.defaults()
  local ok, defaults = pcall(require, "pickers.config.DEFAULTS")
  local smart = ok and type(defaults) == "table" and defaults.smart or nil
  if type(smart) == "table" then return vim.deepcopy(smart) end
  -- Last resort: DEFAULTS itself could not be loaded. Keeping the search
  -- runnable beats returning nothing, and these are the two values it cannot
  -- work without.
  return { limit = 2000, timeout = 3000 }
end

---Resolve the active smart config, merged over defaults.
---@return Pickers.SmartConfig
function M.config()
  local ok, cfg = pcall(function()
    return require("pickers.config").get()
  end)
  local user = (ok and type(cfg) == "table" and cfg.smart) or {}
  return vim.tbl_deep_extend("force", M.defaults(), user)
end

---The per-keystroke query core behind the engines' live `smart` picker:
---`pickers.smart` itself by default, `pickers.filegrep` for the filegrep
---action. Both expose the same `query(query, opts) -> items, problems` and
---`query_async(query, opts, on_done) -> job`.
---@param name "smart"|"filegrep"|nil
---@return { query: fun(query: string, opts: table): Pickers.Smart.Item[], string[], query_async: fun(query: string, opts: table, on_done: fun(items: Pickers.Smart.Item[], problems: string[])): Pickers.Smart.Job }
function M.core(name)
  if name == "filegrep" then return require("pickers.filegrep") end
  return M
end

---Run a combined grep + find search for `query` and return the ranked items.
---@param query string
---@param opts  { roots: string[], find: Pickers.FindOpts, additional_args?: string[] }
---@return Pickers.Smart.Item[] items
---@return string[] problems  Non-empty when a fd/rg run failed, timed out, or was killed (ERR-11) -- an engine adapter MAY surface this; an empty `items` with empty `problems` is a real zero-match query.
function M.query(query, opts)
  local sm = M.config()
  local search = require("pickers.smart.search")
  local files, greps, problems = search.collect({
    roots = opts.roots,
    query = query or "",
    find = opts.find,
    additional_args = opts.additional_args,
    timeout = sm.timeout,
  })
  -- The engine adapters only read the items: show a broken run / refused prompt here.
  search.report(problems)

  local frecency
  if sm.frecency and sm.frecency.enabled then
    local abspaths, roots, seen = {}, {}, {}
    for _, list in ipairs({ files, greps }) do
      for _, item in ipairs(list) do
        abspaths[#abspaths + 1] = item.abspath
        if item.root and not seen[item.root] then
          seen[item.root] = true
          roots[#roots + 1] = item.root
        end
      end
    end
    local cfg = require("pickers.config").get()
    local visits =
      require("pickers.needs_lib").load_or_say("pickers.smart.frecency", "smart.frecency")
    frecency = visits and visits.lookup(cfg, abspaths, roots)
  end

  local ranked = require("pickers.smart.score").rank(
    query or "",
    files,
    greps,
    sm.weights,
    sm.limit,
    frecency,
    sm.dedup_grep_rows
  )
  return ranked, problems
end

---`M.query` as a job (`pickers.smart.job`): returns at once, the processes run while the editor goes
---on, and `on_done(items, problems)` follows on the main loop -- never for a job cancelled first.
---@param query string
---@param opts  { roots: string[], find: Pickers.FindOpts, additional_args?: string[] }
---@param on_done fun(items: Pickers.Smart.Item[], problems: string[])
---@return Pickers.Smart.Job
function M.query_async(query, opts, on_done)
  return require("pickers.smart.job").start(function()
    return M.query(query, opts)
  end, on_done)
end

return M
