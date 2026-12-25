---@module 'pickers'
---@brief pickers.nvim — unified fuzzy-picker plugin.
---@description
--- Consolidates find_config, find_in_folder, dir_picker, repo_pickers,
--- grep, search_all_drives and system_find into one plugin backed by a
--- single telescope or fzf-lua engine (auto-detected from what is installed).
---
--- Minimal setup (lazy.nvim):
---   {
---     "WKDSteve/pickers.nvim",
---     lazy = false,                       -- required: load at startup
---     dependencies = { "WKDSteve/lib.nvim" },
---     config = function()
---       require("pickers").setup({
---         engine = "auto",
---         -- repos_dir already defaults to $REPOS_DIR (via lib.nvim) when set;
---         -- pass it only to override with a different root.
---       })
---     end,
---   }
---
--- Without setup() the plugin still works — default keymaps and compat
--- user-commands are registered automatically at VimEnter by plugin/pickers.lua.
---
--- Optional engine ownership + auto-install: `require("pickers").plugin_spec({
--- engine = "snacks", own_engine = true })` returns a ready lazy.nvim spec
--- list that installs AND configures the chosen engine too, called from
--- your OWN plugin list at spec-build time (not from setup()) — see
--- `pickers.plugin_spec` for why. Off by default; the
--- example above (bring-your-own-engine) remains the default model.

local M = {}

M.plugin_spec = require("pickers.plugin_spec").plugin_spec

---The open list of the native engine: the one the cursor is in, else the one it was in last. nil with another
---engine (their lists are the engine's own) and when none is open.
---@return Pickers.Native.View|nil
function M.current()
  -- no list can be open before the engine was loaded
  local view = package.loaded["pickers.native.view"]
  if type(view) ~= "table" then return nil end
  return view.current() or view.last()
end

---Put the cursor back into the prompt of that list, from any window.
---@return boolean ok  false: no list of the native engine is open.
function M.focus()
  local view = M.current()
  return view ~= nil and view.focus()
end

---Configure and activate pickers.nvim.
---
--- This sets vim.g.pickers_nvim_setup_called so that plugin/pickers.lua
--- does not redundantly re-register bindings at VimEnter.
---
---@param opts Pickers.Config|nil
function M.setup(opts)
  -- Mark as setup so the VimEnter fallback in plugin/pickers.lua is skipped.
  vim.g.pickers_nvim_setup_called = true

  -- Reset before merging: a second setup() call in the same Lua state must
  -- replace the first cleanly, not compose on top of it (LUA-87).
  require("pickers.config").reset()
  require("pickers.config").apply(opts)
  local cfg = require("pickers.config").get()
  require("pickers.bindings").setup(cfg)

  -- the consumers of `lib.nvim.pick` (diff.nvim, gitsuite.nvim ...) are answered by the engine
  require("pickers.pick_provider").register()

  if cfg.smart.frecency and cfg.smart.frecency.enabled then
    local frecency =
      require("pickers.needs_lib").load_or_say("pickers.smart.frecency", "smart.frecency")
    if frecency then frecency.patch(cfg) end
  end

  -- One-time (persisted across restarts) popup on the first setup() after
  -- installing this plugin: which CLI tools it wants and why
  -- (docs/install.json). `:Lib deps show pickers.nvim` thereafter.
  -- `cfg.deps_popup = false` (set right in the setup() spec,
  -- config/DEFAULTS.lua) disables it for this plugin specifically. pcall'd:
  -- an older lib.nvim without lib.nvim.deps mustn't break setup() over an
  -- informational popup.
  if cfg.deps_popup ~= false then
    local ok_deps, deps = pcall(require, "lib.nvim.deps")
    if ok_deps then deps.show_once("pickers.nvim") end
  end
end

return M
