---@module 'pickers.engines.versions'
---@brief The guaranteed version of every foreign picker engine.
---@description
--- telescope, fzf-lua and snacks move on their own; pickers.nvim guarantees
--- ONE commit of each: the one its test sheets run against. This table is the
--- only place that names them. `.testing.lua` reads it for the checkouts of
--- the CI, `pickers.plugin_spec` pins an engine it installs to it, and
--- `:checkhealth pickers` compares the installed engine with it.
---
--- Raising one: docs/FEATURES/ENGINES.md, "Raising a guaranteed version".
---
--- `M.ENGINES` and `M.PLENARY` are plain data and loading the file needs no
--- other module: `.testing.lua` runs it with `dofile`, without a runtimepath.

local M = {}

---@class Pickers.EngineVersion
---@field name   string  Name of the plugin.
---@field repo   string  `owner/name` on GitHub.
---@field commit string  The guaranteed commit (full sha).
---@field module string  A file of the plugin, relative to its root: where it is installed is found by it.

---@type table<"telescope"|"fzf"|"snacks", Pickers.EngineVersion>
M.ENGINES = {
  telescope = {
    name = "telescope.nvim",
    repo = "nvim-telescope/telescope.nvim",
    commit = "1e1bab730218eaf97fce743be3f56e51075928ac",
    module = "lua/telescope/builtin/init.lua",
  },
  fzf = {
    name = "fzf-lua",
    repo = "ibhagwan/fzf-lua",
    commit = "22f0bbd3140a8a3b34fec75e5a640513ca6d4ce3",
    module = "lua/fzf-lua/init.lua",
  },
  snacks = {
    name = "snacks.nvim",
    repo = "folke/snacks.nvim",
    commit = "882c996cf28183f4d63640de0b4c02ec886d01f2",
    module = "lua/snacks/picker/init.lua",
  },
}

---The plenary.nvim the telescope sheets run with. Other plugins share it, so
---`plugin_spec` never pins it.
M.PLENARY = {
  repo = "nvim-lua/plenary.nvim",
  commit = "74b06c6c75e4eeb3108ec01852001636d85a932b",
}

---@class Pickers.EngineVersionStatus
---@field state     "guaranteed"|"other"|"unknown"|"missing"  `unknown`: installed, but not as a git checkout.
---@field installed string|nil  The installed commit (full sha), for `guaranteed` and `other`.

---Compare an installed engine with its guaranteed version. Reads files only
---(no git process in the usual case) and does not load the engine.
---@param engine "telescope"|"fzf"|"snacks"
---@return Pickers.EngineVersionStatus
function M.status(engine)
  local want = M.ENGINES[engine]
  local file = vim.api.nvim_get_runtime_file(want.module, false)[1]
  if not file then return { state = "missing" } end
  file = vim.fs.normalize(file)
  local root = file:sub(1, #file - #want.module - 1)
  -- a copy without a .git of its own: git would answer for whatever repository is around it
  if not vim.uv.fs_stat(root .. "/.git") then return { state = "unknown" } end
  local ok, sha = pcall(function()
    return require("lib.nvim.git").head_hash_fast({ dir = root })
  end)
  if not ok or type(sha) ~= "string" then return { state = "unknown" } end
  return { state = sha == want.commit and "guaranteed" or "other", installed = sha }
end

return M
