---@module 'pickers.keys'
---@brief Engine-agnostic in-picker keymaps: preview scroll, history navigation,
---and the create_file/open_background entry actions — one config surface for
---everything that acts *inside* an open picker (as opposed to `keymaps`, which
---launches a scope in the first place).
---@description
--- Engine-neutral action names, translated per engine:
---
---   preview_scroll_down   preview_scroll_up
---   preview_scroll_left   preview_scroll_right
---   history_back          history_forward
---   create_file           open_background
---   preview_toggle
---   split   vsplit   tab
---   mouse_confirm
---
--- Installation mirrors `pickers.history`: rather than injecting per-call into
--- every engine adapter, preview-scroll/history are patched onto each engine's
--- *global* config, so they apply to every picker that engine opens —
--- pickers.nvim's own pickers AND native builtins (git/lsp/…):
---
---   telescope → `telescope.setup({ defaults = { mappings = ... } })`  (patch)
---   fzf-lua   → `fzf-lua.setup({ keymap = { builtin = ... } })`       (patch)
---   snacks    → `Snacks.picker` `win` keys  (via entry_actions.patch)  (patch)
---
--- On fzf-lua what the user bound on a key stays, unless the key was set in `cfg.keys`
--- (`pickers.keys.adapters.fzf`).
---
--- Snacks is the exception for THIS module: pickers.nvim does not own
--- `Snacks.setup()`, so `keys.patch()` leaves it alone; its keys are installed by
--- `pickers.entry_actions.patch` (into `Snacks.config.picker`). `keys.snacks_win()`
--- stays public for a host that prefers to merge by hand into its own
--- `require("snacks").setup({ picker = ... })` — see docs/keymaps.md.
---
--- fzf-lua is the documented capability gap: its builtin previewer has vertical
--- preview scroll but no horizontal scroll, and its `--history` binds ctrl-p /
--- ctrl-n natively (not remappable here). Unmappable actions are skipped and
--- reported once via `notify.debug` — see `pickers.keys.adapters.fzf`.
---
--- `create_file`/`open_background` are NOT patched globally like the other
--- four actions — unlike preview-scroll/history (built-in engine actions),
--- they run pickers.nvim-specific logic (`pickers.entry_actions.*`), so they
--- follow the same "you merge it into your own setup()" model as before. Only
--- the *config* (`cfg.keys.create_file`/`cfg.keys.open_background`) moved into
--- this unified namespace; see `pickers.entry_actions` for the adapters that
--- read `pickers.keys.resolve()` to build their mapping tables.
---
--- `preview_toggle` is opt-in (`false`/unbound by default) and telescope-only:
--- fzf-lua ships this natively on `<F4>`, snacks on `<A-p>` — neither needs
--- pickers.nvim to provide it. Telescope ships the underlying action
--- (`actions.layout.toggle_preview`) but binds no key to it by default, so
--- this fills that one gap. It IS patched globally (unlike create_file/
--- open_background) since it's a plain built-in telescope action, same as
--- preview-scroll/history.
---
--- `split`/`vsplit`/`tab` open the selected entry in a horizontal/vertical
--- split or a new tab instead of the current window. All three engines
--- already ship the underlying primitive natively (telescope
--- `actions.select_horizontal`/`select_vertical`/`select_tab`, snacks
--- `actions.split`/`vsplit`/`tab`, fzf-lua's fixed `ctrl-s`/`ctrl-v`/`ctrl-t`)
--- so — like `preview_toggle` on fzf-lua/snacks — this is pure `keys.patch()`
--- wiring, no pickers.nvim-side logic. fzf-lua's keys are fixed/unremappable
--- (same class as its history keys) and simply not patched; snacks' action
--- names happen to equal pickers.nvim's (`split`/`vsplit`/`tab`), so they pass
--- straight through like preview-scroll/history do.
---
--- `mouse_confirm` double-clicks a result open (same as `<CR>`), results-
--- window/normal-mode only:
---   telescope → `actions.select_default`, bound in `mappings.n` (telescope
---               has no default mouse mapping at all -- the actual gap).
---   snacks    → its own `list.keys["<2-LeftMouse>"] = "confirm"` default;
---               patched here too so a custom lhs/unbind in `cfg.keys` is
---               still honored by `keys.snacks_win()`.
---   fzf-lua   → not exposed via `keymap.builtin`; the underlying fzf binary
---               handles mouse clicks itself, same capability-gap class as
---               its history keys (see `pickers.keys.adapters.fzf`).
---
--- `copy_absolute`/`copy_dirname`/`copy_env_rooted`/`copy_project_root`/
--- `copy_project_relative`/`copy_buffer_relative`/`markdown_link` copy the
--- selected entries' paths in various formats (see
--- `pickers.entry_actions.path_copy`) -- the curated subset of filetree.nvim's
--- path-copy family that still makes sense on a picker result row -- and
--- `open_system`/`reveal_in_manager` hand the entry to the OS (default
--- application / file manager, `pickers.entry_actions.system`);
--- `reveal_in_tree` shows it in the file tree instead
--- (`pickers.entry_actions.tree_reveal`, fzf-lua `alt-s`). "Selected"
--- follows filetree.nvim's marks idiom: the multi-selection (Tab) when there
--- is one, else the current entry.
---
--- Every prompt starts in INSERT mode, where plain printable keys are just
--- characters of the query -- filetree.nvim's chords (`[a`, `ML`, `<leader>sm`)
--- can never fire there. So each of these actions carries TWO kinds of lhs:
--- a direct Ctrl/Alt key (`<C-y>`, `<M-l>`, ...) bound in insert AND normal
--- mode, and the filetree chords, bound in normal mode only (`chord_modes`,
--- resolved per lhs by `M.modes_for`) so they never swallow typed characters.
--- Like `create_file`/`open_background`/`cheatsheet`, these run pickers.nvim-
--- specific logic, so they are NOT patched globally by `M.patch()` --
--- telescope/snacks read `keys.resolve()` directly in their entry_actions
--- adapters, and fzf-lua's bindings are fixed (`ctrl-y`/`alt-y`/`alt-v`/`alt-t`/
--- `alt-e`/`alt-j`/`alt-l`/`alt-o`/`alt-x`; fzf's own bind syntax has no
--- multi-keystroke chord, so the fzf-lua adapter uses the same single physical
--- keys the direct lhs above resolve to -- see
--- `pickers.entry_actions.adapters.fzf`).
---
--- `cheatsheet` opens a read-only panel (`pickers.cheatsheet`) listing every
--- currently-bound action in this table. Defaults to `<C-/>` (plus `<M-?>`), NOT `<C-?>`:
--- every picker prompt starts in insert mode, where a raw `?` just searches
--- for a literal question mark, and `<C-?>` resolves (in Neovim's own
--- termcode translation, verified via `keytrans()`) to the same byte
--- (0x7F / DEL) that Backspace sends in many terminal setups -- binding it
--- would fire the cheatsheet on every backspace instead. `<C-/>` round-trips
--- through `keytrans()` as its own distinct key. Like create_file/
--- open_background, this runs pickers.nvim-specific logic (not a plain
--- built-in engine action), so it is NOT patched globally by `M.patch()` --
--- telescope/snacks read `keys.resolve()` directly in their entry_actions
--- adapters, and fzf-lua's binding is fixed (same class as its ctrl-a/
--- ctrl-o, see `pickers.entry_actions.adapters.fzf`).

local M = {}

--- Engine-neutral action spec: default lhs + the modes each action binds in.
--- The concrete lhs come from `cfg.keys`; `modes` are fixed per action (preview
--- scroll works in insert + normal, history only in insert, matching how the
--- prompt is used).
---@type table<string, { default: string|string[]|false, modes: string[], chord_modes: string[]|nil }>
M.ACTIONS = {
  preview_scroll_down = { default = "<PageDown>", modes = { "i", "n" } },
  preview_scroll_up = { default = "<PageUp>", modes = { "i", "n" } },
  preview_scroll_left = { default = "<C-Left>", modes = { "i", "n" } },
  preview_scroll_right = { default = "<C-Right>", modes = { "i", "n" } },
  history_back = { default = "<C-p>", modes = { "i" } },
  history_forward = { default = "<C-n>", modes = { "i" } },
  create_file = { default = "<C-a>", modes = { "i", "n" } },
  open_background = { default = { "<S-CR>", "<C-o>" }, modes = { "i", "n" } },
  -- Opt-in (false = unbound by default): fzf-lua ships this natively on
  -- <F4>, snacks on <A-p> -- neither needs pickers.nvim to provide it, only
  -- telescope has the action (actions.layout.toggle_preview) with no
  -- default key bound to it.
  preview_toggle = { default = false, modes = { "i", "n" } },
  -- Open the selected entry in a split/vsplit/new tab. All three engines
  -- already ship the primitive natively; unified here for a consistent lhs
  -- across engines (mirrors the old fzf-lua config's ctrl-s/ctrl-v/ctrl-t).
  split = { default = "<C-s>", modes = { "i", "n" } },
  vsplit = { default = "<C-v>", modes = { "i", "n" } },
  tab = { default = "<C-t>", modes = { "i", "n" } },
  -- Results-window only: a click always focuses that buffer first, which is
  -- never in insert mode (only the prompt buffer is), so "n" is the only
  -- mode that can ever see this lhs.
  mouse_confirm = { default = "<2-LeftMouse>", modes = { "n" } },
  -- Read-only keymap cheatsheet (pickers.cheatsheet). NOT a bare "<C-?>" -- see
  -- the @description block above; "<M-?>" (Alt-Shift-/) is safe, it has no
  -- byte in common with Backspace.
  cheatsheet = { default = { "<C-/>", "<M-?>" }, modes = { "i", "n" } },
  -- Path-copy + system entry actions (pickers.entry_actions.path_copy/system).
  -- Each default is a direct key (Ctrl/Alt, works in the prompt too) plus the
  -- filetree.nvim chords, which only ever bind in normal mode -- see
  -- `chord_modes` and `M.modes_for`. Ctrl-y/Alt-y/Alt-r/Alt-l are the same
  -- physical keys fzf-lua gets (its bind syntax has no chords at all).
  copy_absolute = {
    default = { "<C-y>", "[a", "[f" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  copy_dirname = { default = { "<M-y>", "]a" }, modes = { "i", "n" }, chord_modes = { "n" } },
  copy_env_rooted = { default = { "<M-v>", "[e" }, modes = { "i", "n" }, chord_modes = { "n" } },
  copy_project_root = { default = { "<M-t>", "[R" }, modes = { "i", "n" }, chord_modes = { "n" } },
  copy_project_relative = {
    default = { "<M-e>", "]R" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  copy_buffer_relative = {
    default = { "<M-j>", "]b" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  markdown_link = {
    default = { "<M-l>", "ML", "MM" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  markdown_link_insert = {
    default = { "<M-n>", "MI" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  open_system = {
    default = { "<M-o>", "<leader>sm" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  reveal_in_manager = {
    default = { "<M-x>", "<leader>fm" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  -- Show the entry in the file tree (pickers.entry_actions.tree_reveal).
  reveal_in_tree = {
    default = { "<M-s>", "<leader>ft" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  -- Read the text of an image entry with images.nvim's OCR (pickers.entry_actions.ocr_image).
  ocr_image = {
    default = { "<M-u>", "<leader>io" },
    modes = { "i", "n" },
    chord_modes = { "n" },
  },
  -- Opt-in (false = unbound): switch to the next/previous target of the
  -- active pickers.tabs group, the typed query carried along. Unbound by
  -- default because <Tab> is telescope's multi-select toggle -- a host that
  -- wants tab groups picks the key. telescope + snacks only: fzf-lua's
  -- `keymap.builtin` cannot run Lua (see pickers.keys.adapters.fzf).
  tab_next = { default = false, modes = { "i", "n" } },
  tab_prev = { default = false, modes = { "i", "n" } },
}

--- Stable iteration order (pairs() is unordered; adapters and tests want
--- deterministic output).
---@type string[]
M.ORDER = {
  "preview_scroll_down",
  "preview_scroll_up",
  "preview_scroll_left",
  "preview_scroll_right",
  "history_back",
  "history_forward",
  "create_file",
  "open_background",
  "preview_toggle",
  "split",
  "vsplit",
  "tab",
  "mouse_confirm",
  "cheatsheet",
  "copy_absolute",
  "copy_dirname",
  "copy_env_rooted",
  "copy_project_root",
  "copy_project_relative",
  "copy_buffer_relative",
  "markdown_link",
  "markdown_link_insert",
  "open_system",
  "reveal_in_manager",
  "reveal_in_tree",
  "ocr_image",
  "tab_next",
  "tab_prev",
}

--- Normalise one raw config value into a list of lhs strings.
---   string     → { string }
---   string[]   → filtered copy
---   false/nil  → {}   (nil is only reached when DEFAULTS omit the key)
---@internal
---@param v string|string[]|false|nil
---@return string[]
local function to_lhs_list(v)
  if type(v) == "string" then return { v } end
  if type(v) == "table" then
    local out = {}
    for _, x in ipairs(v) do
      if type(x) == "string" and x ~= "" then out[#out + 1] = x end
    end
    return out
  end
  return {}
end

--- Resolve the active config into `action -> { lhs = string[], modes = string[] }`; `explicit` says the key was set
--- by the user (in `setup()`, or a value other than the default), which wins over what the engine has on it.
--- Returns an empty table when the whole feature is disabled (`keys.enable=false`),
--- keeping every adapter fully inert.
---@param cfg Pickers.Config|nil
---@return table<string, { lhs: string[], modes: string[], chord_modes: string[]|nil, explicit: boolean }>
function M.resolve(cfg)
  cfg = cfg or require("pickers.config").get()
  local kc = cfg.keys or {}
  if kc.enable == false then return {} end

  local out = {}
  for _, name in ipairs(M.ORDER) do
    local spec = M.ACTIONS[name]
    local raw = kc[name]
    if raw == nil then raw = spec.default end
    local explicit = require("pickers.config").is_set("keys", name)
      or not vim.deep_equal(raw, spec.default)
    out[name] = {
      lhs = to_lhs_list(raw),
      modes = spec.modes,
      chord_modes = spec.chord_modes,
      explicit = explicit,
    }
  end
  return out
end

--- Tokens that look like one special key but really produce text (or open a
--- chord): binding them in the prompt's insert mode would swallow typed input.
local TEXT_TOKENS = { space = true, lt = true, bar = true, bslash = true }
TEXT_TOKENS.leader, TEXT_TOKENS.localleader = true, true

--- Whether `lhs` is one non-printing key press (`<C-y>`, `<M-l>`, `<S-CR>`,
--- `<F1>`), as opposed to a chord of several presses (`[a`, `ML`,
--- `<leader>sm`) or a printable one.
---@param lhs string
---@return boolean
function M.is_direct(lhs)
  local inner = lhs:match("^<([^<>]+)>$")
  if inner == nil or TEXT_TOKENS[inner:lower()] then return false end
  -- `<S-a>` is just a capital A: it types a character like a bare one does.
  if inner:match("^[Ss]%-[%w%p]$") then return false end
  return true
end

--- The modes `lhs` may bind in for a resolved action. A chord lhs of an action
--- that declares `chord_modes` is limited to those (normal mode): in the
--- prompt's insert mode `[`, `a`, `M`, `L` are just characters of the query,
--- and every picker prompt starts in insert mode -- which is exactly why
--- filetree.nvim's chords did nothing there. Every other lhs keeps the
--- action's own modes.
---@param spec { lhs: string[], modes: string[], chord_modes: string[]|nil }
---@param lhs string
---@return string[]
function M.modes_for(spec, lhs)
  if spec.chord_modes and not M.is_direct(lhs) then return spec.chord_modes end
  return spec.modes
end

-- ── Engine exports ────────────────────────────────────────────────────────────

--- Snacks `win` keys table for `require("snacks").setup({ picker = { win = ... } })`.
--- Returns `{ input = {keys=...}, list = {keys=...}, preview = {keys=...} }`.
---@param cfg Pickers.Config|nil
---@return { input: { keys: table }, list: { keys: table }, preview: { keys: table } }
function M.snacks_win(cfg)
  return require("pickers.keys.adapters.snacks").win(M.resolve(cfg))
end

--- Snacks `actions` table for `require("snacks").setup({ picker = { actions = ... } })`:
--- the pickers.nvim-side functions behind `tab_next`/`tab_prev`, which snacks
--- resolves by the action *name* the `win` keys reference.
---@return table<string, fun(picker: table)>
function M.snacks_actions()
  return require("pickers.keys.adapters.snacks").actions()
end

--- Telescope `defaults.mappings` table (`{ i = {...}, n = {...} }`).
---@param cfg Pickers.Config|nil
---@return { i: table<string, function>, n: table<string, function> }
function M.telescope_mappings(cfg)
  return require("pickers.keys.adapters.telescope").mappings(M.resolve(cfg))
end

--- fzf-lua `keymap.builtin` table.
---@param cfg Pickers.Config|nil
---@return table<string, string>
function M.fzf_keymap(cfg)
  return require("pickers.keys.adapters.fzf").keymap(M.resolve(cfg))
end

--- Actions bound in the active config that fzf-lua cannot remap (its builtin
--- previewer has no horizontal preview scroll, and history is fzf-native,
--- fixed to ctrl-p/ctrl-n). Empty when nothing is bound to them, or the whole
--- `keys` feature is disabled. Consumed by `:checkhealth pickers`.
---@param cfg Pickers.Config|nil
---@return string[]
function M.fzf_skipped(cfg)
  return require("pickers.keys.adapters.fzf").skipped(M.resolve(cfg))
end

--- Contributions for `pickers.engines.patcher`: the in-picker keys (preview
--- scroll, history, split/tab, ...) for telescope and fzf-lua. Empty when the
--- whole feature is off or nothing is bound. Snacks gets its keys through
--- `pickers.entry_actions.patch`, which also carries the entry actions.
---
--- The keys land on each engine's GLOBAL config, so they apply to every picker
--- it opens -- pickers.nvim's own AND native builtins (git/lsp/...). The
--- patcher waits until the engine is actually loaded (`when_loaded`), so this
--- never forces `require("telescope")` on a startup that opens no picker; the
--- telescope contribution folds into `defaults.mappings` itself (telescope
--- replaces that table on a second `setup()`), the user's own lhs winning --
--- see `pickers.keys.adapters.telescope`.
---@param cfg Pickers.Config|nil
---@return table<string, function>
function M.contribute(cfg)
  cfg = cfg or require("pickers.config").get()
  if cfg.keys and cfg.keys.enable == false then return {} end
  local resolved = M.resolve(cfg)
  if vim.tbl_isempty(resolved) then return {} end
  return {
    telescope = require("pickers.keys.adapters.telescope").contribute(resolved),
    ["fzf-lua"] = require("pickers.keys.adapters.fzf").contribute(resolved),
  }
end

--- Install the in-picker keys AND the entry actions on their own. No-op when
--- disabled. `bindings.setup` installs every feature together through
--- `pickers.engines.patcher` instead; this stays for a host that wants just
--- these two.
---@param cfg Pickers.Config|nil
function M.patch(cfg)
  require("pickers.engines.patcher").install(cfg, { "pickers.keys", "pickers.entry_actions.patch" })
end

return M
