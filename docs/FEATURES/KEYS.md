# Keys

Two separate surfaces, deliberately not merged: `keymaps`/`mappings` **launch**
a picker from normal mode, `keys` acts **inside** one that is already open.

## Launch keymaps

The fixed set — `cwd_files`, `cwd_grep`, `config_files`, `config_grep`,
`folder_files`, `dir_pick`, `explorer`, and the opt-in `repos_*`, `system_*`,
`*_smart`, `cwd_filegrep`, `cwd_find_all`, `focus_list`. Each is a named config field, so a single key is
remapped or disabled (`nil`) without touching the rest.

Most default to `nil` on purpose. A plugin that claims `<leader>ff` on install
is making a decision that belongs to the user; the ones that are bound by
default are the ones with no plausible alternative owner.

- **Module:** [`bindings/keymaps.lua`](../../lua/pickers/bindings/keymaps.lua)
- **Config:** `keymaps.*`
- **Keymaps:** see [`docs/keymaps.md`](../keymaps.md)

## Declarative mappings

One flat table listing every picker action by name, each with an lhs and an
optional per-entry `engine`. It does **not** supersede the fixed `keymaps.*`
fields — it is the surface for "this one key should always use telescope even
though my default is snacks", which the named fields cannot express.

- **Module:** [`mappings/init.lua`](../../lua/pickers/mappings/init.lua)
- **Config:** `mappings`

## which-key labels

Nothing is registered. which-key reads the mappings itself and labels each one
from its own `desc`, so a separate label table would only give one string two
places to drift apart -- which is exactly what happened while it existed, and
why it is gone.

- **Module:** [`bindings/keymaps.lua`](../../lua/pickers/bindings/keymaps.lua)

## In-picker keys

The part that costs the most and shows the least: preview scrolling, history
navigation and the entry actions are defined **once** and translated per
engine, so the same key does the same thing on telescope, fzf-lua and snacks.

Twenty-eight actions, covering preview scroll (four directions), history back
and forward, `create_file`, `open_background`, `preview_toggle`, `split`,
`vsplit`, `tab`, `mouse_confirm`, `cheatsheet`, the path-copy family
(`copy_absolute`, `copy_dirname`, `copy_env_rooted`, `copy_project_root`,
`copy_project_relative`, `copy_buffer_relative`, `markdown_link`,
`markdown_link_insert`), the system actions (`open_system`,
`reveal_in_manager`), `reveal_in_tree`, `ocr_image`, and the opt-in
`tab_next`/`tab_prev`.

**fzf-lua is the capability gap, and it is a real one.** Its builtin previewer
has no horizontal preview scroll; its history is fzf's own `--history` bound to
`ctrl-p`/`ctrl-n` natively; its entry-action bindings are fixed to
`ctrl-a`/`ctrl-o`/`f1` in fzf's own bind syntax, which is not
translatable from Neovim keymap notation; and mouse clicks are handled by the
fzf binary itself, outside `keymap.builtin`. None of those are remappable
there. Unmappable actions are skipped without a notification;
`:checkhealth pickers` lists the bound ones.

The preview scroll keys stay yours on fzf-lua: a key set in
`keys.preview_scroll_*` wins, else what you bound on it in fzf-lua, else the
default ([how](../keymaps.md#installation-across-engines)).

- **Module:** [`keys/`](../../lua/pickers/keys/)
- **Config:** `keys.*`
- **Reference:** the per-engine table in
  [`docs/keymaps.md`](../keymaps.md#in-picker-keys-preview-scroll--history--entry-actions)

### Mouse confirm

A double-click opens the entry, same as `<CR>`. Telescope has no default mouse
mapping at all, which is the actual gap this closes there — patched into
`mappings.n` for the results window only, since a click always focuses that
buffer first and it is never in insert mode. Snacks already ships it; it is
translated there anyway so a custom lhs or `false` in the user's own config is
still honoured.

- **Config:** `keys.mouse_confirm` (default `<2-LeftMouse>`)

### Create file from the picker

Prompt for a name, create the file or folder, open it — driven from inside the
picker with the current entry's path as the starting point. The shared core
does notify + prompt + create; the per-engine parts (extracting the entry path,
closing or deferring the picker) live in sibling adapter modules, so the core
never learns which engine it is running under.

- **Module:** [`entry_actions/create_file.lua`](../../lua/pickers/entry_actions/create_file.lua),
  adapters in `entry_actions/{extract,adapters}/`
- **Config:** `keys.create_file` (default `<C-a>`)

### Open in the background

Loads the selected entry without moving focus — `bufadd` + `bufload`, no
window, no focus change. Opt-in, `keys.open_background_show = true`
additionally points the window *behind* the picker at the entry and its line
where the engine exposes one, still without moving keyboard focus.

- **Module:** [`entry_actions/open_background.lua`](../../lua/pickers/entry_actions/open_background.lua)
- **Config:** `keys.open_background` (default `<S-CR>`, `<C-o>`),
  `keys.open_background_show` (default `false`)

### Split, vsplit, tab

Open the entry in a horizontal split, vertical split or new tab. All three
engines ship the underlying primitive already, so this is pure
translation-table wiring with no logic of its own — the point is a consistent
lhs (`<C-s>`/`<C-v>`/`<C-t>`) across engines rather than three different ones.

- **Config:** `keys.split`, `keys.vsplit`, `keys.tab`

### Cheatsheet

Opens a read-only floating panel (`pickers.cheatsheet`, via `ui.kit.viewer`)
listing every currently-bound `keys.*` action, built from
`pickers.keys.resolve()` so a remapped or unbound key shows up as what it
actually is, not what DEFAULTS.lua says it should be. `q`/`<Esc>` or losing
focus closes it. The rows are grouped, and **Essentials** — the cheatsheet key
itself and `open_background` (`<S-CR>`, "add to the buffer list, no focus
switch") — comes first: those are the two keys worth knowing before any other.

Not `<C-?>`: every picker prompt starts in insert mode, so a raw `?` just
searches for a literal question mark, and Neovim resolves `<C-?>` to the same
byte (`0x7F`/`DEL`) that Backspace sends in many terminals — that would open
the cheatsheet on every backspace. `<C-/>` round-trips through Neovim's own
key translation as a distinct key instead, and `<M-?>` (Alt-Shift-/) is bound
as a second lhs.

Runs pickers.nvim-specific logic like `create_file`/`open_background`, so it
does not close the picker on telescope/snacks (both plain Neovim floats — the
panel opens on top) but does on fzf-lua, which resumes the picker once the
panel closes (same shape as `open_background`'s resume, run in reverse).

**Visible without pressing anything (the legend):** telescope's
`results_title`, fzf-lua's `--header` and the snacks picker `title` show
"`<C-/> cheatsheet, <S-CR> add to buffers`" (fzf-lua:
"`f1 cheatsheet, ctrl-o add to buffers`") the moment a picker opens — the
same two Essentials keys; each half drops out when its action is unbound. On
telescope/fzf-lua no title real estate is spent (both slots were otherwise
unused by pickers.nvim's own pickers); snacks has no static-text slot without
pickers.nvim owning the user's layout config, so the legend is appended to its
`title`, which composes from a template plus the live `{flags}` toggle badges you
may already have seen — `follow`/`hidden`/`ignored`/`modified` booleans rendered
as single-letter badges, e.g. "f"/"h" when both are on by default,
`Snacks.picker.config.defaults.toggles`, nothing to do with a typed query.
Snacks additionally has a native, arguably better way to the same
information: **`?`, in the input or list window's normal mode, opens Snacks' own
native `toggle_help_input`/`toggle_help_list` panel** (bound by default,
`Snacks.win:toggle_help()`) — it reads every keymap really bound on that
buffer and shows its `desc`, `pickers.nvim`'s own keys included.
`pickers.entry_actions.adapters.snacks`'s `get_actions()` feeds
`create_file`/`open_background`/`cheatsheet` a `desc` pulled straight from
`pickers.cheatsheet.DESCRIPTIONS` so that native panel and this one never say
something different for the same key.

- **Module:** [`cheatsheet/init.lua`](../../lua/pickers/cheatsheet/init.lua)
- **Config:** `keys.cheatsheet` (default `{ "<C-/>", "<M-?>" }`; fixed to `f1` on fzf-lua)

### Path copy and system actions

Copy the selected entries' paths in various formats to the `"+"`/unnamed
registers, or hand the current entry to the OS — the curated subset of
filetree.nvim's path-copy, markdown-link, copy-file-list and system features
that still makes sense on a picker result row (a plain path string, not a
`FiletreeNode`):

| Action | Default lhs (direct · chords) | Copies |
|---|---|---|
| `copy_absolute` | `<C-y>` · `[a`, `[f` | absolute path (several selected → one line each, the file list) |
| `copy_dirname` | `<M-y>` · `]a` | absolute parent directory |
| `copy_env_rooted` | `<M-v>` · `[e` | `$REPOS_DIR/…` form |
| `copy_project_root` | `<M-t>` · `[R` | absolute project root (nearest `.git` ancestor, else cwd) |
| `copy_project_relative` | `<M-e>` · `]R` | path relative to that root |
| `copy_buffer_relative` | `<M-j>` · `]b` | path relative to the buffer behind the picker, `./`-marked |
| `markdown_link` | `<M-l>` · `ML`, `MM` | `[name](relative/path)` |
| `markdown_link_insert` | `<M-n>` · `MI` | inserts the links into the window behind the picker (nothing, with a message, when that window is closed or shows another buffer by then) |
| `open_system` | `<M-o>` · `<leader>sm` | opens with the OS default application |
| `reveal_in_manager` | `<M-x>` · `<leader>fm` | shows the entry in the system file manager |
| `reveal_in_tree` | `<M-s>` · `<leader>ft` | shows the entry in the file tree (closes the picker) |
| `ocr_image` | `<M-u>` · `<leader>io` | reads the text of an image entry with images.nvim's OCR into a scratch split (closes the picker; needs images.nvim and tesseract) |

**Marks are the picker's multi-selection.** filetree.nvim copies "the marked
nodes if any, else the node under the cursor"; here `<Tab>` selects entries and
every copy action takes all of them (one line each — that is `[f` and `MM`),
otherwise just the current entry. The system actions use the current entry
only. Deliberately not ported: trash, and the recursive Markdown-link variant
(`MR`, a result row is one file, not a directory subtree). filetree.nvim's `gb`
("add to buffer list") is not duplicated either — `open_background` above
already is that action here.

**Show in the file tree.** `reveal_in_tree` (`<M-s>`, chord `<leader>ft`,
fzf-lua `alt-s`) closes the picker and opens the file tree with its cursor on
the current entry. Which tree is not pickers.nvim's business: the question goes
to `lib.nvim.explorer`, where a tree plugin signs in (filetree.nvim does, for
the backend it runs). The action is offered only while such a tree is loaded:
without one the cheatsheet leaves the row out and the key answers with one line
and keeps the picker open (fzf-lua, which has closed already, resumes). An
entry that is not a file or directory on disk is refused the same way.

Unlike every other entry action, the copies do **not** close the picker on
telescope/snacks (filetree.nvim's own path-copy is non-disruptive); fzf-lua
has to close+resume regardless (its action table always closes the running
process first), which approximates the same effect.

**Why a direct key *and* the chords.** A picker prompt is always in insert
mode, where `[`, `a`, `M`, `L` are just characters of the query — filetree.nvim's
chords can never fire there, which is why they used to do nothing. So every
action carries a direct Ctrl/Alt key, bound in insert **and** normal mode, plus
the filetree chords, bound in **normal mode only** so they never swallow typed
characters (`pickers.keys.modes_for` decides per lhs: one non-printing key press
is direct, anything else — `[a`, `ML`, `<leader>sm`, `<Space>` — is a chord). On
snacks "normal mode" spans both windows: the list window's own *and* the input
window's, reached via `<Esc>` (which stays in that window/buffer rather than
moving focus to the list) — both `get_keys()` and `get_input_keys()` bind
them. telescope needs just one registration (`mappings.n`) since its single
prompt buffer's normal mode already covers both cases. fzf's own `--bind`
syntax additionally has no concept of a multi-keystroke chord (a single logical
key, not a pending-key state machine), so its bindings are fixed to the same
single physical keys the direct lhs resolve to — `ctrl-y`/`alt-y`/`alt-v`/
`alt-t`/`alt-e`/`alt-j`/`alt-l`/`alt-o`/`alt-x`/`alt-s`, same class as its
`ctrl-a`/`ctrl-o`/`f1`. The Alt keys stay clear of the engines'
own defaults (snacks `<A-d>`/`<A-f>`/`<A-h>`/`<A-i>`/`<A-m>`/`<A-p>`/`<A-r>`/`<A-w>`,
fzf-lua `alt-a`/`alt-g`/`alt-q`/`alt-i`/`alt-h`/`alt-f`, fzf's `alt-b`/`alt-f`/`alt-d`);
a test guards this.

`copy_env_rooted` folds `$REPOS_DIR` back into the path (reading
`pickers.config`'s already-resolved `repos_dir`) and falls back to the
plain absolute path when unset or the entry is outside it.

- **Module:** [`entry_actions/path_copy.lua`](../../lua/pickers/entry_actions/path_copy.lua),
  [`entry_actions/system.lua`](../../lua/pickers/entry_actions/system.lua),
  [`entry_actions/tree_reveal.lua`](../../lua/pickers/entry_actions/tree_reveal.lua),
  adapters in `entry_actions/{extract,adapters}/`
- **Config:** `keys.copy_absolute`, `keys.copy_dirname`, `keys.copy_env_rooted`,
  `keys.copy_project_root`, `keys.copy_project_relative`,
  `keys.copy_buffer_relative`, `keys.markdown_link`, `keys.open_system`,
  `keys.reveal_in_manager`, `keys.reveal_in_tree` — each a single lhs, a list, or `false`
