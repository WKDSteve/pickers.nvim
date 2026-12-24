---@module 'pickers.history'
---@brief Native picker-history: file-based, per `Pickers.HistoryConfig`.
---@description
--- fzf-lua's `--history <path>` is a plain per-invocation CLI flag, so each
--- provider (files/grep/item) can get its own file — see `fzf_path()`/`fzf_opts()`
--- and `cfg.history.fzf_scope`.
---
--- Telescope's history is a process-wide singleton (one `History` object,
--- created lazily on first use and cached for the whole session by
--- `telescope.actions.state.get_current_history()`), so there is no
--- per-call/per-scope isolation possible for it — enabling it always behaves
--- like a global default, regardless of `fzf_scope` (which does not apply to
--- telescope at all). See `telescope.opts()` and `patch()`.
---
--- snacks.nvim is NOT covered by this module — its picker core creates a
--- per-source history file unconditionally in `Picker.new` (fixed path under
--- `stdpath("data")/snacks/`, no `enabled`/`dir`/`limit` field anywhere in its
--- opts schema). There is nothing to opt into or patch; `cfg.history.*` simply
--- does not apply when the active engine is snacks. See docs/configuration.md
--- ("History" section) for the user-facing explanation.

local notify = require("lib.nvim.notify").create("[pickers.history]")

local M = {}

---Resolve (and ensure) the history directory.
---@param cfg Pickers.Config
---@return string
function M.dir(cfg)
  local dir = (cfg.history.dir and cfg.history.dir ~= "") and cfg.history.dir
    or (vim.fn.stdpath("data") .. "/pickers.nvim/history")
  -- resolved once, by config/init.lua: a `$NAME` that is still there is part of a name
  dir = vim.fs.normalize(dir, { expand_env = false })
  -- `history.dir` is a user-supplied path (read verbatim after expand_path in
  -- config/init.lua); mkdir on it is a filesystem-boundary call and can raise
  -- (E739) on a read-only mount or a parent that is itself a file (ERR-01).
  -- Called from every picker open while history.enabled -- not a hot loop,
  -- so a pcall here is free -- and a warning naming the actual path beats
  -- E739 aborting the picker before it even opens.
  local ok, err = pcall(vim.fn.mkdir, dir, "p")
  if not ok then
    notify.warn(
      string.format(
        "could not create history.dir %q (%s) -- picker history will not persist this session",
        dir,
        tostring(err)
      )
    )
  end
  return dir
end

---Telescope `defaults.history` value. Always the same regardless of `fzf_scope`
---(telescope's history is a session-wide singleton — see module @brief).
---@param cfg Pickers.Config
---@return { path: string, limit: integer }
function M.telescope_opts(cfg)
  return {
    path = M.dir(cfg) .. "/telescope.txt",
    limit = cfg.history.limit,
  }
end

---Per-provider fzf-lua history file path. Used under `fzf_scope = "plugin"`.
---@param cfg  Pickers.Config
---@param kind "files"|"grep"|"item"|"dir"
---@return string
function M.fzf_path(cfg, kind)
  return M.dir(cfg) .. "/fzf_" .. kind .. ".txt"
end

---Single unified fzf-lua `fzf_opts` table (one shared history file across all
---providers). Used under `fzf_scope = "global"`/`"patch"`, mirroring what a
---global `fzf-lua.setup()` default naturally means.
---@param cfg Pickers.Config
---@return table
function M.fzf_opts(cfg)
  return { ["--history"] = M.dir(cfg) .. "/fzf_global.txt" }
end

---Contributions for `pickers.engines.patcher`: pickers.nvim's history as the
---engines' own default, without the user touching their own
---`telescope.setup()`/`fzf-lua.setup()` calls. Empty unless `history.enabled`.
---
--- Each engine is patched only once it is actually loaded -- so this never
--- forces a `require("telescope")` (or fzf-lua) on a startup where the user
--- opens no picker.
---
--- Telescope: `defaults.history`, "keep" semantics in telescope's own
--- `set_defaults`, so ordering never mattered for correctness.
---
--- fzf-lua (only when `fzf_scope == "patch"`): `fzf_opts["--history"]`. The
--- patcher's `setup(.., true)` keeps the host's own config, and lands after it
--- regardless of plugin declaration order.
---@param cfg Pickers.Config
---@return table<string, function>
function M.contribute(cfg)
  if not (cfg.history and cfg.history.enabled) then return {} end
  local out = {
    -- The directory is created when the engine loads, not at startup.
    telescope = function()
      return { defaults = { history = M.telescope_opts(cfg) } }
    end,
  }
  if cfg.history.fzf_scope == "patch" then
    out["fzf-lua"] = function()
      return { fzf_opts = M.fzf_opts(cfg) }
    end
  end
  return out
end

---Install the history patch on its own (the patcher installs every feature
---together in one call instead). No-op unless `history.enabled`.
---@param cfg Pickers.Config
function M.patch(cfg)
  require("pickers.engines.patcher").install(cfg, { "pickers.history" })
end

return M
