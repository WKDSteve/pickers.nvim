---@module 'pickers.pick_provider'
---@brief pickers.nvim as the provider of `lib.nvim.pick`: the calls of its consumers are answered by the configured engine.
---@description
--- `setup()` registers this module (`M.register`). `lib.nvim.pick` then asks it
--- for `select`, `files`/`grep`/`smart`, `list` and `builtin`; every open call
--- ends once, with `on_select`/`on_choice` or `on_cancel`, and identity is the
--- item's position or its `key`, never its text.
---
--- Where the rows of a `list` are (`location`) is worked out by lib.nvim
--- (`lib.nvim.pick.engines.place`); the engines draw the preview from it and
--- bind their own keys for a split, a tab and the quickfix list to it. In a list
--- without places those keys of telescope and snacks say that there is no file.
--- With a lib.nvim that has no such module `location` counts for nothing.
---
--- `on_move` gets every row an engine puts its cursor on, nil for none; that the caller hears
--- of each one once, and of none after the end, is lib.nvim's part
--- (`lib.nvim.pick.move`).
---
--- What the engines cannot do, and what happens instead:
---   * A list is not redrawn in place: `set_items`, `append`, `set_title` and an
---     action with `close = false` close it and open it again, with the cursor on
---     the same key. Marks are gone after that, and `marked_keys` cannot preselect.
---   * A producer (`items = function(emit)`) is collected first; the list opens
---     on `emit(batch, true)` (or `handle.done()`).
---   * `text`, when given, is what the typed words are matched against. fzf
---     matches the shown text only, so on fzf-lua `text` counts without a
---     `format`, not beside one.
---   * A list with a key that is not a chord (a plain letter) is left to the
---     fallback, which serves it.
---   * A call that names its `engine` gets that one or none (`serves`); the
---     configured engine does not stand in.
---   * `builtin` with `on_confirm` is served for `git_branches` only, without it
---     the engine's own picker acts itself (and its dismissal is not reported).

local engines = require("pickers.engines")

local M = {}

---The name this plugin registers under.
M.NAME = "pickers"

---The engine the call names. A lib.nvim without `pick.serves` hands `engine` through without knowing it, and would
---not tell its caller that nobody answers: there the name counts for nothing, as before.
---@param opts table
---@return string|nil
local function named_engine(opts)
  if type(opts.engine) ~= "string" then return nil end
  return type(require("lib.nvim.pick").serves) == "function" and opts.engine or nil
end

---The engine that answers, set up; raises without one (`lib.nvim.pick` then uses its fallback).
---@param wanted? string  This one and no other.
---@return table mod
---@return string name
local function engine(wanted)
  if wanted then
    local named, why = engines.by_name(wanted)
    if not named then error(why or "unknown engine", 0) end
    engines.ensure_mouse()
    return named, wanted
  end
  local mod, name = engines.probe()
  if not mod or not name then error("no picker engine is installed") end
  engines.ensure_mouse()
  return mod, name
end

---One line of display text.
---@param text any
---@return string
local function flat(text)
  return (tostring(text):gsub("[\r\n\t]+", " "))
end

---Open a list on an engine. When nothing opened the engine says so with `false` and has told `on_cancel`, which is the
---one end of a call without a name. A named engine has to open or say why not: the error is that, and `lib.nvim.pick`
---runs no callback then.
---@param mod table
---@param wanted string|nil
---@param opts Pickers.PickItemOpts
local function open_items(mod, wanted, opts)
  -- the other engines put the title in the frame, fzf-lua in front of what is typed
  if wanted == "fzf-lua" then opts.prompt = opts.prompt .. "> " end
  local opened, why = mod.pick_item(opts)
  if wanted and opened == false then error(why or "nothing opened", 0) end
end

---The places of the rows of one opened list. nil with a lib.nvim that does not know them.
---@param location (fun(item: any): Lib.Pick.Location|nil)|nil
---@param rows Pickers.Item[]  `value` is the item
---@param title string
---@param leave Lib.Pick.Leave
---@return Pickers.Places|nil
local function places_of(location, rows, title, leave)
  local ok, place = pcall(require, "lib.nvim.pick.engines.place")
  if not ok then return nil end
  return {
    known = not not location,
    places = location and place.new(location, function(row)
      return rows[row].value
    end) or place.none(),
    text = function(row)
      return rows[row].text
    end,
    title = title,
    leave = leave,
  }
end

---Tell the caller that a key of the engine has opened the place of a row, then do that.
---@param on_cancel fun(how?: string)|nil
---@param how string
---@param run fun()|nil
local function tell_left(on_cancel, how, run)
  vim.schedule(function()
    require("lib.nvim.pick.engines.closing").after_terminal(function()
      if on_cancel then on_cancel(how) end
      if run then run() end
    end)
  end)
end

---@param items any[]
---@param opts Lib.Pick.SelectOpts
---@param on_choice fun(item: any|nil, idx: integer|nil)
local function select(items, opts, on_choice)
  if #items == 0 then
    vim.schedule(function()
      on_choice(nil, nil)
    end)
    return
  end
  local wanted = named_engine(opts)
  local mod = engine(wanted)
  local rows = {}
  for i, value in ipairs(items) do
    local text = opts.format_item and opts.format_item(value) or tostring(value)
    rows[i] = { text = flat(text), idx = i }
  end
  open_items(mod, wanted, {
    items = rows,
    prompt = opts.prompt or "Select:",
    places = places_of(nil, rows, opts.prompt or "Select:", function()
      return false
    end),
    cursor = opts.initial_index,
    on_select = function(row)
      on_choice(items[row.idx], row.idx)
    end,
    on_cancel = function()
      on_choice(nil, nil)
    end,
  })
end

---@param picked Pickers.Picked[]
---@return Lib.Pick.Selection
local function selection_of_files(picked)
  return { current = picked[1], marked = #picked > 1 and picked or {}, items = picked }
end

---What an engine call of `files`/`grep`/`smart` shares.
---@param opts Lib.Pick.FilesOpts
---@param prompt string
---@return Pickers.EngineOpts
local function find_opts(opts, prompt)
  local roots = {}
  for _, root in ipairs(opts.roots or {}) do
    roots[#roots + 1] = vim.fs.normalize(root, { expand_env = false })
  end
  if #roots == 0 then roots = { vim.fs.normalize(vim.uv.cwd() or ".", { expand_env = false }) } end
  local find = vim.deepcopy(require("pickers.config").get().find or {})
  if opts.hidden ~= nil then find.hidden = opts.hidden end
  return {
    roots = roots,
    prompt = opts.prompt or prompt,
    query = opts.query,
    find = find,
    on_pick = function(picked)
      if opts.on_select then opts.on_select(picked[1], selection_of_files(picked)) end
    end,
    on_cancel = opts.on_cancel,
  }
end

---The fd call that lists the files a glob names: like `lib.nvim.pick`'s own listing, a
---glob without `/` matches the file name, one with `/` a path below the root.
---@param glob string
---@param roots string[]
---@param hidden boolean|nil
---@return string[]
local function fd_glob_command(glob, roots, hidden)
  local fd = vim.fn.executable("fd") == 1 and "fd"
    or (vim.fn.executable("fdfind") == 1 and "fdfind")
  if not fd then error("a glob needs fd") end
  local argv = { fd, "--type", "f", "--color=never", "--exclude", ".git" }
  if hidden then argv[#argv + 1] = "--hidden" end
  if glob:find("/", 1, true) then
    argv[#argv + 1] = "--full-path"
    glob = "**/" .. glob
  end
  vim.list_extend(argv, { "--glob", glob })
  vim.list_extend(argv, roots)
  return argv
end

---@param opts Lib.Pick.FilesOpts
local function files(opts)
  local mod = engine()
  local call = find_opts(opts, "Files")
  if opts.glob and opts.glob ~= "" then
    call.find_command = fd_glob_command(opts.glob, call.roots, call.find.hidden)
  end
  mod.pick_files(call)
end

---@param opts Lib.Pick.FilesOpts
local function grep(opts)
  local mod = engine()
  local call = find_opts(opts, "Grep")
  if opts.glob and opts.glob ~= "" then call.additional_args = { "--glob", opts.glob } end
  mod.live_grep(call)
end

---@param opts Lib.Pick.FilesOpts
local function smart(opts)
  -- the smart core lists with fd's own flags only: a glob goes to the file picker
  if opts.glob and opts.glob ~= "" then return files(opts) end
  local mod = engine()
  if type(mod.smart) ~= "function" then error("the engine has no smart picker") end
  local call = find_opts(opts, "Smart")
  require("pickers.smart.search").prefetch(call.roots, call.find)
  mod.smart(call)
end

---The text a row shows: `format`, else `text`, else the item itself.
---@param item any
---@param opts Lib.Pick.ListOpts
---@return string text
---@return { [1]: string, [2]?: string }[]|nil chunks  The parts of the text, when one of them has a highlight.
local function display_of(item, opts)
  if opts.format then
    local got = opts.format(item)
    if type(got) == "table" then
      local parts, chunks, coloured = {}, {}, false
      for i, chunk in ipairs(got) do
        parts[i] = flat(chunk[1] or "")
        chunks[i] = { parts[i], chunk[2] }
        coloured = coloured or chunk[2] ~= nil
      end
      return table.concat(parts), coloured and chunks or nil
    end
    return flat(got)
  end
  if opts.text then return flat(opts.text(item)) end
  return flat(item)
end

---A row for `pick_item`. With both `format` and `text` the first is shown and the second is matched.
---@param item any
---@param opts Lib.Pick.ListOpts
---@return Pickers.Item
local function row_of(item, opts)
  local text, chunks = display_of(item, opts)
  local row = { text = text, chunks = chunks, value = item }
  if opts.format and opts.text then
    local ordinal = flat(opts.text(item))
    if ordinal ~= row.text then row.ordinal = ordinal end
  end
  return row
end

---The preview of a row for the engine: the description `opts.preview` returns, the lines it
---handed to `surface`, or what it drew into `surface.winid`/`surface.bufnr` itself.
---@param opts Lib.Pick.ListOpts
---@return (fun(row: table): Pickers.PreviewSpec|nil)|nil
local function preview_of(opts)
  if not opts.preview then return nil end
  return function(row)
    return {
      render = function(winid, bufnr)
        local drawn
        local surface = {
          winid = winid,
          bufnr = bufnr,
          set_lines = function(_, lines)
            drawn = lines
          end,
        }
        local ok, desc = pcall(opts.preview, row.value, surface)
        if not ok then return { lines = { "preview failed: " .. tostring(desc) } } end
        if type(desc) == "table" then return desc end
        if drawn then return { lines = drawn } end
        -- nothing to show and no window to have drawn into
        if not winid then return { lines = {} } end
        return nil
      end,
    }
  end
end

---@param opts Lib.Pick.ProviderListOpts
---@return Lib.Pick.Handle|nil
---@return string|nil reason
local function list(opts)
  -- every engine binds chords in the prompt only: a plain letter would be typed
  local names = {}
  for name, action in pairs(opts.actions or {}) do
    if type(action) == "table" and action.key and action.fn then
      if not action.key:match("^<[^<>]+>$") then
        return nil, action.key .. " is no key for a list that is typed in"
      end
      names[#names + 1] = name
    end
  end
  table.sort(names)
  local wanted = named_engine(opts)
  local mod, engine_name = engine(wanted)
  -- an engine with a list of its own redraws it in place (native)
  if type(mod.list) == "function" then return mod.list(opts) end

  local items = type(opts.items) == "table" and vim.list_slice(opts.items) or {}
  local title, query, cursor_key = opts.title, opts.query, opts.cursor_key
  local open, closed, generation = false, false, 0
  local leaving = false -- a choice or a key was accepted, the engine tells it in a moment
  local told = false -- `closed` by an answer or a dismissal, not by the caller
  local on_select, on_cancel = opts.on_select, opts.on_cancel -- of the round on the screen
  local back = nil ---@type { mine: integer, close: fun(), read?: fun(): string, rows?: Pickers.RowsReader }|nil  shown again, its round not begun
  local why_over = nil ---@type string|nil
  local streaming = type(opts.items) == "function"
  local render_queued, stop_stream, closer = false, nil, nil
  local cursor_asked = false -- `set_items` names the row the cursor goes to
  local typed = nil ---@type (fun(): string)|nil
  local on_rows = nil ---@type Pickers.RowsReader|nil  where the cursor and the marks are, of an engine that can say it
  ---@diagnostic disable-next-line: missing-fields
  local handle = {} ---@type Lib.Pick.Handle
  local render, again
  local mode = vim.api.nvim_get_mode().mode

  local function key_of(item)
    if item == nil then return nil end
    if opts.key then return opts.key(item) end
    return item
  end

  local function stop()
    if stop_stream then
      pcall(stop_stream)
      stop_stream = nil
    end
  end

  ---The engine has brought a list back that was over (`:Telescope resume`). Whether it can be answered again, lib.nvim
  ---knows: only one with places, and not one that its caller closed. Only once the end before has been told.
  local function next_round()
    local shown = back
    if not (shown and told) then return end
    back = nil
    if shown.mine ~= generation or type(opts.resumed) ~= "function" then return end
    local callbacks, why = opts.resumed()
    why_over = why
    if not callbacks then return end
    on_select, on_cancel = callbacks.on_select, callbacks.on_cancel
    closed, told, open, leaving = false, false, true, false
    closer, typed, on_rows = shown.close, shown.read, shown.rows
  end

  ---The round ends, by an answer or a dismissal.
  local function finish()
    closed, told, open, closer, typed, on_rows = true, true, false, nil, nil, nil
    stop()
    next_round()
  end

  ---The item under the cursor of the open list; nil also on fzf-lua, which is another process.
  ---@return any|nil
  local function current()
    if not (open and on_rows) then return nil end
    local row = on_rows.current()
    return row and row.value
  end

  ---Close the engine's list without any report.
  local function drop()
    local close, read = closer, typed
    if close and not cursor_asked then
      local ok, item = pcall(current)
      if ok and item ~= nil then cursor_key = key_of(item) end
    end
    cursor_asked = false
    closer, typed, on_rows, open = nil, nil, nil, false
    if close and read then
      -- the list is opened again with what the user has typed by now
      local ok, text = pcall(read)
      if ok and type(text) == "string" then query = text end
    end
    generation = generation + 1
    if close then pcall(close) end
  end

  local function finish_silently()
    closed = true
    stop()
    drop()
  end

  ---The values behind the rows an engine reported, cut to one without marks.
  ---@param env Pickers.ItemEnv|nil
  local function values_of(env)
    local out = {}
    for _, row in ipairs(env and env.items or {}) do
      out[#out + 1] = row.value
    end
    if opts.marks == false then out = { out[1] } end
    return out
  end

  ---@param values any[]
  ---@param env Pickers.ItemEnv|nil
  local function selection(values, env)
    return {
      current = values[1],
      marked = #values > 1 and values or {},
      items = values,
      query = env and env.query,
    }
  end

  ---@param action Lib.Pick.Action
  ---@param env Pickers.ItemEnv
  local function run_action(action, env)
    local sel = selection(values_of(env), env)
    open, closer, leaving = false, nil, false
    query = env.query
    cursor_key = key_of(sel.current) or cursor_key
    if action.close == false then
      action.fn(sel, handle)
      if not closed and not render_queued and not open then again() end
    else
      finish()
      action.fn(sel, handle)
    end
  end

  ---Whether a choice or a key comes from a list that is over. An engine can bring one back that was answered or
  ---dismissed (`:Telescope resume`): then the user is told. One that was replaced, or closed by its caller, is of a
  ---`generation` before.
  ---@param mine integer
  ---@return boolean
  local function ended_before(mine)
    if closed and mine == generation then
      local ok, closing = pcall(require, "lib.nvim.pick.engines.closing")
      if ok and closing.answered_before then closing.answered_before(why_over) end
    end
    return closed or mine ~= generation
  end

  render = function()
    render_queued = false
    -- new rows between the choice and its report must not open the list again over it
    if closed or leaving then return end
    drop()
    local mine, opened = generation, false
    local rows, cursor = {}, nil
    for i, item in ipairs(items) do
      rows[i] = row_of(item, opts)
      if cursor == nil and cursor_key ~= nil and key_of(item) == cursor_key then cursor = i end
    end
    local keys = {}
    for _, name in ipairs(names) do
      local action = opts.actions[name]
      keys[#keys + 1] = {
        key = action.key,
        desc = action.desc or name,
        run = function(env)
          if ended_before(mine) then return end
          run_action(action, env)
        end,
      }
    end
    open = true
    open_items(mod, wanted, {
      items = rows,
      prompt = title or "Items",
      query = query,
      cursor = cursor,
      multi = opts.marks ~= false,
      mark_key = opts.mark_key,
      preview = preview_of(opts),
      places = places_of(opts.location, rows, title or "Items", function(how, run)
        if ended_before(mine) then return false end
        local tell = on_cancel
        finish()
        tell_left(tell, how, run)
        return true
      end),
      keys = keys,
      on_move = opts.on_move and function(row)
        if not closed and mine == generation then opts.on_move(row and row.value) end
      end or nil,
      on_take = function()
        if mine == generation then leaving = true end
      end,
      still_wanted = function()
        return not closed and mine == generation
      end,
      on_open = function(close, read, brought_back, rows_reader)
        if opened then
          -- brought back by the engine: the user's to close, unless a new round begins. The end before is told by then
          if brought_back then
            back = { mine = mine, close = close, read = read, rows = rows_reader }
            vim.schedule(next_round)
          end
          return
        end
        opened = true
        if mine == generation then
          closer, typed, on_rows = close, read, rows_reader
        else
          close()
        end
      end,
      on_select = function(row, env)
        if ended_before(mine) then return end
        open, closer, leaving = false, nil, false
        local values = values_of(env)
        if #values == 0 then values = { row.value } end
        if opts.selectable and opts.selectable(values[1]) == false then
          cursor_key = key_of(values[1])
          query = env and env.query or query
          again()
          return
        end
        local answer = on_select
        finish()
        if answer then answer(values[1], selection(values, env)) end
      end,
      on_cancel = function()
        if closed or mine ~= generation then return end
        local tell = on_cancel
        finish()
        if tell then tell() end
      end,
    })
  end

  ---Open when the caller has its handle already. An engine that fails now ends the call as a dismissal: nobody else
  ---takes over.
  again = function()
    -- takes the windows of a list that opened by half with it; a lib.nvim without named engines has none of it
    local has_engines, lib_engines = pcall(require, "lib.nvim.pick.engines")
    local attempt = has_engines and lib_engines.attempt
      or function(_, open_now)
        return pcall(open_now)
      end
    local ok, err = attempt(mode, function()
      render()
      return true
    end)
    if ok or closed then return end
    closed, open, closer = true, false, nil
    generation = generation + 1
    stop()
    require("lib.nvim.notify")
      .create("[pickers]")
      .warn(("pick.list: %s did not open the list (%s)"):format(engine_name, tostring(err)))
    if on_cancel then on_cancel() end
  end

  ---Open (or open again) once the current event is over, however often asked.
  local function queue_render()
    if render_queued or closed then return end
    render_queued = true
    vim.schedule(function()
      if render_queued then again() end
    end)
  end

  function handle.set_items(new_items, o)
    if closed then return end
    items = vim.list_slice(new_items or {})
    if o and o.cursor_key ~= nil then
      cursor_key, cursor_asked = o.cursor_key, true
    end
    if open then queue_render() end
  end

  function handle.append(batch)
    if closed or type(batch) ~= "table" then return end
    vim.list_extend(items, batch)
    if open and #batch > 0 then queue_render() end
  end

  function handle.done()
    if not closed and streaming then
      streaming = false
      again()
    end
  end

  function handle.set_title(t)
    title = t
    if open then queue_render() end
  end

  function handle.current()
    return current()
  end

  function handle.marked()
    if not (open and on_rows) or opts.marks == false then return {} end
    return vim.tbl_map(function(row)
      return row.value
    end, on_rows.marked())
  end

  function handle.refresh()
    if open then queue_render() end
  end

  function handle.close()
    if closed then return end
    finish_silently()
  end

  function handle.is_closed()
    return closed
  end

  if streaming then
    local ok, got = pcall(opts.items, function(batch, last)
      handle.append(batch)
      if last then handle.done() end
    end)
    if not ok then
      require("lib.nvim.notify")
        .create("[pickers]")
        .error("pick.list: the items producer failed: " .. tostring(got))
      handle.done()
    elseif type(got) == "function" then
      if closed then
        pcall(got)
      else
        stop_stream = got
      end
    end
  else
    render()
  end
  return handle
end

-- ── builtins ─────────────────────────────────────────────────────────────────

---How `git_branches` of an engine reports the chosen branch name to `on_confirm`
---instead of checking it out.
---@type table<string, fun(on_confirm: fun(value: string, item: any), outcome: Pickers.Outcome): table>
local BRANCH_HOOKS = {
  snacks = function(on_confirm, outcome)
    return {
      confirm = function(picker, item)
        local branch = item and (item.branch or item.commit)
        if not branch then return end
        outcome.take()
        picker:close()
        vim.schedule(function()
          on_confirm(branch, item)
        end)
      end,
      on_close = outcome.closed,
    }
  end,
  telescope = function(on_confirm, outcome)
    return {
      attach_mappings = function(prompt_bufnr)
        local actions = require("telescope.actions")
        local state = require("telescope.actions.state")
        vim.api.nvim_create_autocmd("BufWipeout", {
          buffer = prompt_bufnr,
          once = true,
          callback = function()
            outcome.closed()
          end,
        })
        actions.select_default:replace(function()
          -- the picker's own selection: get_selected_entry() is one global for all pickers and still names the
          -- entry of the last one until this list is there
          local picker = state.get_current_picker(prompt_bufnr)
          local entry = picker and picker:get_selection()
          if not (entry and entry.value) then return end
          outcome.take()
          actions.close(prompt_bufnr)
          -- the cursor of the window behind and its mode are settled in the next step
          vim.schedule(function()
            on_confirm(entry.value, entry)
          end)
        end)
        return true
      end,
    }
  end,
  fzf = function(on_confirm, outcome)
    return {
      actions = {
        ["enter"] = function(selected)
          local line = selected and selected[1]
          if line then line = line:gsub("\27%[[%d;]*m", "") end
          -- "* branch", "  branch", "  remotes/origin/branch", "(HEAD detached at ...)"
          local branch = line and line:match("^[%*+]*%s*%(?([^%s)]+)")
          if not branch then return end
          outcome.take()
          require("pickers.engines.fzf").after_terminal(on_confirm)(branch, line)
        end,
      },
      winopts = { on_close = outcome.closed },
    }
  end,
}

---The option an engine's picker takes the initial prompt text in.
---@type table<string, string>
local QUERY_OPT = { snacks = "pattern", telescope = "default_text", fzf = "query" }

---@param name string
---@param opts Lib.Pick.BuiltinOpts
---@return boolean opened
local function builtin(name, opts)
  local builtins = require("pickers.builtins")
  local entry = builtins.REGISTRY[name]
  if not entry then return false end
  local mod, engine_name = engines.probe()
  if not mod or not engine_name or not entry[engine_name] then return false end

  local call = {}
  if name == "git_branches" and opts.on_confirm then
    local hook = BRANCH_HOOKS[engine_name]
    if not hook then return false end
    local outcome = require("pickers.engines.outcome").new(opts.on_cancel)
    call = hook(opts.on_confirm, outcome)
  elseif opts.on_confirm then
    -- an engine's own picker does not say what was chosen: the fallback serves it, if it can
    return false
  end
  if opts.query and opts.query ~= "" then call[QUERY_OPT[engine_name]] = opts.query end
  builtins.run(name, call, engine_name)
  return true
end

---Whether `list`/`select` can be answered by the very engine a caller names.
---@param name string
---@return boolean|nil  nil: no engine of this plugin, lib.nvim answers for it
---@return string|nil reason
local function serves(name)
  local mod, why = engines.by_name(name)
  if mod then return true, nil end
  if why then return false, why end
  return nil, nil
end

---The engine a consumer set to "auto" follows (`lib.nvim.pick.auto`).
---@return string|nil
local function chosen_engine()
  return engines.chosen()
end

---@param what string
---@return boolean
local function available(what)
  local mod, engine_name = engines.probe()
  if not mod then return false end
  -- fzf-lua draws its preview outside the editor
  if what == "preview_window" then return engine_name ~= "fzf" end
  local name = what:match("^builtin:(.+)$")
  if name then
    local entry = require("pickers.builtins").REGISTRY[name]
    return entry ~= nil and not not entry[engine_name]
  end
  return true
end

---@type Lib.Pick.Provider
M.provider = {
  select = select,
  files = files,
  grep = grep,
  smart = smart,
  list = list,
  builtin = builtin,
  available = available,
  serves = serves,
  engine = chosen_engine,
  location = true,
  on_move = true,
}

---Sign in as the provider of `lib.nvim.pick` (again: the earlier sign-in is replaced).
---@return boolean registered  false with a lib.nvim that has no `pick` yet
function M.register()
  local ok, pick = pcall(require, "lib.nvim.pick")
  if not ok or type(pick.register) ~= "function" then return false end
  pick.register(M.NAME, M.provider)
  return true
end

return M
