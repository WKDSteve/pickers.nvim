# pickers.nvim Binding Cheatsheet

Every keymap, user command, and autocommand `pickers.nvim` registers. Kept in sync with `lua/pickers/bindings/`.

---

## Table of content

  - [1. Keymaps (`keymaps`)](#1-keymaps-keymaps)
  - [2. User Commands (`usercmds`)](#2-user-commands-usercmds)
  - [3. Collection-Generated Commands (`collection_commands`)](#3-collection-generated-commands-collection_commands)
  - [4. Autocommands (`autocmds`)](#4-autocommands-autocmds)
  - [5. In-picker keys (`keys`)](#5-in-picker-keys-keys)

---

## 1. Keymaps (`keymaps`)

> **Note:** Registered when `keymaps.enable = true`. You can disable an individual keymap by setting its configuration key to `false` in your setup, or disable all of them via `keymaps = { enable = false }`.

| Default Key (`default`) | Config Key (`config`) | Triggers Command (`maps_to`) | Description |
| --- | --- | --- | --- |
| `<leader>dp` | `"dir_pick"` | `:Pickers dir` | Dir navigation picker (alias / depth / path). A count is the depth: `2<leader>dp` = `:Pickers dir 2` |
| `<leader>.` | `"explorer"` | `:Pickers builtin explorer` | File explorer / browser on the active engine |
| `<leader>fb` | `"folder_files"` | `:Pickers folder files` | Find files in an interactively picked folder |
| `<leader>fc` | `"config_files"` | `:Pickers config files` | Find files in the Neovim config dir |
| `<leader>gc` | `"config_grep"` | `:Pickers config grep` | Live grep in the Neovim config dir |
| `<leader>li` | `"cwd_grep"` | `:Pickers cwd grep` | Live grep in the current working directory |
| *None* (`nil`) | `"cwd_files"` | `:Pickers cwd files` | Find files in the current working directory *(disabled by default)* |
| *None* (`nil`) | `"repos_files"` | `:Pickers repos files` | Pick a repo, then find files *(disabled by default)* |
| *None* (`nil`) | `"repos_grep"` | `:Pickers repos grep` | Pick a repo, then live grep *(disabled by default)* |
| *None* (`nil`) | `"system_files"` | `:Pickers system files` | Systemwide fd search, prompts for query *(disabled by default)* |
| *None* (`nil`) | `"cwd_smart"` | `:Pickers cwd smart` | Combined grep + find in CWD, merged & ranked *(disabled by default)* |
| *None* (`nil`) | `"config_smart"` | `:Pickers config smart` | Combined grep + find in nvim config *(disabled by default)* |
| *None* (`nil`) | `"folder_smart"` | `:Pickers folder smart` | Pick a folder, then combined grep + find *(disabled by default)* |
| *None* (`nil`) | `"cwd_filegrep"` | `:Pickers cwd filegrep` | Files picker with a `grep=<pattern>` content filter *(disabled by default)* |
| *None* (`nil`) | `"cwd_find_all"` | `:Pickers cwd files all` | "Find all" escape hatch: forces hidden+no_ignore+follow for one search *(disabled by default)* |
| *None* (`nil`) | `"focus_list"` | `require("pickers").focus()` | Back into the prompt of an open list of the native engine that lost the focus *(not bound by default)* |

Besides these, every entry of the `mappings` table (empty by default) binds its own normal-mode key(s);
see [keymaps.md](keymaps.md#declarative-mappings-per-entry-engine-override).

---

## 2. User Commands (`usercmds`)

> **Note:** The core `:Pickers` dispatcher (built via `lib.nvim.bindings.usercmd.composer`) is registered immediately by `plugin/pickers.lua` with the built-in scopes; `setup()` (or the `VimEnter` fallback below) re-registers it with the current `collections`, so collection names only appear in `:Pickers <Tab>` once one of those has run. The additional compatibility commands listed below are registered if `usercmds.enable = true`.

| Command Name (`name`) | Equivalent Invocation (`maps_to`) | Arguments (`nargs`) | Description |
| --- | --- | --- | --- |
| `:Pickers` | `:Pickers [scope] [nav\|action] [action]` | `*` | Unified entry point *(always registered; `action` ∈ `files`/`grep`/`smart`/`filegrep`)* |
| `:DirPicker` | `:Pickers dir [nav]` | `*` | Dir navigation picker |
| `:FindConfig` | `:Pickers config files` | `?` | Find files in nvim config |
| `:GrepConfig` | `:Pickers config grep` | `?` | Live grep in nvim config |
| `:FindInFolder` | `:Pickers folder files` | `*` | Pick a folder, then find files |
| `:LiveGrep` | `:Pickers cwd grep` | `?` | Live grep in CWD |
| `:AllDrives` | `:Pickers drives files` | `?` | Find files across all drives |
| `:AllDrivesGrep` | `:Pickers drives grep` | `?` | Live grep across all drives |
| `:FindOnSystem` | `:Pickers system files` | `?` | Systemwide fd search (prompts) |
| `:RepoFiles [repo]` | `:Pickers repos files` | `?` | Pick a repo, then find files. With `[repo]` (tab-completed from `REPOS_DIR`), jumps straight into files for that repo |
| `:RepoGrep [repo]` | `:Pickers repos grep` | `?` | Pick a repo, then live grep. With `[repo]` (tab-completed from `REPOS_DIR`), jumps straight into grep for that repo |
| `:FileGrep [query]` | `:Pickers cwd filegrep` | `*` | Files picker with a `grep=<pattern>` content filter; the optional query seeds the prompt |
| `:FileGrepConfig [query]` | `:Pickers config filegrep` | `*` | Same, in the nvim config |
| `:PickersRepeat` | `pickers.last.run()` | `?` | Reopen the most recently dispatched `:Pickers` action (same resolved scope/root/action), without re-resolving any interactive sub-picker |
| `:PickersScopes` | `pickers.ui.scope_picker.list()` | `?` | List every scope `:Pickers` can resolve — built-in scopes plus every user-defined collection — via `notify.info`, without opening the interactive scope picker |
| `:PickersResume` | `:Pickers builtin resume` | `?` | Reopen the last picker with its last query (the engine's own native resume/history-of-open-pickers feature), on telescope, snacks and fzf-lua |

---

## 3. Collection-Generated Commands (`collection_commands`)

For every user-configured entry in the `collections` table, four compatibility commands are dynamically generated from the **PascalCase** version of the collection's name (e.g., `notes_lua` generates the commands below).

Additionally, optional `keys.files` / `keys.grep` / `keys.smart` / `keys.filegrep` keymaps are bound if they are explicitly configured.

| Type | Dynamic Pattern (`pattern`) | Maps To (`maps_to`) | Example (`notes_lua`) |
| --- | --- | --- | --- |
| **Files** | `:{PascalName}Files` | `:Pickers {name} files` | `:NotesLuaFiles` $\rightarrow$ `:Pickers notes_lua files` |
| **Grep** | `:{PascalName}Grep` | `:Pickers {name} grep` | `:NotesLuaGrep` $\rightarrow$ `:Pickers notes_lua grep` |
| **Smart** | `:{PascalName}Smart` | `:Pickers {name} smart` | `:NotesLuaSmart` $\rightarrow$ `:Pickers notes_lua smart` |
| **FileGrep** | `:{PascalName}FileGrep [query]` | `:Pickers {name} filegrep` | `:NotesLuaFileGrep` $\rightarrow$ `:Pickers notes_lua filegrep` |

`Files`, `Grep` and `Smart` take no argument: one that is typed is ignored, and `<Tab>` offers nothing.

---

## 4. Autocommands (`autocmds`)

They are created through lib.nvim; the `VimEnter` fallback lives in the augroup `"pickers.nvim"`.

| Event | Pattern | Source File | Description |
| --- | --- | --- | --- |
| `VimEnter` | none | `lua/pickers/bindings/autocmds.lua` (registered from `plugin/pickers.lua`) | Register default keymaps/usercmds at startup when the user did *not* call `setup()` (guarded by `vim.g.pickers_nvim_setup_called`). Fires once. |
| `User` | `LazyLoad` | `lua/pickers/engines/when_loaded.lua` | Deferred engine wiring: run the one patch per engine (`pickers.engines.patcher`: in-picker keys, entry actions, history, `find.exclude`, `display.*`, PDF text preview) into telescope, fzf-lua or snacks once lazy.nvim reports that engine loaded, instead of `require`-ing it at `setup()` time. One is registered per engine that still has to be patched, and each deletes itself as soon as its own engine arrives. Not registered at all when the engine is already loaded, or when lazy.nvim is absent (a one-shot hook on `require` of the engine takes over there, scheduled right after the first `require` returns). |

**`preview_mouse`** (on by default, `cfg.preview_mouse`; augroup `pickers_preview_mouse`, installed with an engine):

| Event(s) | Pattern / buffer | Source File | Description |
| --- | --- | --- | --- |
| `WinEnter` | a picker's input, list or preview window | `lua/pickers/preview_mouse.lua` | Bind the mouse maps (double click, context menu) |
| `FileType` | `TelescopePrompt`, `pickers_input` | `lua/pickers/preview_mouse.lua` | The same for a prompt that gets its filetype after `WinEnter` |
| `WinLeave` | a buffer with those maps | `lua/pickers/preview_mouse.lua` | Put the previous maps back |

Autocommands that live only as long as one picker or menu (tab groups tagging their prompt via `FileType`, the native list's own, `BufWipeout` watchers for dismissal) are not listed.

**`quickfix`** (on by default, `cfg.quickfix.enabled`):

| Event(s) | Pattern / buffer | Source File | Description |
| --- | --- | --- | --- |
| `FileType` | `qf` (augroup `pickers.nvim.quickfix`) | `lua/pickers/quickfix/init.lua` | Attach the preview autocmds and the `zf`/`zF`/`p` keys to a quickfix or location buffer, once per buffer |
| `CursorMoved`, `BufEnter`, `WinEnter` | that buffer (augroup `pickers.nvim.quickfix.<buf>`) | `lua/pickers/quickfix/init.lua` | Redraw the preview float for the entry under the cursor, debounced by `quickfix.preview.delay_ms` |
| `BufLeave`, `WinLeave`, `BufWinLeave`, `BufWipeout` | that buffer | `lua/pickers/quickfix/init.lua` | Close the preview; on wipeout also forget the remembered full list and the refine stack |

**`smart.frecency`** (opt-in, only registered when `cfg.smart.frecency.enabled == true`):

| Event(s) | Buffer (pattern) | Source File | Description |
| --- | --- | --- | --- |
| `BufReadPost` | any real, listed file buffer (`buftype == ""`, readable path) | `lua/pickers/smart/frecency.lua` | Records a visit — increments count + updates last-visited timestamp for that abspath |
| `VimLeavePre` | none | `lua/pickers/smart/frecency.lua` | Flushes the in-memory frecency store to `stdpath("data")/pickers.nvim/frecency.json` |

---

## 5. In-picker keys (`keys`)

> **Note:** Registered when `keys.enable = true` (default on). Separate from the normal-mode keymaps in §1 — these act **inside** an already-open picker, translated per engine. See [docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions) for the full writeup (capability gaps, `open_background_show`, etc.).

| Action (`config`) | Default | telescope | fzf-lua | snacks |
| --- | --- | --- | --- | --- |
| `preview_scroll_down` | `<PageDown>` | patched | patched² | patched¹ |
| `preview_scroll_up` | `<PageUp>` | patched | patched² | patched¹ |
| `preview_scroll_left` | `<C-Left>` | patched | — (fzf gap) | patched¹ |
| `preview_scroll_right` | `<C-Right>` | patched | — (fzf gap) | patched¹ |
| `history_back` | `<C-p>` | patched | — (fzf-native, fixed) | patched¹ |
| `history_forward` | `<C-n>` | patched | — (fzf-native, fixed) | patched¹ |
| `create_file` | `<C-a>` | patched | fixed (`ctrl-a`) | patched¹ |
| `open_background` | `<S-CR>`, `<C-o>` | patched | fixed (`ctrl-o`) | patched¹ |
| `preview_toggle` | *(off, opt-in)* | patched | native `<F4>`, not ours | native `<A-p>`, not ours |
| `split` | `<C-s>` | patched | native `ctrl-s`, not ours | patched¹ |
| `vsplit` | `<C-v>` | patched | native `ctrl-v`, not ours | patched¹ |
| `tab` | `<C-t>` | patched | native `ctrl-t`, not ours | patched¹ |
| `mouse_confirm` | `<2-LeftMouse>` | patched (telescope's only gap) | native (fzf's own mouse handling) | patched¹ (native default too) |
| `cheatsheet` | `<C-/>`, `<M-?>` | patched | fixed (`f1`)³ | patched¹ |
| `copy_absolute` | `<C-y>` · chords `[a`, `[f` | patched | fixed (`ctrl-y`) | patched¹ |
| `copy_dirname` | `<M-y>` · chord `]a` | patched | fixed (`alt-y`) | patched¹ |
| `copy_env_rooted` | `<M-v>` · chord `[e` | patched | fixed (`alt-v`) | patched¹ |
| `copy_project_root` | `<M-t>` · chord `[R` | patched | fixed (`alt-t`) | patched¹ |
| `copy_project_relative` | `<M-e>` · chord `]R` | patched | fixed (`alt-e`) | patched¹ |
| `copy_buffer_relative` | `<M-j>` · chord `]b` | patched | fixed (`alt-j`) | patched¹ |
| `markdown_link` | `<M-l>` · chords `ML`, `MM` | patched | fixed (`alt-l`) | patched¹ |
| `markdown_link_insert` | `<M-n>` · chord `MI` | patched | fixed (`alt-n`) | patched¹ |
| `open_system` | `<M-o>` · chord `<leader>sm` | patched | fixed (`alt-o`) | patched¹ |
| `reveal_in_manager` | `<M-x>` · chord `<leader>fm` | patched | fixed (`alt-x`) | patched¹ |
| `reveal_in_tree` | `<M-s>` · chord `<leader>ft` | patched | fixed (`alt-s`) | patched¹ |
| `ocr_image` | `<M-u>` · chord `<leader>io` | patched | fixed (`alt-u`) | patched¹ |
| `tab_next` | *(off, opt-in)* | patched (a pickers.tabs function) | — (fzf gap: no Lua in `keymap.builtin`) | patched¹ + `keys.snacks_actions()` |
| `tab_prev` | *(off, opt-in)* | patched (a pickers.tabs function) | — (fzf gap) | patched¹ + `keys.snacks_actions()` |

The path-copy/system rows carry a **direct key** (Ctrl/Alt, bound in insert *and* normal mode — the prompt is always in insert mode) and filetree.nvim's **chords** (`[a`, `ML`, `<leader>sm`, …), which bind in normal mode only so they never swallow typed characters. Copies act on the `<Tab>`-selected entries, else the current one. `reveal_in_tree` closes the picker and shows the entry in the file tree; it needs a tree that can reveal a path (filetree.nvim, asked through `lib.nvim.explorer`) and says so when there is none. See [docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions).

¹ snacks: pickers.nvim doesn't own `Snacks.setup()`, but snacks reads `Snacks.config.picker` each time a picker opens — so the keys are patched into that table once snacks is loaded (`pickers.entry_actions.patch`), a key you already bound winning. `keys.snacks_win()` stays exported for merging by hand.

² A key you bound in fzf-lua keeps what you gave it, unless you set it in `keys.preview_scroll_*` ([how](keymaps.md#installation-across-engines)).

³ fzf-lua binds `<F1>` to its own help, which would take the key before fzf sees it. pickers.nvim therefore sets `keymap.builtin["<F1>"] = false`, so in every fzf-lua picker `<F1>` no longer toggles that help. An `<F1>` you bound yourself stays (the cheatsheet is then not on a key); so does fzf-lua's help when `keys.cheatsheet` or `keys.enable` is off.

**Preview switch in `pick_item` lists.** When the items carry `previews`, `<M-c>` (`<a-c>` in snacks, `alt-c` in fzf-lua) cycles the preview mode; `preview_toggle_key` moves it per call. It is not `<M-t>`, so `copy_project_root` keeps working in those lists. All three engines put the spec's `line` in view, for `file` and `lines` specs alike. telescope and snacks centre it in their preview window. fzf-lua's preview is fzf's own text window, so there the text starts a little above the line instead (the line sits in the middle of the window, and the mode line on top says `(from line N)` when lines above were left out); fzf's scroll offset is not used, so resizing, fullscreen or `:FzfLua resume` cannot move the preview away from the current mode.

### Keys of the native list (`native.keys`)

Only with `engine = "native"` (off by default). Bound in the prompt of the list, insert and normal mode; each action takes a list of keys. See [FEATURES/ENGINES.md](FEATURES/ENGINES.md#the-native-engine-own-list-off-by-default).

| Action (`native.keys`) | Default | Does |
| --- | --- | --- |
| `down` | `<C-n>`, `<Down>` | Next row (wraps around) |
| `up` | `<C-p>`, `<Up>` | Previous row (wraps around) |
| `page_down` | `<C-f>` | A screen down |
| `page_up` | `<C-b>` | A screen up |
| (`keys.preview_scroll_down`) | `<PageDown>` | Scroll the preview down; a list without a preview moves a screen down |
| (`keys.preview_scroll_up`) | `<PageUp>` | Scroll the preview up; a list without a preview moves a screen up |
| (`preview_toggle_key` of the call) | `<M-c>` | Next preview mode, in a list whose items carry `previews` |
| `mark` | `<Tab>` | Mark the row and move down (lists with marks) |
| `mark_up` | `<S-Tab>` | Mark the row and move up |
| `history_back` | `<C-Up>` | The query typed into this list before (with `history.enabled`) |
| `history_forward` | `<C-Down>` | The next newer query; past the newest, what you had typed |
| `layout` | `<M-p>` | The next layout of `native.layouts`: `default`, `vertical`, `select` |
| `menu` | *(not bound)* | The menu of the row under the cursor: what a right click on it opens, without the mouse |
| `confirm` | `<CR>` | Choose the marked rows, else the row under the cursor |
| `close` | `<Esc>` | Close the list |

The in-picker actions of the table above (`keys.*`: `split`, `vsplit`, `tab`, `open_background`, `create_file`, the `copy_*` family, `markdown_link`, `markdown_link_insert`, `open_system`, `reveal_in_manager`, `reveal_in_tree`, `ocr_image`, `cheatsheet`, `preview_scroll_left`/`_right`) are bound in the native list too, each on its key presses (`<C-y>`), never on a chord (`[a`). Not bound there: `history_back`/`history_forward`, `preview_toggle`, `tab_next`/`tab_prev`. A key of `native.keys` or of the call wins over them.

A list that lost the focus (a click outside, `<C-w>w`) stays open. `keymaps.focus_list` (not bound by default; the same as `require("pickers").focus()`) puts the cursor back into its prompt.

Every way of the mouse has a key: the row with `down`/`up`, choosing with `confirm`, the preview with `keys.preview_scroll_down`/`_up`, the menu of the row with `menu`, the way back into the list with `keymaps.focus_list`. The last two are named actions without a default key.

| Mouse in the native list | Does |
| --- | --- |
| `<LeftMouse>` on a row | Put the cursor on the row (the focus stays in the prompt) |
| `<2-LeftMouse>` on a row (`keys.mouse_confirm`) | Choose the row |
| `<ScrollWheelDown>` / `<ScrollWheelUp>` on the rows | Three rows down / up; over the preview it scrolls the preview |
| `<RightMouse>` on a row or in the preview | The context menu of [the mouse feature](FEATURES/UI.md#mouse-in-the-preview-and-the-result-list) |

### Quickfix-window keys (`quickfix.keys`)

Buffer-local to a quickfix or location buffer, bound by the `FileType qf` autocmd above. Each accepts a lhs string or `false`.

| Action (`config`) | Default | Does |
| --- | --- | --- |
| `filter` | `zf` | Open `pickers.refine`'s prompt over the list (fields `path`, `text`); the list is replaced by what the stack keeps, its title shows the stack |
| `restore` | `zF` | Put the full list back and clear the stack |
| `toggle_preview` | `p` | Preview float on/off for the session |

`create_file`/`open_background`/`cheatsheet`/path-copy/system run pickers.nvim-specific logic (`lua/pickers/entry_actions/`), not a built-in engine action — they are patched into the engine's global config by `pickers.entry_actions.patch` (telescope `defaults.mappings`, fzf-lua `actions`, snacks `Snacks.config.picker`), your own bindings winning on conflict. `entry_actions/adapters/{telescope,fzf,snacks}.lua`'s `get_*()` stay public for merging by hand.

### `<Esc>` in pickers.nvim's fzf-lua lists

Not configurable. In the file, grep, smart, folder and item lists pickers.nvim builds on fzf-lua
(buffer-local on the fzf terminal; not fzf-lua's own builtin pickers) the first `<Esc>` leaves terminal
mode and keeps the list open; a second one, in Normal mode, aborts fzf and closes it.

---

