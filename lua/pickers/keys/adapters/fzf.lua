---@module 'pickers.keys.adapters.fzf'
---@brief Translate resolved in-picker keys into an fzf-lua `keymap.builtin` table.
---@description
--- fzf-lua is the documented capability gap (see `pickers.keys` @brief). Its
--- builtin previewer supports vertical preview scroll but has no horizontal
--- preview scroll action, and its history is fzf's own `--history` bound to
--- ctrl-p / ctrl-n natively — not remappable through `keymap.builtin`.
---
--- So only these two actions translate:
---   preview_scroll_down → "preview-page-down"
---   preview_scroll_up   → "preview-page-up"
---
--- `mouse_confirm` is also skipped: fzf-lua shells out to the real fzf
--- binary, which handles mouse clicks itself (outside `keymap.builtin`) --
--- not a remappable Neovim-side action, same as history.
---
--- Everything else (horizontal scroll, history) is silently skipped here — it's
--- a static, unconditional fzf-lua limitation, not a runtime problem, so it does
--- not belong in a startup notification (that would repeat on every launch with
--- nothing the user can act on). It is surfaced instead in `:checkhealth
--- pickers` (`M.skipped()`, consumed by `pickers.health`), which is pull-based.
--- fzf-lua's `keymap.builtin` keys use Neovim-style notation (`<PageDown>`,
--- `<C-d>`), so the resolved lhs pass through unchanged.
---
--- **What the user bound in fzf-lua stays.** `keymap.builtin` is fzf-lua's too, and
--- pickers.nvim writes into it after the user's own `setup()`. So, per key: one set in
--- `keys.preview_scroll_*` wins; else what the user bound there (in `keymap.builtin`,
--- `keymap.fzf` or `actions`, `false` included) stays; else the default of pickers.nvim
--- is added. Keys are compared as Neovim reads them (`<C-d>`, `<c-d>`, fzf's `ctrl-d`).
--- "The user's" is what fzf-lua keeps of `setup()` (`setup_opts`, the profile named
--- there included), never its built-in defaults.
---
--- `split`/`vsplit`/`tab` are absent from `ACTION_TO_FZF` on purpose (like
--- `preview_toggle`): fzf-lua already ships fixed, unremappable `ctrl-s`/
--- `ctrl-v`/`ctrl-t` for this natively, so it's not a capability gap and
--- does not appear in `M.skipped()` either.

local M = {}

--- action name → fzf-lua builtin previewer action, or false when unsupported.
local ACTION_TO_FZF = {
  preview_scroll_down = "preview-page-down",
  preview_scroll_up = "preview-page-up",
  preview_scroll_left = false,
  preview_scroll_right = false,
  history_back = false,
  history_forward = false,
  mouse_confirm = false,
  -- pickers.tabs: a Lua switch, which `keymap.builtin` cannot run.
  tab_next = false,
  tab_prev = false,
}

--- The keys pickers.nvim itself put into `keymap.builtin`, by the spelling used: what it wrote and what stood there
--- before. A second installation takes them back first, so they never count as the user's.
---@type table<string, { value: string|false, before: any }>
local written = {}

--- A `keymap` the user gave as a function, by the function that stands in for it.
---@type table<function, function>
local wrapped = setmetatable({}, { __mode = "k" })

---@param lhs string
---@return string  # the key as Neovim reads it; fzf-lua lowercases its binds, so case does not count
local function canon(lhs)
  return vim.fn.keytrans(vim.api.nvim_replace_termcodes(lhs:lower(), true, true, true))
end

local FZF_MODIFIERS = { ctrl = "c-", alt = "a-", shift = "s-" }
local FZF_NAMES = {
  ["page-down"] = "pagedown",
  ["page-up"] = "pageup",
  pgdn = "pagedown",
  pgup = "pageup",
  enter = "cr",
  ["return"] = "cr",
  bspace = "bs",
  bskip = "bs",
  backspace = "bs",
  delete = "del",
  btab = "s-tab",
}

--- fzf's notation (`ctrl-d`, `shift-down`, `page-up`) as a Neovim key.
---@param key string
---@return string
local function from_fzf(key)
  local rest, mods = key:lower(), ""
  while true do
    local mod, tail = rest:match("^(%a+)%-(.+)$")
    if not FZF_MODIFIERS[mod] then break end
    mods, rest = mods .. FZF_MODIFIERS[mod], tail
  end
  rest = FZF_NAMES[rest] or rest
  if mods == "" and #rest == 1 then return rest end
  return canon("<" .. mods .. rest .. ">")
end

--- The keys the user gave a meaning outside `keymap.builtin`: fzf's own binds and the actions.
---@param setup_opts table
---@param keymap table
---@return table<string, true>
local function bound_elsewhere(setup_opts, keymap)
  local out = {}
  local function add(t)
    if type(t) ~= "table" then return end
    for key in pairs(t) do
      if type(key) == "string" then out[canon(from_fzf(key))] = true end
    end
  end
  add(keymap.fzf)
  local actions = setup_opts.actions
  if type(actions) == "table" then
    add(actions)
    add(actions.files)
    add(actions.buffers)
  end
  return out
end

--- Put the scroll keys of `resolved` into `keymap` (a copy), around what the user bound.
---@param keymap table
---@param resolved table<string, { lhs: string[], explicit: boolean|nil }>
---@param setup_opts table
---@return boolean changed
local function fill(keymap, resolved, setup_opts)
  local given = type(keymap.builtin) == "table"
  local builtin = given and keymap.builtin or {}

  local changed = false
  local previous = written
  written = {}
  for key, entry in pairs(previous) do
    if builtin[key] == entry.value then
      builtin[key] = entry.before
      -- giving a binding of the user's back needs the `setup()` call, too
      changed = changed or entry.before ~= nil
    else
      previous[key] = nil -- the user's by now
    end
  end

  -- canonical key -> the spellings the user has it under
  local spelled = {}
  for key in pairs(builtin) do
    if type(key) == "string" then
      local c = canon(key)
      spelled[c] = spelled[c] or {}
      table.insert(spelled[c], key)
    end
  end
  local elsewhere = bound_elsewhere(setup_opts, keymap)

  local function set(key, value)
    written[key] = { value = value, before = builtin[key] }
    builtin[key] = value
    changed = true
  end

  local names = vim.tbl_keys(resolved)
  table.sort(names)
  for _, action in ipairs(names) do
    local spec, fzf_action = resolved[action], ACTION_TO_FZF[action]
    for _, lhs in ipairs(fzf_action and spec.lhs or {}) do
      local c = canon(lhs)
      if spec.explicit and spelled[c] then
        -- under the user's spelling: a second one for the same key would leave fzf-lua to pick
        for _, key in ipairs(spelled[c]) do
          set(key, fzf_action)
        end
      elseif spec.explicit or not (spelled[c] or elsewhere[c]) then
        set(lhs, fzf_action)
      end
    end
  end

  -- fzf-lua's own <F1> (its help) is a key of its window: it would take the key before fzf sees it, and the
  -- cheatsheet action on `f1` would never run
  local sheet = resolved.cheatsheet
  local f1 = canon("<F1>")
  if sheet and #sheet.lhs > 0 and not (spelled[f1] or elsewhere[f1]) then set("<F1>", false) end

  -- a key of an earlier installation that is not set any more: `setup(.., true)` keeps what it is not given
  for key in pairs(previous) do
    if builtin[key] == nil then
      set(key, false)
      written[key].before = nil
    end
  end

  if changed then
    -- A table of ours alone would replace fzf-lua's defaults. One of the user's stays as they wrote it: with
    -- `true` it inherits them, without it replaces them.
    if not given then builtin[1] = true end
    keymap.builtin = builtin
  end
  return changed
end

--- The `keymap` to hand to `fzf-lua.setup(.., true)`, or nil when pickers.nvim has nothing to add.
---@param resolved table<string, { lhs: string[], explicit: boolean|nil }>
---@param setup_opts table  fzf-lua's `config.setup_opts`
---@return table|function|nil
local function keymap_part(resolved, setup_opts)
  local user = setup_opts.keymap
  if type(user) == "function" then
    local own = wrapped[user] or user
    local function stand_in(...)
      local keymap = vim.deepcopy(own(...) or {})
      fill(keymap, resolved, setup_opts)
      return keymap
    end
    wrapped[stand_in] = own
    return stand_in
  end
  local keymap = type(user) == "table" and vim.deepcopy(user) or {}
  if not fill(keymap, resolved, setup_opts) then return nil end
  return { builtin = keymap.builtin }
end

--- The keys that scroll the builtin preview of a picker opened now: fzf-lua's and the user's.
---@param setup_opts table
---@return table<string, string[]>  fzf action -> keys
local function scrolling_keys(setup_opts)
  local user = setup_opts.keymap
  if type(user) == "function" then
    -- only the rows of the cheatsheet are read from it: with no options of a picker at hand, and one that cannot do
    -- without them leaves fzf-lua's own keys standing
    local ok, value = pcall(user, {})
    user = ok and value or nil
  end
  local mine = type(user) == "table" and type(user.builtin) == "table" and user.builtin or nil

  local ok, defaults = pcall(require, "fzf-lua.defaults")
  local base = ok and vim.tbl_get(defaults, "defaults", "keymap", "builtin") or {}

  local by_key = {}
  local function add(t)
    for key, action in pairs(t) do
      if type(key) == "string" then by_key[canon(key)] = { key = key, action = action } end
    end
  end
  if not mine or mine[1] == true then add(base) end
  add(mine or {})

  local out = {}
  for _, entry in pairs(by_key) do
    if type(entry.action) == "string" then
      out[entry.action] = out[entry.action] or {}
      table.insert(out[entry.action], entry.key)
    end
  end
  return out
end

--- Rows of the cheatsheet for fzf-lua: the keys that really scroll the preview, pickers.nvim's first, `false` for a
--- row with none (fzf-lua has no horizontal scroll). `{}` when fzf-lua is not loaded.
---@param resolved table<string, { lhs: string[] }>
---@return table<string, string|false>
function M.cheatsheet_keys(resolved)
  local config = package.loaded["fzf-lua.config"]
  if type(config) ~= "table" then return {} end
  local keys = scrolling_keys(config.setup_opts or {})

  local out = {}
  for action, fzf_action in pairs(ACTION_TO_FZF) do
    if action:match("^preview_scroll_") then
      local rank = {}
      for i, lhs in ipairs((resolved[action] or {}).lhs or {}) do
        rank[canon(lhs)] = i
      end
      local list = fzf_action and keys[fzf_action] or {}
      table.sort(list, function(a, b)
        local ra, rb = rank[canon(a)] or math.huge, rank[canon(b)] or math.huge
        if ra ~= rb then return ra < rb end
        return a < b
      end)
      out[action] = #list > 0 and table.concat(list, " / ") or false
    end
  end
  return out
end

--- Build the `keymap.builtin` table of pickers.nvim's own keys, whatever the user bound.
---@param resolved table<string, { lhs: string[], modes: string[] }>
---@return table<string, string>
function M.keymap(resolved)
  local builtin = {}

  for action, spec in pairs(resolved) do
    local fzf_action = ACTION_TO_FZF[action]
    if fzf_action then
      for _, lhs in ipairs(spec.lhs) do
        builtin[lhs] = fzf_action
      end
    end
  end

  return builtin
end

--- Actions the user has bound (non-empty lhs) that fzf-lua cannot remap, given
--- the currently resolved config. Used by `:checkhealth pickers` — see
--- `pickers.health`.
---@param resolved table<string, { lhs: string[], modes: string[] }>
---@return string[]
function M.skipped(resolved)
  local out = {}
  for action, spec in pairs(resolved) do
    if ACTION_TO_FZF[action] == false and #spec.lhs > 0 then out[#out + 1] = action end
  end
  table.sort(out)
  return out
end

--- Contribution for `pickers.engines.patcher`: `keymap.builtin`, the user's
--- bindings with the scroll keys of pickers.nvim around them, or nothing when
--- there is nothing to add.
---@param resolved table<string, { lhs: string[], modes: string[], explicit: boolean|nil }>
---@return fun(current: table): table|nil
function M.contribute(resolved)
  return function(current)
    local keymap = keymap_part(resolved, (current or {}).setup_opts or {})
    if keymap == nil then return nil end
    return { keymap = keymap }
  end
end

--- Install the builtin keys globally on their own (the patcher installs every
--- feature together in one call instead), with `pickers.engines.fzf_setup`, which
--- keeps what fzf-lua already holds. No-op when fzf-lua is not installed.
---@param resolved table<string, { lhs: string[], modes: string[], explicit: boolean|nil }>
function M.patch(resolved)
  if not pcall(require, "fzf-lua") then return end
  local ok_config, config = pcall(require, "fzf-lua.config")

  local part = M.contribute(resolved)({ setup_opts = ok_config and config.setup_opts or {} })
  if not part then return end
  pcall(require("pickers.engines.fzf_setup").apply, part)
end

return M
