---@module 'pickers.engines.snacks'
---@brief snacks.nvim (Snacks.picker) adapter — implements the pickers engine interface.
---@see pickers.engines.fzf  (same interface)
---@description
--- Interface contract (all methods that pickers.nvim calls on an engine):
---   available()        → boolean
---   pick_files(opts)   → nil
---   live_grep(opts)    → nil
---   smart(opts)        → nil   (combined grep + find, the `smart` action)
---   pick_item(opts)    → nil   (used by repos / collection sources)
---   pick_dir(opts)     → nil   (used by folder source)
---
--- Snacks has no native raw-argv override for `files`/`grep` and no native
--- directory-picker source — both are handled here the same way
--- pickers.engines.telescope/fzf handle them: shell out to `fd` ourselves for
--- pick_dir, and build a custom finder via snacks' own proc() builder (the
--- same one files.lua/grep.lua use internally) for find_command.
---
--- `cfg.display.path_shorten` (see `pickers.config`'s `Pickers.DisplayConfig`)
--- is intentionally NOT wired here, unlike telescope/fzf-lua: snacks already
--- truncates the displayed path to fit the available column width by
--- default (`Snacks.picker.util.truncpath`, in its own formatter), so there
--- is nothing to opt into.
---
--- Image previews (`pickers.integrations.images`) are wired into every picker
--- here that lists files -- pick_files, smart, pick_item -- as a `preview`
--- function, which snacks resolves per call. `preview_fn()` returns nil
--- whenever the integration does not apply, and nil is the right value to
--- pass: an unset `preview` is what makes snacks use its own default.
--- pick_dir is left out on purpose (a directory is never an image entry).
--- PDF entries ride the same function; see the adapter for what changes when
--- the picture has to be made before it can be drawn.

local notify = require("lib.nvim.notify").create("[pickers.engines.snacks]")
local spawn_env = require("lib.nvim.cross.run.env")

local M = {}

-- The mouse in the preview and the result list is set up by `pickers.engines.load()`, for
-- every engine.

---@internal
---fd's executable name. Debian and Ubuntu ship it as `fdfind` because `fd` is
---taken by another package, so hard-coding `"fd"` makes the directory picker
---fail outright there. fzf-lua's own `files()` provider auto-detects this
---internally; these two engines shell out themselves and have to do it here.
---@return string|nil  "fd" | "fdfind" | nil
local function fd_exec()
  if vim.fn.executable("fd") == 1 then return "fd" end
  if vim.fn.executable("fdfind") == 1 then return "fdfind" end
  return nil
end

---Safely call a function; report errors via notify.
---@internal
---@param fn function
---@param opts table
local function safe_call(fn, opts)
  local ok, err = pcall(fn, opts)
  if not ok then notify.error("snacks error: " .. tostring(err)) end
end

---`title` for a picker: the prompt plus the legend of the two keys worth
---knowing first (`pickers.cheatsheet.hint`) -- snacks has no header slot of its
---own, but composes its window title from `title`. Unchanged when the legend is
---empty (`keys.enable = false`, both actions unbound).
---@internal
---@param prompt string|nil
---@return string|nil
local function titled(prompt)
  local ok, cheatsheet = pcall(require, "pickers.cheatsheet")
  local hint = ok and cheatsheet.hint("snacks") or ""
  if hint == "" then return prompt end
  return ((prompt and prompt ~= "") and (prompt .. "  ") or "") .. "(" .. hint .. ")"
end

---The image-preview function for this call, or nil when image previews do not
---apply (see `pickers.integrations.images`). Resolved per picker, not cached:
---the terminal, the configuration and images.nvim's own availability can all
---change between two pickers within a session.
---@internal
---@return (fun(ctx: table))|nil
local function preview_fn()
  return require("pickers.integrations.images.adapters.snacks").preview_fn()
end

---A `confirm` that does what snacks' own does (`actions.jump`: close, open, jump)
---and then reports the picked file. The item is read before the jump because a
---closing picker no longer answers `selected()`; the report is scheduled because
---`jump` re-schedules itself once when confirmed from insert mode.
---@internal
---@param on_select (fun(path: string))|nil
---@return (fun(picker: table, item: table, action: table))|nil
local function confirm_with(on_select)
  if type(on_select) ~= "function" then return nil end
  return function(picker, item, action)
    local items = picker:selected({ fallback = true })
    -- A multi-selection opens several files (or fills the quickfix list): there
    -- is no single picked file to report.
    local target = #items <= 1 and require("snacks.picker.util").path(items[1] or item) or nil
    require("snacks.picker.actions").jump(picker, item, action)
    if target then
      require("pickers.engines.report").call(
        on_select,
        vim.fs.normalize(target, { expand_env = false })
      )
    end
  end
end

---`confirm` that reports the marked rows (else the current one) to `on_pick`
---instead of opening them.
---@internal
---@param outcome Pickers.Outcome
---@param on_pick fun(items: Pickers.Picked[])
---@return fun(picker: table)
local function pick_confirm(outcome, on_pick)
  return function(picker)
    local util = require("snacks.picker.util")
    local out = {}
    for _, it in ipairs(picker:selected({ fallback = true })) do
      local path = util.path(it)
      if path then
        out[#out + 1] = {
          file = vim.fs.normalize(path, { expand_env = false }),
          lnum = it.pos and it.pos[1] or nil,
          col = it.pos and (it.pos[2] + 1) or nil,
          text = it.line,
        }
      end
    end
    if #out == 0 then return end
    outcome.take()
    require("pickers.engines.keep_cursor")()
    picker:close()
    vim.schedule(function()
      on_pick(out)
    end)
  end
end

---The `confirm`/`on_close` pair of a call with `on_pick`; otherwise the given
---`confirm` and `on_close` untouched.
---@internal
---@param opts Pickers.EngineOpts
---@param confirm function|nil
---@param on_close function|nil
---@return function|nil confirm
---@return function|nil on_close
local function outcome_hooks(opts, confirm, on_close)
  if type(opts.on_pick) ~= "function" then return confirm, on_close end
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel)
  return pick_confirm(outcome, opts.on_pick),
    function(...)
      if on_close then on_close(...) end
      outcome.closed()
    end
end

-- ── Public engine interface ───────────────────────────────────────────────────

---@return boolean
function M.available()
  local ok, picker = pcall(require, "snacks.picker")
  return ok and type(picker) == "table"
end

--- Initial prompt text for a picker, or nil: pickers.tabs carries the typed query
--- from one tab to the next through `opts.query`. Non-live pickers (files) keep it
--- in `pattern`, live ones (grep, smart) in `search` -- snacks shows whichever one
--- matches `live` in the input.
---@param query string|nil
---@return string|nil
local function initial_text(query)
  if type(query) == "string" and query ~= "" then return query end
  return nil
end

--- The `filter` option that matches `transform(typed text)` instead of the typed
--- text, or nil without a transform. The input keeps what was typed.
---@param transform (fun(pattern: string): string)|nil
---@return table|nil
local function query_filter(transform)
  if type(transform) ~= "function" then return nil end
  return {
    transform = function(_, filter)
      filter.pattern = transform(filter.pattern)
    end,
  }
end

---@param opts Pickers.EngineOpts
function M.pick_files(opts)
  local ok, Picker = pcall(require, "snacks.picker")
  if not ok then
    notify.error("snacks.picker unavailable")
    return
  end

  -- Custom find command (system source) — bypass the "files" source's own
  -- cmd-selection entirely via a custom finder, same proc() builder snacks'
  -- own files.lua uses internally.
  local confirm, on_close = outcome_hooks(opts, confirm_with(opts.on_select), nil)

  if opts.find_command then
    safe_call(Picker.pick, {
      source = "files",
      title = titled(opts.prompt),
      pattern = initial_text(opts.query),
      filter = query_filter(opts.transform_query),
      preview = preview_fn(),
      confirm = confirm,
      on_close = on_close,
      finder = function(_, ctx)
        return require("snacks.picker.source.proc").proc(
          ctx:opts({
            cmd = opts.find_command[1],
            args = vim.list_slice(opts.find_command, 2),
            ---@param item snacks.picker.finder.Item
            transform = function(item)
              item.cwd = opts.roots[1]
              item.file = item.text
            end,
          }),
          ctx
        )
      end,
    })
    return
  end

  local f = opts.find or {}
  local call_opts = {
    title = titled(opts.prompt),
    pattern = initial_text(opts.query),
    filter = query_filter(opts.transform_query),
    hidden = f.hidden,
    ignored = f.no_ignore,
    follow = f.follow,
    exclude = f.exclude,
    preview = preview_fn(),
    confirm = confirm,
    on_close = on_close,
  }

  if #opts.roots > 1 then
    call_opts.dirs = opts.roots
  else
    call_opts.cwd = opts.roots[1]
  end

  safe_call(Picker.files, call_opts)
end

---@param opts Pickers.EngineOpts
function M.live_grep(opts)
  local ok, Picker = pcall(require, "snacks.picker")
  if not ok then
    notify.error("snacks.picker unavailable")
    return
  end

  local extra = opts.additional_args or {}
  -- Same flags telescope/fzf pass; "-S" is redundant with grep's own
  -- always-on "--smart-case" but harmless.
  local args = { "--hidden", "--no-ignore-vcs", "-S" }
  for _, g in ipairs((opts.find or {}).exclude or {}) do
    args[#args + 1] = "-g"
    args[#args + 1] = "!" .. g
  end
  vim.list_extend(args, extra)

  local call_opts = { title = titled(opts.prompt), args = args, search = initial_text(opts.query) }
  call_opts.confirm, call_opts.on_close = outcome_hooks(opts, nil, nil)
  if #opts.roots > 1 then
    call_opts.dirs = opts.roots
  else
    call_opts.dirs = { opts.roots[1] }
  end

  safe_call(Picker.grep, call_opts)
end

---Combined grep + find-files picker (the `smart` action).
---
--- Implemented as a live picker with an async finder: on every prompt change
--- snacks calls the finder with the raw search text (`ctx.filter.search`); its
--- task starts the shared core (pickers.smart.query) as a job through one
--- `pickers.smart.live` runner, suspends (the editor goes on while rg/fd run)
--- and adds the already-merged, already-ranked list once the job is done. A new
--- prompt aborts the task, which cancels the job. Under `live = true` the
--- secondary matcher pattern is empty, so snacks preserves our order instead of
--- re-fuzzy-sorting — i.e. OUR relevance ranking is what the user sees. `format = "file"` renders file rows and grep rows
--- (file + line) natively; the default `jump` confirm opens item.file at pos.
---@param opts Pickers.EngineOpts
function M.smart(opts)
  local ok, Picker = pcall(require, "snacks.picker")
  if not ok then
    notify.error("snacks.picker unavailable")
    return
  end

  local live = require("pickers.smart.live").new(opts.core, {
    roots = opts.roots,
    find = opts.find,
    additional_args = opts.additional_args,
  })

  local confirm, on_close = outcome_hooks(opts, nil, function()
    live:cancel()
  end)

  safe_call(Picker.pick, {
    -- Not snacks' own `smart` source: it would bring its frecency (a sqlite database, on Windows a synchronous
    -- download of sqlite3.dll) and the preview of its several sources, which raises on rows without `source_id`.
    source = "pickers_smart",
    title = titled(opts.prompt or "Smart> "),
    live = true,
    search = initial_text(opts.query),
    format = "file",
    preview = preview_fn() or "file",
    multi = false,
    matcher = { sort_empty = false, frecency = false },
    finder = function(_, ctx)
      local search = ctx.filter.search or ""
      ---@async
      return function(add)
        local task = ctx.async
        local items, done = nil, false
        local token = live:run(search, function(result)
          items, done = result, true
          task:resume()
        end)
        -- snacks emits the abort of this task a step later, maybe after the next
        -- prompt's search started: stop only this task's own search.
        task:on("abort", function()
          live:cancel(token)
        end)
        while not done do
          task:suspend()
        end
        for _, it in ipairs(items or {}) do
          add({
            text = it.display,
            file = it.abspath,
            pos = it.lnum and { it.lnum, (it.col or 1) - 1 } or nil,
            line = it.text,
            score = it.score,
          })
        end
      end
    end,
    confirm = confirm,
    on_close = on_close,
  })
end

---A list was closed by its caller in this very step: its `:stopinsert` is still to come, and would hit the list that
---replaces it.
---@internal
local closing = false

---Start Insert mode in the prompt of a list that has replaced another one. Typed, and out of Insert mode first:
---`:startinsert` does nothing while the `:stopinsert` is on its way.
---@internal
---@param picker table
local function type_on(picker)
  vim.schedule(function()
    local input = picker.input and picker.input.win
    if input and input:valid() and vim.api.nvim_get_current_win() == input.win then
      vim.api.nvim_feedkeys(vim.keycode("<C-\\><C-n><Cmd>startinsert!<CR>"), "n", false)
    end
  end)
end

---Close the list of `Snacks.picker.select` that is open, before the next one opens. All of them are one source to
---snacks, and a second call for the source of an open list only closes that list: the new one would never appear, and
---its caller never hear of an end.
---@internal
---@param Picker table
---@return boolean closed
local function close_open_select(Picker)
  local open = Picker.get({ source = "select" })
  for _, picker in ipairs(open) do
    picker:close()
  end
  return #open > 0
end

---The actions of snacks that cannot do without a file.
---@internal
local NEEDS_FILE = { jump = true, edit = true, qflist = true, qflist_all = true, loclist = true }

---Pick one item from a list. Items may be plain strings (unchanged) or
---`Pickers.Item` tables `{ text, file? }`.
---
---No branching needed here, unlike the telescope/fzf adapters: `Picker.select`
---builds its internal finder entries via `setmetatable({}, { __index = item })`
---for table items (see snacks.picker.select), so `it.file` already resolves
---straight through to our `file` field — and snacks' own picker config
---defaults `preview` to `Snacks.picker.preview.file` whenever nothing else is
---set, which `select()` never overrides. A `file` field is previewed "for
---free"; items without one just get snacks' own graceful "no preview
---available" — the config's own existing default, not new behaviour from
---this change. `format_item` only needs to read `.text` off a table item
---instead of falling through to `tostring()`.
---@param opts Pickers.PickItemOpts
---@return false|nil opened  false: nothing opened, `on_cancel` is told
---@return string|nil reason
function M.pick_item(opts)
  local ok, Picker = pcall(require, "snacks.picker")
  if not ok then
    notify.error("snacks.picker unavailable")
    local outcome = require("pickers.engines.outcome")
    return outcome.not_opened(outcome.new(opts.on_cancel), "snacks.picker unavailable")
  end

  local preview = preview_fn()
  local snacks_opts = preview and { preview = preview } or nil

  -- Items with `previews` (or a preview callback): a preview that follows the
  -- current mode, and a key that switches it (see `pickers.preview_modes`).
  local pm = require("pickers.preview_modes")
  local modes = pm.new(opts)
  if modes then
    local keys = {}
    if modes.key then
      keys[pm.snacks_key(modes.key)] = {
        "pickers_toggle_preview_mode",
        mode = { "i", "n" },
        desc = "switch the preview mode",
      }
    end
    snacks_opts = {
      preview = function(ctx)
        -- `select` wraps every entry: the one that was passed in is `.item`.
        local spec = modes:spec(ctx.item.item)
        if spec and spec.render then
          ctx.preview:reset()
          spec = pm.render(
            spec,
            ctx.preview.win and ctx.preview.win.win,
            ctx.preview.win and ctx.preview.win.buf
          )
          if not spec then
            ctx.preview:set_title(modes:label())
            return
          end
        end
        if spec and spec.file then
          local proxy = setmetatable(
            { item = { file = spec.file, pos = spec.line and { spec.line, 0 } or nil } },
            { __index = ctx }
          )
          require("snacks.picker.preview").file(proxy)
          -- `preview:loc()` reads the position from the real picker item, not from the
          -- proxy, so the line is put in view here
          pm.show_line(ctx.preview.win and ctx.preview.win.win, spec.line)
          ctx.preview:set_title(modes:label())
          return
        end
        ctx.preview:reset()
        ctx.preview:set_lines((spec and spec.lines) or { "(no preview in this mode)" })
        if spec and spec.ft and spec.ft ~= "" then ctx.preview:highlight({ ft = spec.ft }) end
        -- a `lines` spec may carry a `line` too
        if spec then pm.show_line(ctx.preview.win and ctx.preview.win.win, spec.line) end
        ctx.preview:set_title(modes:label())
      end,
      actions = {
        pickers_toggle_preview_mode = function(picker)
          modes:toggle()
          picker.preview:refresh(picker)
        end,
      },
      win = { input = { keys = keys }, list = { keys = keys } },
      -- the `select` layout hides the preview by default; a feature made of previews shows it
      layout = { preset = "select", hidden = {} },
    }
  end

  local place_ctx, lib_snacks ---@type Lib.Pick.SnacksPlaces|nil, table|nil
  if opts.places then
    lib_snacks = require("lib.nvim.pick.engines.snacks")
    place_ctx = setmetatable({
      -- the position `select` gave the entry
      row = function(item)
        return item.idx
      end,
    }, { __index = opts.places })
    if opts.places.known and not opts.preview then
      snacks_opts = {
        preview = lib_snacks.place_preview(place_ctx),
        layout = { preset = "select", hidden = {} },
      }
    end
  end

  local again = closing
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel, opts.on_take)
  local on_screen ---@type table|nil  the list that is there now

  ---What a new list on the screen needs. Its `close` is the one place every way out goes through, `select`'s own
  ---choice included.
  local function take_up()
    if type(on_screen) ~= "table" or type(on_screen.close) ~= "function" then return end
    if opts.places then
      local shown = on_screen
      require("pickers.entry_actions.place").set(shown, {
        places = opts.places.places,
        close = function()
          shown:close()
        end,
      })
    end
    local close = on_screen.close
    on_screen.close = function(self, ...)
      if self.closed then return close(self, ...) end
      require("pickers.engines.keep_cursor")()
      local result = close(self, ...)
      -- after `close`, which takes the windows down in a scheduled step: `on_cancel` is scheduled too, and a list it
      -- opens must not meet the old one
      if opts.on_cancel then outcome.closed() end
      return result
    end
  end

  local placed = false
  ---@param back boolean|nil  the engine has brought the list back
  local function tell_open(back)
    if not opts.on_open then return end
    local shown = on_screen
    opts.on_open(
      function()
        outcome.take()
        if not shown then return end
        closing = true
        vim.schedule(function()
          closing = false
        end)
        shown:close()
      end,
      function()
        return shown.input:get()
      end,
      back,
      {
        current = function()
          -- snacks begins on its first row, before it is sent to `cursor`
          local item = placed and shown and not shown.closed and shown:current({ resolve = false })
          return item and opts.items[item.idx] or nil
        end,
        marked = function()
          local idxs = {}
          for _, item in ipairs(shown and not shown.closed and shown.list.selected or {}) do
            idxs[#idxs + 1] = item.idx
          end
          table.sort(idxs)
          return vim.tbl_map(function(idx)
            return opts.items[idx]
          end, idxs)
        end,
      }
    )
  end

  local function tell_row(shown)
    -- snacks tells its first row before the list is sent to `cursor`
    if not placed then return end
    require("lib.nvim.pick.engines.snacks").tell_row(shown, function(item)
      opts.on_move(item and opts.items[item.idx])
    end)
  end
  if opts.on_cancel or opts.on_open or opts.cursor or opts.on_move then
    snacks_opts = snacks_opts or {}
    -- an empty list must still open, or nothing would ever report it closed
    snacks_opts.show_empty = true
    snacks_opts.on_show = function(shown)
      if opts.cursor then shown.list:view(opts.cursor) end
      placed = true
      if opts.on_move then tell_row(shown) end
      if again then
        again = false -- `Snacks.picker.resume()` shows the same list later
        type_on(shown)
      end
      if on_screen and shown ~= on_screen then
        -- `Snacks.picker.resume()` makes a new one of the same options. `select` has told its end already
        on_screen = shown
        take_up()
        if opts.on_open and outcome.again() then tell_open(true) end
      end
    end
    if opts.on_move then snacks_opts.on_change = tell_row end
  end

  -- The extras of `pickers.items`: what was typed before, keys of the call, and
  -- `<CR>` on several marked rows. Callers that pass none of them get exactly
  -- the options above.
  -- `select`'s own confirm answers once and does nothing in a list that `Snacks.picker.resume()` brings back, which
  -- then cannot even be closed with <CR>: a caller that asks for every end (`on_cancel`) gets the one below.
  local own_confirm = opts.multi or opts.on_take or opts.on_cancel
  if opts.query or own_confirm or (opts.keys and #opts.keys > 0) then
    snacks_opts = snacks_opts or {}
    if opts.query and opts.query ~= "" then snacks_opts.pattern = opts.query end

    ---What a key or `<CR>` acts on (`Pickers.ItemEnv`). `select` wraps every
    ---entry and `picker:selected()` hands out copies, so an entry is found
    ---again by the position `select` gave it (`idx`), never by identity.
    ---@param picker table
    ---@return Pickers.ItemEnv
    local function env_of(picker)
      -- snacks lets rows be marked in every list; a call without `multi` did
      -- not ask for marks and acts on the row under the cursor
      local chosen = opts.multi and picker:selected({ fallback = true }) or { picker:current() }
      local idxs = {}
      for _, it in pairs(chosen) do
        if it and it.idx then idxs[#idxs + 1] = it.idx end
      end
      table.sort(idxs)
      local items = {}
      for i, idx in ipairs(idxs) do
        items[i] = opts.items[idx]
      end
      local filter = picker:filter()
      return { items = items, query = filter and filter.pattern or "" }
    end

    snacks_opts.actions = snacks_opts.actions or {}
    local bound = {}
    if opts.multi and opts.mark_key then
      bound[pm.snacks_key(opts.mark_key)] =
        { "select_and_next", mode = { "i", "n" }, desc = "mark the row" }
    end
    for i, key in ipairs(opts.keys or {}) do
      local name = "pickers_item_key_" .. i
      snacks_opts.actions[name] = function(picker)
        local env = env_of(picker)
        outcome.take()
        picker:close()
        -- after the close has settled, as `select` does for its own choice
        vim.schedule(function()
          key.run(env)
        end)
      end
      bound[pm.snacks_key(key.key)] = { name, mode = { "i", "n" }, desc = key.desc }
    end
    if next(bound) then
      snacks_opts.win = snacks_opts.win or {}
      for _, where in ipairs({ "input", "list" }) do
        snacks_opts.win[where] = snacks_opts.win[where] or {}
        snacks_opts.win[where].keys =
          vim.tbl_extend("force", snacks_opts.win[where].keys or {}, bound)
      end
    end
    if own_confirm then
      -- `select`'s own confirm reports the row under the cursor only, and says
      -- nothing before it does. This one reports the marked rows; `select` then sees a close without a choice
      -- and calls back with nil, which is ignored below.
      snacks_opts.actions.confirm = function(picker)
        local env = env_of(picker)
        if env.items[1] ~= nil then outcome.take() end
        picker:close()
        vim.schedule(function()
          if env.items[1] ~= nil then opts.on_select(env.items[1], opts.multi and env or nil) end
        end)
      end
    end
  end

  if place_ctx and lib_snacks then
    function place_ctx.close(picker)
      outcome.take()
      picker:close()
    end
    snacks_opts = snacks_opts or {}
    snacks_opts.actions = snacks_opts.actions or {}
    for name, action in pairs(lib_snacks.place_actions(place_ctx)) do
      -- without places a key for a split or a tab is <CR> to snacks
      if opts.places.known or NEEDS_FILE[name] then snacks_opts.actions[name] = action end
    end
  end

  for _, item in ipairs(opts.items) do
    if type(item) == "table" and item.ordinal then
      snacks_opts = snacks_opts or {}
      -- `select` matches the text it shows; the position in front of it is its own and stays
      snacks_opts.transform = function(it)
        local ordinal = type(it.item) == "table" and it.item.ordinal
        if ordinal then
          it.shown_text, it.text = it.text, it.idx .. " " .. ordinal
        end
      end
      break
    end
  end

  again = close_open_select(Picker) or again
  on_screen = Picker.select(opts.items, {
    prompt = opts.prompt,
    -- `drawn`: snacks draws the row and takes chunks; without it the text is matched
    format_item = function(item, drawn)
      if type(item) ~= "table" then return tostring(item) end
      if drawn and require("pickers.engines.chunks").spans(item) then
        return vim.deepcopy(item.chunks)
      end
      return item.text
    end,
    -- `select` builds its own picker options and merges `snacks` over them, so
    -- this is the only way in -- and the only key that may travel this way:
    -- `select`'s own `on_close` completes the vim.ui.select contract, and a
    -- merge would replace it rather than wrap it.
    snacks = snacks_opts,
  }, function(item)
    if item then
      outcome.take()
      opts.on_select(item)
    else
      outcome.closed()
    end
  end)
  take_up()
  tell_open()
end

---Open a directory picker. Snacks has no native dir source (neither do
---telescope/fzf — both shell out to `fd --type d` themselves); match that
---precedent, then hand the results to Snacks.picker.select.
---@param opts { prompt: string, cwd: string|nil, on_select: fun(path: string) }
function M.pick_dir(opts)
  local ok, Picker = pcall(require, "snacks.picker")
  if not ok then
    notify.error("snacks.picker unavailable")
    return
  end

  local fd = fd_exec()
  if not fd then
    notify.error("Neither 'fd' nor 'fdfind' found in PATH. Install fd-find.")
    return
  end

  local cwd = opts.cwd or vim.fn.getcwd()
  -- the folder is an argument of fd: a `.cmd` would hand it to cmd.exe, which runs what follows a `&`
  local refusal = require("pickers.smart.search").shim_refusal(fd, cwd, "a folder path")
  if refusal then
    notify.error(refusal)
    return
  end

  local sys_opts = spawn_env.apply({ text = true })
  vim.system(
    require("pickers.start_argv")(
      { fd, "--type", "d", "--hidden", "--follow", "--exclude", ".git", ".", cwd },
      { env = sys_opts.env }
    ),
    sys_opts,
    function(res)
      vim.schedule(function()
        -- a process a signal ended is `code = 0, signal = N` with a part of the folders
        if (res.signal or 0) ~= 0 then
          notify.error("fd was ended by signal " .. res.signal .. ": the folders are not complete")
          return
        end
        if res.code ~= 0 then
          notify.error("fd failed: " .. (res.stderr or "unknown error"))
          return
        end

        local dirs = {}
        for line in (res.stdout or ""):gmatch("[^\r\n]+") do
          -- fd prints absolute paths when its search path is absolute (it is: `cwd`),
          -- relative ones otherwise: only a relative line is joined onto `cwd`.
          local dir = vim.fn.isabsolutepath(line) == 1 and line or (cwd .. "/" .. line)
          dirs[#dirs + 1] = vim.fs.normalize(dir, { expand_env = false })
        end

        if #dirs == 0 then
          notify.warn("No subdirectories found")
          return
        end

        -- Pickers.Item-shaped table entries ({ text, file }), not bare
        -- strings: Snacks.picker.select() wraps every entry the same way
        -- regardless of what it "means" (`{ item = <original>, text = idx
        -- .." "..text }`), so a bare string here is indistinguishable, once
        -- wrapped, from pickers.sources.collection's non-path display-label
        -- lists that also flow through Picker.select via pick_item() --
        -- both would show up to entry_actions.extract.snacks as the exact
        -- same shape, with no way to tell "this string IS a path" from
        -- "this string is just a label" apart (see that module's own
        -- @description for the regression this caused and reverted). A
        -- `.file`-bearing table sidesteps the ambiguity entirely:
        -- extract.snacks already resolves `item.file`/nested `item.item.file`
        -- first, before ever falling back to a bare `item.item` string.
        local items = {}
        for _, d in ipairs(dirs) do
          items[#items + 1] = { text = d, file = d }
        end

        -- format_item: Snacks.picker.select() shows a table item through tostring()
        -- without it ("table: 0x..."), as vim.ui.select() does.
        local select_opts = {
          prompt = opts.prompt or "Folder> ",
          format_item = function(item)
            return item.text
          end,
        }
        if close_open_select(Picker) then
          local shown_before = false
          select_opts.snacks = {
            on_show = function(shown)
              if shown_before then return end -- `Snacks.picker.resume()` shows the same list later
              shown_before = true
              type_on(shown)
            end,
          }
        end
        Picker.select(items, select_opts, function(item)
          if item then opts.on_select(item.file) end
        end)
      end)
    end
  )
end

-- A folder that is really called `$NAME` is searched, previewed and opened as that one (pickers.engines.literal).
for _, name in ipairs({ "pick_files", "live_grep", "smart", "pick_item", "pick_dir" }) do
  local open = M[name]
  M[name] = function(...)
    require("pickers.engines.literal").install("snacks")
    return open(...)
  end
end

return M
