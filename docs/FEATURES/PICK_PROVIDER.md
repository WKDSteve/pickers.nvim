# Provider of `lib.nvim.pick`

[`lib.nvim.pick`](https://github.com/WKDSteve/lib.nvim/blob/main/lua/lib/nvim/pick/README.md) is the one way the
plugins of this family pick something. `require("pickers").setup()` (and the fallback at `VimEnter`, without a
`setup()`) registers pickers.nvim as its provider, so their pickers run on the engine you configured. `:checkhealth
pickers` says whether it is registered.

| call | answered by |
| --- | --- |
| `select` | the engine's list (`pick_item`); the item and its index, `(nil, nil)` on a dismissal |
| `files`, `grep`, `smart` | the engine's file, grep and smart pickers; `on_select` gets the chosen files **instead of** the engine opening them |
| `list` | the engine's list, with the handle of the contract |
| `builtin` | the engine's own picker by name; `on_confirm` is served for `git_branches` (the branch name), other names with `on_confirm` go to `lib.nvim.pick`'s fallback |

A row of a `list` can show one text and be found by another: with both `format` and `text`, `format` is shown and
`text` is what the typed words are matched against (search terms that need not be on the screen). With only one of them
that text is both. A match is marked where the shown text holds it (the native engine marks only rows whose two texts
are the same).

## What the engines cannot do

* A list is not redrawn in place: `set_items`, `append`, `set_title`, `refresh` and an action with `close = false`
  close it and open it again, with the cursor on the same `key`. The marks are gone after that, and `marked_keys`
  cannot preselect rows. What was typed is kept after an action, not after `set_items` from elsewhere.
* A producer (`items = function(emit)`) is collected first: the list opens on the last batch (`emit(batch, true)`) or
  on `handle.done()`.
* The highlights of `format` chunks are not drawn; the joined text is shown.
* fzf matches the text it shows and nothing else, so on fzf-lua `text` does not count beside a `format`: a row is found
  by what it shows only.
* A list with an action on a plain letter goes to `lib.nvim.pick`'s own list, which can bind it: the prompt of an
  engine has the focus and takes chords only.
* A builtin without `on_confirm` acts as the engine does, and its dismissal is not reported.
* On fzf-lua, the split keys of a files or grep list (`ctrl-s`, `ctrl-v`, `ctrl-t`) keep opening the file, and
  report a dismissal to the caller.
