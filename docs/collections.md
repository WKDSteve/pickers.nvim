# Collections

Collections are user-defined named scopes. Each collection becomes a full
`:Pickers` scope, gets auto-generated compat commands (`{PascalName}Files` /
`{PascalName}Grep` / `{PascalName}Smart`), and optional keymaps.

## Collection config

```lua
collections = {
  -- Direct root — dir is used as-is. `keys.smart` (optional) binds the
  -- combined grep + find action for this collection (see docs/commands.md).
  { name = "notes",       dir = vim.env.REPOS_DIR .. "/Notes",
    keys = { files = "<leader>mnf", grep = "<leader>mng", smart = "<leader>mns" } },

  -- Prefix-filtered subdirs — pick one, then search inside it
  { name = "journals",    dir = vim.env.REPOS_DIR .. "/Journals",
    prefix = "journal-",
    keys = { files = "<leader>jnf", grep = "<leader>jng" } },

  -- All subdirs (empty prefix string) — pick one, then search inside it
  { name = "projects",    dir = "/home/user/projects", prefix = "" },

  -- Only subdirs that contain .git/
  { name = "myrepos",     dir = "/home/user/src", prefix = "", only_git = true },

  -- Hide specific subdirs by exact basename (applies alongside prefix/only_git)
  { name = "vendor_docs", dir = "/home/user/vendor-docs",
    prefix = "", exclude = { "ALL", "TEMPLATES", "TOOLS", "_Telemetry" } },

  -- Per-collection find override — merged over the global `find` defaults,
  -- not replacing them; unset fields keep the global value.
  { name = "vendored",    dir = "/home/user/vendor",
    find = { no_ignore = true, exclude = { "*.lock" } } },
}
```

## prefix field behaviour

| `prefix` value | Behaviour |
|---|---|
| `nil` (not set) | `dir` is used directly as the search root |
| `""` (empty string) | All immediate subdirs of `dir` are listed; pick one |
| `"xyz-"` | Only subdirs whose name starts with `"xyz-"` are listed |

## exclude field

A collection's top-level `exclude` field (`string[]`, exact basenames) hides
specific immediate subdirs from the `prefix`/`only_git` listing — useful for
a directory that mixes real targets with bookkeeping folders that don't fit
a `prefix` or `only_git` filter (e.g. subdirs that mirror a plugin's name but
carry no `.git` of their own). Not to be confused with `find.exclude` below,
which is an fd/rg glob list applied inside the resolved search root, not a
subdir-listing filter.

## find override

A collection's `find` field (`{ hidden?, no_ignore?, follow?, exclude? }`)
overrides the global `find` config for that collection's **files** action (and
the file half of `smart` and `filegrep`).
It's a partial merge: only the fields you set change, everything else keeps
the global default. Useful for e.g. a vendored-code collection where you want
`.gitignore`d files included, without changing that behaviour everywhere
else.

`find.exclude` (only) also applies to that collection's **grep** action —
`hidden`/`no_ignore`/`follow` don't apply there since live grep already
searches `--hidden --no-ignore-vcs` unconditionally.

## Auto-generated compat commands

For a collection named `"notes_lua"`:

| Command | Equivalent |
|---|---|
| `:NotesLuaFiles` | `:Pickers notes_lua files` |
| `:NotesLuaGrep` | `:Pickers notes_lua grep` |
| `:NotesLuaSmart` | `:Pickers notes_lua smart` |
| `:NotesLuaFileGrep [query]` | `:Pickers notes_lua filegrep` |

`Files`, `Grep` and `Smart` take no argument: one that is typed is ignored, and
`<Tab>` offers nothing. `:Pickers notes_lua files all` widens a search.
