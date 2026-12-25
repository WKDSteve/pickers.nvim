# Command reference

## `:Pickers`

```
:Pickers [scope] [action]
:Pickers [scope] files all
:Pickers dir [nav] [action]
```

`action` is one of `files`, `grep`, `smart`, or `filegrep`. When an argument is omitted an
interactive picker appears (`hover_select` or `vim.ui.select`).

### Search-flag escalation

`all` is the shorthand. The three flags are also accepted individually and
combine with `+`:

```vim
:Pickers cwd files hidden            " dotfiles, but still respect .gitignore
:Pickers cwd files hidden+follow     " ...and cross symlinks
:Pickers cwd files no_ignore         " ignored files, but no dotfiles
:Pickers cwd files all               " all three, as before
```

They do different things — `hidden` reaches dotfiles, `no_ignore` reaches
ignored ones, `follow` crosses symlinks — so all-or-nothing meant walking
`node_modules` just to see a `.env`. An unknown flag is reported and the
escalation is dropped rather than silently applied in part.

A trailing `all` after `files` is the **"find all" escape hatch**: it forces
`hidden`+`no_ignore`+`follow` on for this one search only, regardless of
configured `find.*` defaults — e.g. `:Pickers cwd files all`. It works for
every built-in scope and every collection, but not for `dir` scope. It's a
no-op on `grep`/`smart` (silently ignored there, since live grep already
searches `--hidden --no-ignore-vcs` unconditionally). See
[docs/keymaps.md](keymaps.md) for the opt-in `cwd_find_all` keymap.

`pickers.command.handle({ fargs = {...}, engine = "telescope" })` also
accepts an optional `engine` override (Lua API only, not exposed on the
`:Pickers` command itself) — falls back to the configured default if that
engine isn't installed. This is what `mappings`' per-entry engine override
uses under the hood; see [docs/keymaps.md](keymaps.md#declarative-mappings-per-entry-engine-override).

| Scope | Nav (dir only) | Action | Result |
|---|---|---|---|
| _(none)_ | — | — | scope picker (built-ins + collections) |
| `cwd` | — | _(none)_ | action picker for CWD |
| `cwd` | — | `files` | find files in CWD |
| `cwd` | — | `smart` | combined grep + find in CWD (merged & ranked) |
| `cwd` | — | `filegrep` | find files in CWD; `grep=<pattern>` in the prompt also filters by content |
| `cwd` | — | `files all` | find files in CWD, forcing hidden+no_ignore+follow |
| `config` | — | `grep` | live grep in nvim config |
| `folder` | — | `files` | pick a folder → find files |
| `repos` | — | `files` | pick a repo → find files |
| `system` | — | `files` | fd systemwide search (prompt) |
| `drives` | — | `grep` | live grep across all drives |
| `dir` | _(none)_ | _(none)_ | nav picker → action picker |
| `dir` | `2` | _(none)_ | 2 dirs up → action picker |
| `dir` | `git` | `files` | git root → find files |
| `dir` | `path=/tmp` | `grep` | explicit path → live grep |
| `notes` _(collection)_ | — | `files` | find files in collection root |
| `journals` _(collection, prefix-filtered)_ | — | `grep` | pick subdir → live grep |

Tab-completion is supported for all arguments, including collection names
(once `setup()` — or the `VimEnter` fallback — has registered them; see
[docs/BINDINGS.md](BINDINGS.md)).

Built via `lib.nvim.bindings.usercmd.composer`: the route tree in
`lua/pickers/command/composer.lua` drives dispatch and `<Tab>` completion
from one source, delegating actual dispatch to the unchanged
`pickers.command.handle`. An unknown scope now reports composer's own
"unknown subcommand" usage block instead of a plain error string.

---

## `:Pickers builtin [name]`

Native pickers (git/LSP/help/…) that aren't a scope×action — dispatches
straight into the resolved engine's own picker function. Tab-completes over
the registry. Without a name, or with one that is not registered, it opens a
choice of the builtins (a typo's closest names first) and runs the one picked. See [docs/builtins.md](builtins.md) for the full name list and
the per-engine parity matrix (some names have no telescope or fzf-lua
equivalent — documented gaps, not bugs).

```
:Pickers builtin git_branches
:Pickers builtin lsp_definitions
:Pickers builtin
```

---

## The `smart` action

`:Pickers <scope> smart` opens ONE live picker that runs `rg` (content) **and**
`fd` (filenames) for the same query and merges both result sets into a single
list **ranked by relevance** — a filename hit and a content hit interleave by
score instead of appearing as two separate blocks. A file matched by name that
*also* contains matches floats to the top (see `smart.weights.both`).

Works with every scope and collection, exactly like `files`/`grep`:

```
:Pickers cwd smart
:Pickers config smart
:Pickers dir git smart
:Pickers notes smart          " collection
```

An empty prompt behaves like a file picker (files only, no grep); results fill
in once you type. Selecting a grep row opens the file at the matched line;
selecting a file row opens it at the top. Ranking is identical across
telescope/fzf-lua/snacks because all three drive the same core
(`lua/pickers/smart/`). Tune the weighting via `smart.weights` — see
[docs/configuration.md](configuration.md#smart-combined-grep--find).

> fzf-lua note: the smart action uses fzf-lua's Lua-function live mode, which
> needs fzf ≥ 0.45. On older fzf, use the telescope or snacks engine for it.

A broken fd/rg run (killed at `smart.timeout`, invalid regex, no result) is
reported as a warning (at most once per 10 s; rg exit 2 with hits, e.g. one
unreadable file, is not a problem), and if `fd`/`rg` is a `.cmd`/`.bat`
shim a query containing `& | < > ^ % !` or a quote is refused with a message
instead of being passed to cmd.exe.

---

## The `filegrep` action

`:Pickers <scope> filegrep` is a **file picker whose prompt can also filter by
content**. Type a path query as usual and add `grep=<pattern>` to keep only the
files that contain a match:

```
akronyms                 files with "akronyms" in the path   (same as a files picker)
akronyms grep=NWBC       ...that also contain NWBC
grep=NWBC grep=TODO      files containing BOTH patterns
grep="foo bar" cfg       quote a value to put spaces in it
grep="say \"hi\""        \" is a literal quote, \<space> a literal space
```

- Without a usable `grep=` it behaves like the files picker, so it can serve as
  an everyday main picker. A `grep=` value shorter than two characters is
  ignored until it grows (no rg run per half-typed token). At most four
  distinct `grep=` tokens run per query (each is a process spawn); identical
  ones are merged.
- The content half honours `find.hidden`, `find.no_ignore` and `find.follow`
  exactly like the file listing, so a `grep=` only ever **narrows** the plain
  list: it never reveals gitignored or hidden files the listing hides. Further
  `grep=` tokens search only the files that already matched.
- A source's `additional_args` are appended after these flags, so they can widen
  the set again (a `--hidden` there wins over `find.hidden = false`).
- Other backslashes are passed to rg as typed, so regex escapes (`\b`, `\(`)
  work; a literal `C++` needs `C\+\+`.
- A broken run (rg/fd missing, killed at `smart.timeout`, invalid regex) is
  reported once per 10 s as a warning instead of looking like zero matches; a
  regex error names its cause. A run killed at the timeout keeps its partial
  hits and is not repeated for a few seconds (a retry would block again).
- If `rg` is a `.cmd`/`.bat` shim (cmd.exe interprets the command line), a pattern
  containing `& | < > ^ % !` or a quote is refused with a message: install
  `rg.exe`. A tool installed while nvim runs is found again within 30 s.
- `:FileGrep [query]` and the picker's seed text work on all three engines.
- Without `grep=` it lists fd's files, ranked by the same simple scorer as
  `smart` (not the engine's native fuzzy matcher) and cut to `smart.limit`
  (default 2000) rows. The file list is scored on every keystroke, so on very
  large trees prefer a narrower scope.
- Path words must all match (substring first, weak subsequence fallback); the
  `grep=` value is a ripgrep regex, smart-case.
- A content match shows as `path:line: text` and opens at the first hit; one row
  per file.
- rg/fd output is memoised for a few seconds, so refining the path part after a
  `grep=` re-ranks without spawning anything.
- Needs `rg` and `fd`. Ranking and filtering are identical on
  telescope/fzf-lua/snacks (same core, `lua/pickers/filegrep/`); the fzf-lua
  note above applies here too.

Opt-in keymap: `keymaps.cwd_filegrep`. As a declarative mapping:
`mappings = { cwd_filegrep = { "<leader>mp" } }`.

---

## Scopes

### Built-in scopes

| Scope | Search root |
|---|---|
| `cwd` | `vim.uv.cwd()` |
| `config` | `vim.fn.stdpath("config")` |
| `folder` | Interactively picked directory |
| `repos` | One git repo selected from `repos_dir` |
| `system` | Systemwide `fd` search (prompts for query) |
| `drives` | All mount points / drive letters (session-cached) |
| `dir` | Depth / alias / explicit-path navigation |

### dir — nav arg forms

| Nav arg | Resolves to |
|---|---|
| `1` … `N` | N directories above cwd |
| `git` | Git repository root of cwd |
| `home` | OS home directory |
| `cwd` | Current working directory |
| `root` | Filesystem root above cwd |
| `<alias>` | Any name registered in `depth_aliases` |
| `path=<dir>` | Explicit path (`~` / `%VAR%` / `$VAR` expanded) |

---

## Compat commands

All commands from the original modules are preserved as aliases:

| Command | Equivalent |
|---|---|
| `:DirPicker [nav]` | `:Pickers dir [nav]` |
| `:FindConfig` | `:Pickers config files` |
| `:GrepConfig` | `:Pickers config grep` |
| `:FindInFolder` | `:Pickers folder files` |
| `:LiveGrep` | `:Pickers cwd grep` |
| `:AllDrives` | `:Pickers drives files` |
| `:AllDrivesGrep` | `:Pickers drives grep` |
| `:FindOnSystem` | `:Pickers system files` |
| `:RepoFiles [repo]` | `:Pickers repos files` (or jump straight to `[repo]`, tab-completed) |
| `:RepoGrep [repo]` | `:Pickers repos grep` (or jump straight to `[repo]`, tab-completed) |
| `:FileGrep [query]` | `:Pickers cwd filegrep` (the optional query seeds the prompt, e.g. `:FileGrep akronyms grep=NWBC`) |
| `:FileGrepConfig [query]` | `:Pickers config filegrep` |

Each user-defined collection also gets a `:{PascalName}Smart` command
(alongside `:{PascalName}Files` / `:{PascalName}Grep`) → `:Pickers {name} smart`,
and `:{PascalName}FileGrep [query]` → `:Pickers {name} filegrep`.

---

## `:PickersRepeat`

Reopens the most recently dispatched `:Pickers` action — same resolved
scope/root, same action (`files`/`grep`/`smart`) — without re-resolving through any
interactive sub-picker (folder/repo/collection subdir) in between. Covers
every scope, including `dir`. In-memory only, current session; warns if
nothing has been dispatched yet. See `lua/pickers/last.lua`.

---

## `:PickersScopes`

Lists every scope `:Pickers` can resolve — built-in scopes (with a one-line
description) plus every user-defined collection (with its root directory) —
via `notify.info`, without opening the interactive scope picker. Useful as a
quick "what have I got configured" check, especially for collections defined
across multiple `setup()` merges.

---

## `:PickersResume`

Reopens the last picker with its last query — the engine's own native
resume/history-of-open-pickers feature, via `:Pickers builtin resume`. Not
the same thing as `:PickersRepeat`: this resumes the *engine's* last picker
session (including whatever you'd typed into the prompt); `:PickersRepeat`
replays pickers.nvim's own last resolved scope/action from scratch, with an
empty prompt. Not offered on fzf-lua: there it only warns that the builtin has
no implementation for this engine; use fzf-lua's own `:FzfLua resume` — see
[docs/builtins.md](builtins.md).

See also [docs/cheatsheet.md](cheatsheet.md) for a condensed, single-page version of this reference.

## `:Pickers tabs [group]`

Open a tab group (default `default`): its first target runs, and the opt-in
in-picker keys `tab_next`/`tab_prev` cycle the rest with the query carried
along. Groups complete with `<Tab>`. See [FEATURES/TABS.md](FEATURES/TABS.md).

## `:Pickers browse [dir]`

Browse `dir` (default: the cwd) on the engine's item picker: directories
first, `../` up, new/rename/delete rows. Also `:Pickers builtin browse`, and
what `:Pickers builtin explorer` runs on fzf-lua. See
[FEATURES/BROWSE.md](FEATURES/BROWSE.md).
