---@diagnostic disable: need-check-nil
-- pickers.nvim -- the provider of `lib.nvim.pick` (pickers.pick_provider): what each
-- call hands the engine and what it reports back, on a recording engine; plus the
-- fzf-lua adapter's extras on a stand-in (no framework, no network, no real picker;
-- the real engines are exercised by TESTS/sheets/pickers-provider-*.sheet.lua).
--
-- Run:
--   nvim -l TESTS/pick_provider_spec.lua

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(vim.fn.fnamemodify(this, ":p:h"), ":h")
vim.opt.runtimepath:append(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. tostring(detail)) or ""))
  end
end

local function pump()
  vim.wait(20, function()
    return false
  end)
end

local real_notify = vim.notify
---@diagnostic disable-next-line: duplicate-set-field
vim.notify = function() end

-- ── the recording engine ─────────────────────────────────────────────────────
local calls, closed_lists, prompt_text = {}, 0, ""
local engine = {}
for _, method in ipairs({ "pick_files", "live_grep", "smart" }) do
  engine[method] = function(opts)
    calls[#calls + 1] = { method = method, opts = opts }
  end
end
function engine.pick_item(opts)
  calls[#calls + 1] = { method = "pick_item", opts = opts }
  if opts.on_open then
    opts.on_open(function()
      closed_lists = closed_lists + 1
    end, function()
      return prompt_text
    end)
  end
end

local engines = require("pickers.engines")
local real_probe = engines.probe
local have_engine = true
engines.probe = function()
  if not have_engine then return nil, nil end
  return engine, "telescope"
end
engines.ensure_mouse = function() end

local function last()
  return calls[#calls]
end

local pick = require("lib.nvim.pick")
local provider = require("pickers.pick_provider")
check("register signs in", provider.register() == true)
check("the name is pickers", pick.available() == "pickers", pick.available())
check("register twice keeps one provider", provider.register() and pick.available() == "pickers")

-- ── select ──────────────────────────────────────────────────────────────────
do
  local got = {}
  local items = { "aa", "bb", "aa" }
  pick.select(items, {
    prompt = "P",
    format_item = function(v)
      return "row " .. v .. "\n2"
    end,
  }, function(item, idx)
    got[#got + 1] = { item, idx }
  end)
  local opts = last().opts
  check("select asks pick_item with the prompt", opts.prompt == "P" and #opts.items == 3)
  check("a row is one line", opts.items[1].text == "row aa 2", opts.items[1].text)
  opts.on_select(opts.items[3])
  check(
    "the third of two equal texts is reported with index 3",
    got[1][1] == "aa" and got[1][2] == 3
  )
  opts.on_select(opts.items[1])
  opts.on_cancel()
  check("on_choice once only", #got == 1)
end

do
  local got = {}
  pick.select({ "x" }, {}, function(item, idx)
    got[#got + 1] = { item, idx }
  end)
  last().opts.on_cancel()
  check("a dismissed select is (nil, nil)", #got == 1 and got[1][1] == nil and got[1][2] == nil)
  local n = #calls
  local empty = {}
  pick.select({}, {}, function(item)
    empty[#empty + 1] = item == nil
  end)
  pump()
  check("an empty select answers nil without a list", empty[1] == true and #calls == n)
end

-- ── files / grep / smart ────────────────────────────────────────────────────
do
  local chosen, cancelled = {}, 0
  local opts = {
    roots = { root },
    query = "ini",
    hidden = true,
    on_select = function(item, sel)
      chosen[#chosen + 1] = { item, sel }
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  }
  pick.files(opts)
  local call = last()
  check("files goes to pick_files", call.method == "pick_files")
  check(
    "root, query and hidden are passed",
    call.opts.roots[1] == vim.fs.normalize(root)
      and call.opts.query == "ini"
      and call.opts.find.hidden == true
  )
  call.opts.on_pick({ { file = "a" }, { file = "b" } })
  check(
    "on_select gets the first file and every picked one",
    #chosen == 1
      and chosen[1][1].file == "a"
      and #chosen[1][2].items == 2
      and #chosen[1][2].marked == 2
  )
  call.opts.on_cancel()
  check("no cancel after a choice", cancelled == 0)

  pick.grep({
    roots = { root },
    query = "q",
    glob = "*.lua",
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  call = last()
  check(
    "grep goes to live_grep with the glob for rg",
    call.method == "live_grep" and vim.deep_equal(call.opts.additional_args, { "--glob", "*.lua" })
  )
  call.opts.on_cancel()
  check("a dismissed grep reports on_cancel", cancelled == 1)

  pick.smart({ roots = { root } })
  check("smart goes to smart", last().method == "smart")

  if vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1 then
    pick.files({ roots = { root }, glob = "lua/*.lua" })
    local cmd = last().opts.find_command
    check(
      "a glob with a path becomes a full-path fd glob",
      cmd and vim.tbl_contains(cmd, "--full-path") and vim.tbl_contains(cmd, "**/lua/*.lua"),
      vim.inspect(cmd)
    )
  end
end

-- ── list ────────────────────────────────────────────────────────────────────
do
  local ran, selected, cancelled = {}, {}, 0
  local handle
  local n = #calls
  handle = pick.list({
    title = "Tasks",
    items = { { id = 1, t = "one" }, { id = 2, t = "two" } },
    key = function(v)
      return v.id
    end,
    text = function(v)
      return v.t
    end,
    cursor_key = 2,
    query = "q",
    actions = {
      mark = {
        key = "<M-d>",
        close = false,
        fn = function(sel)
          ran[#ran + 1] = sel.current.id
          ran.typed = sel.query
        end,
      },
      quit = {
        key = "<M-q>",
        fn = function(sel)
          ran[#ran + 1] = "quit " .. sel.current.id
        end,
      },
    },
    on_select = function(item)
      selected[#selected + 1] = item.id
    end,
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  check("list opens one pick_item", #calls == n + 1 and handle ~= nil)
  local opts = last().opts
  check(
    "the rows carry the text, the cursor is on the cursor_key",
    opts.items[2].text == "two" and opts.cursor == 2
  )
  check("marks and the query are on", opts.multi == true and opts.query == "q")

  local keys = {}
  for _, k in ipairs(opts.keys) do
    keys[k.key] = k.run
  end
  keys["<M-d>"]({ items = { opts.items[1] }, query = "typed" })
  check("an action with close=false gets the item", ran[1] == 1)
  check("and what was typed", ran.typed == "typed", ran.typed)
  local again = last().opts
  check(
    "and the list opens again with the query and the cursor",
    again ~= opts and again.query == "typed" and again.cursor == 1
  )

  n = #calls
  handle.set_items({ { id = 3, t = "three" } })
  pump()
  check("set_items reopens with the new rows", #calls == n + 1 and #last().opts.items == 1)
  check("the replaced list was closed silently", closed_lists >= 1)
  again.on_cancel()
  check("a replaced list's cancel is ignored", cancelled == 0)

  keys = {}
  for _, k in ipairs(last().opts.keys) do
    keys[k.key] = k.run
  end
  keys["<M-q>"]({ items = { last().opts.items[1] }, query = "" })
  check(
    "a closing action runs, with neither end reported",
    ran[#ran] == "quit 3" and #selected == 0 and cancelled == 0
  )
  check("the handle is closed", handle.is_closed())
end

-- shown and matched text of a row
do
  local function row(o)
    o.items = { { shown = "S", words = "W\n2" } }
    local h = pick.list(o)
    local got = last().opts.items[1]
    h.close()
    return got
  end
  local function shown(v)
    return { { v.shown } }
  end
  local function words(v)
    return v.words
  end
  local both = row({ format = shown, text = words })
  check(
    "format is shown, text is matched, on one line",
    both.text == "S" and both.ordinal == "W 2",
    vim.inspect(both)
  )
  local only_format, only_text = row({ format = shown }), row({ text = words })
  check("format alone is both", only_format.text == "S" and only_format.ordinal == nil)
  check("text alone is both", only_text.text == "W 2" and only_text.ordinal == nil)
  check("equal texts are one", row({ format = words, text = words }).ordinal == nil)

  -- the copy keys and the right-click menu name a row by what it shows
  local item = { text = "1 W", shown_text = "1 S", idx = 1, item = both }
  check(
    "snacks: a row without a file is named by its shown text",
    require("pickers.entry_actions.extract.snacks")(item) == "1 S"
  )
  local entry = { value = both, ordinal = both.ordinal, display = both.text }
  check(
    "telescope: so is one in the menu",
    require("pickers.preview_mouse_engines").telescope.item(entry).text == "S"
  )
end

do
  local cancelled = 0
  local h = pick.list({
    items = { "a" },
    on_cancel = function()
      cancelled = cancelled + 1
    end,
  })
  last().opts.on_cancel()
  check("a dismissed list reports on_cancel", cancelled == 1 and h.is_closed())
  last().opts.on_cancel()
  check("once", cancelled == 1)
end

do
  local n = #calls
  local emit_later
  local h = pick.list({
    items = function(emit)
      emit({ "a" })
      emit_later = emit
    end,
  })
  check("a producer is collected before the list opens", #calls == n)
  emit_later({ "b" }, true)
  check("and opens on the last batch", #calls == n + 1 and #last().opts.items == 2)
  h.close()
  check("handle.close closes the engine's list", closed_lists >= 2)
end

do
  local h = pick.list({ items = { "a" }, query = "first" })
  prompt_text = "typed"
  h.set_items({ "a", "b" })
  pump()
  check("set_items keeps what was typed", last().opts.query == "typed", last().opts.query)
  prompt_text = ""
  h.append({ "c" })
  pump()
  check("append too, also an emptied prompt", last().opts.query == "", last().opts.query)
  h.close()
end

-- an engine tells a choice or a key a step after it was accepted: new rows in between do not open the list over it
do
  local picked, pressed
  local h = pick.list({
    items = { "a" },
    actions = {
      stay = {
        key = "<M-r>",
        close = false,
        fn = function(sel)
          pressed = sel.current
        end,
      },
    },
    on_select = function(item)
      picked = item
    end,
  })
  local n, shut = #calls, closed_lists
  local first = last().opts
  h.set_items({ "a", "b" })
  first.on_take()
  pump()
  check("new rows wait for the key that was pressed", #calls == n and closed_lists == shut)
  first.keys[1].run({ items = { first.items[1] }, query = "" })
  check(
    "it is told, and the list comes back once, with them",
    pressed == "a" and #calls == n + 1 and #last().opts.items == 2
  )
  local again = last().opts
  h.append({ "c" })
  again.on_take()
  pump()
  again.on_select(again.items[2], { items = { again.items[2] }, query = "" })
  check(
    "nor do they take a choice away",
    picked == "b" and #calls == n + 1 and closed_lists == shut and h.is_closed()
  )
end

do
  local n = #calls
  local h = pick.list({ items = { "a" }, actions = { p = { key = "p", fn = function() end } } })
  check("a plain letter key leaves the list to the fallback", #calls == n and h ~= nil)
  h.close()
end

-- ── builtin / available ─────────────────────────────────────────────────────
do
  local ran = {}
  local builtins = require("pickers.builtins")
  local real_run = builtins.run
  builtins.run = function(name, call)
    ran[#ran + 1] = { name, call }
  end
  check("a builtin the engine has runs", pick.builtin("marks") == true and ran[1][1] == "marks")
  pick.builtin("lsp_references", { query = "abc" })
  check("the query goes in the engine's own option", ran[2][2].default_text == "abc")
  local n = #ran
  check(
    "on_confirm of another builtin is not served",
    pick.builtin("marks", { on_confirm = function() end }) == false
  )
  check("nor run", #ran == n)
  check(
    "git_branches takes on_confirm",
    pick.builtin("git_branches", { on_confirm = function() end }) == true
  )
  check("by replacing the default action", type(ran[#ran][2].attach_mappings) == "function")

  -- telescope's `get_selected_entry()` is one global for all pickers: the entry of the last one is still there before
  -- this list is
  local branch, selected, confirm
  package.loaded["telescope.actions"] = {
    close = function() end,
    select_default = {
      replace = function(_, fn)
        confirm = fn
      end,
    },
  }
  package.loaded["telescope.actions.state"] = {
    get_selected_entry = function()
      return { value = "last picker" }
    end,
    get_current_picker = function()
      return {
        get_selection = function()
          return selected
        end,
      }
    end,
  }
  pick.builtin("git_branches", {
    on_confirm = function(value)
      branch = value
    end,
  })
  local prompt = vim.api.nvim_create_buf(false, true)
  ran[#ran][2].attach_mappings(prompt)
  confirm()
  check("an early <CR> confirms no branch", branch == nil, branch)
  selected = { value = "main" }
  confirm()
  check("not told in the step that closes", branch == nil, branch)
  pump()
  check("with the list there it is the selected branch", branch == "main", branch)
  vim.api.nvim_buf_delete(prompt, { force = true })
  package.loaded["telescope.actions"], package.loaded["telescope.actions.state"] = nil, nil

  check("available names a builtin the engine lacks", pick.available("builtin:git_diff") == false)
  check("and one it has", pick.available("builtin:git_branches") == true)
  builtins.run = real_run
end

-- ── no engine ───────────────────────────────────────────────────────────────
do
  have_engine = false
  local n = #calls
  local got = 0
  pick.select({ "a" }, {}, function()
    got = got + 1
  end)
  pump()
  check("without an engine the fallback answers", #calls == n and pick.available("files") == true)
  check(
    "available is false for the provider's part only",
    provider.provider.available("files") == false
  )
  have_engine = true
  pcall(vim.cmd, "stopinsert")
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= "" then pcall(vim.api.nvim_win_close, w, true) end
  end
end

-- ── fzf-lua: dismissal, equal texts ─────────────────────────────────────────
do
  engines.probe = real_probe
  package.loaded["fzf-lua"] = {
    fzf_exec = function(lines, o)
      _G.fzf_call = { lines = lines, opts = o }
    end,
  }
  package.loaded["pickers.engines.fzf_version"] = {
    install = function()
      return false
    end,
  }
  local fzf = require("pickers.engines.fzf")
  local reported = {}
  fzf.pick_item({
    items = { "same", "same" },
    prompt = "p",
    cursor = 2,
    on_select = function(item)
      reported[#reported + 1] = item
    end,
    on_cancel = function()
      reported[#reported + 1] = "cancel"
    end,
  })
  local call = _G.fzf_call
  check("equal texts get a hidden index", call.lines[1] ~= call.lines[2], vim.inspect(call.lines))
  check("and only the text is shown", call.opts.fzf_opts["--with-nth"] == "1")
  check("the cursor is set", call.opts.keymap.fzf.load == "pos(2)")
  call.opts.winopts.on_close()
  call.opts.actions["default"]({ call.lines[2] })
  pump()
  check(
    "an action after the close is a choice, not a dismissal",
    reported[1] == "same" and #reported == 1
  )

  reported = {}
  fzf.pick_item({
    items = { "a" },
    prompt = "p",
    on_select = function() end,
    on_cancel = function()
      reported[#reported + 1] = "cancel"
    end,
  })
  _G.fzf_call.opts.winopts.on_close()
  pump()
  check("a close without an action is a dismissal", reported[1] == "cancel")

  -- the history of what was typed: only when the user has it on
  local function history_of()
    fzf.pick_item({ items = { "a" }, prompt = "p", on_select = function() end })
    return _G.fzf_call.opts.fzf_opts["--history"]
  end
  local dir = vim.fn.tempname()
  require("pickers.config").apply({ history = { enabled = false, dir = dir } })
  check("no history unless it is on", history_of() == nil, history_of())
  require("pickers.config").apply({ history = { enabled = true, dir = dir } })
  check("history when it is on", history_of() ~= nil)
  require("pickers.config").reset()
  vim.fn.delete(dir, "rf")
end

-- ── a call that names its engine ────────────────────────────────────────────
do
  local real_by_name, real_serves = engines.by_name, pick.serves
  local there = { ["fzf-lua"] = engine, telescope = engine, native = engine }
  local fails = false
  local real_pick_item = engine.pick_item
  engine.pick_item = function(opts)
    real_pick_item(opts)
    if fails then error("broken engine", 0) end
  end
  local reported = {}
  local function ask(more)
    reported = {}
    return vim.tbl_extend("force", {
      title = "T",
      items = { "a", "b" },
      on_select = function(item)
        reported[#reported + 1] = item
      end,
      on_cancel = function()
        reported[#reported + 1] = "cancel"
      end,
    }, more)
  end

  -- a lib.nvim without `pick.serves` knows no `engine` and cannot say "not served": the configured one answers
  engines.probe = function()
    return engine, "telescope"
  end
  pick.serves = nil
  engines.by_name = function()
    error("must not be asked", 0)
  end
  calls = {}
  provider.provider.list(ask({ engine = "nope" }))
  provider.provider.select({ "a" }, { engine = { "nope", "snacks" }, prompt = "P" }, function() end)
  check("an old lib.nvim: engine counts for nothing", #calls == 2, #calls)
  check("and the title stays as it is", calls[1] and calls[1].opts.prompt == "T")
  pick.serves = real_serves

  engines.by_name = function(name)
    if name == "snacks" then return nil, "snacks.nvim is not installed" end
    return there[name], nil
  end
  if type(real_serves) ~= "function" then
    print("  SKIP this lib.nvim has no pick.serves: a named engine")
  else
    engines.probe = function()
      error("the configured engine must not be asked", 0)
    end
    calls = {}
    check("a served engine", pick.serves("telescope") == true and pick.serves("native", "select"))
    local yes, why = pick.serves("snacks")
    check("one that is not here says why", yes == false and why:find("not installed", 1, true), why)
    local handle, reason = pick.list(ask({ engine = "snacks" }))
    check("is not served", handle == nil and #calls == 0, reason)
    check(
      "and the reason comes back",
      tostring(reason):find("snacks.nvim is not installed", 1, true)
    )
    pump()
    check("without a callback", #reported == 0)
    check("a name this plugin does not know is lib.nvim's", provider.provider.serves("kit") == nil)

    pick.list(ask({ engine = { "snacks", "fzf-lua" } }))
    check(
      "an order: the next one, title and prompt sign",
      last().opts.prompt == "T> ",
      last().opts.prompt
    )
    last().opts.on_select(last().opts.items[2], { items = { last().opts.items[2] } })
    last().opts.on_cancel()
    check("one end", vim.deep_equal(reported, { "b" }), vim.inspect(reported))
    pick.list(ask({ engine = "telescope" }))
    check("the title of another engine is bare", last().opts.prompt == "T", last().opts.prompt)
    last().opts.on_cancel()
    local opened = pick.select({ "x" }, { engine = "fzf-lua", prompt = "S" }, function() end)
    check("select, too", opened == true and last().opts.prompt == "S> ")

    calls = {}
    handle, reason = pick.list(ask({
      engine = "telescope",
      actions = { a = { key = "d", fn = function() end } },
    }))
    check("a plain letter: not served, and why", handle == nil and #calls == 0, reason)
    check("the reason names the key", tostring(reason):find("d is no key", 1, true), reason)

    fails = true
    handle, reason = pick.list(ask({ engine = { "telescope", "native" } }))
    check("an engine that fails is not served", handle == nil and #calls == 1, #calls)
    check("the reason is the error", tostring(reason):find("broken engine", 1, true), reason)
    last().opts.on_cancel()
    pump()
    check("and nothing is called, also later", #reported == 0, vim.inspect(reported))
    fails = false
    handle = pick.list(ask({ engine = "telescope" }))
    local first = last().opts
    fails = true
    handle.set_items({ "c" })
    pump()
    check("one that fails when it opens again: a dismissal", vim.deep_equal(reported, { "cancel" }))
    check("and the handle is closed", handle.is_closed() == true)
    first.on_cancel()
    last().opts.on_cancel()
    pump()
    check("once", #reported == 1, vim.inspect(reported))
    fails = false

    -- an engine that opened nothing returns false and why, and tells its dismissal in the next step
    engine.pick_item = function(opts)
      vim.schedule(opts.on_cancel)
      return false, "no room for it"
    end
    handle, reason = pick.list(ask({ engine = "fzf-lua" }))
    check("an engine that opened nothing is not served", handle == nil, reason)
    check("and says why", tostring(reason):find("no room for it", 1, true), reason)
    local opened_now, why_not = pick.select({ "x" }, { engine = "fzf-lua" }, function()
      reported[#reported + 1] = "choice"
    end)
    check("select, too", opened_now == false and tostring(why_not):find("no room for it", 1, true))
    pump()
    check("no callback of either", #reported == 0, vim.inspect(reported))
  end
  engine.pick_item, engines.by_name = real_pick_item, real_by_name

  -- the real lookup: nobody stands in
  if type(real_serves) == "function" then
    local lib_engines = require("lib.nvim.pick.engines")
    local missing = lib_engines.missing
    lib_engines.missing = function()
      return "gone"
    end
    local mod, why = engines.by_name("telescope")
    check("by_name: no other engine", mod == nil and why == "gone", why)
    mod, why = engines.by_name("fzf")
    check("by_name: the names of lib.nvim only", mod == nil and why == nil)
    lib_engines.missing = missing
    check("by_name: native", engines.by_name("native") == require("pickers.engines.native"))
  end
end

-- ── the engine a consumer set to "auto" follows ─────────────────────────────
do
  local config = require("pickers.config")
  local lib_engines = require("lib.nvim.pick.engines")
  local real_missing, real_serves, real_auto = lib_engines.missing, pick.serves, pick.auto
  local absent = {}
  lib_engines.missing = function(name)
    return absent[name] and (name .. " is not installed") or nil
  end
  local real_modules = {}
  for _, own in ipairs({ "telescope", "fzf", "snacks", "native" }) do
    local path = "pickers.engines." .. own
    real_modules[path] = package.loaded[path]
    package.loaded[path] = {
      available = function()
        return not absent[own]
      end,
    }
  end
  -- the answer must not ask lib.nvim for an order of its own: that one asks here again
  pick.serves = function()
    error("must not be asked", 0)
  end
  pick.auto = pick.serves

  local function chosen(set)
    config.reset()
    if set then config.apply({ engine = set }) end
    local engine_of = provider.provider.engine
    if type(engine_of) ~= "function" then return "no engine()" end
    local ok, name = pcall(engine_of)
    if not ok then return "raised: " .. tostring(name) end
    return tostring(name)
  end

  for set, name in pairs({
    telescope = "telescope",
    fzf = "fzf-lua",
    snacks = "snacks",
    native = "native",
  }) do
    check(("engine(): %s is %s"):format(set, name), chosen(set) == name, chosen(set))
  end
  check('engine(): nil for "auto"', chosen(nil) == "nil", chosen(nil))
  check("engine(): nil for one it does not have", chosen("nope") == "nil", chosen("nope"))
  absent = { telescope = true, ["fzf-lua"] = true, snacks = true, native = true }
  for _, set in ipairs({ "telescope", "fzf", "snacks", "native" }) do
    check(
      ("engine(): nil for %s that is not installed"):format(set),
      chosen(set) == "nil",
      chosen(set)
    )
  end
  absent = {}
  pick.serves, pick.auto = real_serves, real_auto

  if type(pick.auto) ~= "function" then
    print("  SKIP this lib.nvim has no pick.auto: the order of a consumer")
  else
    config.reset()
    config.apply({ engine = "snacks" })
    local order = pick.auto({ "telescope", "fzf-lua" })
    check(
      "pick.auto puts the configured engine first",
      table.concat(order, " ") == "snacks telescope fzf-lua",
      table.concat(order, " ")
    )
    config.reset()
    order = pick.auto({ "telescope", "fzf-lua" })
    check('and leaves the order for "auto"', table.concat(order, " ") == "telescope fzf-lua")
  end

  config.reset()
  lib_engines.missing = real_missing
  for path, mod in pairs(real_modules) do
    package.loaded[path] = mod
  end
  for _, own in ipairs({ "telescope", "fzf", "snacks", "native" }) do
    if not real_modules["pickers.engines." .. own] then
      package.loaded["pickers.engines." .. own] = nil
    end
  end
end

-- ── the places of rows (`location`) ─────────────────────────────────────────
do
  engines.probe = function()
    return engine, "telescope"
  end
  local ends = {}
  local function open(more)
    calls, ends = {}, {}
    return provider.provider.list(vim.tbl_extend("force", {
      items = { "a", "b" },
      location = function(item)
        return item == "b" and { file = "/nowhere/b.lua", lnum = 3 } or nil
      end,
      on_select = function(item)
        ends[#ends + 1] = "select " .. item
      end,
      on_cancel = function(how)
        ends[#ends + 1] = "cancel " .. tostring(how)
      end,
    }, more or {}))
  end
  local name = "lib.nvim.pick.engines.place"
  local has_places = pcall(require, name)

  -- a lib.nvim without places: the list is the one of before
  local loaded, preload = package.loaded[name], package.preload[name]
  package.loaded[name] = nil
  package.preload[name] = function()
    error("not in this lib.nvim", 0)
  end
  open()
  check("an old lib.nvim: no places", #calls == 1 and last().opts.places == nil)
  last().opts.on_select(last().opts.items[2])
  check("and the choice as before", vim.deep_equal(ends, { "select b" }), vim.inspect(ends))
  package.loaded[name], package.preload[name] = loaded, preload

  if not has_places then
    print("  SKIP this lib.nvim has no places of rows")
  else
    check("the provider says that it knows places", provider.provider.location == true)
    local handle = open()
    local call = last().opts
    check("the engine gets the places", call.places.known == true)
    check("by the position of the row", call.places.places.at(1) == nil)
    check("the file and the line", call.places.places.at(2).lnum == 3)
    check("the text of a row", call.places.text(2) == "b")
    local ran = 0
    local left = call.places.leave("vsplit", function()
      ends[#ends + 1] = "run"
      ran = ran + 1
    end)
    call.on_cancel()
    pump()
    check("a key that opens a place ends the call", left == true and handle.is_closed())
    check(
      "once, before the file is opened",
      vim.deep_equal(ends, { "cancel vsplit", "run" }),
      vim.inspect(ends)
    )
    local again = call.places.leave("vsplit", function()
      ran = ran + 1
    end)
    pump()
    check("a second one does and opens nothing", again == false and ran == 1 and #ends == 2)

    handle = open()
    local before = last().opts
    handle.set_items({ "b" })
    pump()
    check("after set_items: the places of the new rows", last().opts.places.places.at(1).lnum == 3)
    check("the list before is over", before.places.leave("split") == false)
    handle.close()

    open({ location = false })
    check("a list without places says so", last().opts.places.known == false)
    provider.provider.select({ "a" }, { prompt = "P" }, function() end)
    check("and a select", last().opts.places.known == false)
  end
end

-- ── a list that the engine brings back ───────────────────────────────────────
do
  local ends, asked, refused = {}, 0, nil
  ---@param resumed boolean  a lib.nvim that knows of rounds
  local function open(resumed)
    ends, asked = {}, 0
    local round = 1
    local function callbacks(n)
      return {
        on_select = function(item)
          ends[#ends + 1] = n .. " " .. item
        end,
        on_cancel = function(how)
          ends[#ends + 1] = n .. " cancel " .. tostring(how)
        end,
      }
    end
    local handle = provider.provider.list(vim.tbl_extend("force", {
      items = { "a", "b" },
      resumed = resumed and function()
        asked = asked + 1
        if refused then return nil, refused end
        round = round + 1
        return callbacks(round)
      end or nil,
    }, callbacks(1)))
    return handle, last().opts
  end
  local function back(call)
    call.on_open(function()
      closed_lists = closed_lists + 1
    end, nil, true)
    pump()
  end

  local handle, call = open(true)
  call.on_select(call.items[1])
  check("over", handle.is_closed())
  back(call)
  check("brought back: the list is open again", not handle.is_closed())
  call.on_cancel()
  call.on_cancel()
  call.on_select(call.items[2])
  back(call)
  call.on_select(call.items[2])
  call.on_select(call.items[1])
  check(
    "each round has one end",
    vim.deep_equal(ends, { "1 a", "2 cancel nil", "3 b" }),
    vim.inspect(ends)
  )
  back(call)
  local before = closed_lists
  handle.close()
  check("its handle closes the list on the screen", closed_lists == before + 1)
  back(call)
  check("closed by its caller: not asked about a round", asked == 3 and handle.is_closed())

  handle, call = open(true)
  call.on_open(function() end, nil, true)
  call.on_cancel()
  pump()
  check("the end before is told after the list is back", not handle.is_closed())
  call.on_select(call.items[1])
  check(
    "and the round begins behind it",
    vim.deep_equal(ends, { "1 cancel nil", "2 a" }),
    vim.inspect(ends)
  )

  handle, call = open(true)
  handle.set_items({ "c" })
  pump()
  back(call)
  call.on_select(call.items[1])
  check("a list that was replaced stays over", asked == 0 and #ends == 0)

  refused = "no way"
  handle, call = open(true)
  call.on_select(call.items[1])
  back(call)
  call.on_select(call.items[1])
  check("lib.nvim says no", handle.is_closed() and #ends == 1 and asked == 1)

  handle, call = open(false)
  call.on_select(call.items[1])
  back(call)
  call.on_select(call.items[1])
  check("a lib.nvim without rounds, or no places", handle.is_closed() and #ends == 1)

  local cancelled = 0
  local outcome = require("pickers.engines.outcome").new(function()
    cancelled = cancelled + 1
  end)
  check("a list that was never away is no new showing", outcome.again() == false)
  outcome.take()
  outcome.closed()
  check("one that went away is", outcome.again() == true)
  outcome.closed()
  check("and only once", outcome.again() == true and outcome.again() == false)
  pump()
  check("a dismissal belongs to its own showing", cancelled == 1, cancelled)
end

-- ── the entry actions on places ──────────────────────────────────────────────
do
  local place = require("pickers.entry_actions.place")
  local background = require("pickers.entry_actions.open_background")
  local real_run, got, closes, yes = background.run, {}, 0, nil
  background.run = function(path, o)
    got[#got + 1] = { path, o.win, o.pos }
    return true
  end
  local here = { file = "/x/a.lua", lnum = 3, col = 2 }
  local far = { file = "//nowhere-host/x/a.lua", host = "nowhere-host" }
  local ctx = {
    places = {
      at = function(row)
        return ({ here, far })[row]
      end,
      reach = function(_, run)
        yes = function()
          run(far)
        end
      end,
    },
    close = function()
      closes = closes + 1
    end,
  }
  local win = vim.api.nvim_get_current_win()
  place.background(ctx, 1, win)
  check(
    "a file on this computer is opened at its place, the list stays",
    vim.deep_equal(got, { { "/x/a.lua", win, { 3, 1 } } }) and closes == 0,
    vim.inspect(got)
  )
  if pcall(require, "lib.nvim.pick.engines.closing") then
    place.background(ctx, 2, win)
    pump()
    check("one on another computer is not, before a yes", #got == 1 and closes == 1 and yes)
    vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(false, true))
    yes()
    check("nor shown in a window that has gone on", #got == 2 and got[2][2] == nil)
  end
  ctx.places.reach = nil
  place.background(ctx, 2, win)
  place.background(ctx, 3, win)
  check("a lib.nvim that cannot ask, and a row that is nowhere", #got <= 2)
  background.run = real_run

  local copy = require("pickers.entry_actions.path_copy")
  local paths = { { foreign = [[\\nowhere-host\share\dir\a.lua]] }, { foreign = "//nowhere-host" } }
  local real_stat, looked = vim.uv.fs_stat, 0
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.uv.fs_stat = function(...)
    looked = looked + 1
    return real_stat(...)
  end
  local out = {}
  for _, fmt in ipairs(copy.FORMAT_ORDER) do
    out[fmt] = copy.build(fmt, paths)
  end
  vim.uv.fs_stat = real_stat
  local both = "//nowhere-host/share/dir/a.lua\n//nowhere-host"
  check("a path on another computer is copied by its text", vim.deep_equal(out, {
    absolute = both,
    env_rooted = both,
    buffer_relative = both,
    dirname = "//nowhere-host/share/dir\n//nowhere-host",
    markdown_link = "[a.lua](//nowhere-host/share/dir/a.lua)\n[nowhere-host](//nowhere-host)",
  }) and looked == 0, vim.inspect(out))
end

engines.probe = real_probe
vim.notify = real_notify
-- ── preview_window: fzf-lua draws its preview outside the editor ────────────
do
  local loader = require("pickers.engines")
  local probe = loader.probe
  for name, want in pairs({ fzf = false, snacks = true, telescope = true, native = true }) do
    loader.probe = function()
      return {}, name
    end
    check("preview_window of " .. name, provider.provider.available("preview_window") == want)
  end
  loader.probe = probe
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
