# Feature log

Development log: what changed, in the order it happened. This is the raw
material the reader-facing catalogue in [`FEATURES/`](FEATURES/) was written
from — that folder answers "what does it do", this file answers "when did it
start doing that, and why".

Kept as-is on purpose. A changelog that gets rewritten into prose stops being
a changelog.

---

[x] **`mark_key` of a `lib.nvim.pick` list.** One more key that marks the row and goes to the next one, on telescope, snacks, fzf-lua and the native list, for a list whose own action takes `<Tab>`. Needs a lib.nvim with `mark_key`. `TESTS/pick_mark_key_real_spec.lua`.

[x] **Fix: a key of a list acts at once on telescope.** `<C-r>` waited for 'timeoutlen' (1 s), because telescope has longer keys that begin with it (`<C-r><C-w>` and three more). A list that binds such a key does without the longer ones. `TESTS/pick_key_at_once_real_spec.lua`.

[x] **The parts of a `lib.nvim.pick` row are drawn in their colours.** The highlight groups of `format` counted only on the native list; now also on telescope, snacks and fzf-lua. What is matched, reported and chosen stays the plain text. `TESTS/pick_colors_real_spec.lua`.

[x] **Fix: the handle of a `lib.nvim.pick` list says where the cursor is.** `current()` was always nil and `marked()` always empty on telescope and snacks. And `set_items`, `append`, `set_title` and `refresh` open the list on the row the cursor was on, not on the one of the first call. On fzf-lua only fzf knows. `TESTS/pick_handle_real_spec.lua`.

[x] **Fix: a list over an open one.** On snacks the second list of `lib.nvim.pick` (or the folder list) never appeared, and its caller never heard of an end: all of them are one source to snacks, which only closes the open one then. On fzf-lua the first list never told its end, because fzf-lua built the second into its window. The open list is closed first now, and each ends once. The new one, the folder list too, is typed into at once. Needs a lib.nvim with `close_open` in its fzf-lua adapter. `TESTS/pick_second_list_real_spec.lua`.

[x] **A `lib.nvim.pick` list tells its caller where the cursor is (`on_move`).** On telescope, snacks, fzf-lua and the native list, also in an editor too narrow for a preview, for a key, the typed words and a list the engine brings back; `nil` when nothing matches any more. Needs a lib.nvim with `on_move`. `TESTS/pick_move_real_spec.lua`.

[x] **Fix: a Markdown link to a path with a blank or a parenthesis stays whole.** The target of `ML`/`MM` and of insert-link now stands in `<…>` in that case; other paths are written as before. `TESTS/entry_places_spec.lua`.

[x] **Fix: the system search takes a folder with spaces in its path.** The prompt was split at every blank, so `C:\Program Files` searched `C:\Program` for `Files`. Double quotes now keep such a word together, and a backslash path no longer starts the lookup of the drives. `TESTS/system_quoted_path_spec.lua`.

[x] **Fix: filtering one quickfix list no longer loses the entries of another one.** All lists of the stack are shown in one buffer, and the full list and the clauses were remembered per buffer: after `:colder`/`:cnewer`, `zF` or `zf` threw away what another list had before its filter. Both are now remembered per list. `TESTS/quickfix_list_stack_spec.lua`.

[x] **Fix: `pickers.setup()` no longer overwrites what you set in `fzf-lua.setup()`.** pickers.nvim added its part with `fzf-lua.setup(…, true)`, and fzf-lua loads its `default` profile with every such call and ranks it above the earlier options. Lost were `winopts.border`, `winopts.preview.border`/`scrollbar`, the title positions, per-picker titles such as `files.winopts.title`, `lsp.title_prefix`, `defaults.enrich`, `<M-Esc>` (when pickers.nvim had no scroll key to add), the values of another profile you had loaded, and `winopts`, `keymap` or `fzf_opts` given as functions. Now, after a `setup()` of yours, only pickers.nvim's own is added. Without one nothing changes: the call of pickers.nvim is then the first one and brings the `default` profile, as before. `TESTS/fzf_setup_keeps_spec.lua`.

[x] **Fix: on fzf-lua the preview scroll keys no longer take over keys you bound there.** `<PageDown>`/`<PageUp>` were written over what `keymap.builtin` of your own `setup()` had on them (another action, `false`), and a key set in pickers.nvim could lose against your spelling of it (`<pagedown>`). Now: a key set in `keys.preview_scroll_*`, else yours in fzf-lua, else the default. The cheatsheet lists the keys that scroll the preview there, and no sideways ones. `TESTS/fzf_scroll_keys_spec.lua`, `TESTS/sheets/pickers-keys-scroll-fzf-lua.sheet.lua`.
[x] **Insert a Markdown link takes the places of the rows in a `lib.nvim.pick` list.** snacks linked the text of the row, the native list the item's `file`. The link is written only into the window and buffer that were behind the list when it came up, else the list stays and says so. A file on another computer is linked by its full path, without a look at it.

[x] **OCR takes the place of the row in a `lib.nvim.pick` list.** snacks used the text of the row, the native list the item's `file`. What is no image by its name is refused before anything else; another computer is asked about first, once, and after a yes nothing is read when the window behind the list is no longer as it was.

[x] **Reveal in the file tree takes the place of the row in a `lib.nvim.pick` list.** snacks used the text of the row, the native list the item's `file`. A row without a place says so; another computer is asked about first, and after a yes nothing happens when the window behind the list is no longer as it was.

[x] **Create a file from a `lib.nvim.pick` list takes the folder of the row's file.** snacks used the text of the row (mostly the working directory), the native list the item's `file`. A row without a place says so; nothing that exists is overwritten, no missing folder is made, another computer is asked about first, and the new file opens only in the window that was behind the list, while it shows what it did.

[x] **Open with the default program takes the place of the row in a `lib.nvim.pick` list.** snacks took the text of the row for a path, the native list the item's `file`. A program is started only after a yes; on another computer the computer is asked about first, then, for a program, the program. fzf-lua has the key there now, too. `TESTS/entry_places_spec.lua`.

[x] **The entry actions for a file know the places of a `lib.nvim.pick` list.** Copying a path, showing the file in the file manager and opening it in the background ask lib.nvim where the row is, on telescope, snacks, fzf-lua (while fzf stays open) and the native list; they found no file there. Another computer is not looked at for a copy, and asked about before the other two. In a list without places they say that the row has no file (the native list takes an item's `file` as before): snacks copied the text of the row as if it were a path. `TESTS/sheets/pickers-location-again-*.sheet.lua`.

[x] **A `lib.nvim.pick` list whose rows are places answers again when it is brought back.** `:PickersResume` or the resume of the engine, then the next hit: each showing has one end of its own. Not after the plugin has closed the list or replaced its rows, nor when the window it was opened from is gone. Needs a lib.nvim that hands `resumed` to its provider; a list without places stays answered. `TESTS/sheets/pickers-location-again-*.sheet.lua`.

[x] **A plugin set to "auto" can follow the engine of pickers.nvim.** The provider of `lib.nvim.pick` names the configured `engine` (`lib.nvim.pick.auto`), in lib.nvim's words; nothing for "auto" and for an engine that is not installed. `TESTS/pick_provider_spec.lua`.

[x] **The rows of a `lib.nvim.pick` list can be places in files (`location`).** Such a list has a preview of the file at that line, and the engine's own keys for a split, a tab and the quickfix list open the place or list it, on telescope, snacks and fzf-lua; the native list has the preview and `keys.split`/`vsplit`/`tab`. The call ends with `on_cancel(how)` then. A file on another computer is not looked at, and asked about before it is opened. In a list without places, and in a `select`, the split and quickfix keys of telescope and the quickfix keys of snacks say that there is no file: telescope opened an empty buffer named like the row, and both filled the quickfix list with entries without a file. Needs a lib.nvim with `lib.nvim.pick.engines.place`. `TESTS/sheets/pickers-location-*.sheet.lua`.

[x] **Fix: a preview of its own on telescope raised on Neovim 0.11.** A list with `preview` (`pickers.items`, `lib.nvim.pick`) showed "E976: Using a Blob as a String" for every row: the name of the preview buffer held a NUL, and telescope asks `vim.filetype.match` about it. `TESTS/sheets/pickers-items-telescope.sheet.lua`, in a size with a preview.

[x] **`:PickersResume` and `:Pickers builtin resume` work on fzf-lua.** They only warned there that fzf-lua had no such thing, but it has: the last list comes back with what was typed. Without a list before, fzf-lua says that there is nothing to resume. `TESTS/sheets/pickers-resume-command-fzf-lua.sheet.lua`.

[x] **Fix: on fzf-lua a list of `lib.nvim.pick` that was replaced in the same step took the next one with it.** The first list of an editor waits for the version of fzf; after `set_items`, or `close()` and a new list, both opened then, fzf-lua built the second into the window of the first, and the late close of the first ended it as dismissed. The same after `close()` and a new list with the version known. A list that nobody waits for any more is not opened now (`still_wanted`), and a close that is still to come is done before the next list opens. `TESTS/sheets/pickers-replaced-fzf-lua.sheet.lua`.

[x] **Fix: a list of `lib.nvim.pick` whose engine raised when it opened again never ended.** After `set_items`, an action with `close = false` or the rows of a producer the error went to the screen and the call got no callback, unless it had named its engine. Every such call ends once with `on_cancel` now, and a warning names the cause. `TESTS/sheets/pickers-reopen-fails.sheet.lua`.

[x] **Fix: `files`, `grep` and `smart` of `lib.nvim.pick` on fzf-lua did not end when nothing opened.** Without a usable fzf and from the command-line window fzf-lua shows its error and returns; the call got no callback at all. It is told as a dismissal now, once, as for `list` and `select`. `TESTS/sheets/pickers-find-not-opened.sheet.lua`.

[x] **Fix: a second answer in a list of `lib.nvim.pick` that the engine brought back was swallowed.** After `:Telescope resume`, `Snacks.picker.resume()` or `:FzfLua resume` of a list that was answered or dismissed, a choice or a key did nothing and said nothing. The user is told now, once, that the list was answered already (with a lib.nvim that has the sentence). A `select` on snacks could not even be closed with `<CR>` there: the own confirm of `Snacks.picker.select` answers once. And a second `<CR>` right behind the first counts as one choice on fzf-lua, where fzf runs on behind the hidden list. `TESTS/sheets/pickers-resume-telescope.sheet.lua`, `TESTS/sheets/pickers-resume-snacks.sheet.lua`, `TESTS/sheets/pickers-resume-fzf-lua.sheet.lua`.

[x] **Fix: a list of `lib.nvim.pick` that its caller had closed could not be brought back.** `:Telescope resume` aborted with "Invalid buffer id" and left the window behind in Insert mode, `:FzfLua resume` closed the list again at once: the engine tells once more that a list opened, and the provider closed it as one that had been replaced meanwhile. The first time counts now. A choice in such a list reports nothing. `TESTS/sheets/pickers-resume-telescope.sheet.lua`, `TESTS/sheets/pickers-resume-fzf-lua.sheet.lua`.

[x] **Fix: after `set_items` the prompt of a `lib.nvim.pick` list on snacks was in Normal mode.** The end of Insert mode of the closed list reached the one that replaced it: what was typed next were commands, and `<C-c>` did not dismiss it. The prompt starts Insert mode again when that end is over. `TESTS/sheets/pickers-reopen-snacks.sheet.lua`.

[x] **Fix: a list of `lib.nvim.pick` on fzf-lua stayed on the screen after `set_items`.** The list was closed by closing its window, and fzf-lua went on taking it for the open one: the next list was built into it, was forgotten when the fzf of the first ended, and a choice was told with its window still there, in terminal mode. fzf-lua closes its list itself now. A list that its caller closes before fzf-lua has opened it (the first one waits for the version of fzf) does not stay either. `TESTS/sheets/pickers-reopen-fzf-lua.sheet.lua`.

[x] **Fix: a `lib.nvim.pick` call whose list could not open never ended.** fzf-lua reports its errors itself and returns: nothing without a usable fzf, a call that is over from the command-line window. `list` and `select` waited for a choice that could not come. `pick_item` returns `false` and why now when nothing opened, and tells `on_cancel`: one end for a call without `engine`. One that names its engine gets the reason and no callback, also for fzf-lua without fzf and for a selection on the native list without room, which counted as open before. `nil` still says nothing, as telescope and snacks return it for an open list. `TESTS/sheets/pickers-provider-not-opened.sheet.lua`, `TESTS/pick_provider_spec.lua`, `TESTS/native_engine_spec.lua`.

[x] **Fix: `<M-n>` after the window behind was closed put its link into another split.** When that window was gone before the key was pressed, there was no buffer to remember, and a window was looked for as if none had been named; snacks looks for another one itself, and the native engine named none. Nothing is inserted now and a message says so. A list without a window behind it, or one opened from a sidebar, still gets the window the user came from. `TESTS/sheets/pickers-link-insert-window-gone.sheet.lua`, `TESTS/pickers_spec.lua`.

[x] **Fix: on fzf-lua without its `hide` profile `<M-n>` did not know the window behind the list.** fzf-lua hides its list by default and keeps its context of it; with `no_hide`, another profile or fzf-tmux it closes the list and clears that context before the key acts. The link went into whatever buffer the window showed by then, `copy_buffer_relative` took the alternate file or the cwd as its base, and `keys.open_background_show` showed nothing. The window comes from the options of the run now. `TESTS/sheets/pickers-link-insert-late.sheet.lua`, `TESTS/audit_spec.lua`.

[x] **`<M-n>` / `MI` write their link into the buffer they were pressed over, or not at all.** The link is written after the list is closed. When the window behind is gone by then or shows another buffer, nothing is inserted and a message says so; the link went into that other buffer or window before. `TESTS/sheets/pickers-link-insert-late.sheet.lua`, `TESTS/pickers_spec.lua`.

[x] **Fix: a choice on snacks left the cursor one character further to the left.** The window behind has the focus before the Insert mode of the prompt ends, and the end of Insert mode moves the cursor there: text inserted by `on_select` or a key went before the wrong character, and a key with `close = false` moved it again each time. It stays where it was, by the means the native engine has for that (`pickers.engines.keep_cursor`). `TESTS/sheets/pickers-after-close-snacks.sheet.lua`.

[x] **Fix: a choice on fzf-lua was told in the mode of its terminal.** The window of fzf was gone, its terminal mode was not: Insert mode that `on_select` or a key started ended again at once. The reports of a call (`on_select`, keys, `on_cancel`, `on_pick`, `on_confirm` of `git_branches`) wait for the end of that mode, half a second at most. A key on an empty list is no dismissal any more. `TESTS/sheets/pickers-after-close-fzf-lua.sheet.lua`.

[x] **Fix: a choice on telescope was told before the list was gone.** `on_select` and the keys of a call ran right after `actions.close`, while telescope had moved the cursor of the window behind by one and Insert mode was still on: text inserted there landed one character too far to the right, inside a character of several bytes, and Insert mode started there ended again. They run in the next step now, as on the other engines, `on_confirm` of `git_branches` as well. New rows that arrive in between (`set_items`, `append`) do not open the list again over the choice (`Pickers.PickItemOpts.on_take`). `TESTS/sheets/pickers-after-close-telescope.sheet.lua`, `TESTS/pick_provider_spec.lua`.

[x] **Fix: `cursor_key` without `key` on the native engine.** A list of `lib.nvim.pick` whose items are their own identity opened on the first row: the key was compared with the row number. It is compared with the item now, as on the other engines. `TESTS/native_engine_spec.lua`.

[x] **A call of `lib.nvim.pick` can name its engine.** `list` and `select` with `engine` (a name; lib.nvim resolves an order) open on that very engine, not on the configured one; `serves` in the provider says whether it is there, and why not. No other engine stands in, also not for one that fails while it opens. With a lib.nvim without `pick.serves` the name counts for nothing, as before. `TESTS/pick_provider_spec.lua`, `TESTS/sheets/pickers-engine-*.sheet.lua`.

[x] **Fix: `git_status_filtered` does not block the editor on git.** Both git calls run in the background and the list opens when they have answered; the newer of two calls wins. The list takes the focus, so it stays closed, with a message, once the user is in another window or buffer or in Insert mode. `TESTS/git_status_async_spec.lua`.

[x] **Fix: a list of `lib.nvim.pick` with `format` and `text` is searched by `text`.** The rows were matched against the text they show, and `text` was dropped: search terms that are not on the screen found nothing. A row has two texts now (`Pickers.Item.ordinal` beside `text`) on telescope, snacks and native; the copy keys and the right-click menu name it by the shown one, and telescope marks no match in a row that does not show it. fzf matches only what it shows, so there `format` alone counts. `TESTS/sheets/pickers-two-texts-*.sheet.lua`.

[x] **Fix: `../../link/dir/b.md` for the file next to the open one.** With a search root that is reached through a link, the entry kept the name of the link while Neovim had resolved the folder of the buffer and the cwd: the path relative to the buffer climbed out and back in, and a link relative to the cwd was written in full. The folders of such an entry are resolved, too (`pickers.entry_actions.relative`). `TESTS/linked_folder_spec.lua`.

[x] **Fix (Windows): the folder picker with `fd` from npm ran a part of a folder name.** npm installs `fd` as `fd.cmd`, so its line goes through cmd.exe, and what follows a `&` in the path of the folder was a command. Snacks and telescope refuse such a folder now, as smart and filegrep refuse such a prompt (`search.shim_refusal`), also when the lookup names the shell script npm puts beside the `.cmd`. An `fd.exe` gets every folder as before. `TESTS/pick_dir_shim_spec.lua`.

[x] **Fix (Windows): the quickfix preview went to another computer by itself.** Moving through a list with an entry like `//server/share/x`, which can come from the output of a program, connected to that server. Such an entry is not read any more: the float names the computer, `<CR>` opens the file as before. The computers of the working directory and of the buffer one came from are not asked about. `TESTS/quickfix_foreign_host_spec.lua`.

[x] **`<Tab>` after `:{PascalName}Files`, `Grep` and `Smart` of a collection** typed a tab character. They take no argument, so it offers nothing, as after `:FindConfig` and the like. `TESTS/pickers_spec.lua`.

[x] **The native engine has layouts, a count and a history.** Three layouts (`default`: the preview beside the rows, `vertical`: above them, `select`: none, smaller), set with `native.layout` and changed in an open list with `<M-p>` (`native.keys.layout`, order in `native.layouts`); query, cursor and marks stay. The frame of the prompt shows matching rows of all rows (`native.counter`). With `history.enabled` the queries of a list are kept per title and recalled with `<C-Up>`/`<C-Down>` (`native.keys.history_back`/`history_forward`). One key written in two spellings (`<c-y>`, `<C-y>`) is bound once.

[x] **The native engine has the entry actions, the cheatsheet and the mouse.** One table (`pickers.native.actions`) is behind the keys of its lists: `split`/`vsplit`/`tab`, `open_background`, `create_file`, the path copies, Markdown links, system application, file manager, file tree, OCR and the cheatsheet, each under its `keys.*` of the configuration, with no engine configuration patched. `<C-/>` shows the keys of the very list that is open. A click puts the cursor on a row, a double click chooses it, the wheel moves through the list, and the right click opens the same menu as in the other engines (`pickers.preview_mouse` through a native adapter). `TESTS/native_actions_spec.lua`.

[x] **The native engine previews.** A list whose rows have a `file`, `previews` or a `preview` function gets a preview window: one buffer that is refilled (no file is loaded as a buffer), a file read off the main loop with limits (first megabyte, 2000 bytes a line, no binary as text), the first preview at once and the next after 40 ms, the modes of `pickers.preview_modes` on `<M-c>`, pictures and PDF pages through the images integration. The preview scrolls with `keys.preview_scroll_down`/`_up`; the list pages with `<C-f>`/`<C-b>` now. `TESTS/native_preview_spec.lua`.

[x] **A fourth engine: `engine = "native"`, this plugin's own list.** Prompt and list are its own windows (on `lib.nvim.ui.kit.picker`), matching is `lib.nvim.pick.core` (fzf's syntax and ranking, filtered in slices, only the rows of one screen drawn). It answers `pick_item` and the list of `lib.nvim.pick`, which it redraws in place (`set_items` keeps cursor and marks by `key`, `append`, producers, `format` highlights). Files, grep, smart, directories and the builtins go to `native.fallback`. Off unless named: "auto" never picks it. `TESTS/native_engine_spec.lua`.

[x] **Fix: grep on fzf-lua listed two notices among the hits** ("Added missing '--line-number' flag to 'rg'"). The two flags are passed now. `TESTS/sheets/pickers-literal-fzf-lua.sheet.lua`.

[x] **Fix: several folders on fzf-lua.** `files` over more than one root listed nothing: fd took the first folder for the pattern. `TESTS/sheets/pickers-literal-fzf-lua.sheet.lua`.

[x] **Fix: one folder in the list, another in the preview.** telescope, fzf-lua and snacks expand the paths they are given themselves, so with a folder called `$NAME` the list came from it and the preview or the opened file from the one the variable names. An absolute path that is on disk under exactly that name is now taken as it stands by all three (`pickers.engines.literal`), also in their own pickers once they are loaded. `TESTS/sheets/pickers-literal-*.sheet.lua`, `TESTS/literal_names_spec.lua`.

[x] **Fix: `:Pickers dir` from a folder called `$NAME`** went to the folder the variable names (`cwd`, a number, `git`). A typed path or an alias still resolves `~` and `$VAR`, once. `TESTS/literal_names_spec.lua`.

[x] **Fix: the files of another folder in a folder called `$NAME`.** The cwd, config, folder, repos and collection scopes, smart, filegrep and the provider of `lib.nvim.pick` searched the folder the variable names. `TESTS/literal_names_spec.lua`.

[x] **Fix: `history.dir` was resolved twice.** With a folder that is really called `$NAME` in the value of the variable it starts with, the history was written to another folder. `TESTS/literal_names_spec.lua`.

[x] **The drives source starts PowerShell without `-ExecutionPolicy Bypass`.** It runs one inline command, which needs no policy switch. `TESTS/drives_argv_spec.lua`.

[x] **Fix: the browser on Windows.** A buffer opened under another spelling (`e:/Repos/x`) did not follow a renamed folder, `E:/` listed the working directory of the drive, and a rename that changes the case only was refused as "exists". Also: "new file" below something that is no folder is reported, not raised, and a scratch buffer below a renamed folder keeps its text. `TESTS/audit_spec.lua`.

[x] **Fix: "new directory" in the browser with a name that is taken by a file** (or in a folder without write permission) raised E739 with a stack trace. It says that the folder could not be created and shows the list again. `TESTS/audit_spec.lua`.

[x] **Fix: the grep and smart pickers of a tab group did not say which tab they are.** `[2/3 cwd grep]` stood in the prompt of files and filegrep only. `TESTS/audit_spec.lua`.

[x] **Fix: `:PickersRepeat` came back with an old query** when the picker had been opened with one (a tab switch, a mapping). The docs promise an empty prompt; `:PickersResume` is the one that keeps it. `TESTS/audit_spec.lua`.

[x] **Fix: `:PickersRepeat` forgot the search flags** of `:Pickers cwd files all` (or `hidden+...`): the same picker came back without the hidden and ignored files. `TESTS/audit_spec.lua`.

[x] **Fix: "copy the parent directory" on a folder entry copied the folder itself.** `TESTS/audit_spec.lua`.

[x] **Fix: umlauts and other letters outside ASCII were matched case-sensitively** by smart, filegrep and the quickfix filter: `übersicht` did not find `Übersicht.md`. ASCII letters always ignored the case. `TESTS/audit_spec.lua`.

[x] **Fix: a file or folder with `$NAME` in its name.** Where that variable is set, the pick was reported, opened from the mouse menu, browsed and counted under a path with the value in it, one that does not exist. `TESTS/audit_spec.lua`.

[x] **Fix: a double click (or the menu) in the preview of a CRLF file jumped to the line of the hit**, not to the one clicked: the preview has no `\r`, the file read for the comparison has. `TESTS/audit_spec.lua`.

[x] **Fix: "Open all entries in a new buffer" with an entry of several lines** closed the picker, left an empty buffer and raised ("item contains newlines"). Such an entry is one line there. `TESTS/audit_spec.lua`.

[x] **Fix: a generated preview with a line break in one of its lines raised** on telescope and snacks ("String cannot contain newlines"), at every move of the cursor; the message of a preview that failed did the same. Such a line is split. `TESTS/audit_spec.lua`.

[x] **Fix: list rows on fzf-lua that came back as another item.** A text with a line break became two rows and the callback got a piece of it as a string; a text with a tab was cut there and its preview read "could not read ..."; two rows with the same text and file folded into one, so the last was opened whichever was picked. `TESTS/audit_spec.lua`.

[x] **Fix: the folder scope on fzf-lua failed with file icons on.** The icon in front of the row became part of the path ("Not a valid directory"). `TESTS/audit_spec.lua`.

[x] **Fix: the folder scope on telescope never opened anything.** `fd` prints absolute paths for an absolute search path, and the engine joined them onto the cwd again: every pick ended in "Not a valid directory". snacks had the same defect and its fix long ago. `TESTS/audit_spec.lua`.

[x] **Fix: `zF` could replace a new quickfix list with the old one.** "Is this still the list I filtered?" compared the changedtick only, and every list of the stack counts its own from the same start: after a new `:grep` the full old list was written over its result. The id of the list is compared, too. `TESTS/audit_spec.lua`.

[x] **Fix: the first `zf` filter in the quickfix window did nothing.** With no list remembered yet, applying the stack cleared it first, and the clause just typed went with it; only a second filter worked. The same after the list was replaced (a new `:grep`). `TESTS/audit_spec.lua`.

[x] **Fix: the entry actions on fzf-lua worked on the wrong path.** Copy, create file, open in background, reveal, OCR and link insert cut the first word off every row that has a space in it (`my file.txt` became `file.txt`, a grep row a word of its text), kept the icon otherwise, and took the path relative to the cwd instead of the root of the picker, so "create file" could make the file in another folder. fzf-lua's own `entry_to_file` reads the row now. `TESTS/audit_spec.lua`.

[x] **Fix: `:w` was refused after a rename in the browser** (E13, "File exists"). A buffer without unsaved changes is read again under its new name; one with changes keeps them (and still needs `:w!`). `TESTS/audit_spec.lua`.

[x] **Fix: buffers below a folder renamed in the browser kept the old path.** Only a buffer of the renamed path itself followed; one below it pointed into a folder that is gone, and `:w` failed. `TESTS/audit_spec.lua`.

[x] **Fix: renaming in the browser could replace a dangling link.** The check for an existing target followed the link, saw nothing, and the rename overwrote it. `TESTS/audit_spec.lua`.

[x] **Fix: "new file" in the browser renamed the file behind it.** With fileops.nvim installed the row called its `edit_new`, which gives the CURRENT buffer the new name: the open file went on as the new one, unsaved edits included, and the next `:w` wrote them there. The new file is opened with `:edit` now, and fileops only reports the change to the explorers. `TESTS/audit_spec.lua`.

[x] **Fix: a killed `fd` or `df` counted as finished.** `vim.system` reports a process a signal ended as `code = 0` with the output up to that point: the snacks folder picker opened with a part of the folders, and `:Pickers drives` kept a part of the mounts for a minute. The first is an error now, the second falls back to the fixed list (`/`, `/media` ...). `TESTS/pickers_spec.lua`.

[x] **One guaranteed version per foreign engine.** telescope, fzf-lua and snacks each have one commit pickers.nvim is tested with, named in `pickers.engines.versions` only: `.testing.lua` reads the CI checkouts from it, `plugin_spec({ own_engine = true })` pins the engine to it (`pin_engine = false` turns that off), and `:checkhealth pickers` warns about another installed version. See docs/FEATURES/ENGINES.md. `TESTS/engine_versions_spec.lua`.

[x] **pickers.nvim answers `lib.nvim.pick`.** `setup()` registers `pickers.pick_provider`: `select`, `files`/`grep`/`smart`, `list` and `builtin` of consumers (diff.nvim, gitsuite.nvim) go to the configured engine, with an end that is reported once, choice or dismissal. The engine adapters learned `on_cancel`, `on_open` and `cursor` for `pick_item` and `on_pick` for files and grep; equal rows no longer fold into one on fzf-lua. See docs/FEATURES/PICK_PROVIDER.md.

[x] **A file picker can rewrite the typed text before matching.** A source passed to `pickers.command.dispatch("files", ...)` may carry `transform_query(pattern)`: what it returns is matched, the prompt keeps what was typed. snacks and telescope; fzf-lua matches inside fzf and ignores it. casedesk.nvim uses it to find a case folder by the full ticket number.

[x] **Fix: every fzf-lua picker with pickers' actions closed at once.** The fzf-lua actions bound `shift-enter` next to `ctrl-o` for `open_background`; fzf (0.73.1, the current release) knows no such key and exits with `unsupported key: shift-enter` before it draws anything. `shift-enter` is gone, `ctrl-o` stays, and the fzf-lua legend says "f1 cheatsheet, ctrl-o add to buffers". `TESTS/pickers_spec.lua` hands every key of the actions table to the installed fzf. Found by lsp.nvim's sheet `lsp.typedefpick-fzf`.

[x] **Fix: the mouse was set up only by the snacks engine.** `pickers.preview_mouse.install()` ran at the top of `engines/snacks.lua`, and `engines.load()` loads only the chosen engine's module: with `engine = "telescope"` or `"fzf"` the mouse stayed off. `engines.load()` installs it now, once per session, for every engine; the telescope sheet no longer calls `install()` by hand. `TESTS/preview_mouse_engines_spec.lua`.

[x] **Mouse sheets on the real telescope and fzf-lua.** `TESTS/sheets/pickers-mouse-telescope.sheet.lua` and `pickers-mouse-fzf-lua.sheet.lua` click the real engines. The telescope one found three gaps the spec's stand-ins hid: the prompt gets its filetype only after `WinEnter` (now also bound on `FileType TelescopePrompt`; before, a right click opened the editor's PopUp menu), telescope closes the picker on the prompt's `BufLeave`, which the menu triggered (`before_menu` takes that autocmd off), and the focus did not come back to the prompt (`after_menu` on the menu's `on_close`, which also puts telescope's autocmd back and restores insert mode).

[x] **Fix: every telescope file preview was empty.** `pickers.integrations.pdf_text` installs a telescope `filetype_hook`, whose answer telescope reads as "go on previewing?". It answered `false` for every file that is not a PDF, so with pickers' bindings installed no telescope file preview showed anything. Now `true` for non-PDFs, `false` for a PDF pdfport drew (pdfport answers the other way round), and the host's own hook can stop a preview. Found by the telescope mouse sheet.

[x] **Preview mouse on telescope and fzf-lua.** `pickers.preview_mouse` speaks to a picker in the shape of a snacks picker; `pickers.preview_mouse_engines` builds a handle of that shape for telescope (from `telescope.state`, the picker's windows, `get_selection`/`set_selection`, `manager:iter`, `actions.close`) and for fzf-lua (its window object, the builtin previewer's `last_entry` through `entry_to_file`). telescope: the right click in list and preview, bound in the prompt; no own double click, telescope's click in the preview already opens. fzf-lua: double and right click in the preview; no list entries, fzf's list is a terminal. Binding asks a cheap `classify(win)`, so a telescope prompt is bound before telescope has filed the picker. `TESTS/preview_mouse_engines_spec.lua`.

[x] **Context menu: mdview, gitsuite blame, Markdown link.** The right-click menu of the snacks preview and result list gains "Preview in mdview" (a Markdown row, with mdview.nvim: the file is loaded unlisted and `mdview.open()` runs in it, the picker closes first), "Blame this line (gitsuite)" (a row with a line, with gitsuite.nvim: `gitsuite.features.blame.for_location`, shown as a notification) and "Copy Markdown link" (`[name](target)` as `entry_actions.link_insert` builds it). Soft coupling as for filetree: hidden without the plugin, errors reported, not raised. A git log of the file was left out: gitsuite has no per-path log, only the history of the current buffer. `TESTS/preview_mouse_spec.lua`.

[x] **Context menu: "Reveal in filetree".** The right-click menu of the snacks preview and result list shows the file of the row in filetree.nvim (`require("filetree").adapter().open_reveal(path)`), closing the picker first. Soft coupling: the entry is hidden without filetree.nvim (or before its setup) and for rows without an existing path; a filetree error is reported, not raised. `TESTS/preview_mouse_spec.lua`.

[x] **Mouse in the preview and the result list (snacks).** A double click in the preview asks whether to jump and then opens the file in a new buffer on the clicked line; a right click in the preview or the list opens a context menu (open in split/vsplit/tab, copy selection/line/file/path, go to a selected path via gopath.nvim, copy/quickfix/buffer for the whole list). Module `pickers.preview_mouse`, option `preview_mouse`. `TESTS/preview_mouse_spec.lua`.

[x] **smart and filegrep no longer make the editor wait for rg and fd.** Every keystroke ran `rg` (and `fd` for a regex query) with `vim.system():wait()`: `testing perf` measured 482 ms of blocked editor on the smart sheet (rg up to 220 ms per keystroke, fd 102 ms, filegrep's rg 82 ms; StevesPC). The cores now run as a job (`pickers.smart.job`: `vim.system` with an exit callback, a coroutine that is suspended instead of the editor) and each engine starts it through one runner per picker (`pickers.smart.live`): `smart.debounce` ms (30) after the last key, the next key cancels the running search and kills its processes, and only the newest query's rows are shown. snacks uses an async finder, telescope a finder object, fzf-lua the reload path with a writer (its transform path takes only a finished list, so `rg_glob` is off). A cancelled filegrep run is not memoised. Measured again: 0 ms blocked. `TESTS/pickers_spec.lua` (stand-ins whose `wait()` raises, newest-wins, kill on cancel, debounce, error paths) and two new sheets for telescope and fzf-lua.

[x] **`ocr_image`: read the text of an image entry.** `<M-u>` (chord `<leader>io`, fzf-lua `alt-u`) hands the current image entry to images.nvim's OCR (`images.ocr`, tesseract; the text opens in a scratch split) and closes the picker, as `reveal_in_tree` does. Offered only with images.nvim and tesseract there (the cheatsheet leaves the row out otherwise); a non-image keeps the picker open. `pickers.entry_actions.ocr_image`, covered in `TESTS/pickers_spec.lua` with stand-ins for images.nvim.

[x] **The first fzf-lua picker no longer waits for `fzf --version`.** fzf-lua asks for the version synchronously on every picker (`utils.fzf_version`, 243-505 ms through a shim) and has no option to hand it in. `pickers.engines.fzf_version` looks it up once, asynchronously, when fzf-lua has loaded, and wraps `utils.fzf_version` to answer from that result (0.07 ms); until the lookup is done fzf-lua's own call runs. `TESTS/fzf_version_spec.lua` covers it.

[x] **smart and filegrep list each root once instead of running fd per keystroke.** Every keystroke of
  the smart picker started `fd` and waited for it (90-145 ms, also for zero hits, through the scoop shim).
  Now the picker lists every root once when it opens (`lib.nvim.fs.fast`: the file helper, `fd`, `rg`,
  Lua) and filters that list in Lua the way `fd` applies its pattern; a regex query still runs `fd`.
  Later keystrokes cost 0-3 ms, the first 33-53 ms with the helper. The spec compares the listing with
  `fd` per keystroke for several queries and `find` options. `vim.g.pickers_smart_listing = false` is
  the way back.

[x] **`:Pickers builtin` without a name opens the choice of the builtins.** It used to stop at "missing required
  argument", while a name that is not registered already opened a choice of every builtin. The name is optional
  now: without one the same choice comes up, every builtin in alphabetical order under "Run which builtin?";
  picking one runs it, cancelling does nothing. `pickers.builtins.run_interactive(nil)` is that path; the spec
  and the `pickers.bindings-snacks` sheet check it.

[x] **The keys and commands of the bindings checklist are test sheets.** The pickers.nvim items of the nvim
  config's `BINDINGS-RUNTIME-CHECKLIST.md` (its pickers section, `<leader>fa`, `:Pickers` with its scopes, the
  compat commands and the commands of the nine collections) were to be tried by hand. Three sheets type them
  now: `pickers.bindings-keys` and `pickers.bindings-commands` read what reached the picker (a recorder standing
  in for the engine and for ui.kit, the sub-pickers answered as a person would, the configuration that of the
  nvim config on fixture folders), `pickers.bindings-snacks` runs what hands over to the engine's own pickers
  (`:Pickers builtin`, `:PickersResume`, `<leader>.`) on the real snacks. What stays for a person: the real
  collection folders on the machine, the real drives and fd. `:Pickers builtin` without a name only says that
  it needs one.

[x] **The `drives.roots` checks of `pickers_spec.lua` pass on WSL.** Four checks were red there for as long as
  the suite ran on a WSL host (`shells out to the platform's own tool`, `picks powershell on Windows, df
  elsewhere`, `a duplicate line collapses to one entry`, `drives.clear: forces the next call to shell out
  again`). The cause was the spec, not `pickers.sources.drives`: on WSL the module reads the `/mnt/<letter>`
  folders and starts no process, by design, and the spec knew two platforms only (Windows: PowerShell, anything
  else: `df`). The block about the two that shell out now pins "not WSL" off Windows, and WSL has a block of
  its own that runs on every host (the platform and two folders are pinned): no process, the folders that
  exist, in order. While the suite was known-red on WSL, a new red check in the same file hid behind it in
  `ci commit --wsl`. Tests 1298 -> 1302.

[x] **`pickers.items`: a list of your own rows, with keys, marks and a generated preview, on every engine.**
  `pick_item` picks one entry and is done. `require("pickers.items").open({ items, title, preview, marks,
  actions, on_select })` is the list that is worked in: `actions` are keys of the call (`<M-s>`, chords only)
  that get the marked rows, else the one under the cursor; `preview` is a function per row (a file or lines);
  `items` and `title` may be functions. A key closes the list and `ctx.reopen()` opens it again with fresh rows
  and the query kept: the documented restart, the one way that is the same on telescope, fzf-lua and snacks.
  `columns()` aligns cells into row texts. The adapters take it as optional fields of `pick_item` (`query`,
  `multi`, `keys`, `preview`); a call without them is unchanged. See [FEATURES/ITEMS.md](FEATURES/ITEMS.md).
  Nothing in the plugin uses it yet: it is for the task dashboard of tasks.nvim and lists like it.

[x] **fzf-lua: a preview mode key on the letter `s` was spelled as a modifier.**
  `preview_toggle_key = "<M-s>"` reached fzf as `alt-shift`, which fzf refuses ("unsupported key"), so the
  list did not open. The translation now reads the modifiers and the key apart (`alt-s`, `ctrl-alt-x`,
  `shift-f5`). The default `<M-c>` was not affected.

[x] **The directory browser reads its order and its folder rule from `lib.nvim.fs.listing`.**
  `pickers.browse` carried a copy of the rule below (its own comparator, its own `fs_stat` for links).
  It now calls `listing.sorter()` and `listing.is_dir`, the same two functions filetree.nvim's own tree
  calls, so the rule is written once. Nothing changes in what is listed. `TESTS/browse_tree_order_spec.lua`
  lists real folders through the browser and through the tree and wants zero positions to differ; without
  a filetree.nvim next to the checkout it reports "n/a". Needs a lib.nvim that has `lib.nvim.fs.listing`.

[x] **The directory browser sorts like the file tree; a link to a directory is a directory.**
  `pickers.browse` sorted on the row text, whose trailing `/` put `foo-x/` and `foo.bar/` before `foo/`
  (`-` and `.` sort before `/`), and listed a link to a directory (a Windows junction) as a file, which
  picking then tried to edit. It now sorts by the name itself, case-insensitively, names that differ in case
  only by their bytes (the rule of filetree.nvim's own tree, compared on real folders: same order, same time),
  and asks what a link points to.

[x] **`reveal_in_tree`: show a picker entry in the file tree.**
  New entry action on all three engines (`<M-s>`, chord `<leader>ft`, fzf-lua `alt-s`): the picker closes and
  the file tree opens with its cursor on the entry. The tree is asked through `lib.nvim.explorer`
  (`can_reveal()` / `reveal(path)`), so pickers.nvim names no tree plugin; filetree.nvim signs in there.
  Offered only while such a tree is loaded: otherwise the cheatsheet leaves the row out and the key says so
  and keeps the picker open (fzf-lua resumes). An entry that is not on disk is refused the same way.
  New: `pickers.entry_actions.tree_reveal` (`available()`, `target(path)`, `run(abs)`).

[x] **`:Pickers builtin <unknown>` offers the builtins instead of the `<Tab>` hint.**
  A name that is not registered now opens a choice of every builtin (names containing the typed text first,
  then by edit distance) through lib.nvim's `ui.kit.select` (`vim.ui.select` as fallback); the pick runs, a
  cancel does nothing. `pickers.builtins.run()` called from Lua still only reports the error. New:
  `builtins.ranked_names()` and `builtins.run_interactive()` (the `:Pickers builtin` route).

[x] **`pick_item()` previews: the mode is tracked in Lua only; every engine scrolls `lines` specs too.**
  Review fixes for the entry below. fzf's `--preview-window` offset (`+{N}` and the
  `change-preview-window(a|b)` cycle on the toggle key) was a second copy of the current mode. fzf-lua resets
  it on its own: its flex-layout resize handler, `toggle-preview`/fullscreen and window resizes all emit
  `change-preview-window`, which put fzf back on the first mode's line while the preview showed another mode,
  and the toggle in turn undid fzf-lua's layout flip. `:FzfLua resume` restarted fzf at the first mode's
  offset while the Lua state kept the last mode, and fzf < 0.46's native alternative layout (`<N(...)`)
  ignored the cycle. Now fzf's offset is left alone (`preview_offset` only pins the mode line, `~1`) and the
  Lua preview cuts the text so the spec's `line` sits in the middle of `$FZF_PREVIEW_LINES` (the mode line
  then reads `(from line N)`); a (re)started fzf window starts in the first mode. The item index is the
  only hidden field again and is read from the end of the line, so an item text with a TAB in it previews
  (the per-mode fields were matched from the start and lost the index). telescope and snacks now put a
  `lines` spec's `line` in view as well (`pickers.preview_modes.show_line`), which BINDINGS.md already
  claimed.

[x] **`pick_item()` previews: fzf-lua scrolls to the line, and the switch moved to `<M-c>`.** fzf-lua's
  preview of a mode with a `line` now puts that line in view (centred) instead of showing the top: every fzf
  line carries one hidden field per mode with that mode's line (0 = top), fzf-lua's `preview_offset` scrolls
  to the first mode's field (`+{3}+1-/2`, the mode line on top kept as a fixed header `~1`), and the toggle
  key runs `change-preview-window(...)` with the other modes' fields, which fzf cycles in step with the mode.
  Checked against a real fzf 0.73. A `lines` spec may carry a `line` too (fzf-lua honours it). The default
  toggle key is now `<M-c>` instead of `<M-t>`, which was `copy_project_root`'s key and got shadowed in
  these lists; `preview_toggle_key` still moves it per call.

[x] **`pick_item()` switchable previews.** A `Pickers.Item` may carry
  `previews = { normal = { file, line }, table = { lines, ft } }` (any mode names); all three engines then
  preview the current mode and `<M-t>` (`opts.preview_toggle_key`) cycles them. Built for markdown.nvim's
  `:Markdown table list`: the table in its file context vs only the table, formatted. telescope uses a custom
  buffer previewer (cached per entry and mode), snacks a preview function plus a picker action, fzf-lua a
  preview function and a silent `refresh-preview` bind (the hidden second field is the item index there, not a
  file). Items without `previews` behave as before. New `pickers.preview_modes` holds the shared state.
  Review fixes: snacks puts the item's `line` in view itself (`preview:loc()` reads the real picker item, not
  the proxy) and shows the preview in the `select` layout (hidden there by default); telescope keys its
  buffer cache by the entry's position (two entries with the same text no longer share a preview) and
  updates the preview title on toggle; fzf-lua names the modes in the first preview line and spells `<CR>` /
  `<S-Tab>` as `enter` / `shift-tab`. Known limits: the default toggle key `<M-t>` is also the
  `copy_project_root` entry action, so in a `pick_item` with `previews` it switches the preview instead (set
  `preview_toggle_key` to change it); fzf-lua previews are text, so `line` is not scrolled to there.

[x] **`:Pickers` option float: every positional argument now says what it is for.** lib.nvim's help float
  (the cheatsheet key after `:Pickers cwd `) shows one line per next argument. The `action` slot
  (`files`/`grep`/`smart`/`filegrep`, with a line per value), the `all` search-escalation slot (`all`,
  `hidden`, `no_ignore`, `follow` and their `+` combinations), `dir`'s nav slot (`PICKERS_DIR_NAV`: levels
  up, alias or `path=`) and `builtin`'s name (`PICKERS_BUILTIN_NAME`) had no text; the `tabs` group text
  now names where the groups come from. `help.undocumented("Pickers", { args = true })` is empty and a
  spec block pins it, plus the one-short-line, no-full-stop style of every text. Tests 1178 -> 1181.

[x] **filegrep fifth/sixth review round: the abort rule keys on rg's `(os error N)`, smart warns less and shows more.**
  The fourth round's chunk abort was too coarse in two directions and is now rg's own signal: exit 2
  without hits is a chunk-specific file error when stderr carries `(os error N)` (also in localised
  messages) and does NOT stop the other chunks, otherwise it is a pattern/flag error (regex, PCRE2, bad
  flag, invalid UTF-8) and does. The first version looked for the word "regex" in stderr, which a vanished
  file named `regex_x.txt` also contains (the other chunks were silently dropped). A killed token stops
  the later `grep=` tokens too and says `-- later patterns not applied` (the remaining rows were not
  checked against them); `-- results incomplete` is added when chunks were left unsearched without the
  message saying so (a failed spawn, a killed run that reported no result). Shared throttled
  `search.report` (10 s) now also serves `smart.query`, so a broken or refused smart run is no longer
  silent -- but rg exit 2 WITH hits (one unreadable file) is a partial success there too, as in filegrep,
  and a missing tool is still not reported by smart. The advice names `fd.exe` for `fdfind`. Tests
  1157 -> 1172 (a missing file named `regex...`, PCRE2/UTF-8/flag errors, a killed token with partial
  hits, the throttle reset, the notified shim refusal, smart exit 2 with hits, fdfind advice; the block
  mutes and drains its notifications).

[x] **filegrep fourth review round: abort rules, memo order, one sweep chain, shim guard for smart.** A focused
  review of the third round found: `narrow()` spawned every chunk even after one was killed or hit a
  regex error, multiplying the timeout by up to 8 per step and by the number of `grep=` tokens -- it
  stops after a killed chunk, a pattern error (exit 2 without hits and rg's `regex`/`error:` stderr; a
  chunk whose survivor file vanished since the first scan does NOT stop the others) or a spawn failure,
  and a failed spawn says `-- results incomplete` (it is retried, a kill is memoised and says "may be
  truncated"); `grep_files()` ran the first full-tree scan before it looked up the live narrowed memo, so
  an expired first scan was repeated and thrown away -- the narrowed key is consulted first; two sweep
  timer chains could stay alive after `clear_cache()` -- a generation counter ends the stale one; a
  `:wait()` that came back empty after the kill was counted as a spawn failure and retried per keystroke
  -- it counts as killed (memoised); the cmd.exe guard for a `.cmd`/`.bat` shim now also covers the smart
  action's fd/rg calls (`search.shim_refusal`) and the problems of a broken or refused smart run are shown
  (`search.report`, 10 s throttle, shared with filegrep -- the adapters only read items); a blank first
  stderr line no longer hides rg's reason; the advice says `fd.exe` for the `fdfind` alias.
  Tests 1134 -> 1163 (scaled to the platform budget so Linux/macOS exercise the chunk path, union and
  abort rules, narrowing failures, memo order, 20 roots, sweep generations, the 30 s tool re-check,
  smart shim refusal; the new blocks are guarded and restore their stubs on error). `drives.roots`
  no longer aborts the whole spec under WSL (an ordinary FAIL now). Not changed: `vim.system():wait(T)`
  returns only after the process ends or is killed, so `smart.timeout` bounds a stall only as far as
  the OS delivers the kill.

[x] **filegrep third review round: CI actually requires the tools, chunking back, timeouts memoised.** A third
  review of the previous commit found: `PICKERS_REQUIRE_TOOLS` never reached the spec in CI because
  `.testing.lua`'s `env_allow` stripped it (now allowed; fd/rg are installed on Linux/macOS without
  `continue-on-error`, Windows stays best effort); narrowing was all-or-nothing against the Windows
  command-line budget on every OS, so a second `grep=` fell back to a 50x slower whole-tree scan once
  ~330 files survived -- it chunks again (budget 24000 chars on Windows, 100000 elsewhere, at most 8
  spawns, then one tree scan); a run killed at the timeout was never memoised, so each keystroke of the
  path part blocked for the whole timeout again -- now only a process that could not be SPAWNED is
  retried, a timeout keeps its partial hits and problem for the TTL; a `.cmd`/`.bat` rg shim also
  receives the PATTERN on the cmd.exe command line, so a pattern containing `& | < > ^ % !` or a quote
  is refused with a message instead of passed on; the "tool installed meanwhile" re-check stamp was one
  scalar for every tool (fd's re-check spent rg's budget) and missing from the smart action -- one
  per-tool `search.find_tool` (30 s) serves both; rg's regex errors showed only the heading
  (`regex parse error:`), now the `error:` line with the cause is appended, cut on a character
  boundary with C1 control characters stripped; the LRU holds 128 entries (32 thrashed with ~17 roots).
  Corrects the previous entry: the filegrep suites pass on Linux (WSL), but the whole spec does not --
  `drives.roots` (WSL) and `link_name` backslash (Linux) fail there independently of filegrep (open task
  "CI red on Linux/macOS"). Tests 1106 -> 1134: first-run memo key, timeout memo, spawn failures,
  stderr reasons, shim variants and pattern refusal, chunk budget, LRU, sweep, per-tool throttle.
  Left as is on purpose: `score.basename` treats a backslash as a separator on POSIX as the old pattern
  did; a 1-character path word at 100k files costs ~100 ms per keystroke (needs a prefix-reuse index).

[x] **filegrep verification round: POSIX names, memo semantics, multi-root, shims.** A second four-lens
  review of the fix commit found: `unify_path` rewrote backslashes on POSIX too, where they are legal
  file-name characters (now Windows only); `root .. "/" .. rel` doubled the slash under a drive root
  (`C://x`) -- new `search.join_root`; a file named `-` was read by rg as stdin when narrowing a later
  `grep=` -- survivors are passed as `./<path>`; `\\` before a space or quote swallowed the separator
  in the prompt parser; the memo dropped every rg exit-2 run, so a dangling symlink respawned the
  full-tree scan on each keystroke -- only runs that themselves broke (spawn error, killed at the
  timeout) are retried now, a regex error is memoised and reported with rg's first stderr line (control
  characters stripped), and exit 2 with hits is a silent partial success; the first pattern's rows are
  memoised under their own key, so editing a later `grep=` token no longer repeats the full scan; the
  memo is an LRU of 32 (it was one slot per root, 8 in all) and is swept shortly after the TTL instead of
  holding a 100k-file result until the next lookup; a "not installed" lookup was memoised by lib.nvim for
  the whole session -- it is re-checked at most every 10 s; with several roots an empty prompt is merged
  by path and no root is starved by the limit; a `.cmd`/`.bat` rg shim (cmd.exe would interpret file
  names on the command line) always scans the tree instead of narrowing; narrowing is one spawn, never
  one per chunk. `score.basename` is linear now (the old pattern was quadratic on long paths) and
  `smart/search.lua` uses the memoised executable lookup too. Tests: 1077 -> 1106 (POSIX backslash name,
  `-`/`$HOME`/`~both` through the narrowing step, failure/throttle/shim/limit-tie/tool-retry cases,
  `command.handle` wiring). Not changed on purpose: a POSIX file name
  containing `:<digits>:<digits>:` or a newline is still mis-split by the vimgrep parse (pre-existing in
  `smart`, needs `--null`), and explicit-file narrowing vs. the whole-tree scan disagree for files with a
  NUL byte (rg searches an explicitly named file past a NUL).

[x] **filegrep review round: file names, flag parity, seeding, speed.** A four-lens review of the
  filegrep commits found and fixed: (1) `vim.fs.normalize` on fd/rg output expanded a leading `~`
  and `$VAR`, so `~$report.docx` was listed as a different, non-existent path (also in
  `smart/search.lua`) -- now a pure slash transform (`search.unify_path`); (2) the `grep=` half ran
  rg with a hardcoded `--hidden --no-ignore-vcs`, so typing `grep=` revealed gitignored/hidden files
  the plain listing hides and dropped followed symlinks -- `find.hidden/no_ignore/follow` are now
  appended after those flags; (3) `:FileGrep [query]`, `:{Name}FileGrep` and tab carry-over seeded
  the prompt on snacks only -- telescope (`default_text`) and fzf-lua (`query`) now take it, and
  `dir`-scope targets forward the query too; (4) `:FileGrep` rebuilt the query from f-args, which
  collapsed spaces and ate backslashes -- it uses the raw `opts.args`; (5) the "failed run" cache
  rule also dropped rg exit-2 runs that still had hits (an unreadable file) -- only runs with no
  result are retried; (6) fd/rg problems were dropped by the adapters -- the first one is now
  shown once per 10 s; (7) `find_all` (`:Pickers cwd filegrep all`) and the scope label in the
  prompt were ignored. Hardening: at most 4 distinct `grep=` tokens, a `grep=` shorter than 2
  *characters* (not bytes) is ignored, `\"` / `\<space>` escapes. Speed (measured): the PATH lookup
  went through lib.nvim's memoised `cross.executable` (a hit cost ~19 ms per keystroke on Windows),
  the memo moved to `lib.nvim.cache.memory` (hrtime TTL, sweep) holding compact path arrays, path
  words are lowercased once per entry (`score.match_lc`/`score_file_lc`), only the best `limit` rows
  are sorted, and later patterns search only the surviving files in argv chunks. Warm keystroke on a
  134-file tree: 20-28 ms -> 0.2-0.5 ms. Tests: 1032 -> 1077, now including real fd/rg runs on a temp
  tree, argv assertions, per-engine seed/core routing, `actions.filegrep`/`actions.dir`.

[x] **New action `filegrep`: a files picker with a `grep=` content filter in the prompt.**
  `akronyms grep=NWBC` lists files whose path matches `akronyms` AND whose content matches `NWBC`;
  several `grep=` tokens AND together, `grep="a b"` quotes a value, and a prompt without a usable
  `grep=` (shorter than 2 chars is ignored) is a plain files picker -- so it can be the everyday
  main picker. Core in `lua/pickers/filegrep/` (pure `parse`/`score_path`, `query`); the first
  pattern runs as `rg --vimgrep --max-count 1` (one row per file, positioned on the first hit),
  further ones as `rg --files-with-matches` and are intersected, the path part is scored in Lua
  (no file list on the command line -- Windows caps its length). Process output is memoised for 5 s
  so editing the path part does not respawn rg. No new engine adapters: the three `smart` live
  pickers take `opts.core = "filegrep"` and pick the core via `pickers.smart.core()`. Wired
  everywhere an action is named: `:Pickers <scope> filegrep` (+ completion, action picker),
  `mappings.<scope>_filegrep`, opt-in `keymaps.cwd_filegrep`. `smart/search.lua` exports
  `classify_run` and gained `rg_files_args`. See [commands.md](commands.md#the-filegrep-action).

[x] **Tab keys never break a plain picker; `builtin` tab targets work.** `tab_next`/`tab_prev`
  closed the picker and reopened the next target even outside a tab group, so binding them to
  `<Tab>`/`<S-Tab>` would have killed multi-select everywhere. Now only a picker the tab group
  opened (prompt buffer marked `b:pickers_tab_picker`, set by a `FileType` autocmd armed right
  before the launch) switches; a group left active by `<Esc>` cannot hijack a later picker.
  Elsewhere `<Tab>`/`<S-Tab>` fall back to the engine's own select-and-step (telescope
  `toggle_selection` + `move_selection_*`, snacks `select_and_next`/`select_and_prev` via the
  `tab_next_select_*`/`tab_prev_select_*` actions), any other lhs only reports it.
  Found by a live run in a real TUI: a `builtin <name>` target (the default group has one, the
  `git` group is all of them) went through `command.handle`, which does not know `builtin` -- the
  unit tests stubbed `handle` and never saw it. It now calls `pickers.builtins.run`.

[x] **snacks: the query now travels with a tab switch.** `pickers.tabs` hands the typed text to the next
  target as `opts.query`, but the snacks engine never read it -- only telescope's `default_text` did,
  so on snacks (the engine in use) every switch opened an empty prompt. `pick_files` now sets
  `pattern`, `live_grep` and `smart` set `search` (snacks keeps the input text in `pattern` for
  non-live and in `search` for live pickers); the switch action reads the prompt with `input:get()`
  instead of `filter.pattern`, which is empty in a live picker. Found by a live run, not by the
  stubbed unit tests. fzf-lua has no tab switch at all.

[x] **Tab-group fixes found by an `ultracode` review of the three entries above, all through-the-code
  rather than live-observed this time.** Four issues, each pinned by a new regression test:
  - The `FileType` autocmd that tags a tab-opened picker's prompt buffer was `once = true` -- tagging
    only the FIRST matching buffer. Wrong for any target that opens an interactive selector first
    (`dir`, `repos`, a collection with `prefix`): the selector's own prompt buffer consumed the tag
    and the real target picker never got it, so `tab_next`/`tab_prev` silently broke for those
    targets. The autocmd now tags every matching buffer while armed (each tag also refreshes the
    disarm window, so the ~3s safety net survives the gap between the selector and the real picker).
  - `pickers.actions.smart.run()` never forwarded `source.query` to the engine, unlike `actions.files`
    and `actions.grep` -- so the snacks query-carry-over fix above never actually reached a `smart`
    tab target; it always opened with an empty prompt.
  - The `tab_next_select`/`tab_prev_select` native-fallback variants (both adapters) chose their
    step direction from WHICH ACTION owned the lhs (`tab_next`→forward, `tab_prev`→backward),
    not from the PHYSICAL key pressed. Invisible with the documented default pairing
    (`tab_next="<Tab>"`/`tab_prev="<S-Tab>"`), but a user who swaps the two lhs got the native
    multi-select step running backwards on `<Tab>` and forwards on `<S-Tab>`. Split into
    `tab_next_select_next`/`tab_next_select_prev`/`tab_prev_select_next`/`tab_prev_select_prev`
    (snacks) and keyed telescope's fallback off the lhs string directly, so the fallback always
    matches what that physical key does everywhere else, independent of which action it is bound to.
  - `tabs.groups.git`'s own shipped default (`M.DEFAULTS` here and in `pickers.config.DEFAULTS`)
    used `"builtin git_commits"` -- not a registered `pickers.builtins` name (the registry key is
    `git_log`; `git_commits` is only that entry's telescope/fzf function name). Predates this
    feature's own first commit; any install that never overrides `tabs.groups.git` got an
    "Unknown builtin" error on the group's second target instead of a git-log picker. Fixed to
    `"builtin git_log"`, matching `git_branches`/`git_stash` in the same list.

[x] **Entry actions say what they did.** Copy/open/reveal/insert actions report
  `copied [fmt] …` / `opened x` / `inserted N markdown link(s)` through `lib.nvim.notify` and into `:messages`.
  Root cause of "no feedback at all" under snacks: the toast was drawn at zindex 50, below the
  picker layout (52) and its windows (54) -- fixed in `ui.kit.toast` (theme `zindex.toast`, 70),
  verified against a real snacks picker.

[x] **`markdown_link_insert` (`<M-n>` / `MI`, fzf `alt-n`).** Inserts the selected entries as
  Markdown links into the window behind the picker (closes it), cursor into the first link,
  insert mode; `link_insert.path` = buffer | cwd | absolute | env, `link_insert.cursor`.
  `<M-i>`/`alt-i` were rejected by the engine-default shadow test (snacks/fzf-lua `toggle_ignored`).

[x] **Review fixes for the in-picker path/system keys.** Two of the new default keys took an
  engine's own default away: `<M-r>` is snacks' `toggle_regex` and `alt-g` is fzf-lua's
  `first`. Env-rooted is now `<M-v>` / `alt-v`, project root `<M-t>` / `alt-t`; a test
  compares every default direct key (and the fixed fzf keys) with a list read off the
  installed engines' defaults. `open_system`/`reveal_in_manager` refuse a path that does not
  exist -- some entries carry a display label, and explorer.exe answers an unresolvable path
  with some folder window instead of an error. `buffer_relative` no longer takes a terminal,
  `nofile` or `oil://` buffer's name as its base directory. `<S-a>` counts as a chord (it types
  a letter). fzf-lua copy actions accept the `{ path = ... }` metadata shape as well as a list
  of lines. The legend separator is ASCII (`<C-/> cheatsheet, <S-CR> add to buffers`): the fzf-lua
  `--header` goes through the Windows shell.

[x] **In-picker path/system keys that work in the prompt, plus a grouped cheatsheet
  and legend.** filetree.nvim's `[a`/`]a`/`[e`/`ML` (results, normal mode only) were
  unreachable while typing: every prompt starts in insert mode, where those are just
  query characters. Every path/system action now carries a *direct* Ctrl/Alt key, bound
  in insert **and** normal mode (`<C-y>` abs, `<M-y>` dirname, `<M-v>` env-rooted,
  `<M-t>` project root, `<M-e>`/`<M-j>` relative to root/open buffer, `<M-l>` Markdown
  link, `<M-o>` open with the OS, `<M-x>` reveal in file manager), plus filetree's
  chords (`[a [f ]a [e [R ]R ]b ML MM <leader>sm <leader>fm`), bound in normal mode
  only. `pickers.keys.modes_for` decides per lhs (`chord_modes` on the action spec), so
  a chord never swallows typed characters. New actions: `copy_project_root`,
  `copy_project_relative`, `copy_buffer_relative` (relative to the buffer behind the
  picker, `./`-marked), `open_system`, `reveal_in_manager` (`pickers.entry_actions.system`,
  via `lib.nvim.cross.open_default`/`reveal_in_fm`). filetree's "marks if any, else the
  current node" maps onto the picker's `<Tab>` multi-selection: every copy takes all
  selected entries, one line each, which is `[f` and `MM`. fzf-lua gets the same physical
  keys (`ctrl-y alt-y alt-v alt-t alt-e alt-j alt-l alt-o alt-x`); `markdown_link` moved
  from `alt-m` to `alt-l` to stay clear of snacks' `<A-m>` (toggle_maximize). Default
  `keys.copy_*`/`markdown_link`/`cheatsheet` values are now lists (`cheatsheet` also
  binds `<M-?>`). The cheatsheet panel is grouped, "Essentials" (the cheatsheet key and
  `<S-CR>` = add to buffer list) first, and those two keys are the legend every picker
  shows: telescope `results_title`, fzf-lua `--header`, and now the snacks `title`
  (`pickers.cheatsheet.hint`). The path_copy/system engine wiring is one shared table per
  engine adapter instead of three copies of `FMT_TO_ACTION`.

[x] **One `setup()` per engine: the engine patcher.** Keys, entry actions, history,
  `find.exclude`, `display.*` and the PDF text preview each called the engine's
  `setup()` on their own -- up to five `telescope.setup()` and four `fzf-lua.setup()`
  at the moment the engine loaded, each re-reading what the previous one had just
  written (LUA-90). They now only *contribute* (`contribute(cfg) -> { [engine] =
  fun(current) }`); `pickers.engines.patcher` takes one snapshot of the engine's
  config, collects the parts, deep-merges them in a fixed order and applies them
  with a single call (snacks: one merge into `Snacks.config.picker`). Contributions
  fold the host's own values in, so the host still wins; one that throws is reported
  and skipped. `bindings.setup` installs everything together; `keys.patch`,
  `history.patch`, `find_native.patch`, ... stay as thin single-contributor installs.
  `pickers.setup` no longer patches history separately -- the history contribution
  is gated on `history.enabled` inside the patcher. An engine that is already loaded
  is patched at once even when an earlier waiter never fired.

[x] **`when_loaded` without lazy.nvim no longer loads the engine.** The fallback was a
  `vim.schedule`, which `require`d telescope/fzf-lua/snacks at startup -- the load
  cost the module exists to avoid. It is now a one-shot searcher hook: the patch runs,
  scheduled, after the first `require` of the engine returns (after the host's own
  `setup()` in that chunk), and never if the engine is never required. The hook
  resolves the real loader itself: LuaJIT parks a sentinel in `package.loaded` while a
  loader runs, so a nested `require` of the same module would fail.

[x] **Fix: telescope excludes no longer match as substrings.** The first `find_native`
  wrote the globs into `file_ignore_patterns`, which telescope applies with
  `string.find` -- as substrings -- to every result: `out` hid `layout.lua` and
  `output.lua`, `bin` hid `combine.lua`, and each pattern cost every entry. The
  excludes now go to `pickers.find_files.find_command` (a function: telescope appends
  flags to the table it gets) and `pickers.live_grep.additional_args`, i.e. to rg/fd,
  which match whole path components. A `find_command`/`additional_args` the host set
  is left alone. Other telescope lists (oldfiles, LSP) are no longer filtered.
  Also: `display.cycle = false` now switches an earlier `--cycle` off, snacks
  `preview_wrap` follows the same explicit-switch-wins rule, and the PDF text hook
  looks pdfport up once and tests the extension before anything else.

[x] **`display.path_adaptive` (telescope).** Global `path_display` that shortens a path
  to the picker's own width via lib.nvim's `fs.path_shorten`; the boolean
  `path_shorten` (fixed native "shorten") is unchanged. fzf-lua and snacks have no equivalent.

[x] **`mappings`: several lhs per entry, `desc`, `nowait`.**
  `recent = { { "<leader>fo", "<leader>old" }, desc = "Recent files" }`. A list with an
  empty or non-string element is rejected as a whole (warning, nothing bound).
  What lets a host move every `builtin(...)`/`scope_action(...)` keymap it kept in
  its own plugin spec into `setup({ mappings = ... })`.

[x] **Fix: fzf-lua entry actions were patched onto the wrong table.**
  fzf-lua groups its global actions per provider; the entry actions went into a flat
  top-level `actions`, which no picker reads, so `:FzfLua files` never got
  `ctrl-a`/`ctrl-o`/`f1`. They now go into `actions.files`, which the file-based
  pickers inherit. Covered by a test.

[x] **`images.pdf_text`: readable PDF preview on telescope.**
  `pickers.integrations.pdf_text` installs pdfport.nvim's `filetype_hook` as
  telescope's global `defaults.preview.filetype_hook` (a hook the host already
  set runs first), so a PDF the `images` integration cannot draw previews as
  extracted text. pdfport is required lazily, on the first PDF preview. fzf-lua
  is not wired: its `preview` function is ignored while a builtin previewer
  is active, which the files picker always has.

[x] **`display.cycle` / `prompt_top` / `preview_wrap`: cosmetic switches for every engine.**
  `pickers.display_native` patches them onto telescope (`scroll_strategy`,
  `sorting_strategy` + `prompt_position`), fzf-lua (`--cycle`, `--layout`,
  `winopts.preview.wrap`) and snacks (`win.preview.wo.wrap`) once loaded. `nil`
  (default) leaves the engine alone; where an engine has no equivalent (telescope
  preview wrap -- its previewer always turns wrap off; snacks cycles and lays out
  the prompt by its own layout) the switch is skipped rather than faked.

[x] **`find.exclude` reaches the engines' native pickers; `find.ignore_list`.**
  `pickers.find_native` patches the effective exclude list onto telescope
  (`pickers.find_files.find_command` / `pickers.live_grep.additional_args`, see the fix below), fzf-lua (`files.fd_opts`
  / `grep.rg_opts`) and snacks (`sources.{files,grep}.exclude`) once each is
  loaded, so a keymap calling `:FzfLua files` directly honours the same list as
  `:Pickers cwd files`. Entries already present are not duplicated;
  `find.native = false` opts out. `find.ignore_list = true` folds lib.nvim's
  shared ignore list into `find.exclude` (plain basenames and the simple
  `%.ext` patterns become globs; real Lua-pattern magic is dropped).

[x] **Entry actions and snacks keys are patched in, not merged by hand.**
  `pickers.entry_actions.patch` (called from `keys.patch`, gated by
  `keys.enable`) installs create_file / open_background / cheatsheet /
  path_copy on every engine once it is loaded: telescope `defaults.mappings`,
  fzf-lua global `actions`, and — new — snacks, through `Snacks.config.picker`
  (read live by snacks on each open, so before/after `Snacks.setup()` both
  work), together with the preview-scroll/history `win` keys and the tab
  actions. A key or action the host already bound is kept. The adapters'
  `get_*()` and `keys.snacks_win()` stay public. Makes the per-engine glue
  modules in a host config (`config/{fzf,snacks,telescope}`) unnecessary.

[x] **`on_select(path)` for `pick_files`: report the picked file after the engine
  opened it.** filetree's `f` used to reveal the chosen file in the tree through
  its own telescope `<CR>`; through pickers.nvim that was lost, and the engines
  had no hook. telescope: `select_default:enhance({ pre, post })` (the entry is
  read in `pre`, before the picker closes; `enhance`, not `replace`, so
  multi-select and the variants stay telescope's). snacks: a `confirm` that runs
  `actions.jump` and then reports (scheduled, since `jump` re-schedules itself
  from insert mode). fzf-lua: the default `files` action wrapped, the entry
  resolved by fzf-lua's own `entry_to_file`. Carried on `Pickers.Source` /
  `Pickers.EngineOpts`; `pickers.integrations.filetree.files` takes it in
  `opts`. Not set by any scope. Review pass: a multi-selection is not reported on
  any engine (telescope/snacks used to report the highlighted entry); a callback
  that throws is notified instead of raised from inside the picker; fzf-lua wraps
  the user's configured `actions.files.enter` instead of replacing it; the
  shared bits live in `pickers.engines.report`. Tests: `TESTS/pickers_spec.lua`,
  "on_select".

[x] **`pickers.integrations.filetree`: files / live grep scoped to a directory,
  for filetree.nvim.** filetree's `f`/`gr`/`tf`/`tg` used to reach into
  `pickers.actions.*` and `pickers.engines` directly; this is the public entry
  point (`files(dir, opts)`, `grep(dir, opts)`) that builds the same `{ roots,
  prompt }` source a scope does. Opt-out `filetree = { enabled = false }`
  (default on) — off, or with no engine installed, both answer `false` and the
  caller falls back. Test: `TESTS/pickers_spec.lua`, "integrations.filetree".

[x] **Removed the `wkdbooks` built-in scope and the `plugins_book` source —
  both were this author's own private collections, promoted to hardcoded
  status instead of staying user config.** `wkdbooks` added nothing the
  generic `collections` mechanism didn't already provide (it was a thin
  wrapper synthesizing `{ name = "wkdbooks", dir = repos_dir .. "/WKDBooks",
  prefix = "wkdbook-" }` when that collection wasn't configured) — removed
  from `BASE_SCOPES` in `command/composer.lua`/`command/init.lua`, the scope
  picker, `mappings`' scope set, and the `Pickers.Scope` alias; the
  `:WkdBookFiles`/`:WkdBookGrep` compat commands are gone with it, since any
  user who configures a `wkdbooks` collection themselves already gets
  `:WkdbooksFiles`/`:WkdbooksGrep`/`:WkdbooksSmart` for free from
  `bindings.collections`. `plugins_book` (direct-jump-by-name over a
  personal plugin-docs mirror) had no equivalent generic replacement, so it
  was deleted outright rather than generalized — a `resolve`/`complete` pair
  like `pickers.sources.repos`' own is there as a template if a future
  collection wants the same jump-by-name command. Every doc example that
  used to show `wkdbooks`/`WKDBooks`/`plugins_book` now uses a neutral
  `journals`/`vendor_docs`-style collection instead, so the shipped plugin
  and its docs carry no assumption about any particular user's private repo
  layout.

---

[x] **New in-picker keymap cheatsheet (`pickers.cheatsheet`), a fourteenth
  `keys.*` action.** A read-only floating panel (`ui.kit.viewer`) listing
  every currently-bound `keys.*` action, built straight from
  `pickers.keys.resolve()` so a remapped or unbound key shows up as what it
  actually is, not what `DEFAULTS.lua` says. Wired the same way as
  `create_file`/`open_background` (entry_actions adapters, merged into your
  own engine `setup()` — not patched globally, since it runs pickers.nvim
  logic). Default lhs is `<C-/>`, deliberately NOT the requested `<C-?>`:
  every picker prompt starts in insert mode, where a raw `?` just searches
  for a literal question mark, and `nvim_replace_termcodes`/`keytrans()`
  showed `<C-?>` resolves to the same byte (`0x7F`/`DEL`) that Backspace
  sends in many terminal setups — binding it would fire the cheatsheet on
  every backspace instead. `<C-/>` round-trips through Neovim's own key
  translation as a distinct key. fzf-lua's binding is fixed to `f1` (same
  class as its `ctrl-a`/`ctrl-o`/`shift-enter`, fzf's own bind syntax isn't
  translatable from Neovim notation); telescope/snacks are both plain
  Neovim floats so the panel opens on top without closing the picker, while
  fzf-lua's action table always closes the running fzf process first, so
  its adapter reopens fzf (`fzf.resume()`) once the panel closes.

  Follow-up, same feature: the cheatsheet key is now visible **without
  pressing anything** — telescope's `results_title` and fzf-lua's `--header`
  show a "`<C-/> cheatsheet`"/"`f1 cheatsheet`" hint the moment a picker
  opens (`pickers.cheatsheet.hint()`, wired into every `pick_files`/
  `live_grep`/`smart`/`pick_item`/`pick_dir` call in both engine adapters).
  Investigating what snacks.nvim could offer here surfaced two things worth
  recording: first, the "f"/"h" single-letter badges snacks shows in a
  picker's title bar (e.g. after `:RepoFiles`) are NOT typed query text —
  they're `Snacks.picker.config.defaults.toggles`' own native `{flags}`
  badges, rendered whenever `find.hidden`/`find.follow` are on, which they
  are by default. Second, and more useful: snacks already ships its own
  native `?` → `toggle_help_input`/`toggle_help_list` (bound by default,
  `Snacks.win:toggle_help()`), which reads every keymap actually bound on
  the picker's buffer and shows its `desc` — including pickers.nvim's own,
  automatically, with zero code needed on our side. So rather than forcing a
  static title hint into snacks (there is no clean slot for one without
  pickers.nvim owning the user's layout config, and the `{flags}` toggle
  mechanism is for live boolean search flags, not static text — hijacking it
  for a permanently-on decorative badge would be a real misuse), snacks users
  reach the same information through that native panel instead.
  `pickers.entry_actions.adapters.snacks`'s `get_actions()` now hands
  `create_file`/`open_background`/`cheatsheet` a `desc` pulled from
  `pickers.cheatsheet.DESCRIPTIONS` (exported for exactly this reuse) so that
  native panel and `pickers.cheatsheet`'s own panel never describe the same
  key differently.

---

[x] **`config/DEFAULTS.lua`'s `repos_dir` is no longer computed on require.**
  Follow-up to the entry below: the call-site fix stopped the early
  `:Pickers` registration from pulling in the full config, but
  `DEFAULTS.lua` itself still had `repos_dir = require("lib.nvim.system.env")
  .get().repo_base` at module scope — so merely `require`ing that module (a
  docgen script, a test, any future early call site) still ran a `lib.nvim`
  env read as a side effect. `repos_dir` is now a `nil` placeholder in
  `DEFAULTS.lua`; the real value is resolved once in `config/init.lua`'s
  `M.get()`, right after the deep-copy. Same runtime behavior, `DEFAULTS.lua`
  is pure data now (wkdbook-Lua Checklists `LUA-06`).

---

[x] **`plugin/pickers.lua` no longer materializes the full default config at
  startup.** The early `:Pickers` registration (before `setup()` runs, so
  built-in scopes still work if the user never calls it) passed
  `require("pickers.config").get()` into `composer.register`, which reads only
  `cfg.collections` — always `{}` at this point, collections come from user
  config that has not run yet. That call forced a `vim.deepcopy` of the whole
  `DEFAULTS` table (keymaps, keys, find, smart, history, images,
  `depth_aliases` closures, plus a `lib.nvim.system.env` read for `repos_dir`)
  on every single start, `setup()` or not. Replaced with the literal
  `{ collections = {} }` composer.register already treats identically — the
  real config still materializes exactly once, at `setup()` (or the VimEnter
  fallback), where it is actually needed.

---

[x] **`pickers.refine` — a shared filter-stack building block.** Big result
  lists (a `cwd`-scoped grep, a plugin's few-hundred-match list) need
  structured narrowing the single fuzzy prompt cannot express: "path contains
  X **and** content does not contain Y", stacked and removable. `pickers.refine`
  is the pure model for that — a stack of `{ field, mode, term, negate }`
  clauses, `predicate()`/`apply()` built from it, a `summary()`/`title()` for
  the prompt line, and a `vim.ui.select` → `vim.ui.input` `prompt()` flow to
  edit it (`/…/` = Lua pattern, else case-insensitive substring). `field` is
  caller-defined via a `fields` resolver table, so it is not tied to any item
  shape.
  Deliberately **no engine wiring**: it never opens, closes or refreshes a
  picker. The caller re-runs or `:refresh()`es its own picker in the
  `on_change` callback. First consumer is replacer.nvim, which wires it into
  its own telescope/fzf match picker locally; pickers.nvim's own list pickers
  can adopt it later. See [FEATURES/REFINE.md](FEATURES/REFINE.md).

---


[x] **A scoped grep on fzf-lua searched the CWD, not the roots it was given.**
  The adapter passed `search_dirs`, which is telescope's spelling; fzf-lua
  reads `search_paths` and drops an option it does not know without a word. So
  `:Pickers <collection> grep`, every `dir=`/`root=` caller, and every external
  caller handing `engine.live_grep({ roots = … })` a path list got a grep over
  the current directory — no error, results on screen, and only their paths
  saying anything was wrong. Found from outside, by a caller whose roots were
  two files rather than a tree.
  Fixed by the one word, and pinned by a test per engine: the three libraries
  spell the same idea `search_dirs` / `search_paths` / `dirs`, and a wrong one
  is invisible at runtime, so the mapping is now asserted against a stub of
  each library instead of trusted. Verified additionally against fzf-lua's own
  command builder (`make_entry.get_grep_cmd`): with `search_paths` the paths
  appear in the `rg` argv, with `search_dirs` they are simply absent.
  `search_paths` also accepts files, which is what a caller narrowing a grep to
  a handful of files needs — see [FEATURES/ENGINES.md](FEATURES/ENGINES.md).

[x] **PDF entries preview as their first page.** The same feature as the image
  previews below, reaching the entries that were the other half of the
  disappointment: a `.pdf` in a result list previewed as bytes for exactly the
  reason a `.png` did. images.nvim answers for it on the surface it already
  exposes — it rasterizes page 1 through `pdfport.nvim` (poppler's `pdftoppm`)
  and draws the PNG like any other picture — so nothing here reads a PDF or
  knows what a page is. The adapters changed by one word: `is_previewable()`
  where they asked `is_image()`. An images.nvim without it falls back to
  `is_image()` rather than going dark, so the two plugins update in either
  order, and a machine without a rasterizer keeps the engine's text preview
  with nothing said about it.
  Two things follow from a page not existing yet when its entry is selected,
  and neither is left to the engines. The preview window says `rendering the
  page…` for the ~250 ms a first rasterization takes, and takes that line back
  out in `on_ready`, the tick before the draw — a drawn image covers the box it
  was given and that box is shaped like the picture, so a portrait page leaves
  most of a wide preview window uncovered and a line left behind would sit
  beside it rather than under it; `on_done` is too late, because a buffer edit
  after the draw repaints over the picture. (images.nvim caches the page on disk
  afterwards, so every later sight of it is immediate.) And the fall-through to
  the engine's own previewer is passed as a completion callback, so a page that
  will not rasterize still ends at a working preview.
  `pickers.integrations.images.preview()` silences that callback as soon as a
  newer preview or a `clear()` has replaced it — otherwise a failure from two
  entries ago would overwrite what the engine has just correctly put in the
  window. `:checkhealth pickers` reports the PDF half as a line of its own
  under the image previews, because it needs everything they need *plus* a
  rasterizer. Which page and at what dpi is images.nvim's `pdf = { … }`, not a
  setting here. See [docs/FEATURES/IMAGES.md](FEATURES/IMAGES.md) and
  [docs/configuration.md](configuration.md#image-previews).

[x] **Image previews in the preview window (images.nvim).** An entry whose file
  is an image (`.png`/`.jpg`/… — images.nvim's own `extensions` list) is drawn
  as a picture instead of previewed as bytes. New `pickers.integrations.images`
  bridge plus two engine adapters: snacks gets a per-call `preview` function
  (`pick_files`, `smart`, `pick_item`) that falls through to
  `Snacks.picker.preview.file` for everything else — which is what those
  sources default to anyway; telescope gets a per-call `previewer` object
  (`pick_files`, `pick_item`) that is `previewers.cat` with one branch in front
  of it, so non-image entries still reach `conf.values.buffer_previewer_maker`
  with the user's own `defaults.preview` settings. telescope's `smart` keeps
  `grep_previewer` (a grep row must jump to its matched line); fzf-lua is a
  documented gap — its builtin previewer has no per-call Lua hook and ships its
  own image support (`previewers.builtin.extensions` = chafa/viu/ueberzug),
  same class as its history keys.
  The dependency is one-directional and soft: images.nvim exposes
  `images.integrations.picker` (`available()`/`is_image()`/`preview(winid,
  file)`), pickers.nvim calls it, and with images.nvim absent every engine
  keeps its own previewer unchanged. Three gates, in order: `images.enabled`
  (opt-out, default true), images.nvim present, terminal able to draw — the
  last one strict, unlike images.nvim's own commands, because an empty preview
  window is worse than the text preview it replaced (`display.assume_supported
  = true` on images.nvim's side overrides the detection). Reported by
  `:checkhealth pickers`. See
  [docs/FEATURES/IMAGES.md](FEATURES/IMAGES.md) and
  [docs/configuration.md](configuration.md#image-previews).

[x] **`pick_item()` preview support.** Items passed to `engine_mod.pick_item()`
  may now be `Pickers.Item` tables `{ text, file? }` instead of plain strings —
  when at least one item in a call carries `file`, every engine attaches its
  own native file preview (telescope's `file_previewer`, snacks' existing
  default `preview.file` — already worked via its `select()` metatable
  passthrough, nothing to change there — and, since fzf is a separate process
  with no Lua object passthrough, a hidden per-line field previewed through a
  pure-Lua `opts.preview` callback rather than shelling out to `cat`/`bat`).
  `on_select` always receives back the exact original entry, string or table,
  never a re-parsed copy. Fully backward compatible: plain `string[]` callers
  (`sources/collection.lua`, `repos.lua`, `wkdbooks.lua`) are unaffected. First
  external consumer: filetree.nvim's `create_from_template` template picker.
  See `lua/pickers/engines/@types/init.lua` (`Pickers.Item`) and
  `TESTS/pickers_spec.lua`'s `pick_item/*` checks.

- [x] **Smart action (combined grep + find files).** A third action alongside
  `files`/`grep`: `:Pickers <scope> smart` runs `rg` (content) and `fd`
  (filenames) for the same live query and merges both into ONE list ranked by a
  shared, engine-agnostic scorer (`lua/pickers/smart/`), so a filename hit and a
  content hit interleave by relevance instead of appearing as two blocks; a file
  matched by name that also contains matches floats to the top
  (`smart.weights.both`). Works with every scope and collection (per-collection
  `keys.smart`, `:{PascalName}Smart`), plus opt-in `cwd_smart`/`config_smart`/
  `folder_smart` keymaps. All three engines drive the same core: snacks via a
  sync live finder (order preserved under `sort_empty=false`), telescope via
  `new_dynamic` + `sorters.empty()`, fzf-lua via Lua-function live mode
  (`fzf ≥ 0.45`). Tunable via `smart = { weights, limit, timeout }`. See
  [docs/commands.md](commands.md#the-smart-action) and
  [docs/configuration.md](configuration.md#smart-combined-grep--find).
  - [x] **Frecency / recently-opened boost.** `smart.frecency = { enabled,
    weight, dir }`, opt-in and off by default. A new `pickers.smart.frecency`
    module records visits on `BufReadPost` (real, listed file buffers only),
    persisted as JSON under `stdpath("data")/pickers.nvim/frecency.json`
    (override via `dir`, same convention as `pickers.history`'s `dir`).
    `M.score()` combines log-dampened visit frequency with a bucketed
    recency weight (the same shape of heuristic telescope-frecency/browsers
    use) into a plain number; `pickers.smart.query` builds a per-query
    `abspath -> bonus` lookup table and threads it into `score.rank`'s new
    optional `frecency` param, keeping the scorer itself pure/side-effect-
    free (the lookup is computed once by the caller, not read from disk
    inside the scorer). See [docs/configuration.md](configuration.md#frecency-opt-in-ranking-boost).
  - [x] **Dedup grep rows down to one-per-file (best line).** `smart.
    dedup_grep_rows = false` (opt-in). `score.rank`'s new optional 7th
    param collapses multiple grep hits sharing an `abspath` down to the
    single highest-scoring line; a file's other matches are dropped
    entirely (a display-density choice, not a re-scoring). See
    [docs/configuration.md](configuration.md#dedup-grep-rows-opt-in).

- [x] **Optional engine ownership + auto-install.** `require("pickers")
  .plugin_spec({ engine = "snacks", own_engine = true })` — the shape the
  earlier design note below concluded "could actually work" — returns a
  ready lazy.nvim spec list (1 entry when `own_engine` is off/default, 2
  when on): the engine's own spec (`config()` calls `Snacks.setup()`/
  `telescope.setup()`/`fzf-lua`'s `setup()` with `opts.engine_opts`) plus
  pickers.nvim's own spec (depending on both `lib.nvim` and the engine,
  `config()` calls `pickers.setup(opts.picker_opts)` with `engine=` filled
  in). Called from the *user's own* plugin list at spec-BUILD time (not
  from `setup()`), since lazy.nvim resolves `dependencies` before any
  `config()` runs — `setup({ own_engine = true })` alone genuinely cannot
  install a missing engine, only configure one already present. No new
  `Pickers.Config` runtime field needed: the engine's own `config()` (which
  lazy.nvim runs before the dependent pickers.nvim's `config()`) already
  calls its `setup()`, so `pickers.setup()` itself needs nothing beyond the
  `engine=` it already supported. `own_engine` defaults to off (unchanged
  behaviour — pickers.nvim still never calls the engine's `setup()` on its
  own by default); `engine = "auto"` + `own_engine = true` errors
  immediately (at spec-build time) since there's no single engine to
  install. See `lua/pickers/plugin_spec.lua` and
  [docs/installation.md](installation.md#optional-engine-ownership--auto-install).
  - **Why this is harder than "just add a dependency":** lazy.nvim reads a
    plugin's static `dependencies` field *before* any `config()` function
    runs — so pickers.nvim's own spec can't conditionally depend on
    `folke/snacks.nvim` based on the `engine=` value passed into `setup()`,
    since that value isn't known until `config()` runs, which is *after*
    lazy has already resolved/installed dependencies.
  - **Why `own_engine` must default to off:** `docs/keymaps.md` and
    `pickers.keys` already document, deliberately, that "pickers.nvim does
    not own `Snacks.setup()`" — so users keep full control over
    engine-specific config that has nothing to do with picking (snacks
    dashboard/explorer/notifier, telescope extensions, fzf-lua winopts, …)
    without a second competing `setup()` call fighting theirs. `own_engine =
    true` is a real, separate mode — self-contained convenience for users
    who want zero engine config of their own — not a replacement for
    today's "you own the engine, pickers.nvim just detects it" model, which
    stays the default.

- [x] **Ignore/hidden/follow control.** `find = { hidden, no_ignore, follow, exclude }`
  in `setup()`, honoured by both engines for the built-in file pickers.
- [x] **Exclude globs.** `find.exclude` (list of glob patterns) is passed to the
  engine command.
- [x] **Unified in-picker keys.** `keys = { enable, preview_scroll_*, history_*,
  create_file, open_background, preview_toggle }` in `setup()` — preview
  scrolling, native history navigation, the create_file/open_background entry
  actions, and a preview-toggle keymap all share one config surface. Preview
  scroll/history/preview_toggle are patched globally into telescope/fzf-lua
  (snacks via the exported `keys.snacks_win()`); create_file/open_background
  stay merge-it-yourself, like before, since they run pickers.nvim logic
  rather than a built-in engine action. fzf-lua is a documented capability
  gap for most of these (no horizontal preview scroll, fixed fzf-native
  history, fixed ctrl-a/ctrl-o/shift-enter entry actions) — `preview_toggle`
  is the one exception where fzf-lua/snacks are *already covered natively*
  (`<F4>`/`<A-p>`) and don't need pickers.nvim at all; it's opt-in and
  telescope-only, filling the one real gap (telescope ships the action,
  `actions.layout.toggle_preview`, but binds no default key to it). See
  `lua/pickers/keys/`, `lua/pickers/entry_actions/`, and
  [docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions).
- [x] **Native builtin pickers.** `:Pickers builtin <name>` — a registry of 52
  native pickers (git/LSP/help/vim-intrinsics/diagnostics/explorer/…)
  dispatched straight to the resolved engine's own function, name/capability-
  verified against the actual installed telescope/fzf-lua/snacks sources (not
  guessed from docs). See `lua/pickers/builtins/` and
  [docs/builtins.md](builtins.md) for the full parity matrix and documented
  per-engine gaps (e.g. `git_diff`/`lsp_declarations` have no telescope
  picker; `gh_issue`/`gh_pr`/`projects`/`git_log_line`/`notifications` are
  snacks-only).
  - [x] **File explorer / browser** (`explorer`, bound `<leader>.` by
    default). Reverses the earlier Phase-4 "explorer is out of scope, not a
    picker" call — the user explicitly wants one file-explorer keymap that
    follows the active engine like everything else. snacks: its native tree
    explorer picker source (`Snacks.picker.explorer`); telescope: the
    `telescope-file-browser.nvim` *extension* (dispatched via a new custom
    `run`-invoker on the registry Impl, since extensions aren't
    `telescope.builtin.*` functions — loaded on demand, warns if the
    extension isn't installed); fzf-lua: documented gap (no explorer picker).
  - [x] **Bug fix: snacks builtins never worked.** `ENGINE_MODULE.snacks` was
    `"snacks"`, so every `:Pickers builtin <name>` on the snacks engine (the
    user's default!) crashed — snacks picker functions live on `snacks.picker`,
    and the top-level `Snacks` metatable turns `Snacks.command_history` into a
    failing `require("snacks.command_history")`. Fixed to `"snacks.picker"`;
    guarded by `builtins.engine_module()` + a stubbed-dispatch regression test.
    (Never caught before because the run-path tests only exercised gap/missing-
    module branches, never a real snacks call.)
  - [x] A user config's own snacks-only picker keymaps (git/LSP/search/…, ~31
    active bindings) migrated to call through `pickers.command.handle`
    (files/grep) / `pickers.builtins.run` (everything else) instead of
    `snacks.picker.*` directly — same keys, engine-agnostic now.
  - [x] A user config's `:SnacksXxx` usercommands (~20 additional pickers with
    no active keymap — buffers/git_files/marks/jumps/registers/quickfix/
    loclist/autocmds/highlights/filetypes/spell_suggest/search_history/
    treesitter/resume/undo/icons/lazy_specs/grep_word/diagnostics/
    diagnostics_buffer) are now covered by the registry (51 entries total, up
    from the initial 31). The `:SnacksXxx`/`:Snacks <cat> <sub>` usercommand
    layer itself (`config/snacks/usrcmds/` in the user's config) was deleted
    as a result — every command it exposed has an engine-agnostic
    `:Pickers builtin <name>` equivalent now.
- [x] **Per-collection find overrides.** `collections[].find` (partial
  `Pickers.FindOpts`) overrides the global `find` defaults for that
  collection's `files` action — merged, not replaced, so unset fields keep
  the global value. Grep is unaffected (no `find` flags there). Built-in
  scopes (cwd, config, folder, repos, wkdbooks, system, drives) stay global-only —
  they aren't user-configurable objects the way collections are, so there's
  no natural per-scope config surface to attach an override to. See
  `pickers.actions.files`, `pickers.sources.collection`, and
  [docs/collections.md](collections.md#find-override).
- [x] **Result count.** `result_count = { enabled }` in `setup()` — live match
  count in the prompt title (e.g. "Find Files (128)"). Telescope-only,
  disabled by default; fzf-lua/snacks already show a position/total counter
  natively. Polls the entry manager every 150ms (result counts can change
  asynchronously as a live finder streams in matches, with no CursorMoved/
  TextChanged to hang an update off of). See `lua/pickers/result_count/` and
  [docs/configuration.md](configuration.md#result-count). Preview toggle is
  also done — see `keys.preview_toggle` above.
- [x] **Remember last scope/action.** `:PickersRepeat` reopens the most
  recently dispatched {action, source} pair, in-memory only for the current
  session. `pickers.command.dispatch` is the single choke point every scope
  (standard, collection, `dir`) routes through, so `pickers.last.set()` is
  called there once rather than duplicated per-scope — `pickers.actions.dir`
  used to bypass it with its own inline files/grep branch, now delegates to
  `pickers.command.dispatch` instead. See `lua/pickers/last.lua` and
  [docs/commands.md](commands.md#pickersrepeat).
- [x] ~~**Selected-index overlay.**~~ **Removed.** The `experimental.selected_index`
  overlay (telescope-only) never worked reliably even after the row↔index
  fix, so the whole feature was pulled — code, config surface (`experimental`
  namespace and all), health check, docs, and tests. Passing
  `selected_index`/`experimental.selected_index` to `setup()` is now silently
  ignored (with a one-time `notify.warn`) rather than erroring.
- [x] **Native picker history.** `history = { enabled, fzf_scope, dir, limit }` in
  `setup()` — file-based history under `stdpath("data")/pickers.nvim/history`,
  disabled by default. See `lua/pickers/history/`. `fzf_scope` (`"plugin"` |
  `"global"` | `"patch"`) only affects fzf-lua, where each provider call can carry
  its own `--history` file. Telescope's history is a process-wide singleton with no
  per-call override, so enabling it always behaves like a global default there
  regardless of `fzf_scope` — a Telescope architecture limitation, not a choice
  made here.
  - [x] ~~Snacks history~~ — investigated and closed as N/A, not a gap. Snacks'
    picker history is built-in and unconditional (created in `Picker.new`, fixed
    path under `stdpath("data")/snacks/`, no `enabled`/`dir`/`limit` field
    anywhere in its opts schema) — there is nothing to opt into or patch.
    `cfg.history.*` simply doesn't apply to snacks; `:checkhealth pickers` now
    says so explicitly. Documented in docs/configuration.md and the
    `pickers.history` module @brief.

## Commands

- [x] `:PickersRepeat` — reopen the most recently dispatched action (same
  resolved scope/root/action). See "Remember last scope/action" above.
- [x] `:PickersResume` — reopen the last picker with the last query, i.e. the
  engine's own native resume/history-of-open-pickers feature. A thin wrapper
  over `pickers.builtins.run("resume")` (the registry already had a `resume`
  entry: telescope + snacks, fzf-lua has no resume concept). Distinct from
  `:PickersRepeat`, which replays pickers.nvim's own last resolved
  scope/action from scratch (empty prompt) rather than the engine's session
  history (prompt text included).
- [x] `:PickersScopes` — lists every scope :Pickers can resolve (built-in
  scopes with a one-line description, plus every collection with its root
  dir) via `notify.info`. See `pickers.ui.scope_picker.list()` (exported,
  the same list the interactive scope picker uses) and
  [docs/commands.md](commands.md#pickersscopes).

## Keymaps

- [x] Optional default keymap for the `system`/`repos` scopes. Three new
  opt-in (`nil` by default, same convention as the existing `cwd_files`)
  `keymaps.<name>` entries: `repos_files`, `repos_grep`, `system_files`. See
  `bindings/keymaps.lua`/`bindings/whichkey.lua` and
  [docs/keymaps.md](keymaps.md).
- [x] **`keys.open_background_show`.** Opt-in (off by default) addition to
  `open_background` (`<S-CR>`/`<C-o>`): on top of the existing silent
  `bufadd`+`bufload`, also point the window *behind* the picker at the
  selected entry — never focusing it, focus always stays in the picker.
  telescope/snacks resolve that window from the picker instance
  (`original_win_id`/`picker.main`); fzf-lua from its cached invocation
  context (`fzf-lua.utils.__CTX().winid`), best-effort, no line positioning.
  See `lua/pickers/entry_actions/open_background.lua` and
  [docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions).
- [x] **Declarative `mappings` table with per-entry engine override.**
  `mappings = { [name] = { lhs, engine? } }` (empty by default) — a new
  `lua/pickers/mappings/` module resolves `name` against a single unified
  table: `pickers.builtins.names()` for builtins, and `<scope>_files` /
  `<scope>_grep` / `<scope>_smart` / `<scope>_find_all` for scope×action
  (any built-in scope or collection; `dir` unsupported, same limitation as
  the "find all" escape hatch). Threaded `pickers.command.handle`'s
  `opts.engine` straight into `pickers.engines.load(opts.engine)` (already
  had the fallback-to-auto-detect scaffolding) — a one-line change, since
  every internal routing helper already took an already-resolved
  `engine_mod`, not a name. Builtins pre-resolve the requested engine via
  `engines.load(requested)` too (rather than passing the raw name straight
  to `builtins.run`'s `engine_name` param, which does NOT itself re-verify
  availability). An engine named but not installed falls back to the
  default (never a dead keymap); an unresolvable name or malformed entry is
  skipped with a warning, never a throw. Does **not** supersede the fixed
  `keymaps.*` fields — both stay, `mappings` is a second, more flexible
  surface. See [docs/keymaps.md](keymaps.md#declarative-mappings-per-entry-engine-override).

## Feature-parity audit vs. the pre-pickers.nvim config

2026-07-22: compared the old standalone config (before pickers.nvim existed —
plain fzf-lua + telescope.nvim + snacks.nvim, each configured/keymapped
separately) against the current scope/builtin/keys registries, to find
anything that quietly never got ported plus anything from the earlier
migration ([[pickers-config-migration]] phases 1-4, see git history) worth
re-confirming.

**Already covered, no action needed** — `custom.find_config` → `config`
scope; `custom.find_in_folder` → `folder` scope (plus `dir path=<dir>` for a
non-interactive explicit path, which the old command also supported);
`custom.repo_pickers` (+ WkdBooks) → `repos` scope + `collections` (WkdBooks
is the doc's own example collection); `custom.picker_fd_depth` → `dir` scope
numeric nav (`:Pickers dir 2 files`); `usrcmds.search_all_drives` → `drives`
scope, and more correct than the original (works on native Windows; the old
one only handled WSL/POSIX via `df`/mount-letter probing); the old config's
blocking `vim.fn.input()` prompt *before* opening a grep picker doesn't
recur here since `:Pickers … grep` always opens a live picker directly; the
old config resolved "auto" engine (fzf → telescope, snacks never considered)
separately in each of 5 custom utilities, all replaced by pickers.nvim's one
`engine="auto"` resolution.

- [x] **"Find all" escape hatch.** `:Pickers <scope|collection> files all`
  forces `hidden`+`no_ignore`+`follow` for that one search only, regardless
  of configured `find.*` defaults — matching the old `<leader>fa` behaviour,
  now generalised to every scope/collection (not just cwd). Threaded as an
  optional 3rd arg through `pickers.actions.files.run` (merged force on top
  of `cfg.find`/`source.find`) and an optional `force_find_all` flag through
  `pickers.command`'s internal routing helpers; `pickers.command.dispatch`
  (the public entry point used by `pickers.last`/`dir` scope) and `dir`
  scope itself are unaffected — the escape hatch is one-off by design, so
  `:PickersRepeat` replaying a recorded {action, source} without it is
  correct, not a gap. New opt-in `keymaps.cwd_find_all` (nil by default,
  same convention as `cwd_files`). See `lua/pickers/command/init.lua`,
  `lua/pickers/actions/files.lua`.
- [x] **Selective escalation** (2026-08-24). `all` is now the shorthand:
  `hidden`, `no_ignore` and `follow` are also accepted individually and
  combine with `+` (`:Pickers cwd files hidden+follow`). The three do
  different things — dotfiles, ignored files, symlinks — so all-or-nothing
  meant walking `node_modules` just to see a `.env`, which is the
  flag/option audit's entry. The token resolves to the same override table
  `actions.files.run` already merged, so nothing downstream changed; an
  unknown flag is reported and the escalation dropped rather than applied in
  part. Covered in `TESTS/pickers_spec.lua`.
- [x] **`<leader>dp` reads a count** (2026-08-24) as the directory depth:
  `2<leader>dp` is two levels up, the same thing `:Pickers dir 2` has always
  meant. The concept existed on the command and nothing was passing it from
  the keymap. Raw `vim.v.count`, not `count1` — 0 has to stay
  distinguishable, since no count opens the interactive picker while
  `:Pickers dir 0` is a real depth (the cwd itself).
- [x] **Split/vsplit/tab as a unified `keys` action.** `keys = { split,
  vsplit, tab }`, default `<C-s>`/`<C-v>`/`<C-t>` across all three engines
  (matching the old fzf-lua config). Wired the same shape as
  `preview_scroll_*`/`history_*`/`preview_toggle`: telescope via
  `actions.select_horizontal`/`select_vertical`/`select_tab`, snacks via its
  own matching action names (`split`/`vsplit`/`tab`, passthrough like
  preview-scroll/history), fzf-lua left unpatched since `ctrl-s`/`ctrl-v`/
  `ctrl-t` are fixed/native there already (not a capability gap). No new
  pickers.nvim-side logic. See `lua/pickers/keys/` and
  [docs/keymaps.md](keymaps.md#in-picker-keys-preview-scroll--history--entry-actions).
- [x] **Grep exclude globs.** `find.exclude` now also applies to live grep
  (`pickers.actions.grep` merges `source.find`/`cfg.find` and forwards it as
  `opts.find`, same pattern as `pickers.actions.files`), each engine turning
  it into its own correctly-escaped `-g '!glob'` rg flags: raw/unescaped for
  telescope and snacks (argv lists, no shell), `vim.fn.shellescape`d for
  fzf-lua (`rg_opts` is a shell string there). The `smart` action's own rg
  call (`smart/search.lua`'s `M.rg_args`, exported for unit testing) got the
  same fix. See `lua/pickers/actions/grep.lua`,
  `lua/pickers/engines/{telescope,fzf,snacks}.lua`.
- [x] _(optional, low value)_ **Long-path display shortening.** `display =
  { path_shorten = false }`, opt-in, purely cosmetic. Pass-through to each
  engine's own native mechanism: telescope gets `path_display = {
  "shorten" }`, fzf-lua gets `path_shorten = true` (verified against both
  plugins' installed sources — `telescope/utils.lua`'s `path_display`
  handling, `fzf-lua/make_entry.lua`'s `opts.path_shorten`). snacks is
  intentionally left unwired: it already truncates the displayed path to
  fit the available column width by default
  (`Snacks.picker.util.truncpath`), so there's nothing to opt into there.
  See [docs/configuration.md](configuration.md#long-path-display-shortening).

**Explicit non-goals** (recommend documenting rather than building):
file-browser/explorer parity — telescope-file-browser and fzf-lua's explorer
mode have no pickers.nvim equivalent, but snacks' own `explorer()` was
already ruled out of scope in Phase 4 ("not a picker"); the consistent call
is the same for the other two, not building a partial file manager just for
telescope/fzf. `custom.open` (`:Open <url/path>` → external apps) isn't a
picker feature at all. `usrcmds.system_find`'s `.ext`/`/path` mini query
language isn't worth porting as-is — the old implementation was itself
broken (its keymap called a non-existent function) and hardcoded a personal
POSIX path; today's plain-prompt `system` scope is simpler and isn't broken.


## Quality / infrastructure

- [x] which-key labels for pickers keymaps (guarded, no hard dep) — see `bindings/whichkey.lua`.
- [x] Cross-platform audit of path handling / `shellescape` across sources and
  engines. Two passes: (1) sources/engines as they stood before `pickers.keys`/
  `builtins`/`last`/`result_count`/entry_actions find-overrides existed — found
  `pickers.sources.system`'s "/" fallback breaking "systemwide search" on
  native Windows (fixed via `pickers.sources.drives.get_roots()`/
  `is_windows()`), and `engines/{telescope,snacks}.lua`'s `pick_dir` hardcoding
  `fd` with no `fdfind` fallback (fixed). (2) A follow-up pass specifically
  covering everything added since — found `entry_actions/extract/fzf.lua`
  icon-stripping already-clean `.path`/`.filename` fields, truncating any path
  with a space near the start (not Windows-exclusive, but far more common
  there — `Program Files`, `Users\<Full Name>`); fixed.
- [x] Fix `system` source passing the search path as fd's first positional
  (interpreted as a pattern instead of a path on Windows).
- [x] `TESTS/**` for command parsing, collection normalisation and PascalCase conversion.

## Checklist audit — open items

Distilled from the applied Lua/Neovim checklist audits. Ordered by value.

- [x] Use `lib.nvim.bindings.usercmd` instead of raw `nvim_create_user_command`
  (`plugin/pickers.lua`, `lua/pickers/bindings/util.lua`), with raw fallback.
- [x] Use `lib.nvim.bindings.autocmd` + a named augroup (`pickers.nvim`) instead of raw
  `nvim_create_autocmd` (`lua/pickers/bindings/autocmds.lua`), with raw fallback.
- [x] Add `stylua.toml` + `.luacheckrc` and a GitHub Actions CI (advisory lint +
  `nvim -l TESTS/pickers_spec.lua` as the gate).
- [x] Flip CI linters (stylua/luacheck) from advisory to gating — repo is
  stylua-formatted and luacheck-clean (0 warnings).
- [x] Structured error types — `lua/pickers/error.lua` (`Pickers.Error`/`ErrorKind`
  + `safe_call`), adopted in the command dispatcher.
- [x] Per-subdirectory `@types` folders (engines/sources/command/config) replacing
  the single central one; root `@types` is now an index.



