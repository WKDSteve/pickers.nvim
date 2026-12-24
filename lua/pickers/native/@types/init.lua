---@meta
---@module 'pickers.native.types'
---@brief Types of the native engine's own list (`pickers.native.view`).

---One key of a list.
---@class Pickers.Native.Key
---@field key string  Vim notation; bound in the prompt, insert and normal mode.
---@field desc string?
---@field fn fun(view: Pickers.Native.View)  Called with the list finished for what is typed.

---What a list is opened with.
---@class Pickers.Native.ViewSpec
---@field items any[]
---@field text (fun(item: any): string)?  What the typed words are matched against (default: `format`'s text, else `item.text`, else the item).
---@field format (fun(item: any): (string|{ [1]: string, [2]?: string }[]))?  Chunks `{ text, highlight }` of a row.
---@field key (fun(item: any): any)?  Identity of an item for the cursor and the marks (default: its position in `items`).
---@field selectable (fun(item: any): boolean)?  `false` for rows the cursor steps over (headings).
---@field multi boolean?  Rows can be marked.
---@field marked_keys any[]?  Open with these keys marked.
---@field title string?
---@field query string?  What is typed in the prompt when the list opens.
---@field cursor integer?  Open with the cursor on this row.
---@field cursor_key any?  Open with the cursor on the item with this key.
---@field keys Pickers.Native.Key[]?
---@field on_confirm (fun(view: Pickers.Native.View))?  `<CR>`; closes the list or leaves it open.
---@field on_close fun()?  The windows are gone, whichever way.

---An open list.
---@class Pickers.Native.View
---@field query fun(): string
---@field settle fun()
---@field current fun(): any|nil, integer|nil
---@field marked fun(): any[]
---@field selection fun(): any[]
---@field move fun(delta: integer)
---@field toggle_mark fun(delta?: integer)
---@field confirm fun()
---@field set_items fun(items: any[], o?: { keep_marks?: boolean, keep_cursor?: boolean, cursor_key?: any })
---@field append fun(batch: any[])
---@field set_title fun(title: string|nil)
---@field refresh fun()
---@field is_closed fun(): boolean
---@field close fun()
---@field windows fun(): { prompt: integer, list: integer }

---`native` of the configuration.
---@class Pickers.NativeConfig
---@field width? number   Share of the editor's width (0..1) or columns (default 0.8).
---@field height? number  Share of the editor's height (0..1) or lines (default 0.6).
---@field prompt? "top"|"bottom"  Where the prompt sits (default "top": the best row is right below it).
---@field limit? integer  Rows kept in order; further down the list is ordered as it is scrolled to (default 300).
---@field budget_ms? number  Time a slice of filtering may take before keys get their turn (default 6).
---@field sync_ms? number  How long `<CR>` waits for a list that is still being filtered (default 300).
---@field scheme? "default"|"path"  How matches are scored, as fzf's `--scheme` (default "default").
---@field fallback? Pickers.Engine  The engine that answers what the native one does not have yet (default "auto").
---@field keys? table<string, string[]>  Action (`down`, `up`, `page_down`, `page_up`, `mark`, `mark_up`, `confirm`, `close`) -> keys.

return {}
