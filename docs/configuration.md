# Configuration

All keys are optional. Unset keys keep their default values.

What `setup()` is given is checked against the defaults (`lib.lua.config`): an unknown key is reported with the
nearest known one (`smart.limmit` -> did you mean `smart.limit`?), and a value of the wrong type, below its bound or
outside its list of values (`history.fzf_scope`, `link_insert.path`, ...) is reported and left out, so the default
applies. `setup()` can be called again: it replaces the first call. The lower-level `require("pickers.config").apply()`
adds to what the earlier calls said (several lazy.nvim specs for this plugin): a rejected value keeps the value an
earlier call set, `collections` and `mappings` of a later call replace the earlier ones, `tabs.groups` and
`depth_aliases` merge entry by entry (a group set to `false` removes it), any other table merges key by key and a list
replaces. `require("pickers.config").issues()` lists what was dropped.

```lua
require("pickers").setup({
  -- "auto" detects telescope first, then fzf-lua, then snacks.nvim
  engine = "auto",                      -- "auto" | "telescope" | "fzf" | "snacks" | "native"

  -- engine = "native": this plugin's own list (see FEATURES/ENGINES.md). It
  -- answers lists of items; files, grep, smart, directories and the builtins
  -- go to `fallback`.
  native = {
    width = 0.8,           -- share of the editor (0..1), or columns
    height = 0.6,          -- share of the editor (0..1), or lines
    prompt = "top",        -- "top" | "bottom"
    limit = 300,           -- rows kept in order
    budget_ms = 6,         -- a slice of filtering before keys get their turn
    sync_ms = 300,         -- <CR> waits this long for a list still being filtered
    scheme = "default",    -- scoring, as fzf's --scheme: "default" | "path"
    fallback = "auto",     -- "auto" | "telescope" | "fzf" | "snacks"
    keys = {               -- action -> keys, in the prompt
      down = { "<C-n>", "<Down>" }, up = { "<C-p>", "<Up>" },
      page_down = { "<C-f>" }, page_up = { "<C-b>" },
      mark = { "<Tab>" }, mark_up = { "<S-Tab>" },
      confirm = { "<CR>" }, close = { "<Esc>" },
      history_back = { "<C-Up>" }, history_forward = { "<C-Down>" }, -- with history.enabled
      layout = { "<M-p>" },                                           -- the next of `layouts`
      menu = {},                                                      -- the menu of the row (needs preview_mouse); no key by default
    },
    counter = true,        -- "12/340" in the frame of the prompt
    layout = "default",    -- "default" (preview beside the rows) | "vertical" (above them) | "select" (none)
    layouts = { "default", "vertical", "select" }, -- what the layout key steps through
    select = { width = 0.5, height = 0.4 },        -- the size of the "select" layout
    preview = {            -- of a list whose rows have one; scrolls with keys.preview_scroll_*
      width = 0.5,         -- share of the list's width
      height = 0.5,        -- share of the list's height, in the "vertical" layout
      max_bytes = 1048576, -- of a file, the first megabyte is read
      max_line_len = 2000, -- of a line, this many bytes are shown
      debounce_ms = 40,    -- the first preview at once, a following one after this long without a new row
    },
  },

  -- One-time "which CLI tools does this plugin want, and why" popup on the
  -- first setup() after install, built from docs/install.json by lib.nvim's
  -- deps module. false silences it for pickers.nvim only, right here, without
  -- touching any vim.g. `:Lib deps show pickers.nvim` repeats it on demand.
  deps_popup = true,
  preview_mouse = true,           -- every engine: double click in the preview jumps, right click opens a context menu

  -- Root directory that contains git repositories. Optional — only needed
  -- for the "repos" scope; nil is fine otherwise. Defaults to $REPOS_DIR via
  -- lib.nvim's env snapshot if that's set on your machine — this author's
  -- own convention, not a Neovim/OS standard. Set explicitly to override.
  repos_dir = nil,

  -- `keys.markdown_link_insert` (`<M-n>` / `MI`): write the selected entries as
  -- Markdown links into the window behind the picker.
  link_insert = {
    path = "buffer", -- "buffer" (relative to that buffer, ./x ../x) | "cwd" | "absolute" | "env"
    cursor = {
      enable = true, -- false: cursor behind the inserted text
      startinsert = true, -- insert mode, cursor where the link still needs typing
      path_cursor = "end", -- in a filled path: "end" | "start"
    },
  },

  -- User-defined named scopes (see docs/collections.md)
  collections = {
    { name = "notes",    dir = vim.env.REPOS_DIR .. "/Notes",
      keys = { files = "<leader>mnf", grep = "<leader>mng" } },
    { name = "journals", dir = vim.env.REPOS_DIR .. "/Journals",
      prefix = "journal-",
      keys = { files = "<leader>jnf", grep = "<leader>jng" } },
  },

  -- Add or override named dir aliases (merged with built-ins: cwd/home/root/git)
  depth_aliases = {
    work = function() return "/home/user/work" end,
    dots = function() return vim.fn.expand("~/.config") end,
  },

  -- File-listing behaviour for the built-in file pickers (config/cwd/folder/
  -- repos/collections). The `system` scope builds its own fd command and is
  -- unaffected. Telescope and fzf-lua both honour these.
  find = {
    hidden    = true,   -- show dotfiles (.github/, .luarc.json, …)
    no_ignore = false,  -- respect .gitignore/.ignore; set true to list ignored files too
    follow    = true,   -- follow symlinks
    exclude   = nil,    -- optional list of extra globs to skip, e.g. { "node_modules", "*.min.js" }
    -- Honoured by telescope, fzf-lua, and snacks.nvim, for BOTH the file
    -- listing and live grep (as rg -g '!<glob>'), and by the smart action's
    -- own fd/rg calls.
    ignore_list = false, -- true: also exclude lib.nvim's shared ignore list
                         -- (lib.nvim.fs.ignore.list), merged into `exclude`
    native      = true,  -- also apply `exclude` to the engines' NATIVE pickers
                         -- (:FzfLua files/grep, :Telescope find_files/live_grep,
                         -- Snacks.picker files/grep); no-op while `exclude` is empty
  },

  keymaps = {
    enable       = true,
    dir_pick     = "<leader>dp",   -- Dir navigation picker
    explorer     = "<leader>.",    -- File explorer/browser on the active engine
    folder_files = "<leader>fb",   -- Find in interactively picked folder
    config_files = "<leader>fc",   -- Find files in nvim config
    config_grep  = "<leader>gc",   -- Grep in nvim config
    cwd_grep     = "<leader>li",   -- Live grep in CWD
    cwd_files    = nil,            -- Find files in CWD (disabled by default)
    cwd_filegrep = nil,            -- CWD files, filtered by `grep=<pattern>` (disabled by default)
    repos_files  = nil,            -- Pick a repo, then find files (disabled by default)
    repos_grep   = nil,            -- Pick a repo, then live grep  (disabled by default)
    system_files = nil,            -- Systemwide fd search, prompts for query (disabled by default)
    cwd_smart    = nil,            -- Smart (grep + find) in CWD           (disabled by default)
    config_smart = nil,            -- Smart (grep + find) in nvim config    (disabled by default)
    folder_smart = nil,            -- Smart (grep + find) in picked folder  (disabled by default)
    cwd_find_all = nil,            -- "Find all" escape hatch: forces hidden+no_ignore+follow
                                    -- for one search in CWD (disabled by default)
    focus_list   = nil,            -- Back into an open list of the native engine (disabled by default)
  },

  -- Declarative mappings: a second, more flexible keymap surface alongside
  -- keymaps.* above -- any scope×action or builtin name, with an optional
  -- per-entry engine override. Empty by default. See "Declarative mappings"
  -- in docs/keymaps.md.
  mappings = {},

  usercmds = { enable = true },

  -- Smart action: combined grep + find files, merged and ranked. See
  -- "Smart (combined grep + find)" below.
  smart = {
    weights = { filename = 1.0, content = 1.0, both = 25 },
    limit   = 2000,   -- max merged results kept after ranking
    timeout = 3000,   -- per-command (rg/fd) time limit in ms
    debounce = 30,    -- ms after the last keystroke before a search starts
    -- Opt-in recency/frequency ranking boost, disabled by default.
    frecency = {
      enabled = false,
      weight  = 1.0,  -- multiplier applied to the raw frecency score
      dir     = nil,  -- default: stdpath("data") .. "/pickers.nvim"
    },
    -- Collapse multiple grep hits for the same file to its single
    -- best-scoring line, for a denser merged list. Off by default.
    dedup_grep_rows = false,
  },

  -- Native picker history, disabled by default. See "History" below.
  history = {
    enabled = false,
    fzf_scope = "plugin",  -- "plugin" | "global" | "patch" — fzf-lua only
    dir = nil,             -- default: stdpath("data") .. "/pickers.nvim/history"
    limit = 200,
  },

  -- Live result count in the prompt title. Telescope-only, off by default.
  -- See "Result count" below.
  result_count = {
    enabled = false,
    interval_ms = 150,
  },

  -- Cosmetic long-path shortening, off by default. See "Long-path display
  -- shortening" below.
  display = {
    path_shorten = false,
    -- true: telescope shortens a long path to the width of the picker; fzf-lua
    -- and snacks are left as they are. See "Layout switches" below.
    path_adaptive = nil,
  },

  -- Unified in-picker keys: preview scroll + history navigation (patched
  -- globally into telescope/fzf-lua/snacks), plus the create_file/
  -- open_background and other entry actions, patched in too (your own
  -- bindings win; see lua/pickers/entry_actions/README.md). See docs/keymaps.md.
  keys = {
    enable = true,
    preview_scroll_down  = "<PageDown>",
    preview_scroll_up    = "<PageUp>",
    preview_scroll_left  = "<C-Left>",
    preview_scroll_right = "<C-Right>",
    history_back         = "<C-p>",
    history_forward      = "<C-n>",
    create_file          = "<C-a>",
    open_background      = { "<S-CR>", "<C-o>" },
    open_background_show = false, -- opt-in: also display (not focus) the entry in the background window
    preview_toggle       = false, -- opt-in, telescope-only (fzf-lua/snacks ship this natively)
    split                = "<C-s>", -- open selected entry in a horizontal split
    vsplit               = "<C-v>", -- open selected entry in a vertical split
    tab                  = "<C-t>", -- open selected entry in a new tab
    mouse_confirm        = "<2-LeftMouse>", -- double-click a result to open it
    cheatsheet           = { "<C-/>", "<M-?>" }, -- keymap panel; also the title legend (with <S-CR>)
    -- Path copy + system actions: a direct key (works in the prompt) plus
    -- filetree.nvim's chords (normal mode only). Copies take the <Tab>-selected
    -- entries, else the current one.
    copy_absolute         = { "<C-y>", "[a", "[f" },
    copy_dirname          = { "<M-y>", "]a" },
    copy_env_rooted       = { "<M-v>", "[e" },
    copy_project_root     = { "<M-t>", "[R" },
    copy_project_relative = { "<M-e>", "]R" },
    copy_buffer_relative  = { "<M-j>", "]b" },
    markdown_link         = { "<M-l>", "ML", "MM" },
    markdown_link_insert  = { "<M-n>", "MI" }, -- INSERT the links into the window behind the picker
    open_system           = { "<M-o>", "<leader>sm" },
    reveal_in_manager     = { "<M-x>", "<leader>fm" },
    reveal_in_tree        = { "<M-s>", "<leader>ft" }, -- show the entry in the file tree (closes the picker)
    ocr_image             = { "<M-u>", "<leader>io" }, -- read the text of an image entry (images.nvim OCR; closes the picker)
    -- fzf-lua only takes the vertical preview scroll from here; its entry
    -- actions are on fixed keys (ctrl-a, ctrl-o, f1, ctrl-y, alt-*), and the
    -- rest is fzf-native.
    -- split/vsplit/tab are fzf-native too (fixed ctrl-s/ctrl-v/ctrl-t), and
    -- mouse clicks are handled by the fzf binary itself.
  },

  -- Image and PDF previews via images.nvim (soft dependency). On by default,
  -- but only ever active when images.nvim is installed AND the terminal can
  -- draw -- otherwise every engine keeps its own previewer. A PDF additionally
  -- needs pdfport.nvim, which images.nvim reaches. See "Image previews".
  images = {
    enabled = true,
    pdf_text = true, -- telescope + pdfport.nvim: a PDF that cannot be drawn
                     -- previews as extracted text (lazy, first PDF preview)
  },

  -- filetree.nvim's `f` / `gr` run through this plugin when it is installed.
  -- On by default; false makes filetree fall back to its own backends.
  -- See "filetree.nvim integration".
  filetree = {
    enabled = true,
  },
})
```

---

## History

File-based picker history, disabled by default. Files live under
`stdpath("data")/pickers.nvim/history` (override with `history.dir`).

```lua
require("pickers").setup({
  history = {
    enabled = true,
    fzf_scope = "plugin", -- "plugin" | "global" | "patch"
    limit = 200,
  },
})
```

**Telescope has no scope knob.** Telescope's history is a process-wide
singleton (one `History` object, created on first use and reused for the rest
of the session by *every* telescope picker, not just pickers.nvim's — see
`:h telescope.defaults.history`). There's no per-call override, so enabling
history for telescope always behaves like a global default regardless of
`fzf_scope` — this is a Telescope architecture limitation, not a choice made
here. If you already use `telescope-smart-history` (sqlite-backed, scoped by
picker+cwd), keep managing that yourself instead of enabling history here for
telescope — this feature is plain file-based, with no sqlite involvement.

**`fzf_scope` only affects fzf-lua**, where each provider call *can* carry
its own `--history` file:

| `fzf_scope` | Effect |
|---|---|
| `"plugin"` (default) | Separate history files per provider (files/grep/item), set only on pickers.nvim's own fzf-lua calls. Doesn't touch your own `fzf-lua.setup()`. |
| `"global"` | pickers.nvim doesn't set its own `fzf_opts`; in your own `fzf-lua.setup()` pass `fzf_opts = require("pickers.history").fzf_opts(require("pickers.config").get())` (both functions take the config; `.telescope_opts(cfg)` is the telescope counterpart, which pickers.nvim already applies). One shared history file, same as `"patch"`. |
| `"patch"` | pickers.nvim calls `fzf-lua`'s `setup()` itself (deferred via `vim.schedule`, merged non-destructively) so your own direct `:FzfLua` usage also gets the shared history file — no config change needed on your end. |

**This `history` config has no effect on snacks.nvim.** Unlike telescope/fzf-lua
(no history unless you opt in), snacks.picker's history is a built-in, always-on
feature of the picker core itself — every `Snacks.picker.*` call gets its own
per-source history file at `stdpath("data")/snacks/picker_<source>.history`,
with no `enabled`/`dir`/`limit` knob exposed anywhere in its `opts` schema (see
`snacks/picker/core/picker.lua` — history is created unconditionally in
`Picker.new`, not read from config). Setting `history.enabled = true` while
using the snacks engine is therefore a no-op for snacks specifically; it still
takes effect for telescope/fzf-lua if you have them installed alongside it.
Snacks history navigation (`<C-Up>`/`<C-Down>` by default) is separate from,
and additive with, the `history_back`/`history_forward` keys in
[docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions).

---

## Result count

Shows the live result count in the prompt window's title, e.g. `Find Files
(128)`. **Telescope-only** — fzf-lua and snacks.nvim both already show a
position/total counter natively, so this has no effect there and is
skipped. **Disabled by default.**

```lua
require("pickers").setup({
  result_count = {
    enabled = true,
    interval_ms = 150,   -- how often the count is re-read, in ms
  },
})
```

Updates by polling the entry manager every `interval_ms` (default 150) while
the results buffer is open (not event-driven) — result counts can change asynchronously as a
live finder (e.g. `live_grep`) streams in matches, with no `CursorMoved` or
`TextChanged` event to hang the update off of.

---

## Smart (combined grep + find)

The `smart` action runs `rg` (content) **and** `fd` (filenames) for the same
live query and merges both result sets into **one list ranked by relevance** —
see [docs/commands.md](commands.md#the-smart-action) for what it does and how to
open it (`:Pickers <scope> smart`, per-scope/collection `*_smart` keymaps, or
`:{PascalName}Smart`). This section covers only the tuning knobs.

All three engines drive the same core (`lua/pickers/smart/`), so the ranking is
identical regardless of engine. The scorer is deliberately simple and
transparent (a substring/subsequence matcher with prefix/word-boundary/exact
bonuses); these weights only decide the *relative* order between a filename hit
and a content hit.

```lua
require("pickers").setup({
  smart = {
    weights = {
      filename = 1.0,  -- multiplier for the filename-match component (fd hits)
      content  = 1.0,  -- multiplier for the grep content-match component (rg hits)
      both     = 25,   -- flat bonus added to a file that ALSO has grep hits
    },
    limit   = 2000,    -- max merged results kept after ranking
    timeout = 3000,    -- per-command (rg/fd) wait timeout in ms
  },
})
```

Tuning guide:

- **Favour filenames** (typing a name should surface the file itself first):
  raise `weights.filename` or lower `weights.content`.
- **Favour content** (you mostly search inside files): raise `weights.content`.
- **`weights.both`** floats a file that is matched by name *and* contains
  matches above lone hits of either kind — its grep rows still appear on their
  own merits. Set it to `0` to disable that boost.
- **`limit`** caps the merged list after ranking; lower it on huge trees if the
  picker feels heavy.
- **`timeout`** bounds each per-keystroke `rg` call, and how long a search
  waits for the file listing of a root to arrive (it is listed once per picker,
  see `FEATURES/ACTIONS.md`). The editor does not wait for either: the search
  runs beside it, and a newer keystroke cancels it.

Requirements: `fd` (or `fdfind`) and `rg` on `PATH`. The files half honours
`find` (hidden/no_ignore/follow/exclude); the grep half always searches
`--hidden --no-ignore-vcs --smart-case` plus `find.exclude`, exactly like
`live_grep`. On the
fzf-lua engine the smart action needs fzf ≥ 0.45 (Lua-function live mode); use
telescope or snacks on older fzf.

### Frecency (opt-in ranking boost)

`smart.frecency.enabled = true` adds a recency/frequency bonus to the score
of any file you've opened before, so a file you edit often outranks an
equal-scoring stranger. Visits are recorded on `BufReadPost` (real, listed
file buffers only) and persisted as JSON under
`stdpath("data")/pickers.nvim/frecency.json` (override with
`smart.frecency.dir`). The bonus combines visit frequency (log-dampened, so
one file opened hundreds of times doesn't permanently dominate) with how
recently it was last opened (a visit from the last hour counts far more
than one from a month ago); tune the overall strength with
`smart.frecency.weight`. See `lua/pickers/smart/frecency.lua`.

### Dedup grep rows (opt-in)

`smart.dedup_grep_rows = true` collapses multiple grep hits for the same
file down to its single highest-scoring line, for users who want the merged
list denser (one row per file instead of one row per match). The file's
other matches are dropped entirely, not merged into the kept row — this is
a display-density choice, not a re-scoring. Off by default.

---

## Long-path display shortening

Cosmetic only, **disabled by default**. When on, long paths in the results
list are visually shortened by each engine's own native mechanism — no
pickers.nvim-side logic:

```lua
require("pickers").setup({
  display = {
    path_shorten = true,
  },
})
```

| Engine | Effect |
|---|---|
| telescope | `path_display = { "shorten" }` passed to `find_files`/`live_grep` |
| fzf-lua | `path_shorten = true` passed to `files`/`live_grep` |
| snacks | no-op — snacks already truncates the displayed path to fit the available column width by default, so there's nothing to opt into |

## Layout switches (`cycle`, `prompt_top`, `preview_wrap`, `path_adaptive`)

Three more cosmetic switches under `display`, each `nil` by default (the engine
keeps its own behaviour) until you set a boolean. They are patched onto each
engine's global config, so native pickers (`:FzfLua files`, `:Telescope
find_files`, …) follow too:

```lua
require("pickers").setup({
  display = { cycle = true, prompt_top = true, preview_wrap = false },
})
```

| Switch | telescope | fzf-lua | snacks |
|---|---|---|---|
| `cycle` | `scroll_strategy` `"cycle"`/`"limit"` | `--cycle` | already cycles — untouched |
| `prompt_top` | `sorting_strategy` + `layout_config.prompt_position` | `--layout` `reverse`/`default` | layout-dependent — untouched |
| `path_adaptive` | `path_display` function fitting long paths to the picker width (lib.nvim `fs.path_shorten`) | no equivalent — untouched | truncates by itself — untouched |
| `preview_wrap` | no option (its previewer always turns wrap off) — untouched | `winopts.preview.wrap` | `win.preview.wo.wrap` |

---

## Image previews

An image entry in the results (`.png`, `.jpg`, `.webp`, … — whatever
images.nvim's own `extensions` lists) is drawn as a picture in the preview
window instead of previewed as bytes. Requires
[images.nvim](https://github.com/WKDSteve/images.nvim); **on by default**,
and inert without it.

A `.pdf` entry previews as its first page, on the same switch, when
[pdfport.nvim](https://github.com/WKDSteve/pdfport.nvim) and poppler's
`pdftoppm` are there as well — images.nvim reaches both, pickers.nvim never
does. Which page and at what resolution is images.nvim's own
`pdf = { enabled, page, dpi }`; the switch below turns the whole integration
off, images and pages alike.

```lua
require("pickers").setup({
  images = {
    enabled = true,   -- false keeps the engine's text preview even with images.nvim installed
  },
})
```

| Engine | Effect |
|---|---|
| snacks | `pick_files`, `smart` and `pick_item` draw image and PDF entries; anything else falls through to snacks' own `preview.file` |
| telescope | `pick_files` and `pick_item` draw image and PDF entries; anything else goes to telescope's own buffer previewer. `smart` keeps `grep_previewer`, which has to jump to a matched line |
| fzf-lua | no-op — its builtin previewer has no per-call Lua hook and ships image support of its own (`previewers.builtin.extensions` = chafa/viu/ueberzug) |

Being "enabled" is not the same as being active: images.nvim must be installed
*and* report that the terminal can draw. On a terminal it does not recognise
the answer is no and the text preview stays — deliberately, since an empty
preview window would be worse than the one the engine already had.
images.nvim's `display.assume_supported = true` overrides that detection.
`:checkhealth pickers` names which state applies — switched off, images.nvim
absent, present but unable to draw on this terminal, or active — and reports
separately whether PDF pages can be rasterized.

Full details, and why each engine draws the line where it does, in
[FEATURES/IMAGES.md](FEATURES/IMAGES.md).

## filetree.nvim integration

With [filetree.nvim](https://github.com/WKDSteve/filetree.nvim) installed,
its `f` (find files) and `gr` (grep) on a tree node, and `tf` / `tg` which force
this plugin, hand the node's directory to pickers.nvim. Engine choice, `find.*`
flags and entry actions are then the ones the rest of your setup uses. Nothing
needs wiring on either side, and **it is on by default**.

Either end can switch it off; filetree then falls back to its own backends
(telescope, fzf-lua, ...):

```lua
require("pickers").setup({
  filetree = { enabled = false },   -- do not let filetree.nvim drive pickers.nvim
})
-- and, on filetree.nvim's side:
require("filetree").setup({ integrations = { pickers = false } })
```

The entry point is `require("pickers.integrations.filetree")`:
`files(dir, { query, on_select })` and `grep(dir, { query, extra_args })`, both
returning `false` when disabled, when no engine is installed, or when `dir` is
not a directory.

`on_select(path)` is called with the absolute path of the file that was picked,
after the engine opened it (a multi-selection is not reported). filetree.nvim
uses it to reveal the file in its tree. It works on all three engines: telescope
enhances `select_default`, snacks wraps `confirm` around its own `jump`, fzf-lua
wraps its default `files` action; in each the engine's own opening is unchanged.

---

## Quickfix

The quickfix/location window's preview float and refine filter — see
[FEATURES/QUICKFIX.md](FEATURES/QUICKFIX.md). On by default; no engine involved.

```lua
quickfix = {
  enabled = true,
  preview = {
    enabled = true,     -- the float above the list
    height = 12,        -- rows
    context = 4,        -- lines shown above the entry's line
    border = "rounded",
    delay_ms = 40,      -- debounce after CursorMoved
  },
  keys = {              -- buffer-local in the list window; false unbinds
    filter = "zf",
    restore = "zF",
    toggle_preview = "p",
  },
},
```

## Tabs

Tab groups cycled from inside a picker — see [FEATURES/TABS.md](FEATURES/TABS.md).
A group given in `setup()` replaces the default group of the same name
wholesale; `false` drops one.

```lua
tabs = {
  groups = {
    default = { "cwd files", "cwd grep", "builtin buffers" },
    git = { "builtin git_branches", "builtin git_log", "builtin git_stash" },
  },
},
keys = {
  tab_next = false,   -- e.g. "<Tab>"; opt-in, telescope + snacks
  tab_prev = false,   -- e.g. "<S-Tab>"
},
```
