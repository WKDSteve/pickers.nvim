---@module 'pickers.engines.types'
---@brief Engine-related type definitions (adapter interface + call options).

-- ###########################################################################
-- Engine identifier

---@alias Pickers.Engine
---| '"auto"'       # Detect: telescope → fzf → snacks
---| '"telescope"'
---| '"fzf"'
---| '"snacks"'
---| '"native"'     # This plugin's own list for `pick_item` and `lib.nvim.pick.list`; never chosen by "auto"

-- ###########################################################################
-- Engine call-options (passed from action → engine)

---@class Pickers.EngineOpts
---@field roots           string[]
---@field prompt          string
---@field query           string|nil
---@field transform_query (fun(pattern: string): string)|nil  pick_files: rewrites the typed text before it is matched; the prompt keeps what was typed (snacks and telescope; fzf-lua matches inside fzf and ignores it)
---@field find_command    string[]|nil
---@field additional_args string[]|nil
---@field on_select      fun(path: string)|nil  pick_files: called with the absolute path of the file the user chose, AFTER the engine's own default action opened it (a multi-selection is not reported). Lets a caller do something with the pick -- filetree.nvim reveals it in its tree -- without replacing what opening does
---@field core            "smart"|"filegrep"|nil  smart: which per-keystroke query core feeds the live picker (default "smart")
---@field find            Pickers.FindOpts|nil   pick_files: full flags (ignored when find_command is set). live_grep: only `.exclude` is honoured (hidden/no_ignore/follow are hardcoded there already)
---@field on_pick         (fun(items: Pickers.Picked[]))|nil  pick_files/live_grep/smart: REPLACES the engine's default action; gets the marked entries, else the one under the cursor. Used by the `lib.nvim.pick` provider.
---@field on_cancel       fun()|nil   With `on_pick`: the list was dismissed without a choice. Called once.

---One chosen file or grep hit of `on_pick`.
---@class Pickers.Picked
---@field file string  Absolute, normalised path.
---@field lnum integer|nil
---@field col integer|nil  1-based.
---@field text string|nil  The matched line.

-- ###########################################################################
-- pick_item

---A richer alternative to a plain string for `pick_item`'s `items`. Only
---`text` is required — everything else (a `file` to preview, or any extra
---field a caller wants to carry through, e.g. filetree.nvim's template
---picker stashing the original template descriptor) rides along untouched:
---`on_select` is always called with the EXACT entry that was in `items`
---(string in, string out; table in, that same table out), never a re-parsed
---copy — so a caller never needs to search its own list back by label.
---@class Pickers.Item
---@field text string   Display text — what's shown and fuzzy-matched against.
---@field ordinal string?  What the typed words are matched against instead of `text`, which is still what
---                      is shown (telescope, snacks, native). fzf matches the shown text only: fzf-lua ignores it.
---@field chunks { [1]: string, [2]?: string }[]?  The parts of `text` with their highlight groups, for drawing it; joined
---                      they are `text`. Parts that are not are left out, the text is shown without colours then.
---@field file string?  Absolute path to preview. When at least one item in a
---                      `pick_item` call carries this, every engine attaches
---                      its own native file previewer (telescope's
---                      `file_previewer`, snacks' default `preview.file`, or
---                      — since fzf is a separate process with no Lua object
---                      passthrough — a hidden per-line field fzf previews via
---                      a pure-Lua callback). Items without `file` still show
---                      (with no/blank preview) alongside ones that have it.
---@field line integer?  1-based line of `file` to put in view (modes preview).
---@field previews table<string, Pickers.PreviewSpec>?  Switchable previews:
---                      mode name -> what to show (`file`/`line` or `lines`/`ft`,
---                      a `lines` spec may carry a `line` too).
---                      When at least one item carries this, every engine shows
---                      the preview of the current mode and the key
---                      `opts.preview_toggle_key` (default `<M-c>`) cycles the
---                      modes (`opts.preview_modes` fixes their order; else
---                      "normal" first, then alphabetically). A `file` on the
---                      item stands in for a missing "normal" mode. See
---                      `pickers.preview_modes`.

---@class Pickers.RowsReader
---@field current fun(): string|Pickers.Item|nil  The item under the cursor.
---@field marked fun(): (string|Pickers.Item)[]  In the order of the list.

---What `pick_item` takes. The first three fields are the call every caller
---makes. The rest is optional and what `pickers.items` builds its lists from;
---a caller that passes none of it gets the list `pick_item` always was.
---`pick_item` returns `false` and why when nothing opened, and `on_cancel` is told then; nil says nothing.
---@class Pickers.PickItemOpts
---@field items (string|Pickers.Item)[]
---@field prompt string
---@field on_select fun(item: string|Pickers.Item, env?: Pickers.ItemEnv)  With `multi`, `item` is the first of `env.items`.
---@field preview_modes string[]?        Order of the modes of `Pickers.Item.previews`.
---@field preview_toggle_key string?     Key that cycles them (default `<M-c>`).
---@field preview (fun(item: string|Pickers.Item): Pickers.PreviewSpec|nil)?  A preview worked out per item (a file, or lines); takes the place of the items' own `file`/`previews`.
---@field query string?                  What is typed in the prompt when the list opens.
---@field multi boolean?                 `<CR>` reports every marked row (`env.items`), not only the one under the cursor. Marking itself is the engine's own (`<Tab>`).
---@field mark_key string?               With `multi`, one more key that marks the row and goes to the next one, beside the engine's own.
---@field keys Pickers.ItemKey[]?        Keys of this call. The engine closes the list and calls `run` in a later step, when the window behind it has the focus.
---@field on_cancel fun()?               The list was dismissed without a choice. Called once, never after `on_select` or a key.
---@field on_move fun(item: string|Pickers.Item|nil)?  The row under the cursor, whenever the engine sets it (also the same one again), with or without a preview; nil when nothing matches.
---@field on_take fun()?                 A choice or a key was accepted and the list closes; `on_select` or `run` follows in a later step. Not every engine tells it for every call.
---@field on_open fun(close: fun(), typed?: fun(): string, again?: boolean, rows?: Pickers.RowsReader)?  Told once more, with `again`, when the engine brings the list back; every showing has its own end then. Gets a function that closes this list silently (neither `on_select` nor `on_cancel`), and one that reads the prompt (not on fzf-lua: its prompt is another process). `rows` says where the cursor and the marks are (telescope, snacks).
---@field still_wanted (fun(): boolean)?  Asked by an engine that opens the list later than it was asked for (fzf-lua, the first time): `false` when the caller has closed or replaced it meanwhile. It is not opened then, and nothing is reported.
---@field places Pickers.Places?        Where the rows are, for a list of `lib.nvim.pick`: a preview (unless there is a `preview`), and the engine's own keys for a split, a tab and the quickfix list.
---@field cursor integer?                Open with the cursor on this row.

---The places of the rows, by their position in `items` (`lib.nvim.pick.engines.place`).
---@class Pickers.Places: Lib.Pick.PlaceCtx
---@field known boolean  `false`: the list has none, those keys only say so.

---One key of a `pick_item` call.
---@class Pickers.ItemKey
---@field key string   Vim notation with a modifier or a special key (`<M-s>`, `<C-x>`, `<F5>`): the prompt has the focus on every engine, and fzf-lua binds nothing else.
---@field desc string?
---@field run fun(env: Pickers.ItemEnv)

---What a key (or `<CR>` with `multi`) acts on.
---@class Pickers.ItemEnv
---@field items (string|Pickers.Item)[]  The marked rows in the order of the list; without marks the row under the cursor; empty when the list shows nothing.
---@field query string                   What was typed in the prompt.

return {}
