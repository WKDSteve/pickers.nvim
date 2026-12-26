# Engines

Every picker in this plugin runs on one of three backends. Which one is a
resolution step, not a hard-coded choice — the same `:Pickers cwd files` works
on telescope.nvim, fzf-lua or snacks.nvim, and the features in
[KEYS.md](KEYS.md) exist so it also *behaves* the same on all three.

## Engine resolution

`engine = "auto"` (the default) picks the first installed backend in the order
telescope → fzf-lua → snacks. Naming an engine explicitly pins it, and falls
back to the resolved default when that one is not installed rather than failing
the call.

An engine adapter is a small module with a fixed surface — `available`,
`pick_files`, `live_grep`, `smart`, `pick_item`, `pick_dir` (plus the separate
builtin dispatch in `builtins/`) — so a fourth backend is a new file in
`engines/`, not a change anywhere else. `pick_item` also takes the optional
fields a worked-in list needs (`query`, `multi`, `keys`, `preview`); they are
what [`pickers.items`](ITEMS.md) is built on.

- **Module:** [`engines/init.lua`](../../lua/pickers/engines/init.lua),
  adapters in `engines/{telescope,fzf,snacks,native}.lua`
- **Config:** `engine` (`"auto"` | `"telescope"` | `"fzf"` | `"snacks"` | `"native"`)

## The native engine (own list, off by default)

`engine = "native"` is a fourth backend with no picker library behind it: the
prompt and the list are this plugin's own windows, and matching is
`lib.nvim.pick.core` — fzf's extended search syntax (`'exact`, `^prefix`,
`suffix$`, `!not`, `a | b`), smart case, the same ranking as fzf. `"auto"` never
picks it; it has to be named.

What it answers itself, for now:

- **lists of items** (`pick_item`: everything built on [`pickers.items`](ITEMS.md),
  `vim.ui.select` through the provider, a caller's own rows), with the initial
  `query`, `multi` marks, the `keys` of the call and `cursor`;
- **the list of `lib.nvim.pick`** ([PICK_PROVIDER.md](PICK_PROVIDER.md)), redrawn
  in place: `set_items` keeps the cursor and the marks by `key`, `append` adds
  rows to the open list, the rows of a producer show as they come, and the
  highlights of `format` chunks are drawn.

Files, grep, smart, the directory picker and the builtins are not its own yet.
They go to the engine `native.fallback` names (`"auto"`: the first of telescope,
fzf-lua and snacks that is installed), and `:checkhealth pickers` says which one
that is.

A list whose rows have something to show gets a preview window beside it: the
`file` of an item (with its `line` in view and marked), the switchable
`previews` of [`pickers.preview_modes`](ITEMS.md) (`<M-c>`, or the call's
`preview_toggle_key`; the title lists the modes), or what a `preview` function
answers per item. It is one buffer that is refilled, never the file itself as a
buffer: no swap file, no filetype autocommands, no language server for a file
that was only looked at. A file is read off the main loop, its first megabyte
at most (`native.preview.max_bytes`), each line cut to 2000 bytes
(`max_line_len`); a binary file is not shown as text. The first preview comes
at once, a following one when no further row came for 40 ms (`debounce_ms`), so
holding a key down reads the row the cursor stops on, not every row it passes.
Only a regular file is opened: a named pipe or a device is named, not read. A picture or the
first page of a PDF is drawn by images.nvim where
[the images integration](IMAGES.md) is available.

A list of any length stays typeable: it is filtered in slices of
`native.budget_ms`, only the rows of one screen are formatted and drawn, and
only `native.limit` rows are kept in order (further down the list is ordered as
it is scrolled to). `<CR>` waits up to `native.sync_ms` for a list that is still
being filtered, so the row it takes is the best one for what is typed.

| Key (in the prompt) | Does | `native.keys` |
|---|---|---|
| `<C-n>` / `<Down>`, `<C-p>` / `<Up>` | next / previous row, wrapping around | `down`, `up` |
| `<C-f>`, `<C-b>` | a screen down / up | `page_down`, `page_up` |
| `<PageDown>`, `<PageUp>` | scroll the preview (a list without one moves by a screen) | `keys.preview_scroll_down`, `keys.preview_scroll_up` |
| `<M-c>` | next preview mode (lists with `previews`) | `preview_toggle_key` of the call |
| `<Tab>`, `<S-Tab>` | mark the row and move down / up (lists with marks) | `mark`, `mark_up` |
| `<CR>` | choose: the marked rows, else the row under the cursor | `confirm` |
| `<Esc>` | close | `close` |

The entry actions and the cheatsheet of [KEYS](KEYS.md) work in these lists
under the same `keys.*` of the configuration: open in a split, a vertical split
or a tab, add to the buffer list, create a file, the path copies, Markdown
links, the system application, the file manager, the file tree, OCR, and
`<C-/>` for the cheatsheet of the very list that is open (its own keys, the
caller's keys, the actions, the mouse). They come from one table
([`native/actions.lua`](../../lua/pickers/native/actions.lua)); nothing is
patched into an engine's configuration. An action acts on the marked rows, else
on the row under the cursor; a row without a file has nothing to open or copy.
Only a key press is bound (`<C-y>`), not a chord (`[a`): the prompt would type
it. A key of the call wins over the table, and so does a key of `native.keys`.
The query history, the preview toggle and the tab groups have nothing behind
them in this list yet.

With the mouse, a click puts the cursor on a row, a double click
(`keys.mouse_confirm`) chooses it, the wheel moves through the list or scrolls
the preview, and a right click on a row or in the preview opens
[the menu every engine has](UI.md#mouse-in-the-preview-and-the-result-list).
`preview_mouse = false` switches all of it off.

A list has three layouts: `default` (the preview beside the rows), `vertical`
(the preview above them) and `select` (no preview, the smaller window of
`native.select`). `native.layout` is how lists open, and `<M-p>`
(`native.keys.layout`) goes to the next of `native.layouts` while the list is
open; what is typed, the cursor and the marks stay. A list without a preview has
two of them. The frame of the prompt shows how many rows match, of how many
(`12/340`, with `…` while the list is still being filtered; `native.counter =
false` switches it off).

With `history.enabled`, what was typed is kept per list (by its title, in
`native-<title>.txt` under `history.dir`, `history.limit` queries) when a row
was chosen or acted on, not when the list was dismissed. `<C-Up>` and `<C-Down>`
(`native.keys.history_back`/`history_forward`) step through it; past the newest
the prompt has what you had typed. `keys.history_back`/`history_forward`
(`<C-p>`/`<C-n>`) are not used here: they move the cursor in this list.

The windows have the filetypes `pickers_input`, `pickers_list` and
`pickers_preview`, stay open
when the focus leaves them, follow the size of the editor, and several lists
can be open at once. `require("pickers.engines.native").current()` is the list the
cursor is in. `require("pickers").current()` is that list, else the open one
the cursor was in last, and `require("pickers").focus()` puts the cursor back
into its prompt from any window (false when no list is open). No key is bound
to it; `keymaps.focus_list = "<leader>sp"` binds one. The menu of the row (a
right click) opens without the mouse with `native.keys.menu`, which has no
default key either. The cheatsheet of a list names both, bound or not.
Rows that arrive while the cursor is elsewhere do not take the focus back, and
a source that answers after the list was closed changes nothing. The highlight
groups are `PickersNativeMatch` (the matched
characters, linked to `Special`) and `PickersNativeMark` (linked to
`DiagnosticOk`).

- **Module:** [`engines/native.lua`](../../lua/pickers/engines/native.lua),
  [`native/view.lua`](../../lua/pickers/native/view.lua),
  [`native/preview.lua`](../../lua/pickers/native/preview.lua),
  [`native/actions.lua`](../../lua/pickers/native/actions.lua),
  [`native/history.lua`](../../lua/pickers/native/history.lua)
- **Config:** `native` (`width`, `height`, `prompt`, `limit`, `budget_ms`,
  `sync_ms`, `scheme`, `fallback`, `keys`, `preview`, `counter`, `layout`,
  `layouts`, `select`), `history`
- **Needs:** a lib.nvim with `lib.nvim.pick.core`; without it the engine counts
  as not installed
- **Specs:** `TESTS/native_engine_spec.lua`, `TESTS/native_preview_spec.lua`,
  `TESTS/native_actions_spec.lua`, `TESTS/native_layout_spec.lua`; with a UI
  attached: `TESTS/sheets/pickers-items-native.sheet.lua` and
  `TESTS/sheets/pickers-focus-native.sheet.lua` (the list survives a change
  of window), `TESTS/sheets/pickers-windows-native.sheet.lua` (two lists at
  once, a smaller editor)

## Guaranteed versions

telescope.nvim, fzf-lua and snacks.nvim are developed elsewhere and change
without notice. pickers.nvim guarantees one version of each, the one its tests
run against with the real engine:

| Engine | Guaranteed commit |
|---|---|
| [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim) | `1e1bab730218eaf97fce743be3f56e51075928ac` |
| [fzf-lua](https://github.com/ibhagwan/fzf-lua) | `22f0bbd3140a8a3b34fec75e5a640513ca6d4ce3` |
| [snacks.nvim](https://github.com/folke/snacks.nvim) | `882c996cf28183f4d63640de0b4c02ec886d01f2` |

Another version may work just as well; it is only not tested. `:checkhealth
pickers` names the installed version and warns when it is another one.

- **You declare the engine yourself:** add `commit = "<sha>"` from the table to
  its spec.
- **[`plugin_spec()`](../installation.md#optional-engine-ownership--auto-install)
  installs it** (`own_engine = true`): it is pinned for you.
- **A newer version, at your own risk:** leave `commit` out of your spec, or
  pass `pin_engine = false` to `plugin_spec()`.

- **Module:** [`engines/versions.lua`](../../lua/pickers/engines/versions.lua),
  the only place that names the commits (the CI reads it too)

### Raising a guaranteed version

1. Change the commit in `lua/pickers/engines/versions.lua` and in the table
   above (a test compares the two).
2. Write the workflow anew, it holds the same commits: `testing init
   --workflow=public --force`.
3. Run every test sheet of that engine against a checkout of the new commit
   (`TELESCOPE_NVIM_DIR`, `FZF_LUA_DIR` or `SNACKS_NVIM_DIR` names it).
4. Land it only when the CI is green on Linux, Windows and macOS.

## Per-call engine override

`pickers.command.handle({ fargs = {…}, engine = "telescope" })` runs one
dispatch on a named engine regardless of the configured default. This is a Lua
API, deliberately not exposed as a `:Pickers` argument: it exists so a single
*keymap* can prefer a specific engine for a specific job, which is what
`mappings`' per-entry override uses underneath.

- **Module:** [`command/init.lua`](../../lua/pickers/command/init.lua)
- **Keymaps:** see [KEYS.md](KEYS.md#declarative-mappings)

## One idea, three option names

A picker call carries its `roots` — the directories, or single files, a grep is
restricted to. Each backend spells that differently, and none of them complains
about a name it does not know:

| Engine | Option the library reads |
|---|---|
| telescope | `search_dirs` |
| fzf-lua | `search_paths` |
| snacks | `dirs` |

The fzf-lua adapter passed `search_dirs` until 2026-09-03 — telescope's
spelling. fzf-lua dropped it in silence, so every scoped grep on that engine
ran over the CWD and returned plausible results from the wrong place; only
their paths gave it away. Since the failure is invisible at runtime, the
mapping is asserted in `TESTS/pickers_spec.lua` (one stub per library, one
check per engine) rather than trusted.

All three take **files** where they take directories, which is what lets a
caller narrow a grep to a handful of files rather than a whole tree.

## Deferred engine wiring

Everything pickers.nvim puts onto an engine's *global* config — the in-picker
keys and entry actions, history, `find.exclude`, the `display.*` switches, the
PDF text preview — is applied after the engine has loaded, not at `setup()`
time. A lazy-loaded telescope is therefore still patched, and pickers.nvim
does not force any engine to load just to configure it.

- **Under lazy.nvim** the wait is its `User LazyLoad` event, which fires after
  the plugin's own `config`/`opts` ran: the host's `setup()` is always first.
- **Without lazy.nvim** nothing announces a load, so pickers.nvim hooks the
  first `require` of the engine (a one-shot searcher) and patches, scheduled,
  right after it returns — after the host's own `setup()` in the same chunk.
  An engine the host never requires is never loaded by this plugin either.
- **One call per engine.** A feature only *contributes* a part
  (`contribute(cfg) -> { [engine] = fun(current) }`); `engines/patcher.lua`
  takes one snapshot of the engine's current configuration, collects every
  part, deep-merges them in a fixed order and applies the result with a single
  `telescope.setup()` / `fzf-lua.setup(…, true)` (snacks: one merge into
  `Snacks.config.picker`). Each contribution folds the host's own values in, so
  the host's key or action still wins over ours. A contribution that throws is
  reported and skipped; the others still land.
- **On fzf-lua only our part is added.** After a `fzf-lua.setup()` of yours,
  `engines/fzf_setup.lua` keeps fzf-lua from loading its `default` profile with
  that call, which would rank above your settings: your border, titles, `<M-Esc>`, your own profile and settings given
  as functions stay. Where pickers.nvim has to set something inside a function
  of yours (`winopts`, `fzf_opts`), yours still runs and ours lies on top.
  Without a `fzf-lua.setup()` of your own there is nothing to protect: the call
  of pickers.nvim brings the `default` profile (rounded border, picker names in
  the titles, `<Esc>` hides).

- **Modules:** [`engines/patcher.lua`](../../lua/pickers/engines/patcher.lua),
  [`engines/fzf_setup.lua`](../../lua/pickers/engines/fzf_setup.lua),
  [`engines/when_loaded.lua`](../../lua/pickers/engines/when_loaded.lua)

## External tool dependencies, declared

The find and grep actions shell out to `fd` and `rg`. Rather than failing at
first use with a shell error, the plugin declares those tools through
`lib.nvim.deps` and shows a one-time popup after install explaining which tools
it wants and why.

- **Module:** `lib.nvim.deps`, reading this repo's
  [`docs/install.json`](../install.json)
- **Config:** `deps_popup` (default `true`) — set `false` in the spec passed to
  `setup()` to silence it for this plugin only, no `vim.g` needed
- **Usercmds:** `:Lib deps show pickers.nvim`, `:Lib deps install pickers.nvim`
