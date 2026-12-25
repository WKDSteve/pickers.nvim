---@module 'pickers.engines'
---@brief Engine loader: detects availability and returns the right adapter.
---@description
--- Priority order for "auto": telescope → fzf → snacks. "native" (this plugin's own list) is never picked by
--- "auto": it has to be named.
--- The resolved engine module exposes:
---   pick_files(opts)   pick_item(opts)
---   live_grep(opts)    pick_dir(opts)
---   smart(opts)

local notify = require("lib.nvim.notify").create("[pickers.engines]")

local M = {}

---Has the mouse of the pickers been set up yet (`ensure_mouse`)?
local mouse_installed = false

---Set up the mouse in the preview and the result list of every engine (double click jumps, right click opens a
---context menu), once per session. Called by `load()` and by every path that takes an engine module without it
---(`pickers.builtins.run` with an engine named): only the module of the chosen engine is loaded, so no engine's own
---module can do it. `cfg.preview_mouse = false` switches it off (asked when a picker window is entered, not here). A
---failed setup is tried again next time.
function M.ensure_mouse()
  if mouse_installed then return end
  mouse_installed = pcall(function()
    require("pickers.preview_mouse").install()
  end)
end

---The name callers pick an engine's own implementation by. An engine that hands part of its work to another one
---(native: files, grep and the builtins) says so with `engine_name()`.
---@internal
---@param mod table
---@param name string
---@return table mod
---@return string name
local function named(mod, name)
  if type(mod.engine_name) == "function" then return mod, mod.engine_name() end
  return mod, name
end

---Try to load and verify an engine module.
---@internal
---@param name string  "telescope"|"fzf"|"snacks"|"native"
---@return table|nil
local function try_load(name)
  local ok, mod = pcall(require, "pickers.engines." .. name)
  if not ok or not mod then return nil end
  if type(mod.available) ~= "function" or not mod.available() then return nil end
  return mod
end

---The engine `load()` would take, without notifications and without setting up the mouse.
---@param requested Pickers.Engine|nil
---@return table|nil
---@return string|nil name
function M.probe(requested)
  local cfg = require("pickers.config").get()
  local want = (type(requested) == "string" and requested) or cfg.engine
  if want ~= "auto" then
    local mod = try_load(want)
    if mod then return named(mod, want) end
  end
  for _, name in ipairs({ "telescope", "fzf", "snacks" }) do
    local mod = try_load(name)
    if mod then return mod, name end
  end
  return nil, nil
end

---The engines by their names in `lib.nvim.pick`.
---@type table<string, string>
local LIB_NAMES =
  { telescope = "telescope", ["fzf-lua"] = "fzf", snacks = "snacks", native = "native" }

---The engine a caller of `lib.nvim.pick` names, and no other one: neither the configured engine nor "auto" stands in.
---@param name string  In the words of `lib.nvim.pick`: "telescope"|"fzf-lua"|"snacks"|"native"
---@return table|nil mod
---@return string|nil reason  nil with a nil `mod`: no engine of this plugin
function M.by_name(name)
  local own = LIB_NAMES[name]
  if not own then return nil, nil end
  local mod = try_load(own)
  if own == "native" then return mod, not mod and "this lib.nvim is too old for it" or nil end
  local reason = require("lib.nvim.pick.engines").missing(name)
  if reason or not mod then return nil, reason or "not installed" end
  return mod, nil
end

---The engine the user has set, by its name in `lib.nvim.pick`, when a call that names it could be served. nil for
---"auto" (no choice to pass on) and for one that is not installed. Reads the configuration and the installation and
---asks `lib.nvim.pick` for no list: a caller building its own order from the answer cannot run in a circle.
---@return string|nil  "telescope"|"fzf-lua"|"snacks"|"native"
function M.chosen()
  local want = require("pickers.config").get().engine
  for name, own in pairs(LIB_NAMES) do
    if own == want then
      if M.by_name(name) then return name end
      return nil
    end
  end
  return nil
end

---Load the best available engine, respecting the config default.
---@param requested Pickers.Engine|nil  Override; nil → use config default.
---@return table|nil  Engine module, or nil when nothing is available.
---@return string|nil name  "telescope"|"fzf"|"snacks", the module's own name — for
---callers (e.g. pickers.builtins) that need to pick an engine-specific
---implementation rather than just the pick_files/live_grep/... interface.
function M.load(requested)
  M.ensure_mouse()
  local cfg = require("pickers.config").get()
  local want = (type(requested) == "string" and requested) or cfg.engine

  if want ~= "auto" then
    local mod = try_load(want)
    if mod then return named(mod, want) end
    notify.warn("Engine '" .. want .. "' not available — falling back to auto-detect")
  end

  for _, name in ipairs({ "telescope", "fzf", "snacks" }) do
    local mod = try_load(name)
    if mod then return mod, name end
  end

  notify.error("No picker engine found. Install telescope.nvim, fzf-lua, or snacks.nvim.")
  return nil, nil
end

return M
