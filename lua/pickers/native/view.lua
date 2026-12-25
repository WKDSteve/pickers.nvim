---@module 'pickers.native.view'
---@brief The list of the native engine: a prompt and the rows that match, drawn by this plugin itself.
---@description
--- The window and the prompt are `lib.nvim.ui.kit.picker` (mounted through `kit.layout`), the matching is
--- `lib.nvim.pick.core`: a session filters the items in slices, this module draws the rows that fit into the
--- window and nothing else. A list of 100 000 items costs a redraw of one screenful.
---
--- A row is told apart by the `key` of its item, or by its position in the items when no `key` is given;
--- never by its text.

local api = vim.api

local M = {}

local ns = api.nvim_create_namespace("pickers_native_list")

---The open lists by the windows they own.
---@type table<integer, Pickers.Native.View>
local open_views = {}

---Keys `kit.picker` binds itself, to its own idea of a list: every one of them is bound here again.
local KIT_KEYS = {
  down = { "<C-n>", "<Down>" },
  up = { "<C-p>", "<Up>" },
  confirm = { "<CR>" },
}

local function define_highlights()
  api.nvim_set_hl(0, "PickersNativeMatch", { link = "Special", default = true })
  api.nvim_set_hl(0, "PickersNativeMark", { link = "DiagnosticOk", default = true })
end

---One line of display text.
---@param text any
---@return string
local function flat(text)
  return (tostring(text):gsub("[\r\n\t]+", " "))
end

---@param item any
---@return string
local function plain(item)
  if type(item) == "table" and item.text ~= nil then return tostring(item.text) end
  return tostring(item)
end

---The arrangements of a list. `default`: the preview beside the rows; `vertical`: the preview above them;
---`select`: no preview, a smaller window.
local LAYOUTS = { default = true, vertical = true, select = true }

---The list the cursor was in last (see `M.last`).
local last_view ---@type Pickers.Native.View|nil

---The list whose prompt or rows the cursor is in.
---@return Pickers.Native.View|nil
function M.current()
  return open_views[api.nvim_get_current_win()]
end

---The list `win` belongs to (its prompt, its rows or its preview).
---@param win integer
---@return Pickers.Native.View|nil
function M.of(win)
  return open_views[win]
end

---The open list the cursor was in last, also when it is in another window now; nil when none is open.
---@return Pickers.Native.View|nil
function M.last()
  if last_view and not last_view.is_closed() then return last_view end
  last_view = nil
  for _, view in pairs(open_views) do
    if not view.is_closed() then return view end
  end
end

---Whether what a list needs from lib.nvim is there.
---@return boolean
function M.available()
  local ok_core = pcall(require, "lib.nvim.pick.core")
  local ok_kit = pcall(require, "lib.nvim.ui.kit.picker")
  return ok_core and ok_kit
end

---@param spec Pickers.Native.ViewSpec
---@return Pickers.Native.View|nil
---@return "no_core"|"no_room"|nil why  Why there is no list: lib.nvim lacks its core, or the editor has no room.
function M.open(spec)
  if not M.available() then return nil, "no_core" end
  local core = require("lib.nvim.pick.core")
  local kit_picker = require("lib.nvim.ui.kit.picker")
  local autocmd = require("lib.nvim.bindings.autocmd")
  local cfg = require("pickers.config").get().native or {}
  local origin = api.nvim_get_current_win()
  define_highlights()

  ---@type Pickers.Native.View
  ---@diagnostic disable-next-line: missing-fields
  local view = {}
  local closed = false
  ---@type table<any, true>
  local marks = {}
  local cur, top = math.max(1, spec.cursor or 1), 1
  local want_key = spec.cursor_key
  local last_query = spec.query or ""
  local redraw_queued = false
  -- the row the list itself put the cursor on (not the user): from there it may step off a heading
  local snap = cur ---@type integer|false
  -- The row the user put the cursor on, by its place in the items: `cur` is only a row number, and while a list
  -- fills or is still being ordered another row can come to stand there. As long as the query is the same the
  -- cursor follows this row; a new query starts at the first row again.
  local held ---@type integer|nil
  local drawn = {} ---@type integer[]  The place in the items of each line the list window shows.
  local limit = cfg.limit or 300
  local key_fn = spec.key
  local session, picker, prompt, results, group
  local preview ---@type Pickers.Native.Preview|nil
  local preview_win ---@type integer|nil
  local previewed ---@type integer|false|nil  The item the preview shows (its position), false: none.
  local layout = LAYOUTS[cfg.layout] and cfg.layout or "default" ---@type string
  local title = spec.title
  local mounted = 0 -- which set of windows is the current one: a layout change opens new ones
  local counter_shown ---@type string|nil
  local used = false -- a row was chosen or acted on: what was typed is worth remembering
  local history = require("pickers.native.history")
  local past ---@type string[]|nil  The queries of this source, oldest first (read on the first step back).
  local past_at ---@type integer|nil  Where in them the prompt is; nil: at what the user typed.
  local past_typed = "" -- what the user had typed before stepping back
  local past_text ---@type string|nil  The query the prompt was given from the history.

  ---@param item any
  ---@param idx integer
  ---@return any
  local function key_of(item, idx)
    if key_fn then return key_fn(item) end
    return idx
  end

  ---The text of a row and the highlights its `format` asks for.
  ---@param item any
  ---@return string text
  ---@return { [1]: integer, [2]: integer, [3]: string }[]|nil spans  0-based bytes, end exclusive
  local function line_of(item)
    if spec.format then
      local chunks = spec.format(item)
      if type(chunks) ~= "table" then return flat(chunks), nil end
      local parts, spans, col = {}, {}, 0
      for _, chunk in ipairs(chunks) do
        local piece = flat(chunk[1] or "")
        if chunk[2] and #piece > 0 then spans[#spans + 1] = { col, col + #piece, chunk[2] } end
        parts[#parts + 1] = piece
        col = col + #piece
      end
      return table.concat(parts), spans
    end
    return flat((spec.text or plain)(item)), nil
  end

  ---What the typed words are matched against.
  ---@param item any
  ---@return string
  local function match_text(item)
    if spec.text then return flat(spec.text(item)) end
    return (line_of(item))
  end

  ---@param item any
  ---@return boolean
  local function selectable(item)
    return item ~= nil and (not spec.selectable or spec.selectable(item) ~= false)
  end

  ---@param row integer
  ---@return any|nil item
  ---@return integer|nil idx
  local function item_at(row)
    local items, idx = session:rows(row, row)
    return items[1], idx[1]
  end

  ---Put the cursor back on the row it was put on, wherever the list has that row now.
  local function follow_held()
    if held == nil then return end
    local _, at = item_at(cur)
    if at == held then return end
    -- as far as the cursor is, and a little further: rows that came in above it pushed it down
    local _, idx = session:rows(1, math.max(limit, cur + 100))
    for row = 1, #idx do
      if idx[row] == held then
        cur = row
        return
      end
    end
    -- no longer among the rows that are kept in order: once the list is finished, it is gone for good
    if not session:busy() then held = nil end
  end

  local function redraw()
    redraw_queued = false
    if closed or not results:is_valid() then return end
    local height = api.nvim_win_get_height(results.winid)
    local width = api.nvim_win_get_width(results.winid)
    local n = (session:count())

    if want_key ~= nil then
      -- the item the cursor belongs on, among the rows that are kept in order
      local items, idx = session:rows(1, limit)
      for i, item in ipairs(items) do
        -- without a `key` the item itself, as on the other engines: a caller knows no positions here
        local key = item
        if key_fn then key = key_fn(item) end
        if key == want_key then
          cur, want_key, snap, held = i, nil, false, idx[i]
          break
        end
      end
      if want_key ~= nil and not session:busy() then want_key = nil end
    end

    follow_held()
    cur = math.max(1, math.min(cur, math.max(1, n)))
    if snap and spec.selectable and want_key == nil then
      -- a list that starts with a heading opens on the first row that can be chosen
      -- from the row it was put on, every time: while the list fills, a better row may come first
      local head = session:rows(snap, snap + height - 1)
      for i, item in ipairs(head) do
        if selectable(item) then
          cur = snap + i - 1
          break
        end
      end
      if not session:busy() then snap = false end
    end
    if cur < top then
      top = cur
    elseif cur > top + height - 1 then
      top = cur - height + 1
    end
    top = math.max(1, math.min(top, math.max(1, n - height + 1)))

    -- only the rows of this screen are asked for, formatted and highlighted
    local items, idx = session:rows(top, top + height - 1)
    local has_query = not session:query().empty
    local prefix = spec.multi and 2 or 0
    local lines, row_spans, row_marked = {}, {}, {}
    for i, item in ipairs(items) do
      local text, spans = line_of(item)
      spans = spans or {}
      if has_query then
        -- where the query matched, when the row shows the very text that was matched
        if not spec.text or match_text(item) == text then
          for _, range in ipairs(session:positions(idx[i]).text or {}) do
            spans[#spans + 1] = { range[1], range[2], "PickersNativeMatch", true }
          end
        end
      end
      if #text > width * 4 then
        -- the window does not wrap: what lies beyond its width is never seen, and a line of 100 000 bytes
        -- would be the cost of the redraw
        text = vim.fn.strcharpart(text, 0, width)
      end
      local marked = spec.multi and marks[key_of(item, idx[i])] == true
      lines[i] = (prefix > 0 and (marked and "+ " or "  ") or "") .. text
      row_spans[i], row_marked[i] = spans, marked
    end

    results:set_lines(lines)
    drawn = idx
    api.nvim_buf_clear_namespace(results.bufnr, ns, 0, -1)
    for i, spans in ipairs(row_spans) do
      local len = #lines[i]
      if row_marked[i] then
        pcall(
          api.nvim_buf_set_extmark,
          results.bufnr,
          ns,
          i - 1,
          0,
          { end_col = 1, hl_group = "PickersNativeMark" }
        )
      end
      for _, span in ipairs(spans) do
        local from, to = span[1] + prefix, math.min(span[2] + prefix, len)
        if from < to then
          pcall(api.nvim_buf_set_extmark, results.bufnr, ns, i - 1, from, {
            end_col = to,
            hl_group = span[3],
            priority = span[4] and 200 or 100,
          })
        end
      end
    end
    local row = math.max(1, math.min(cur - top + 1, math.max(1, #lines)))
    pcall(api.nvim_win_set_cursor, results.winid, { row, 0 })

    if cfg.counter ~= false then
      -- how many rows match, of how many: in the frame of the prompt, written only when it changes
      local matched, total = session:count()
      local text = (" %d/%d%s "):format(matched, total, session:busy() and " …" or "")
      if text ~= counter_shown then
        counter_shown = text
        pcall(api.nvim_win_set_config, prompt.winid, { footer = text, footer_pos = "right" })
      end
    end

    if preview then
      -- the preview follows the row under the cursor; the same row is not read again
      local item, at = nil, false
      if n > 0 then
        local one, one_idx = session:rows(cur, cur)
        item, at = one[1], one_idx[1] or false
      end
      if at ~= previewed then
        previewed = at
        local what, shown_as = nil, nil
        if item ~= nil then
          what = spec.preview(item)
          shown_as = spec.preview_title and spec.preview_title(item, what) or nil
        end
        preview.show(what, shown_as)
      end
    end
  end

  local function request_redraw()
    if redraw_queued or closed then return end
    redraw_queued = true
    vim.schedule(redraw)
  end

  ---Take over what is in the prompt now.
  local function apply_query()
    if closed then return end
    local typed = picker.query()
    if typed == last_query then return end
    -- typed over a query of the history: the next step back starts at the newest again
    if typed ~= past_text then
      past_at, past_text = nil, nil
    end
    last_query = typed
    cur, top, want_key, snap, held = 1, 1, nil, 1, nil
    session:set_query(typed)
    request_redraw()
  end

  ---What is typed in the prompt.
  ---@return string
  function view.query()
    apply_query()
    return last_query
  end

  ---The list as the prompt says it now, finished: an action reads the rows of what is typed, not of the
  ---keystroke before. A list too long to finish in `sync_ms` is acted on as far as it is known.
  function view.settle()
    if closed then return end
    apply_query()
    session:sync(cfg.sync_ms or 300)
    redraw()
  end

  ---The item under the cursor.
  ---@return any|nil item
  ---@return integer|nil idx  Its position in the items.
  function view.current()
    if closed then return nil, nil end
    apply_query()
    if (session:count()) == 0 then return nil, nil end
    follow_held()
    return item_at(cur)
  end

  ---The marked items, in the order of the items.
  ---@return any[]
  function view.marked()
    local out = {}
    if closed or next(marks) == nil then return out end
    local _, total = session:count()
    for idx = 1, total do
      local item = session:item(idx)
      if marks[key_of(item, idx)] then out[#out + 1] = item end
    end
    return out
  end

  ---What an action acts on: the marked items, else the one under the cursor; empty when the list shows nothing.
  ---@return any[]
  function view.selection()
    local marked = spec.multi and view.marked() or {}
    if #marked > 0 then return marked end
    local item = view.current()
    if item == nil then return {} end
    return { item }
  end

  ---Move the cursor by `delta` rows. A single step wraps around, a page stops at the ends.
  ---@param delta integer
  function view.move(delta)
    if closed then return end
    apply_query()
    local n = (session:count())
    if n == 0 then return end
    local step = delta < 0 and -1 or 1
    follow_held()
    cur = math.max(1, math.min(cur, n))
    local row = cur + delta
    snap = false
    if row < 1 then
      row = delta == -1 and n or 1
    elseif row > n then
      row = delta == 1 and 1 or n
    end
    if spec.selectable then
      -- step over rows that cannot be acted on (headings), at most once around
      for _ = 1, math.min(n, 1000) do
        local item = item_at(row)
        if item == nil or selectable(item) then break end
        row = row + step
        if row < 1 then
          row = n
        elseif row > n then
          row = 1
        end
      end
    end
    cur = row
    local _, at = item_at(row)
    if at == nil and session:busy() then
      -- further down than the rows that are in order yet: they are ordered now, the step waits for them
      session:sync(cfg.sync_ms or 300)
      _, at = item_at(row)
    end
    held = at
    redraw()
  end

  ---Put the cursor on the row that line `line` of the list window shows (a click). It is the row that line was
  ---drawn with: the list may have put another one there since.
  ---@param line integer
  ---@return boolean moved  false: no row there, or one the cursor steps over
  function view.select_line(line)
    if closed or type(line) ~= "number" or line < 1 then return false end
    local typed = last_query
    apply_query()
    -- what was typed since the rows were drawn is a new list: the line shows none of its rows
    if last_query ~= typed then return false end
    local idx = drawn[line]
    if idx == nil then return false end
    local item = session:item(idx)
    if item == nil or not selectable(item) then return false end
    cur, snap, want_key, held = top + line - 1, false, nil, idx
    redraw()
    if select(2, item_at(cur)) ~= idx then
      -- the list no longer has that row
      held = nil
      return false
    end
    return true
  end

  ---The line of the list window the pointer is on, nil when it is on none. Below the last row `getmousepos()`
  ---names the last line; only the row of the window tells the two apart (as `lib.nvim.contextmenu` does it).
  ---@return integer|nil
  function view.pointed()
    if closed or not results:is_valid() then return nil end
    local pos = vim.fn.getmousepos()
    if pos.winid ~= results.winid or pos.line < 1 then return nil end
    local border = api.nvim_win_get_config(pos.winid).border
    local edge = type(border) == "table" and border[2] or "" -- the top one
    edge = type(edge) == "table" and edge[1] or edge
    local row = pos.winrow - (edge ~= "" and 1 or 0) - vim.fn.getwininfo(pos.winid)[1].winbar
    -- the window shows one line of the buffer per row, never wrapped or folded
    local first = vim.fn.line("w0", pos.winid)
    if row ~= pos.line - first + 1 or drawn[pos.line] == nil then return nil end
    return pos.line
  end

  ---Every row of the list as it is filtered now, in its order.
  ---@return any[]
  function view.rows()
    if closed then return {} end
    apply_query()
    return (session:rows(1, (session:count())))
  end

  ---The text a row shows.
  ---@param item any
  ---@return string
  function view.text(item)
    return (line_of(item))
  end

  ---The window the list was opened from.
  ---@return integer|nil
  function view.origin()
    return api.nvim_win_is_valid(origin) and origin or nil
  end

  ---The keys this list was opened with (`keys` of its spec).
  ---@return Pickers.Native.Key[]
  function view.keys()
    return spec.keys or {}
  end

  ---Mark or unmark the row under the cursor, then move by `delta` (default one down).
  ---@param delta? integer
  function view.toggle_mark(delta)
    if closed or not spec.multi then return end
    local item, idx = view.current()
    if item == nil or idx == nil or not selectable(item) then return end
    local key = key_of(item, idx)
    marks[key] = (not marks[key]) or nil
    view.move(delta or 1)
    redraw()
  end

  ---`<CR>`: hand the list to `on_confirm`, which closes it or leaves it open.
  function view.confirm()
    if closed then return end
    view.settle()
    used = true
    if spec.on_confirm then spec.on_confirm(view) end
  end

  ---Replace the items. The cursor stays on its item and the marks of items that are still there stay, both by
  ---`key`; without a `key` the cursor keeps its row and the marks are dropped.
  ---@param items any[]
  ---@param o? { keep_marks?: boolean, keep_cursor?: boolean, cursor_key?: any }
  function view.set_items(items, o)
    if closed then return end
    o = o or {}
    local keep = o.cursor_key
    if keep == nil and o.keep_cursor ~= false and key_fn then
      local item, idx = view.current()
      if item ~= nil and idx ~= nil then keep = key_of(item, idx) end
    end
    if o.keep_marks == false or not key_fn then
      marks = {}
    elseif next(marks) ~= nil then
      local present = {}
      for _, item in ipairs(items) do
        present[key_fn(item)] = true
      end
      for key in pairs(marks) do
        if not present[key] then marks[key] = nil end
      end
    end
    if o.keep_cursor == false and keep == nil then
      cur, top, snap = 1, 1, 1
    end
    want_key = keep
    held = nil -- the places are those of the new items
    previewed = nil -- the same place may hold another item now
    session:set_items(items)
    request_redraw()
  end

  ---Add items to the end (a source that streams).
  ---@param batch any[]
  function view.append(batch)
    if closed or type(batch) ~= "table" or #batch == 0 then return end
    session:append(batch)
    request_redraw()
  end

  ---@param new_title string|nil
  function view.set_title(new_title)
    title = new_title
    if not closed and prompt:is_valid() then prompt:set_title(new_title) end
  end

  ---Draw the rows again (their `format` reads something that changed).
  function view.refresh()
    request_redraw()
  end

  ---Show the preview of the row under the cursor again, now (its mode changed).
  function view.refresh_preview()
    if closed or not preview then return end
    local item = view.current()
    local what = item ~= nil and spec.preview(item) or nil
    preview.show(
      what,
      item ~= nil and spec.preview_title and spec.preview_title(item, what) or nil,
      true
    )
  end

  ---Scroll the preview by `delta` half pages (`sideways`: half screens to the side); a list without a
  ---preview moves by pages instead.
  ---@param delta integer
  ---@param sideways boolean?
  function view.scroll_preview(delta, sideways)
    if closed then return end
    if preview then
      preview.scroll(delta, sideways)
    elseif not sideways then
      view.move(delta * math.max(1, api.nvim_win_get_height(results.winid) - 1))
    end
  end

  ---@return boolean
  function view.is_closed()
    return closed
  end

  ---Close the windows. `on_close` of the spec is told, as on every other way the list goes away.
  function view.close()
    if not closed then picker.close() end
  end

  ---The windows of the list.
  ---@return { prompt: integer, list: integer, preview: integer|nil }
  function view.windows()
    return { prompt = prompt.winid, list = results.winid, preview = preview_win }
  end

  ---Put the cursor back into the prompt of the list, from wherever it is.
  ---@return boolean ok  false: the list is closed.
  function view.focus()
    if closed or not prompt or not api.nvim_win_is_valid(prompt.winid) then return false end
    if api.nvim_get_current_win() ~= prompt.winid then api.nvim_set_current_win(prompt.winid) end
    vim.cmd("startinsert!")
    return true
  end

  -- ── keys ───────────────────────────────────────────────────────────────────
  -- by one spelling of a key: `<c-n>` of a configuration replaces `<C-n>`, it is not bound beside it
  ---@type table<string, fun()>
  local keymap = {}
  ---@param lhs string
  ---@return string
  local function canon(lhs)
    return vim.fn.keytrans(api.nvim_replace_termcodes(lhs, true, true, true))
  end
  ---@param keys string|string[]|nil
  ---@param fn fun()
  local function bind(keys, fn)
    if type(keys) == "string" then keys = { keys } end
    for _, lhs in ipairs(type(keys) == "table" and keys or {}) do
      if type(lhs) == "string" and lhs ~= "" then
        keymap[canon(lhs)] = function()
          fn()
        end
      end
    end
  end
  local function page()
    return math.max(1, api.nvim_win_get_height(results.winid) - 1)
  end
  local actions = {
    down = function()
      view.move(1)
    end,
    up = function()
      view.move(-1)
    end,
    page_down = function()
      view.move(page())
    end,
    page_up = function()
      view.move(-page())
    end,
    mark = function()
      view.toggle_mark(1)
    end,
    mark_up = function()
      view.toggle_mark(-1)
    end,
    preview_down = function()
      view.scroll_preview(1)
    end,
    preview_up = function()
      view.scroll_preview(-1)
    end,
    history_back = function()
      view.history(-1)
    end,
    history_forward = function()
      view.history(1)
    end,
    layout = function()
      view.next_layout()
    end,
    menu = function()
      require("pickers.preview_mouse").menu(prompt.winid)
    end,
    confirm = view.confirm,
    close = view.close,
  }
  for name, keys in pairs(KIT_KEYS) do
    bind(keys, actions[name])
  end
  for name, keys in pairs(cfg.keys or {}) do
    if actions[name] then bind(keys, actions[name]) end
  end
  -- the preview scrolls with the keys every engine of this plugin scrolls it with
  local shared = require("pickers.config").get().keys or {}
  bind(shared.preview_scroll_down or nil, actions.preview_down)
  bind(shared.preview_scroll_up or nil, actions.preview_up)
  for _, key in ipairs(spec.keys or {}) do
    keymap[canon(key.key)] = function()
      if not key.quick then
        view.settle()
        used = true
      end
      key.fn(view)
    end
  end

  -- ── session and windows ────────────────────────────────────────────────────
  if type(cfg.budget_ms) == "number" and cfg.budget_ms > 0 then
    -- one budget for every open list: the scheduler is shared
    core.scheduler().budget_ms = cfg.budget_ms
  end
  session = core.new({
    text = match_text,
    limit = limit,
    scheme = cfg.scheme,
    on_update = request_redraw,
  })

  ---The window behind has the focus before the Insert mode of the prompt ends, and the end of Insert mode moves the
  ---cursor one character to the left there. Taken back right where it happens, from the place the cursor had at that
  ---moment: a jump of the caller, before or after, stays.
  local function keep_origin_cursor()
    if not api.nvim_get_mode().mode:find("^i") then return end
    local leaving = api.nvim_create_augroup("PickersNativeLeave", { clear = true })
    local win, buf, at
    api.nvim_create_autocmd("InsertLeavePre", {
      group = leaving,
      once = true,
      callback = function()
        win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
        at = api.nvim_win_get_cursor(win)
      end,
    })
    api.nvim_create_autocmd("InsertLeave", {
      group = leaving,
      once = true,
      callback = function()
        if at and api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf then
          pcall(api.nvim_win_set_cursor, win, at)
        end
      end,
    })
    -- a prompt that opened meanwhile goes on in Insert mode: its end is none of ours
    vim.schedule(function()
      pcall(api.nvim_del_augroup_by_id, leaving)
    end)
  end

  local function on_closed()
    if closed then return end
    closed = true
    keep_origin_cursor()
    if last_view == view then last_view = nil end
    if prompt then open_views[prompt.winid] = nil end
    if results then open_views[results.winid] = nil end
    if preview_win then open_views[preview_win] = nil end
    if preview then preview.close() end
    if group then pcall(api.nvim_del_augroup_by_id, group) end
    session:close()
    if used then pcall(history.add, spec.source, last_query) end
    if spec.on_close then spec.on_close() end
  end

  ---Open the windows of the list in its layout.
  ---@return boolean ok
  local function mount()
    local pcfg = cfg.preview or {}
    local with_preview = spec.preview ~= nil and layout ~= "select"
    local body = { name = "results" }
    if with_preview and layout == "default" then
      local share = math.min(0.9, math.max(0.1, pcfg.width or 0.5))
      body =
        { cols = { { name = "results", width = 1 - share }, { name = "preview", width = share } } }
    end
    local rows = { { name = "prompt", height = 3 }, body }
    if cfg.prompt == "bottom" then rows = { rows[2], rows[1] } end
    if with_preview and layout == "vertical" then
      -- the preview on top: the prompt and its rows stay together below it
      local share = math.min(0.8, math.max(0.2, pcfg.height or 0.5))
      table.insert(rows, 1, { name = "preview", height = share })
    end
    local size = layout == "select" and (cfg.select or {}) or cfg
    mounted = mounted + 1
    local mine = mounted
    picker = kit_picker.open({
      spec = {
        width = size.width or (layout == "select" and 0.5 or 0.8),
        height = size.height or (layout == "select" and 0.4 or 0.6),
        gap = 0,
        rows = rows,
      },
      debounce = 0,
      -- the query is taken over on TextChanged below, at once: the list is filtered in slices anyway
      on_change = function() end,
      keys = keymap,
      on_close = function()
        -- windows a layout change put away are not the end of the list
        if mine == mounted then on_closed() end
      end,
    })
    if not picker then return false end
    prompt, results = picker.slots.prompt, picker.slots.results
    open_views[prompt.winid], open_views[results.winid] = view, view
    last_view = view

    api.nvim_set_option_value("filetype", "pickers_input", { buf = prompt.bufnr })
    api.nvim_set_option_value("filetype", "pickers_list", { buf = results.bufnr })
    api.nvim_set_option_value("wrap", false, { win = results.winid, scope = "local" })
    local slot = with_preview and picker.slots.preview or nil
    if slot then
      preview_win = slot.winid
      open_views[preview_win] = view
      api.nvim_set_option_value("filetype", "pickers_preview", { buf = slot.bufnr })
      api.nvim_set_option_value("wrap", false, { win = preview_win, scope = "local" })
      preview = require("pickers.native.preview").new(preview_win, pcfg)
    end
    if title then prompt:set_title(title) end

    -- ── mouse ──────────────────────────────────────────────────────────────────
    -- The focus stays in the prompt, and a key is looked up in the buffer that has the focus: so the clicks are
    -- bound there (and in the rows, should the focus get there) and ask where the pointer is. A click that is
    -- not on a row is passed on as it came. The right click is `pickers.preview_mouse`, as for every engine.
    if require("pickers.config").get().preview_mouse ~= false then
      ---@param lhs string
      ---@param fn fun(line: integer)
      ---@param desc string
      local function on_row(lhs, fn, desc)
        for _, buf in ipairs({ prompt.bufnr, results.bufnr }) do
          vim.keymap.set({ "n", "i" }, lhs, function()
            local line = view.pointed()
            if not line or closed then return lhs end
            vim.schedule(function()
              if closed then return end
              fn(line)
              if api.nvim_get_current_win() == results.winid then
                pcall(api.nvim_set_current_win, prompt.winid)
              end
            end)
            return ""
          end, {
            buffer = buf,
            expr = true,
            replace_keycodes = true,
            silent = true,
            desc = desc,
          })
        end
      end
      on_row("<LeftMouse>", function(line)
        view.select_line(line)
      end, "pickers: put the cursor on the clicked row")
      local resolved = require("pickers.keys").resolve().mouse_confirm
      for _, lhs in ipairs(resolved and resolved.lhs or {}) do
        on_row(lhs, function(line)
          if view.select_line(line) then view.confirm() end
        end, "pickers: choose the clicked row")
      end
      on_row("<ScrollWheelDown>", function()
        view.move(3)
      end, "pickers: move down the list")
      on_row("<ScrollWheelUp>", function()
        view.move(-3)
      end, "pickers: move up the list")
    end

    group = autocmd.group("pickers_native_" .. prompt.winid, true)
    autocmd.create({ "TextChangedI", "TextChanged" }, apply_query, {
      group = group,
      buffer = prompt.bufnr,
      record = false,
      desc = "pickers.native: the query changed",
    })
    autocmd.create({ "VimResized", "WinResized" }, request_redraw, {
      group = group,
      record = false,
      desc = "pickers.native: the list has another height",
    })

    -- A click into the rows or the preview takes the focus there with the prompt's Insert mode still on, and
    -- the maps of those windows (double click, a selection to copy) are Normal mode maps. kit.picker puts
    -- Insert mode back when the focus returns to the prompt.
    autocmd.create("WinEnter", function()
      last_view = view
    end, {
      group = group,
      buffer = prompt.bufnr,
      record = false,
      desc = "pickers.native: the list the cursor was in last",
    })
    for _, buf in ipairs({ results.bufnr, slot and slot.bufnr or nil }) do
      autocmd.create("WinEnter", function()
        last_view = view
        if api.nvim_get_mode().mode:find("^i") then vim.cmd("stopinsert") end
      end, {
        group = group,
        buffer = buf,
        record = false,
        desc = "pickers.native: the rows and the preview are read in Normal mode",
      })
    end
    return true
  end

  ---Put `text` into the prompt, the cursor behind it.
  ---@param text string
  local function set_prompt(text)
    api.nvim_buf_set_lines(prompt.bufnr, 0, -1, false, { text })
    pcall(api.nvim_win_set_cursor, prompt.winid, { 1, #text })
    if api.nvim_get_current_win() == prompt.winid then vim.cmd("startinsert!") end
  end

  ---The layout of the list.
  ---@return string
  function view.layout()
    return layout
  end

  ---Show the list in the layout `name`: new windows, the same rows, query, cursor and marks.
  ---@param name string  "default", "vertical" or "select".
  ---@return boolean changed
  function view.set_layout(name)
    if closed or not LAYOUTS[name] or name == layout then return false end
    apply_query()
    local typed = last_query
    local old, old_group = picker, group
    if prompt then open_views[prompt.winid] = nil end
    if results then open_views[results.winid] = nil end
    if preview_win then open_views[preview_win] = nil end
    if preview then preview.close() end
    preview, preview_win, previewed, counter_shown = nil, nil, nil, nil
    layout = name
    if old_group then pcall(api.nvim_del_augroup_by_id, old_group) end
    if not mount() then
      -- no room for it: the list is over
      mounted = mounted + 1
      pcall(old.close)
      closed = true
      session:close()
      if spec.on_close then spec.on_close() end
      return false
    end
    pcall(old.close)
    if typed ~= "" then set_prompt(typed) end
    redraw()
    return true
  end

  ---The next layout of `native.layouts` that shows this list differently.
  function view.next_layout()
    if closed then return end
    local order = type(cfg.layouts) == "table" and cfg.layouts
      or { "default", "vertical", "select" }
    local at = 0
    for i, name in ipairs(order) do
      if name == layout then at = i end
    end
    for step = 1, #order do
      local name = order[(at + step - 1) % #order + 1]
      -- without a preview, "vertical" is "default"
      local same = not spec.preview and name ~= "select" and layout ~= "select"
      if LAYOUTS[name] and name ~= layout and not same then
        view.set_layout(name)
        return
      end
    end
  end

  ---Step through what was typed into this source before: `delta` -1 is one query back, 1 one forward; past
  ---the newest the prompt has what the user typed again.
  ---@param delta integer
  function view.history(delta)
    if closed or not spec.source then return end
    past = past or history.load(spec.source)
    if #past == 0 then return end
    apply_query()
    if past_at == nil then past_typed = last_query end
    local at = (past_at or (#past + 1)) + delta
    if at < 1 then at = 1 end
    local text
    if at > #past then
      past_at, text = nil, past_typed
    else
      past_at, text = at, past[at]
    end
    past_text = text
    set_prompt(text)
    apply_query()
    if past_at == nil then past_text = nil end
  end

  if not mount() then
    session:close()
    return nil, "no_room"
  end

  for _, key in ipairs(spec.marked_keys or {}) do
    marks[key] = true
  end
  session:set_query(last_query)
  session:set_items(spec.items or {})
  if last_query ~= "" then set_prompt(last_query) end
  redraw()
  return view
end

return M
