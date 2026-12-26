---@module 'pickers.engines.fzf_setup'
---@brief Hand fzf-lua what pickers.nvim contributes, and nothing else.
---@description
--- `fzf-lua.setup(part, true)` does more than merging `part` into the earlier options. Without a
--- profile in `part[1]` it loads the profile `default` and ranks its values ABOVE the earlier
--- options: the user's border, titles, `defaults.enrich` or `<M-Esc>` were replaced, a `winopts`,
--- `keymap` or `fzf_opts` function was dropped, and another profile the user chose was overruled.
---
--- So, after a `setup()` of the user's, `part[1] = false`: fzf-lua's `setup()` then loads no
--- profile. No profile name says that; this relies on `opts[1] = opts[1] == nil and "default" or opts[1]` followed by
--- `if opts[1] then` in fzf-lua's `setup()` (the spec `fzf_setup_keeps_spec` runs the real one).
---
--- Without a `setup()` before there is nothing to protect, and pickers.nvim leaves `part[1]` alone:
--- the profile `default` comes with the call, as it always did for this case (rounded border, picker
--- names in the titles, `<Esc>` hides). "No `setup()` before" is an empty `config.setup_opts`:
--- every `setup()` stores at least its `[1]`, `setup({})` included, and nothing else writes there.
--- A second call finds what the first stored, profile and all, and keeps it like any other options.
---
--- The third thing: where the user gave a function and `part` holds a table, the merge would keep
--- the table alone. A function then stands in, which calls the user's and lays the table over it.

local M = {}

---@param theirs function  the user's, as fzf-lua would call it
---@param ours table
---@return function
local function layered(theirs, ours)
  return function(...)
    local given = theirs(...)
    return vim.tbl_deep_extend("force", type(given) == "table" and given or {}, ours)
  end
end

--- `fzf-lua.setup(part, true)` that leaves everything `part` does not name as it is. As the first
--- `setup()` of all it brings fzf-lua's profile `default` with it.
---@param part table  not changed
function M.apply(part)
  local fzf = require("fzf-lua")
  local ok, config = pcall(require, "fzf-lua.config")
  local earlier = ok and config.setup_opts or {}

  local opts = {}
  for key, value in pairs(part) do
    if type(value) == "table" and type(earlier[key]) == "function" then
      value = layered(earlier[key], value)
    end
    opts[key] = value
  end
  if next(earlier) ~= nil then opts[1] = false end
  -- `true`: keep fzf-lua's earlier options; it otherwise resets to defaults.
  fzf.setup(opts, true)
end

return M
