---@module 'pickers.engines.telescope'
---@brief telescope.nvim adapter — implements the pickers engine interface.
---@see pickers.engines.fzf  (same interface)
---@description
--- Image previews (`pickers.integrations.images`) are wired into the two
--- pickers here that preview plain files -- pick_files and pick_item -- by
--- swapping in the previewer from
--- `pickers.integrations.images.adapters.telescope`, which falls back to
--- telescope's own buffer previewer for everything that is not an image (or a
--- PDF page, which rides the same previewer).
--- `image_previewer()` returns nil whenever the integration does not apply, so
--- the previous previewer choice stands unchanged.
---
--- `smart` keeps `grep_previewer` regardless: its list interleaves file rows
--- with grep rows, and a grep row has to land on its matched line -- a
--- capability the image previewer would have to reimplement to hand back. An
--- image found through the smart action therefore still previews as bytes on
--- telescope; use the file picker (or snacks, which needs no such trade-off)
--- for browsing images. See docs/FEATURES/IMAGES.md.

local notify = require("lib.nvim.notify").create("[pickers.engines.telescope]")

local M = {}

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

-- ── Helpers ──────────────────────────────────────────────────────────────────

---Require multiple telescope sub-modules at once.
---@internal
---@return boolean ok, table builtin, table pickers, table finders, table conf, table actions, table state
local function load_telescope()
  local ok_b, builtin = pcall(require, "telescope.builtin")
  local ok_p, pickers = pcall(require, "telescope.pickers")
  local ok_f, finders = pcall(require, "telescope.finders")
  local ok_c, conf = pcall(require, "telescope.config")
  local ok_a, actions = pcall(require, "telescope.actions")
  local ok_s, state = pcall(require, "telescope.actions.state")
  local ok = ok_b and ok_p and ok_f and ok_c and ok_a and ok_s
  return ok, builtin, pickers, finders, conf, actions, state
end

---What is selected in the picker of `prompt_bufnr`, nil until its list is there.
---Not `state.get_selected_entry()`: that is one global for all pickers and still
---names the entry of the last one until then.
---@internal
---@param state table  telescope.actions.state
---@param prompt_bufnr integer
---@return table|nil entry
local function selected_entry(state, prompt_bufnr)
  local picker = state.get_current_picker(prompt_bufnr)
  return picker and picker:get_selection()
end

---Safely call a function; report errors via notify.
---@internal
---@param fn function
---@param opts table
local function safe_call(fn, opts)
  local ok, err = pcall(fn, opts)
  if not ok then notify.error("telescope error: " .. tostring(err)) end
end

---`results_title` hint pointing at the cheatsheet key ("<C-/> cheatsheet"),
---or nil when the action is disabled/unbound -- telescope has no separate
---header slot, but `results_title` sits right above the results list, is
---currently unused by every source in this file, and (unlike `prompt_title`,
---already `opts.prompt`) is free real estate for this.
---@internal
---@return string|nil
local function cheatsheet_hint()
  local ok, cheatsheet = pcall(require, "pickers.cheatsheet")
  if not ok then return nil end
  local hint = cheatsheet.hint("telescope")
  return hint ~= "" and hint or nil
end

---History opts for `call_opts.history`, or nil when history is disabled.
---Always the same value regardless of `fzf_scope` — see `pickers.history`
---@brief for why telescope has no per-call/per-scope history isolation.
---@internal
---@return table|nil
local function history_opts()
  local cfg = require("pickers.config").get()
  if not cfg.history.enabled then return nil end
  return require("pickers.history").telescope_opts(cfg)
end

---`path_display` opts for `find_files`/`live_grep`, or nil when the cosmetic
---"shorten long paths" toggle is off (the default). See `pickers.config`'s
---`Pickers.DisplayConfig`.
---@internal
---@return string[]|nil
local function path_display_opts()
  local cfg = require("pickers.config").get()
  if not (cfg.display and cfg.display.path_shorten) then return nil end
  return { "shorten" }
end

---The image-aware file previewer for this call, or nil when image previews do
---not apply (see `pickers.integrations.images`). Resolved per picker, like
---telescope's own previewers, which are per-picker stateful objects.
---@internal
---@return table|nil
local function image_previewer()
  return require("pickers.integrations.images.adapters.telescope").previewer()
end

-- ── Public engine interface ───────────────────────────────────────────────────

---@return boolean
function M.available()
  local ok = pcall(require, "telescope.builtin")
  return ok
end

---@internal
---Wrap an `attach_mappings` so `on_select(path)` runs after the default action
---has opened the file. `enhance` (not `replace`) on purpose: the default action
---keeps doing what it does -- multi-select, quickfix, `<C-x>` variants stay
---telescope's -- and only the picked entry is read in `pre`, before the picker
---closes. A multi-selection is not reported: it does not have "the" picked file.
---telescope drops every `enhance`/`replace` when the NEXT picker opens (not when
---this one closes, because `post` has to outlive the close), so this one stays
---registered until then -- harmless, its `chosen` is reset after every report.
---@param orig (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
---@param on_select (fun(path: string))|nil
---@param cwd string|nil  # Root the entry's relative name is against.
---@return (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
local function with_on_select(orig, on_select, cwd)
  if type(on_select) ~= "function" then return orig end
  return function(prompt_bufnr, map)
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")
    local report = require("pickers.engines.report")
    local chosen
    actions.select_default:enhance({
      pre = function()
        chosen = nil
        local picker = state.get_current_picker(prompt_bufnr)
        if picker and #picker:get_multi_selection() > 1 then return end
        -- telescope-selection: reports what telescope's own default action opens
        local entry = state.get_selected_entry()
        local name = entry and (entry.path or entry.filename or entry.value)
        if type(name) == "string" and name ~= "" then chosen = report.absolute(name, cwd) end
      end,
      post = function()
        local path = chosen
        chosen = nil
        if path then report.call(on_select, path) end
      end,
    })
    if orig then return orig(prompt_bufnr, map) end
    return true
  end
end

---Reports a dismissal of the picker whose prompt is `bufnr`.
---@internal
---@param bufnr integer
---@param outcome Pickers.Outcome
local function watch(bufnr, outcome)
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = bufnr,
    once = true,
    callback = function()
      outcome.closed()
    end,
  })
end

---`attach_mappings` of a call with `on_pick`: the default action reports the
---marked entries (else the current one) instead of opening them. Without
---`on_pick`, `orig` comes back untouched.
---@internal
---@param orig (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
---@param opts Pickers.EngineOpts
---@param cwd string|nil
---@return (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
local function with_on_pick(orig, opts, cwd)
  if type(opts.on_pick) ~= "function" then return orig end
  local outcome = require("pickers.engines.outcome").new(opts.on_cancel)
  return function(prompt_bufnr, map)
    local actions = require("telescope.actions")
    local state = require("telescope.actions.state")
    local report = require("pickers.engines.report")
    watch(prompt_bufnr, outcome)
    actions.select_default:replace(function()
      local picker = state.get_current_picker(prompt_bufnr)
      local entries = picker and picker:get_multi_selection() or {}
      if #entries == 0 then entries = { selected_entry(state, prompt_bufnr) } end
      local out = {}
      for _, entry in ipairs(entries) do
        local name = entry.path or entry.filename or entry.value
        if type(name) == "string" and name ~= "" then
          out[#out + 1] = {
            file = report.absolute(name, cwd),
            lnum = entry.lnum,
            col = entry.col,
            text = entry.text,
          }
        end
      end
      if #out == 0 then return end
      outcome.take()
      actions.close(prompt_bufnr)
      vim.schedule(function()
        opts.on_pick(out)
      end)
    end)
    if orig then return orig(prompt_bufnr, map) end
    return true
  end
end

---`attach_mappings` of a picker whose entries are opened by telescope itself.
---@internal
---@param orig (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
---@param opts Pickers.EngineOpts
---@param cwd string|nil
---@return fun(prompt_bufnr: integer, map: function): boolean|nil
local function file_mappings(orig, opts, cwd)
  return require("pickers.engines.literal").telescope_mappings(with_on_pick(orig, opts, cwd))
end

---@param opts Pickers.EngineOpts
function M.pick_files(opts)
  local ok, builtin = pcall(require, "telescope.builtin")
  if not ok then
    notify.error("telescope.builtin unavailable")
    return
  end

  local call_opts = {
    prompt_title = opts.prompt,
    results_title = cheatsheet_hint(),
    default_text = opts.query,
  }
  local transform = opts.transform_query
  if type(transform) == "function" then
    call_opts.on_input_filter_cb = function(prompt)
      return { prompt = transform(prompt) }
    end
  end

  if opts.find_command then
    -- Custom find command (system source) — it carries its own flags.
    call_opts.find_command = opts.find_command
    call_opts.cwd = opts.roots[1]
  else
    -- Apply user find flags (telescope find_files understands these natively).
    local f = opts.find or {}
    call_opts.hidden = f.hidden
    call_opts.no_ignore = f.no_ignore
    call_opts.follow = f.follow

    if #opts.roots > 1 then
      -- Multi-root: telescope supports search_dirs natively
      call_opts.search_dirs = opts.roots
    else
      call_opts.cwd = opts.roots[1]
    end
  end

  call_opts.attach_mappings = file_mappings(
    with_on_select(
      require("pickers.result_count").wrap_attach_mappings(nil),
      opts.on_select,
      call_opts.cwd
    ),
    opts,
    call_opts.cwd
  )
  call_opts.history = history_opts()
  call_opts.path_display = path_display_opts()
  -- nil leaves find_files' own default previewer in place: `pickers.new(opts,
  -- defaults)` only falls back to a default for keys the opts do not carry.
  call_opts.previewer = image_previewer()

  safe_call(builtin.find_files, call_opts)
end

---@param opts Pickers.EngineOpts
function M.live_grep(opts)
  local ok, builtin = pcall(require, "telescope.builtin")
  if not ok then
    notify.error("telescope.builtin unavailable")
    return
  end

  local extra = opts.additional_args or {}
  local exclude = (opts.find or {}).exclude or {}
  safe_call(builtin.live_grep, {
    prompt_title = opts.prompt,
    results_title = cheatsheet_hint(),
    search_dirs = opts.roots,
    default_text = opts.query,
    additional_args = function()
      local args = { "--hidden", "--no-ignore-vcs", "-S" }
      for _, g in ipairs(exclude) do
        args[#args + 1] = "-g"
        args[#args + 1] = "!" .. g
      end
      return vim.list_extend(args, extra)
    end,
    attach_mappings = file_mappings(
      require("pickers.result_count").wrap_attach_mappings(nil),
      opts,
      nil
    ),
    history = history_opts(),
    path_display = path_display_opts(),
  })
end

---Combined grep + find-files picker (the `smart` action).
---
--- A custom async finder starts the shared core (pickers.smart.query) as a job
--- on every prompt change, through one `pickers.smart.live` runner (debounced,
--- the newest prompt wins, the editor goes on while rg/fd run), and hands the
--- already-merged, already-ranked list to telescope once the job is done. The picker
--- is wired with `sorters.empty()` (constant score) so telescope preserves OUR
--- relevance order instead of re-sorting — the point of the smart action
--- is that a filename hit and a content hit interleave by relevance, which the
--- shared scorer, not telescope's fuzzy sorter, decides. grep_previewer jumps to
--- the matched line for grep rows and previews from the top for file rows.
---@param opts Pickers.EngineOpts
function M.smart(opts)
  local ok2, pickers = pcall(require, "telescope.pickers")
  local ok3, sorters = pcall(require, "telescope.sorters")
  local ok4, conf = pcall(require, "telescope.config")
  if not (ok2 and ok3 and ok4) then
    notify.error("telescope modules unavailable")
    return
  end

  local live = require("pickers.smart.live").new(opts.core, {
    roots = opts.roots,
    find = opts.find,
    additional_args = opts.additional_args,
  })
  ---@param it Pickers.Smart.Item
  local function entry_maker(it)
    return {
      value = it,
      display = it.display,
      ordinal = it.display,
      filename = it.abspath,
      lnum = it.lnum,
      col = it.col,
    }
  end
  -- Telescope calls a finder as `finder(prompt, process_result, process_complete)`
  -- and `finder:close()` when the picker closes; results of an older prompt are
  -- dropped by telescope itself (find id) and by the runner (newest wins).
  local finder = setmetatable({
    entry_maker = entry_maker,
    close = function()
      live:cancel()
    end,
  }, {
    __call = function(_, prompt, process_result, process_complete)
      live:run(prompt or "", function(items)
        if not items then return end
        for i, it in ipairs(items) do
          local entry = entry_maker(it)
          entry.index = i
          if process_result(entry) then return end
        end
        process_complete()
      end)
    end,
  })

  pickers
    .new({}, {
      prompt_title = opts.prompt or "Smart",
      default_text = opts.query,
      results_title = cheatsheet_hint(),
      finder = finder,
      sorter = sorters.empty(),
      previewer = conf.values.grep_previewer({}),
      attach_mappings = file_mappings(
        require("pickers.result_count").wrap_attach_mappings(nil),
        opts,
        nil
      ),
      history = history_opts(),
    })
    :find()
end

---Pick one item from a list. Items may be plain strings (unchanged, no
---previewer attached) or `Pickers.Item` tables `{ text, file? }` — when at
---least one carries `file`, entries get a `path` field and the SAME
---`conf.values.file_previewer({})` `pick_dir` below already uses, so preview
---is "free": native syntax highlighting/scrolling, nothing custom to
---maintain. With image previews available, the image-aware previewer takes
---its place — the same fallback for every non-image entry, one branch in
---front of it. `on_select` always receives back the exact original entry
---(string or table), via `entry.value` rather than telescope's `entry[1]` —
---the latter isn't guaranteed to equal the whole entry once a custom
---`entry_maker` is in play.
---A previewer that follows the current preview mode of `state` (see
---`pickers.preview_modes`): the file (and line) of the item in a mode that has
---one, the item's own lines otherwise. Telescope caches a preview buffer by
---name, so the mode is part of the name and switching back is instant.
---@internal
---@param state Pickers.PreviewModes
---@param conf table  telescope.config
---@return table previewer
local function modes_previewer(state, conf)
  local previewers = require("telescope.previewers")
  return previewers.new_buffer_previewer({
    title = "Preview",
    dyn_title = function()
      return state:label()
    end,
    get_buffer_by_name = function(_, entry)
      -- the entry's position, not its text: two entries may read the same
      -- no NUL in it: telescope asks `vim.filetype.match` about the name, which raises on 0.11 then
      return state:current() .. " " .. tostring(entry.index or entry.value.text)
    end,
    define_preview = function(self, entry)
      local spec = state:spec(entry.value)
      local bufnr, winid = self.state.bufnr, self.state.winid
      if spec and spec.render then
        vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {})
        spec = require("pickers.preview_modes").render(spec, winid, bufnr)
        if not spec then return end
      end
      if spec and spec.file then
        conf.values.buffer_previewer_maker(spec.file, bufnr, {
          bufname = self.state.bufname,
          winid = winid,
          callback = function()
            require("pickers.preview_modes").show_line(winid, spec.line)
          end,
        })
        return
      end
      vim.api.nvim_buf_set_lines(
        bufnr,
        0,
        -1,
        false,
        (spec and spec.lines) or { "(no preview in this mode)" }
      )
      -- a `lines` spec may carry a `line` too
      if spec then require("pickers.preview_modes").show_line(winid, spec.line) end
      if spec and spec.ft and spec.ft ~= "" then
        require("telescope.previewers.utils").highlighter(bufnr, spec.ft)
      end
    end,
  })
end

---The sorter of a list whose rows are matched against another text than the shown one (`Pickers.Item.ordinal`).
---Telescope marks the match in the shown text without asking whether it is there: fzy then marks a whole row that
---happens to be as long as the query. A row whose shown text does not match gets no marks.
---@param sorter table
---@return table
local function marks_only_matches(sorter)
  if type(sorter.highlighter) ~= "function" then return sorter end
  return setmetatable({
    highlighter = function(self, prompt, display)
      local ok, score = pcall(
        sorter.scoring_function,
        self,
        prompt,
        display,
        { ordinal = display, display = display, index = 1 },
        function(got)
          return got
        end,
        function()
          return -1
        end
      )
      if ok and score == -1 then return {} end
      return sorter.highlighter(self, prompt, display)
    end,
  }, { __index = sorter })
end

---Let a key of a call act at once. telescope binds its own keys, and those of the user's telescope setup, after
---`attach_mappings`: one that begins with this key (`<C-r><C-w>` for `<C-r>`) would make it wait for 'timeoutlen', and
---`nowait` does not count against a longer mapping of the same buffer. A key claimed with `false` is not bound.
---@internal
---@param map function  the `map` of `attach_mappings`
---@param key string
local function claim_longer(map, key)
  local function raw(lhs)
    return vim.api.nvim_replace_termcodes(lhs, true, true, true)
  end
  local short = raw(key)
  local values = require("telescope.config").values
  for _, bound in ipairs({ require("telescope.mappings").default_mappings, values.mappings or {} }) do
    for mode, keys in pairs(bound) do
      for lhs in pairs(keys) do
        local long = raw(lhs)
        if #long > #short and vim.startswith(long, short) then map(mode, lhs, false) end
      end
    end
  end
end

---How telescope draws a row whose parts have highlights.
---@internal
---@param it Pickers.Item
---@return (fun(): string, table[])|nil  nil: the plain text
local function coloured(it)
  local spans = require("pickers.engines.chunks").spans(it)
  if not spans then return nil end
  local marks = {}
  for i, span in ipairs(spans) do
    marks[i] = { { span[1], span[2] }, span[3] }
  end
  return function()
    return it.text, marks
  end
end

---Tell the caller of a list, one step after `actions.close`: telescope moves the cursor of the window behind the list
---ahead of the end of Insert mode, which only comes with the next step. A caller that reads the cursor or starts Insert
---mode sooner gets the wrong place. The other engines wait as well.
---@param fn function
---@param ... any  Read before the close: the prompt is gone when `fn` runs.
local function after_close(fn, ...)
  local args, n = { ... }, select("#", ...)
  vim.schedule(function()
    fn(unpack(args, 1, n))
  end)
end

---@param opts Pickers.PickItemOpts
---@return false|nil opened  false: nothing opened, `on_cancel` is told
---@return string|nil reason
function M.pick_item(opts)
  local ok, _, pickers, finders, conf, actions, action_state
  ok, _, pickers, finders, conf, actions, action_state = load_telescope()
  if not ok then
    notify.error("telescope modules unavailable")
    local outcome = require("pickers.engines.outcome")
    return outcome.not_opened(outcome.new(opts.on_cancel), "telescope modules unavailable")
  end

  ---The items of marked entries, in the order of the list.
  ---@param marked table[]
  ---@return any[]
  local function in_order(marked)
    table.sort(marked, function(a, b)
      return (a.index or 0) < (b.index or 0)
    end)
    return vim.tbl_map(function(entry)
      return entry.value
    end, marked)
  end

  ---What a key or `<CR>` acts on (`Pickers.ItemEnv`): the marked entries in the
  ---order of the list, else the one under the cursor; and what was typed. Read
  ---before the picker closes.
  ---@param bufnr integer
  ---@return Pickers.ItemEnv
  local function env_of(bufnr)
    -- telescope lets rows be marked in every list; a call without `multi` did
    -- not ask for marks and acts on the row under the cursor
    local picker = action_state.get_current_picker(bufnr)
    local items = in_order(opts.multi and picker and picker:get_multi_selection() or {})
    if #items == 0 then
      local sel = selected_entry(action_state, bufnr)
      if sel then items[1] = sel.value end
    end
    return { items = items, query = picker and picker:_get_prompt() or "" }
  end

  local has_preview = false
  for _, it in ipairs(opts.items) do
    if type(it) == "table" and it.file then
      has_preview = true
      break
    end
  end
  local sorter = conf.values.generic_sorter({})
  for _, it in ipairs(opts.items) do
    if type(it) == "table" and it.ordinal then
      sorter = marks_only_matches(sorter)
      break
    end
  end
  -- Items with `previews` get switchable previews instead of the file-only one.
  local modes = require("pickers.preview_modes").new(opts)

  local outcome = require("pickers.engines.outcome").new(opts.on_cancel, opts.on_take)
  local shown = false

  local lib_telescope = opts.places and require("lib.nvim.pick.engines.telescope")
  ---@param prompt integer|nil
  ---@return Lib.Pick.TelescopePlaces
  local function places_for(prompt)
    return setmetatable({
      row = function(entry)
        return entry.index
      end,
      close = function()
        outcome.take()
        actions.close(prompt)
      end,
    }, { __index = opts.places })
  end
  local place_previewer = opts.places
    and opts.places.known
    and not opts.preview
    and lib_telescope.place_previewer(places_for())

  pickers
    .new({}, {
      prompt_title = opts.prompt,
      default_text = opts.query,
      default_selection_index = opts.cursor,
      results_title = cheatsheet_hint(),
      finder = finders.new_table({
        results = opts.items,
        entry_maker = function(it)
          if type(it) == "table" then
            return {
              value = it,
              display = coloured(it) or it.text,
              ordinal = it.ordinal or it.text,
              path = it.file,
            }
          end
          return { value = it, display = it, ordinal = it }
        end,
      }),
      sorter = sorter,
      previewer = place_previewer
        or modes and modes_previewer(modes, conf)
        or (has_preview and (image_previewer() or conf.values.file_previewer({})) or false),
      history = history_opts(),
      attach_mappings = require("pickers.result_count").wrap_attach_mappings(function(prompt, map)
        -- `:Telescope resume` asks for the mappings once more
        local again = shown and opts.on_open ~= nil and outcome.again()
        shown = true
        if opts.on_cancel then watch(prompt, outcome) end
        if opts.on_open then
          opts.on_open(
            function()
              outcome.take()
              if vim.api.nvim_buf_is_valid(prompt) then actions.close(prompt) end
            end,
            function()
              return action_state.get_current_picker(prompt):_get_prompt()
            end,
            again,
            {
              current = function()
                local picker = action_state.get_current_picker(prompt)
                local entry = picker and picker:get_selection()
                return entry and entry.value
              end,
              marked = function()
                local picker = action_state.get_current_picker(prompt)
                return in_order(picker and picker:get_multi_selection() or {})
              end,
            }
          )
        end
        actions.select_default:replace(function(bufnr)
          if opts.multi then
            -- the marked entries, else the current one: the same set a key gets
            local env = env_of(bufnr)
            if env.items[1] ~= nil then outcome.take() end
            actions.close(bufnr)
            if env.items[1] ~= nil then after_close(opts.on_select, env.items[1], env) end
            return
          end
          local sel = selected_entry(action_state, bufnr)
          if sel then outcome.take() end
          actions.close(bufnr)
          if sel then after_close(opts.on_select, sel.value) end
        end)
        if opts.on_move then
          require("lib.nvim.pick.engines.telescope").on_move(prompt, function(entry)
            opts.on_move(entry and entry.value)
          end)
        end
        if opts.places then
          lib_telescope.place_actions(prompt, places_for(prompt))
          require("pickers.entry_actions.place").set(prompt, {
            places = opts.places.places,
            close = function()
              actions.close(prompt)
            end,
          })
        end
        if map then
          if opts.multi and opts.mark_key then
            map({ "i", "n" }, opts.mark_key, function(prompt_bufnr)
              actions.toggle_selection(prompt_bufnr)
              actions.move_selection_worse(prompt_bufnr)
            end, { desc = "mark the row", nowait = true })
            claim_longer(map, opts.mark_key)
          end
          for _, key in ipairs(opts.keys or {}) do
            map({ "i", "n" }, key.key, function(prompt_bufnr)
              local env = env_of(prompt_bufnr)
              outcome.take()
              actions.close(prompt_bufnr)
              after_close(key.run, env)
            end, { desc = key.desc, nowait = true })
            claim_longer(map, key.key)
          end
        end
        if modes and modes.key and map then
          map({ "i", "n" }, modes.key, function(prompt_bufnr)
            modes:toggle()
            local picker = action_state.get_current_picker(prompt_bufnr)
            if picker then
              -- `dyn_title` is only honoured with telescope's `dynamic_preview_title`
              if picker.preview_border and picker.preview_border.change_title then
                pcall(picker.preview_border.change_title, picker.preview_border, modes:label())
              end
              picker:refresh_previewer()
            end
          end, { desc = "switch the preview mode" })
        end
        return true
      end),
    })
    :find()
end

---Open a directory picker.
---@param opts { prompt: string, cwd: string|nil, on_select: fun(path: string) }
function M.pick_dir(opts)
  local ok, _, pickers, finders, conf, actions, action_state
  ok, _, pickers, finders, conf, actions, action_state = load_telescope()
  if not ok then
    notify.error("telescope modules unavailable")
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

  pickers
    .new({}, {
      prompt_title = opts.prompt or "Folder",
      results_title = cheatsheet_hint(),
      finder = finders.new_oneshot_job(
        { fd, "--type", "d", "--hidden", "--follow", "--exclude", ".git", ".", cwd },
        {
          entry_maker = function(entry)
            return {
              value = entry,
              display = entry,
              ordinal = entry,
              -- fd prints absolute paths when its search path is absolute (`cwd` is)
              path = require("pickers.engines.report").absolute(entry, cwd),
            }
          end,
        }
      ),
      sorter = conf.values.file_sorter({}),
      previewer = conf.values.file_previewer({}),
      history = history_opts(),
      attach_mappings = require("pickers.result_count").wrap_attach_mappings(function(_, _map)
        actions.select_default:replace(function(bufnr)
          local sel = selected_entry(action_state, bufnr)
          actions.close(bufnr)
          if sel then
            opts.on_select(
              vim.fs.normalize(sel.path or sel.value or sel[1], { expand_env = false })
            )
          end
        end)
        return true
      end),
    })
    :find()
end

-- A folder that is really called `$NAME` is searched, previewed and opened as that one (pickers.engines.literal).
for _, name in ipairs({ "pick_files", "live_grep", "smart", "pick_item", "pick_dir" }) do
  local open = M[name]
  M[name] = function(...)
    require("pickers.engines.literal").install("telescope")
    return open(...)
  end
end

return M
