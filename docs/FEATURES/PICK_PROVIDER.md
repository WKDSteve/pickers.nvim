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
are the same). The highlight groups of `format` parts are drawn on every engine; on fzf-lua as the colours they have
when the list opens, so a colour scheme set while it is open shows in the next one.

With `mark_key` a list names one more key that marks the row and goes to the next one, beside the engine's own
(`<Tab>`), for a list whose own action takes `<Tab>`. Every engine binds it, in place of what the engine has on that key.
On fzf-lua it must be a key fzf has a name for and the terminal passes on.

A `preview(item, surface)` of a `list` may return a description, hand its lines to `surface:set_lines`, or draw into
`surface.winid`/`surface.bufnr` itself. fzf-lua draws its preview outside the editor, so there is no window there:
ask `lib.nvim.pick.preview_window()` first. `on_close` of the call is where such a drawing is taken away again.

## Rows that are places in files

With `location` a plugin says where a row is (file, line, column). The list then shows the file at that line, in its
colours, and these keys work on it:

| engine | split, vertical split, tab | quickfix list |
| --- | --- | --- |
| telescope | its `select_*` and `file_*` actions, whatever key they are on | its `send_*`, `add_*` and `smart_*` actions |
| snacks | `split`, `vsplit`, `tab`, `drop` | `qflist`, `qflist_all`, `loclist` |
| fzf-lua | the keys of its `actions.files`; the first of several marked rows | the keys of its `actions.files` |
| native | `keys.split`, `keys.vsplit`, `keys.tab` | none |

Such a key ends the call: the plugin is told `on_cancel("vsplit")` and so on, and the file opens after that. A file
on another computer is not read by the preview and left out of the quickfix list; a split asks first. A row with
nothing to open says so and the list stays, except on fzf-lua, where it is closed by then.

A list without places, and a `select`, has nothing to open: on telescope these keys say so. On snacks the keys for the
quickfix list do, and one for a split or a tab is `<CR>`. fzf-lua has none of them there.

The entry actions for a file take the place of the row, too, in a list with places. fzf-lua has them only there, on
the keys of its `actions.files`. In a list without places these keys say that the row has no file; only the native list
still takes the `file` of an item there.

* **Copy a path** (`keys.copy_*`, `keys.markdown_link`), **show the file in the file manager**
  (`keys.reveal_in_manager`) and **open it in the background** (`keys.open_background`) leave the list open. The name of
  a file on another computer is copied without a look at it; the project it is in is not looked for.
* **Open with the default program** (`keys.open_system`) leaves the list open, unless the system would run the file:
  then the list closes and it is started only after a yes (`lib.nvim.fs.open.ask_program`).
* **Create a file or folder** (`keys.create_file`) closes the list and asks for a name in the folder of the row's file,
  or in the folder the row is. Nothing that is there is overwritten, and no missing folder is made. The new file opens
  in the window behind the list, only while that shows what it did when the list came up.
* **Reveal in the file tree** (`keys.reveal_in_tree`) and **OCR** (`keys.ocr_image`) close the list. When there is no
  tree or no OCR, or the file is no image by its name, they say so and the list stays.
* **Insert a Markdown link** (`keys.markdown_link_insert`) writes links to the files of the rows into the window behind
  the list and closes it, only while that window shows what it did when the list came up; else the list stays and says
  so. A file on another computer is linked by its full path: it is only written, nothing looks at it and nothing is
  asked.

A file on another computer is not looked at before a yes. To reveal it, open it (in the background or with the default
program), create beside it, show it in the tree or read its text the user is asked, and the list is closed for the
question, as if it had been dismissed. A program there is asked about twice: once for the computer and then, for
opening it, for the program. Create, tree and OCR do nothing when the window behind the list has gone or shows another
file by the time of the answer.

`:PickersResume`, and the engine's own `:Telescope resume`, `Snacks.picker.resume()` and `:FzfLua resume`, bring such a
list back to take the next hit from it. Every showing has one end. It stays over when the plugin has closed it, when
other rows have replaced it, or when the window it was opened from is closed: a choice does nothing then. It says why
for a list that had been answered or dismissed; one that the plugin closed or replaced while it was on the screen had
no end of its own, and nothing is said. A list without places never answers twice. The native list has no resume.

All of this needs a lib.nvim with `lib.nvim.pick.engines.place`; with an older one the rows have no place. With one
that has places and no `resumed` a list that is brought back stays over, and of the actions that would ask about a file
on another computer only the message remains that this needs a newer lib.nvim.

## A call that names its engine

A plugin can ask `list` and `select` for one engine (`engine = "telescope"`, `"fzf-lua"`, `"snacks"`, `"native"`) or
for the first of an order that is there. pickers.nvim answers with exactly that engine, whatever `engine` you
configured; one that is not installed is "not served": nothing opens, and the plugin gets the reason. An engine that
fails while it opens is not replaced by another one either. On fzf-lua the title stands in front of what is typed, so
it ends in `> ` there. What was typed is remembered only with `history.enabled`, as in every other list.

This needs a lib.nvim with `pick.serves`. With an older one the name is ignored and the configured engine answers.

## A plugin set to "auto"

A plugin whose own engine option is `"auto"` can follow the `engine` you set here (`lib.nvim.pick.auto`): pickers.nvim
names it, as `telescope`, `fzf-lua`, `snacks` or `native`. With `engine = "auto"`, and with one that is not installed,
it names nothing and the plugin keeps its own order. An engine set in the plugin itself goes first. This needs a
lib.nvim with `pick.auto` and a plugin that asks; with older ones everything stays as it is.

## What the engines cannot do

* A list is not redrawn in place: `set_items`, `append`, `set_title`, `refresh` and an action with `close = false`
  close it and open it again, with the cursor on the same `key`. The marks are gone after that, and `marked_keys`
  cannot preselect rows. What was typed is kept after an action, not after `set_items` from elsewhere.
* A producer (`items = function(emit)`) is collected first: the list opens on the last batch (`emit(batch, true)`) or
  on `handle.done()`.
* On fzf-lua `handle.current()` is nil and `handle.marked()` is empty while the list is open (`on_move` tells the
  row), and a list opened again starts at `cursor_key`: where its cursor is only fzf knows.
* fzf matches the text it shows and nothing else, so on fzf-lua `text` does not count beside a `format`: a row is found
  by what it shows only.
* A list with an action on a plain letter goes to `lib.nvim.pick`'s own list, which can bind it: the prompt of an
  engine has the focus and takes chords only.
* A builtin without `on_confirm` acts as the engine does, and its dismissal is not reported.
* On fzf-lua, the split keys of a files or grep list (`ctrl-s`, `ctrl-v`, `ctrl-t`) keep opening the file, and
  report a dismissal to the caller.
