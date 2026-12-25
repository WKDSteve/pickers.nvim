# Installation

## Requirements

### Hard required

- Neovim **0.11+** — `vim.uv` and `vim.system` are used unguarded (directory
  navigation, the collection and repo sources, and the `smart` action's `rg`/
  `fd` calls all depend on them)
- [lib.nvim](https://github.com/WKDSteve/lib.nvim)

### One of (auto-detected, telescope preferred, then fzf-lua, then snacks.nvim)

- [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim)
- [fzf-lua](https://github.com/ibhagwan/fzf-lua)
- [snacks.nvim](https://github.com/folke/snacks.nvim) (picker module)

### Optional, each detected at runtime and degrading to nothing when absent

| | |
| --- | --- |
| `rg` (ripgrep) | Live grep, and the content half of `smart` |
| `fd` | The file and directory source, and the `system` scope |
| `fzf` | The fzf engine itself |
| [images.nvim](https://github.com/WKDSteve/images.nvim) | Image entries drawn in the preview window |
| [pdfport.nvim](https://github.com/WKDSteve/pdfport.nvim) | A PDF entry previewed as its first page |
| [ui.nvim](https://github.com/WKDSteve/ui.nvim) | `ui.kit` backs the directory-nav/action/scope pickers (falls back to `vim.ui.select` without it) and the create-file/system-search prompts (no fallback for those two -- they need it if actually invoked) |

`rg`, `fd` and `fzf` are declared in [install.json](install.json) and
read by lib.nvim's
[deps module](https://github.com/WKDSteve/lib.nvim/blob/main/lua/lib/nvim/deps/README.md).
A popup explains what is missing the first time `setup()` runs after
installing; `:Lib deps show pickers.nvim` repeats it any time, and it is folded
into `:checkhealth pickers`. Turn the popup off in this plugin's own spec with
`require("pickers").setup({ deps_popup = false })`, or globally with
`vim.g.lib_nvim_deps_disable_first_run = true`.

---

## lazy.nvim — recommended spec

```lua
{
  "WKDSteve/pickers.nvim",
  lazy = false,                      -- required: must load at startup for keymaps
  dependencies = { "WKDSteve/lib.nvim" },
  config = function()
    require("pickers").setup({
      engine    = "auto",            -- "auto" | "telescope" | "fzf" | "snacks" | "native"
      -- repos_dir already defaults to $REPOS_DIR (via lib.nvim) when set, used
      -- by the "repos" scope — omitted here, set it only to override
      collections = {
        { name = "notes", dir = vim.env.REPOS_DIR .. "/Notes",
          keys = { files = "<leader>mnf", grep = "<leader>mng" } },
        { name = "journals", dir = vim.env.REPOS_DIR .. "/Journals",
          prefix = "journal-",
          keys = { files = "<leader>jnf", grep = "<leader>jng" } },
      },
    })
  end,
}
```

> **Why `lazy = false`?**
> `pickers.nvim` registers keymaps and compat user-commands inside `setup()`.
> Without a load trigger lazy.nvim never executes `config`, so nothing gets
> registered. `lazy = false` guarantees startup loading. Alternatively use
> `event = "VeryLazy"` to defer until after startup completes.

## Alternative — true lazy loading

If startup time matters and you only want the plugin loaded on first use:

```lua
{
  "WKDSteve/pickers.nvim",
  dependencies = { "WKDSteve/lib.nvim" },
  cmd = {
    "Pickers",
    "DirPicker", "FindConfig", "GrepConfig", "FindInFolder",
    "LiveGrep", "AllDrives", "AllDrivesGrep", "FindOnSystem",
    "RepoFiles", "RepoGrep", "FileGrep", "FileGrepConfig",
    "PickersRepeat", "PickersScopes", "PickersResume",
  },
  keys = {
    { "<leader>dp", desc = "[pickers] Dir navigation" },
    { "<leader>.",  desc = "[pickers] File explorer" },
    { "<leader>fb", desc = "[pickers] Find in folder" },
    { "<leader>fc", desc = "[pickers] Find in config" },
    { "<leader>gc", desc = "[pickers] Grep in config" },
    { "<leader>li", desc = "[pickers] Live grep" },
  },
  config = function()
    require("pickers").setup({
      engine = "auto",
    })
  end,
}
```

lazy.nvim registers stub keymaps / commands that load the plugin on first
use; `setup()` then replaces them with the real ones.

Both lists cover the built-in defaults only. A collection's generated
`:{PascalName}Files`/`Grep`/`Smart` commands and any keymap you bind yourself
have to be added to `cmd`/`keys` as well, or they will not exist until
something else has already loaded the plugin.

## Optional: engine ownership + auto-install

By default pickers.nvim only *detects* whichever engine you already declared
and configured yourself (the spec above). It never calls `Snacks.setup()` at
all — it patches `Snacks.config.picker` instead (keys and entry actions, your
own bindings winning; see docs/keymaps.md). For
telescope and fzf-lua it stops short of full ownership too, but not all the
way to "never calls setup()": what it patches onto the engines (the in-picker
keys and entry actions, `history`, `find.exclude`, the `display.*` switches, the
PDF text preview — see docs/keymaps.md and docs/configuration.md) is applied
with ONE `telescope.setup()` / `fzf-lua.setup()` call per engine, once the
engine has loaded, deep-merging its own values in rather than replacing your
config wholesale. Nothing else — dashboard, extensions,
winopts, … — is ever touched.

If you'd rather have pickers.nvim install **and** configure the engine too —
zero engine config of your own — use `require("pickers").plugin_spec()` in
your own plugin list, at spec-build time:

```lua
require("lazy").setup({
  require("pickers").plugin_spec({
    engine      = "snacks",       -- "telescope" | "fzf" | "snacks" ("auto" not supported here)
    own_engine  = true,           -- opt-in; false/unset is the default (unchanged) behaviour
    pin_engine  = true,           -- default: the engine's guaranteed version; false = whatever lazy.nvim takes
    engine_opts = {},             -- passed to Snacks.setup() / telescope.setup() / fzf-lua's setup()
    picker_opts = {},              -- passed to require("pickers").setup() (engine= is filled in for you)
  }),
  -- ...your other plugins
})
```

`plugin_spec()` returns a list of ready lazy.nvim spec entries (splat it
into your own list as shown) — a plain `setup({ own_engine = true })` call
alone can't install a missing engine, since lazy.nvim resolves a plugin's
`dependencies` *before* `config()` runs, so the engine choice has to be
known at spec-build time instead. `own_engine = true` requires an explicit
`engine` — there's no single engine to install for `"auto"`.

The engine is pinned to the version pickers.nvim is tested with (see
[Guaranteed versions](FEATURES/ENGINES.md#guaranteed-versions)), so
`:Lazy update` leaves it alone. `pin_engine = false` turns the pin off.

## packer.nvim

```lua
use {
  "WKDSteve/pickers.nvim",
  requires = { "WKDSteve/lib.nvim" },
  config = function()
    require("pickers").setup({
      engine = "auto",
    })
  end,
}
```

> With packer the plugin is loaded eagerly by default, so keymaps and compat
> user-commands are registered right away — the `lazy = false` note above does
> not apply here.

---

## Health check

```
:checkhealth pickers
```

Verifies: lib.nvim · telescope/fzf-lua/snacks.nvim and whether each is the
guaranteed version · rg · fd/fdfind ·
repos_dir · registered aliases · whether image previews are active and whether
PDF pages can be rasterized · each collection directory · the tools declared in
[`install.json`](install.json) · the `:Pickers` command tree.
