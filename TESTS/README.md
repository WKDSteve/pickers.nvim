# Tests

Lightweight, framework-free unit tests for pickers.nvim. No network, no plugins
beyond `lib.nvim` (auto-detected as a sibling repo or via `$REPOS_DIR`).

## Run

```sh
bash scripts/test.sh                      # all specs
bash scripts/test.sh --json ir.json       # plus the machine-readable result
```

The runner is [testing.nvim](https://github.com/WKDSteve/testing.nvim); it
and `lib.nvim` are looked up in `$TESTING_NVIM_DIR` / `$LIB_NVIM_DIR`,
`.deps/<name>`, `../<name>` and `stdpath('data')/lazy/<name>` (a missing one is
an error). The spec itself is still a self-running script and can be run
directly with `nvim -l TESTS/pickers_spec.lua` (it bootstraps its own
`runtimepath`); it exits non-zero on a failing check. Configuration:
`.testing.lua`.

## Test sheets

`TESTS/sheets/*.sheet.lua` are feature sheets of testing.nvim
([SHEETS.md](https://github.com/WKDSteve/testing.nvim/blob/main/docs/SHEETS.md)):
what a person would check by hand, written down as data and run in a child
editor with a UI attached. `TESTS/sheets_spec.lua` runs each as one case
(`sheet:<id>`); `TESTS/sheets/features.lua` is the catalog of functionalities
they name.

| Sheet | Checks |
| --- | --- |
| `pickers.keys-scroll-fzf-lua` | the preview scroll keys next to what the user bound in the real fzf-lua, typed in `:FzfLua files`: a key with another meaning, `false` and a key of `keymap.fzf` stay, a key set in pickers.nvim wins, the default is added where the key is free, fzf-lua's own keys stay, and the cheatsheet names the keys in force (without a UI: `TESTS/fzf_scroll_keys_spec.lua`; that the rest of the user's `setup()` stays: `TESTS/fzf_setup_keeps_spec.lua`, on the real fzf-lua without a UI) |
| `pickers.items-telescope` | `pickers.items` on the real telescope: the list shows, `al` narrows it, `<Tab>` marks two rows, `<M-s>` gets both and the list comes back with `al` typed, `<CR>` hands both over |
| `pickers.items-fzf-lua` | the same on the real fzf-lua, with fzf running in the child's terminal (the hand test is in `abnahme-runde-pickers-nvim-im-echten-editor`) |
| `pickers.items-snacks` | the same on the real snacks picker |
| `pickers.two-texts-telescope`, `pickers.two-texts-snacks`, `pickers.two-texts-native`, `pickers.two-texts-fzf-lua` | a list of `lib.nvim.pick` with `format` and `text` on each real engine: a word of the matched text finds the rows that do not show it, the marks of a match, the cursor row, two marked rows and the row handed over; on fzf-lua the limit (only the shown text is matched) |
| `pickers.after-close-telescope` | a choice and a key of a `lib.nvim.pick` list on the real telescope, told with the cursor and the mode of the window behind as they stay: text inserted from Normal, Visual and Insert mode, before a character of two bytes and at the end of the line; a key with `close = false` keeps the typed text and Insert mode, a dismissal is told once |
| `pickers.after-close-fzf-lua` | the same on the real fzf-lua, where the mode of its terminal has to be over first |
| `pickers.after-close-snacks` | the same on the real snacks, which leaves the prompt out of Insert mode with the window behind in focus |
| `pickers.link-insert-late` | `<M-n>` on all four engines, on fzf-lua with the list hidden and with it closed (`no_hide`): the link goes into the buffer it was asked for; with another buffer in that window by then nothing is written and a message says so |
| `pickers.link-insert-window-gone` | `<M-n>` on the same engines after the window behind was closed with the list open: nothing is written into the other split and a message says so |
| `pickers.provider-not-opened` | `list` and `select` of `lib.nvim.pick` on the real fzf-lua without fzf and from the command-line window: each call ends once, as dismissed; with `engine` nothing opened, a reason and no callback |
| `pickers.replaced-fzf-lua` | two `lib.nvim.pick` lists in one step on the real fzf-lua (`set_items` right after the call, `close()` and a new list), while the version of fzf is looked up and with it known, hidden and closed (`no_hide`): the second stands, is answered or dismissed and ends once, the first reports nothing, no window is left |
| `pickers.location-again-telescope`, `-snacks`, `-fzf-lua`, `-native` | a `lib.nvim.pick` list whose rows are places: the entry actions copy, reveal and open the place (clipboard and file manager are stand-ins, another computer is asked about), and a list the engine brings back answers once per showing, not after its caller closed it or its window went (not on native, which has no resume); n/a with a lib.nvim without `places.reach` |
| `pickers.reopen-fails` | a `lib.nvim.pick` list without a named engine, on the real telescope that raises when the list opens again (`set_items`, an action that keeps the list, a producer): one `on_cancel`, one note with the cause |
| `pickers.find-not-opened` | `files`, `grep` and `smart` of `lib.nvim.pick` on the real fzf-lua without the program fzf and from the command-line window: one `on_cancel` each; with fzf they open, and a dismissal is told once |
| `pickers.resume-telescope`, `pickers.resume-snacks`, `pickers.resume-fzf-lua` | a `lib.nvim.pick` list that is over comes back with the `resume` of the real engine: closed by its caller it stays, and a choice in it reports nothing; answered or dismissed, a second choice or key (also of `select`) reaches no callback and is told once that the list was answered; no such word for a double `<CR>`, a dismissal or after `set_items` |
| `pickers.reopen-snacks` | the same on the real snacks: the prompt is in Insert mode after `set_items`, and `<C-c>` dismisses the list |
| `pickers.reopen-fzf-lua` | a `lib.nvim.pick` list on the real fzf-lua, with the list hidden and with it closed (`no_hide`): after `set_items`, twice, one list is on the screen, takes what is typed, and is gone after a choice and after `close()`; also after a `close()` before it opened |
| `pickers.engine-telescope`, `pickers.engine-snacks`, `pickers.engine-fzf-lua`, `pickers.engine-native` | a `list` and a `select` of `lib.nvim.pick` that name the engine while another one is configured: the named one opens, one end each, an engine that is not here and one that fails while it opens are not served and nothing stays open (needs a lib.nvim with `pick.serves`) |
| `pickers.bindings-keys` | every key of the nvim config's pickers section (defaults, the opt-in `<leader>mp`/`CW`/`CF`/`fa`, the 21 collection keys): typed, and the picker that comes is read (which one, root, prompt, find flags), the sub-pickers in between answered; the engine is a recorder (`_bindings.lua`) |
| `pickers.bindings-commands` | the same for the commands: `:Pickers` and its scopes, `tabs` and `browse`, the compat commands, `:RepoFiles`/`:RepoGrep`, `:FileGrep`, `:PickersRepeat`, `:PickersScopes` and the generated commands of the nine collections (`fd` is a stand-in) |
| `pickers.bindings-snacks` | what hands over to the engine's own pickers, on the real snacks: `:Pickers builtin`, `:PickersResume` (the query comes back), `<leader>.` (the explorer) |
| `pickers.resume-command-fzf-lua` | `:PickersResume` and `:Pickers builtin resume` on the real fzf-lua, hidden and closed (`no_hide`): after a list of `lib.nvim.pick`, `files` and `grep`, dismissed or answered, the last list comes back with what was typed, a second answer is told as one; without a list before there is a sentence and no error |
| `pickers.system-fd-snacks` | `:FindOnSystem` with the real `fd` on the real snacks: the files below the folder typed that match are listed, the others not (a skip without `fd`, so on CI) |
| `pickers.actions-smart-telescope` | the same on the real telescope: its finder only starts the search, the rows follow when `rg`/`fd` are done |
| `pickers.actions-smart-fzf-lua` | the same on the real fzf-lua: the reload hands fzf a writer that the search fills when `rg`/`fd` are done |
| `pickers.actions-smart-snacks` | the smart action and `:FileGrep` with the real `rg` and `fd` on the real snacks: a word finds a file by its content, a regex query by its name (fd for that keystroke), `:FileGrep` by path and `grep=` content |
| `pickers.literal-telescope`, `pickers.literal-fzf-lua`, `pickers.literal-snacks` | a folder that is really called `$NAME`, next to the one the variable points at, on each real engine: find files, grep, smart, filegrep and the folder picker show, preview, open and send to the quickfix list the literal one |
| `pickers.scopes-folder-drives-snacks` | `:FindInFolder` lists the folders with the real `fd --type d`, the one picked becomes the root of a files picker; `:Pickers drives grep` probes the drives (PowerShell, `df`) and stops before a search |
| `pickers.keys-system-snacks` | `<M-o>` and `<M-x>` on a row of the real snacks: the file goes to the default application and the file manager, both stand-ins (`fakes`), on lib.nvim's Linux dispatch on every system |
| `pickers.builtins-git-github-telescope` | `:Pickers builtin git_status_filtered` with the real `git` and `:Pickers builtin gh_issue` with a stand-in `gh` that prints two issues, on the real telescope |
| `pickers.user-collections` | on the installed nvim config (`config = "user"`, a skip on CI, and where the only missing folders belong to a `tasks-vault` or `rules-vault` the machine does not have): every collection folder and `repos_dir` exist on this machine, every collection key is mapped to its picker |

The libraries (`telescope.nvim` with `plenary.nvim`, `fzf-lua`, `snacks.nvim`)
are looked up in `$<NAME>_DIR` (`$FZF_LUA_DIR`, ...), `.deps/<name>`,
`../<name>` and the lazy.nvim directory of the real editor; they stay off the
runtimepath of the specs. Without one a sheet is a reported skip (`n/a`), which
is red on CI, where the workflow checks them out at pinned commits and installs
`fzf`, `fd` and `rg`.

`testing perf` (testing.nvim docs/PERF.md) runs these sheets to see which
processes pickers.nvim starts; the functionalities of the catalog that start
none of their own carry `perf = "skip:<why>"` there.

```sh
bash scripts/test.sh --file sheets                               # all sheets
testing sheets step pickers.items-fzf-lua --run --format=text   # one sheet, step by step
```

## Coverage

`native_engine_spec.lua` covers the native engine (`engine = "native"`): which
engine answers what, `pick_item` with real windows and the real matcher of
lib.nvim (only one screen of rows in the buffer, typing, the match highlight,
moving and wrapping, marks, the keys of a call, every way a list ends, two lists
at once, a resize), and the list of `lib.nvim.pick` redrawn in place
(`set_items`, `append`, a producer, headings, actions that keep the list open).
With a lib.nvim that has no `lib.nvim.pick.core` it reports `n/a`.

`native_preview_spec.lua` covers its preview with real files in a temp folder:
the one buffer that is refilled, the limits on a file and on a line, a binary
and a missing file, the first preview at once and the next after the pause, a
read that comes back late, the modes and their key, a `preview` function, the
list of `lib.nvim.pick`, and a picture handed to a stand-in of images.nvim.

`native_actions_spec.lua` covers its action table and its mouse: the keys the
table binds (a key press, never a chord; `keys.*` moves them; a key of the call
wins), copy with and without marks, a row without a file, open in a split
without a cancel, the cheatsheet of the open list, click, double click and
wheel through a stand-in of `getmousepos`, and the right-click menu of
`pickers.preview_mouse` on a row and in the preview.

`native_layout_spec.lua` covers its layouts (where the windows are, what stays
through a change, `native.layout`/`native.layouts`), the count in the frame of
the prompt, and the query history in a temp folder (per source, only after a
choice, stepping back and forward, the limit).

`quickfix_foreign_host_spec.lua` covers the quickfix preview and entries on
another computer (`//server/share/x`), a Windows matter played on every
system: what would look at a disk is replaced and written down.

`git_status_async_spec.lua` covers `pickers.git_status_filtered.open` with a fake
`vim.system`: git is not waited for, the newer of two calls wins, and a list whose
answer comes after the user moved on stays closed and says so.

`items_spec.lua` covers `pickers.items` (the list of a caller's own rows): the
neutral part on a fake engine (the check of a call, which rows an action gets,
the restart that keeps the query, the columns), and what each adapter does with
`query`, `multi`, `keys` and `preview` against a stand-in of its library. The
marked rows of a real fzf-lua cannot be driven headless (its list stays empty
without a UI), so in this spec that path is pinned on the stand-in; the test
sheet `pickers.items-fzf-lua` drives the real one with a UI attached.

`entry_places_spec.lua` covers the entry actions for a file on the rows of a
`lib.nvim.pick` list with `location`: what each looks at, asks and does; n/a with
a lib.nvim without `places.reach`.

`link_named_rename_spec.lua` covers a rename in the browser while the file is open
under the name of a link to its folder, as Windows leaves it: unsaved changes, two
buffers of one file, a rename that fails.

`old_lib_spec.lua` covers a lib.nvim that lacks a module two functions need: `setup()`
goes through, `smart.frecency` is off and says so once, a rename in the browser is
refused with the reason, also when only `lib.nvim.fs.moved_buffers` is missing.

`browse_tree_order_spec.lua` has a file of its own too: it lists
real folders through the directory browser and through the own tree of
filetree.nvim and wants zero positions to differ (both read the rule from
`lib.nvim.fs.listing`). filetree.nvim is not a dependency: it is looked up in
`$FILETREE_NVIM_DIR`, as a sibling checkout and under `$REPOS_DIR`, and without
it the spec prints "n/a" and passes. It has its own file so that the modules of
filetree.nvim are not loaded into the process of the other suites.

Everything else lives in `pickers_spec.lua`, one commented suite per area. The
suites read top to bottom as a tour of the plugin: config normalisation
(collections, keymaps, `history`, `result_count`, `display`, and the removed
`selected_index` shape being ignored rather than applied), command dispatch and
the "find all" escape hatch, `:PickersRepeat`'s recorded state, the `mappings`
name classifier, `plugin_spec()`'s engine-ownership builder, the builtin
registry, the in-picker keys and their three per-engine adapters, the entry
actions, the `smart` scorer and its frecency boost, the `repos`/`system`
sources, the quickfix window's preview float and refine filter (against a
real `:copen` over a temp file), the `gh` source's argv and JSON parsing, the
directory browser's listing and flow on a fake engine, the tab groups'
switching and query carry-over, and `:Pickers` tab-completion.

Two of them exist because the failure they pin is invisible at runtime rather
than because the code looked risky:

- **The per-engine roots option** — `search_dirs` on telescope, `search_paths`
  on fzf-lua, `dirs` on snacks. A wrong name is dropped in silence and the
  search runs over the CWD instead, returning plausible results from the wrong
  place. One library stub per engine, one assertion each.
- **Prompt routing** — every place that asks the user for a string (the
  `system` source, `create_file`, `dir`'s `path=…` entry) has to go through
  `lib.nvim`'s input kit rather than `vim.fn.input`, which is only observable
  by stubbing it.

The `:Pickers` completion tests register the real composer-backed command and
drive it through `getcompletion()`, so they are skipped automatically when
`lib.nvim` is not on the runtimepath (`pickers.command.composer` hard-requires
`lib.nvim.bindings.usercmd.composer`). That same suite now also asserts the
`dir` route's nav-slot completion (aliases, numeric depths, `path=`) and that
a collection named `cwd` loses to the built-in scope of the same name instead
of registering a second, silently-shadowed route.

A later pass filled in the leaf logic the first round of suites had left
alone: `pickers.error`'s typed-Result wrapper; the `depth_aliases` resolvers
behind `dir`'s `git`/`root` lookups (walked from a real temp `.git`, not
mocked); `actions.grep` and `actions.smart`'s find-override merge, the same
contract `actions.files` already pinned, plus `smart`'s missing-adapter
guard; `actions.dir.run()` end to end — numeric depth, `path=`, a named
alias, an alias resolver that errors, an unresolvable raw path, and the
nil/nil interactive fallback through stubbed nav/action pickers;
`engines.when_loaded`'s three load-timing branches (already-loaded, no
lazy.nvim → `vim.schedule`, lazy.nvim → one-shot `User LazyLoad`); the
telescope/snacks entry-path extractors (mirroring the existing fzf one);
`open_background`'s empty-path guard and its opt-in `open_background_show`
window switch (a real scratch buffer, not a fake bufnr, since the window API
does not tolerate one); the `folder` source;
`ui.action_picker`'s `ui.kit`/`vim.ui.select` fallback; `pickers.smart`'s own
`defaults()`/`config()` merge and its frecency-gated `query()` orchestration
over stubbed `search`/`score`/`frecency`; and the binding layer's compat
commands — `bindings.collections`' skip-if-registered guard and optional
per-collection keymaps, `bindings.usrcmds`' direct-dispatch-vs-fallback split
for `:RepoFiles`, `bindings.autocmds`' `setup()`-was-already-called guard —
down to `bindings.setup()`'s and the top-level `setup()`'s own enable-flag
gating of every sub-registrar.

Deliberately left untested: `sources.config`/`sources.cwd`, which are one
line each with no branch to exercise. The `keys.adapters.*` modules have no
suite of their own because `pickers.keys`' own suite already drives
`fzf_keymap`/`telescope_mappings`/`snacks_win` straight through to them.

## Re-audit (round 2)

A second pass re-checked every file under `lua/pickers` against the list
above and re-verified each stated skip reason still holds. Most of it does:
`telescope.nvim`/`fzf-lua`/`snacks.nvim` are still absent as CI/dev siblings
(only `lib.nvim` and `ui.nvim` are), `sources.config`/`sources.cwd` are still
one-liners, and no new source files have appeared since round 1. Two
skip reasons, however, no longer held up:

- **`pickers.health`** — round 1's reasoning ("nothing it returns to assert
  on") is true for the bulk of the function, but `M.check()` is one
  unbroken function body: if it raises partway through, the WHOLE report
  never finishes, and `pcall` can see that even with no return value to
  check. That turned up a real bug (below), so the file now has two checks:
  a smoke test that the full report runs to completion when `lib.nvim` is
  actually present (the normal case), and a pinned regression for the crash.
- **`sources.drives`** — round 1's reasoning ("shells real `Get-PSDrive`/`df`
  via `vim.system`, no stable mock surface without replacing the whole
  process layer") missed that `vim.system` is a plain global, not a
  `require()`-time upvalue — it can be monkey-patched directly around the
  call and restored right after, the same technique `open.nvim`'s
  `keywords_spec` already uses for its own subprocess calls, with no real
  PowerShell/`df` ever spawned. The suite branches on the REAL command the
  module built (`powershell` vs `df`) rather than assuming a host, so it is
  correct on both the Windows dev box and the Ubuntu CI runner. Covered:
  `is_windows()`, `roots()`'s trim + dedup parsing of both platforms' output
  and its session cache (a second call does not shell out again), and
  `get()`'s `Pickers.Source` wrapping (prompt, `.git`/`node_modules`/etc.
  exclusion globs). Not covered: `wsl_roots()` (only reachable on real WSL,
  not exercisable from either CI or this Windows dev box) and the "truly
  zero roots" branch of `get()` — both `windows_roots`' A-Z brute-force
  fallback and `posix_roots`' fixed candidate list probe REAL directories
  with `vim.fn.isdirectory()`, so reaching an empty list needs every one of
  those checks to fail on a live filesystem, which no host this suite runs
  on can simulate without also breaking the fallback logic itself.

**Two real bugs found, both pinned as `BUG:`-marked regression assertions
in `pickers_spec.lua` rather than fixed** (neither blocks writing its own
test, so per the campaign's convention they are left for a decision on how
to fix rather than changed here):

1. `pickers.health`'s dependency section reports
   `lib.nvim.bindings.usercmd.composer` missing via an ordinary
   `vim.health.error()` when absent — the same graceful pattern every other
   missing-dependency check in the function uses. But the very last line of
   `M.check()` unconditionally does
   `require("lib.nvim.bindings.usercmd.composer").checkhealth("Pickers")`,
   outside any `pcall`, straight into the exact module the section above
   just reported as absent. On a real "not found" that `require` throws
   again — this time uncaught — so `:checkhealth pickers` crashes outright
   instead of finishing the report, in precisely the situation where the
   user most needs a coherent one.
2. `pickers.smart.frecency`'s `M.patch()` has no idempotency guard of its
   own, and the shared `"pickers.nvim"` augroup it registers `BufReadPost`/
   `VimLeavePre` into is resolved by name through
   `lib.nvim.bindings.autocmd.group()`, which memoizes the augroup id and
   hands it back without clearing unless the caller explicitly passes
   `clear=true` — which `frecency.lua` never does. Calling `pickers.setup()`
   a second time with `smart.frecency.enabled=true` both times (a config
   reload, or a plugin manager re-running `config()`) does not replace the
   handler, it adds a second one: every buffer read gets recorded twice and
   `VimLeavePre` flushes twice, permanently, for the rest of the session.
   Verified directly against real autocmd counts via `nvim_get_autocmds`,
   not simulated.

Test count: 575 → 592 checks (0 fails), stable across repeated runs.
`luacheck lua plugin TESTS` and `stylua --check lua plugin TESTS` both green
(`.luacheckrc` gained `vim.system` alongside the existing `vim.g`/`vim.ui`
allowance, for the same reason: the spec monkeypatches it around a handful
of cases and restores it right after).

## filegrep (real tools)

The `filegrep` suites run the **real** `fd` and `rg` against a temp tree (literal
file names such as `~both.txt`, `$HOME.txt`, `-`, a POSIX file with a backslash;
`find.hidden` / `find.no_ignore` parity between the listing and `grep=`; regex
errors; the narrowing of a second `grep=`). They are skipped, with a printed
note, when `fd` or `rg` is missing. `PICKERS_REQUIRE_TOOLS=1` (set by CI on
Linux and macOS, which install both) turns a missing tool into a failure so the
block cannot silently become a no-op. The other filegrep cases stub
`vim.system`/`vim.fn.executable`/`vim.fn.exepath` and clear lib.nvim's memoised
executable lookup (`require("lib.nvim.cross.executable").clear()`) around the
stubs.
