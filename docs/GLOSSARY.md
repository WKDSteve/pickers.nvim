# Glossary

The words this repository uses, explained as far as they matter here. It is not
a manual: each entry says what the term means in pickers.nvim and where to read
more. The command syntax is on the [cheatsheet](cheatsheet.md).

- [The command](#the-command)
- [Engines and pickers](#engines-and-pickers)
- [Inside a picker](#inside-a-picker)
- [Extras](#extras)
- [Family libraries](#family-libraries)

## The command

| Term | Meaning here | More |
| --- | --- | --- |
| **Scope** | Where a picker searches: `cwd`, `config`, `folder`, `repos`, `system`, `drives`, `dir`, or a collection. | [SCOPES.md](FEATURES/SCOPES.md) |
| **Action** | What it does there: `files`, `grep`, `smart` or `filegrep`. Left out, you are asked. | [ACTIONS.md](FEATURES/ACTIONS.md) |
| **`dir` navigation** | The argument of `dir`: levels up, `git`, `home`, `cwd`, `root`, an alias or `path=<dir>`. | [dir](FEATURES/SCOPES.md#dir--navigation-instead-of-a-name) |
| **Collection** | Your own named scope: a folder, or the subfolders of one. It also gets commands such as `:NotesFiles`. | [collections.md](collections.md) |
| **Smart** | Content and file name search for the same query, merged into one ranked list. | [ACTIONS.md](FEATURES/ACTIONS.md#smart--grep-and-find-merged-and-ranked) |
| **Filegrep** | A file picker whose prompt also takes `grep=<pattern>`, to narrow by content. | [ACTIONS.md](FEATURES/ACTIONS.md#filegrep--files-by-path-narrowed-by-content) |
| **Search flags** | `hidden`, `no_ignore`, `follow`, or `all`: widen one `files` search. | [ACTIONS.md](FEATURES/ACTIONS.md#search-flag-escalation) |

## Engines and pickers

| Term | Meaning here | More |
| --- | --- | --- |
| **Engine** | The picker plugin that runs the lists: telescope.nvim, fzf-lua or snacks.nvim. `auto` takes the first installed, in that order. | [ENGINES.md](FEATURES/ENGINES.md) |
| **Builtin** | `:Pickers builtin <name>`: the engine's own picker (git, LSP, help and so on). Not every engine has every name. | [builtins.md](builtins.md) |
| **Items** (`pickers.items`) | An API for lists of your own rows with keys that act on marked rows. | [ITEMS.md](FEATURES/ITEMS.md) |
| **Pick provider** | pickers.nvim registers as the provider of `lib.nvim.pick`, so the sibling plugins' pickers run on your engine. | [PICK_PROVIDER.md](FEATURES/PICK_PROVIDER.md) |
| **Browse** | A folder browser on the engine's list, with new, rename and delete rows. | [BROWSE.md](FEATURES/BROWSE.md) |

## Inside a picker

| Term | Meaning here | More |
| --- | --- | --- |
| **Launch keys** / **in-picker keys** | `keymaps` and `mappings` open a picker from Normal mode; `keys` act inside an open one. | [KEYS.md](FEATURES/KEYS.md) |
| **Entry actions** | Keys that act on the highlighted or selected entries: copy a path, insert Markdown links, open with the system, create a file. | [keymaps.md](keymaps.md) |
| **Cheatsheet panel** | The panel listing the keys of the open picker (`<C-/>` or `<M-?>`). | [keymaps.md](keymaps.md) |
| **Tabs** | A named group of `:Pickers` targets you cycle through from an open picker; the query travels along. Opt-in. | [TABS.md](FEATURES/TABS.md) |
| **Refine** | A stack of filter clauses that narrows a list beyond what one query can say. | [REFINE.md](FEATURES/REFINE.md) |

## Extras

| Term | Meaning here | More |
| --- | --- | --- |
| **Quickfix preview** | A float over the `:copen` window showing the entry under the cursor; `zf` filters the list, `zF` restores it. | [QUICKFIX.md](FEATURES/QUICKFIX.md) |
| **History** | Saved past queries, off by default. What it can do differs by engine. | [PERSISTENCE.md](FEATURES/PERSISTENCE.md#picker-history) |
| **Frecency** | An opt-in bonus in `smart` for files you open often and recently. | [PERSISTENCE.md](FEATURES/PERSISTENCE.md#frecency) |
| **`rg` / `fd`** | The programs behind the content search and the file search. | [installation.md](installation.md#requirements) |
| **Health check** | `:checkhealth pickers`: engine, tools and whether the pick provider is registered. | [WORKFLOW.md](WORKFLOW.md#8-traps-worth-knowing-before-you-hit-them) |

## Family libraries

| Term | Meaning here | More |
| --- | --- | --- |
| **lib.nvim** | Shared base of the plugins of this family: command layer, notifications, file writes, progress. | [lib.nvim](https://github.com/WKDSteve/lib.nvim) |
| **ui.nvim** | Draws the scope, action and folder-navigation choosers, the new-file and system-search prompts and the key panel (`ui.kit`). Optional: the choosers and prompts fall back to `vim.ui.select` and `vim.ui.input`. | [ui.nvim](https://github.com/WKDSteve/ui.nvim) |
| **testing.nvim** | Test runner of this family; runs the specs headless. | [testing.nvim](https://github.com/WKDSteve/testing.nvim) |
