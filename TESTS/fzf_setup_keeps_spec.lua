-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- what the user set in `fzf-lua.setup()` is still there after `pickers.setup()`
-- (pickers.engines.fzf_setup), and without a `setup()` of theirs fzf-lua still gets its profile `default`. Runs the REAL fzf-lua: its `setup()` is what this is about. No picker is
-- opened and no program is started (the version lookup is a stand-in).
--
-- Run:
--   nvim -l TESTS/fzf_setup_keeps_spec.lua
--
-- fzf-lua is looked for in $FZF_LUA_DIR, .deps/, beside the repository and in lazy.nvim's directory.

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.fnamemodify(this, ":p:h"), ":h"))
vim.opt.runtimepath:prepend(root)

local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
for _, dir in ipairs({ vim.env.LIB_NVIM_DIR, vim.env.LIB_NVIM_PATH, root .. "/.deps/lib.nvim" }) do
  if dir and vim.fn.isdirectory(dir) == 1 then
    lib = dir
    break
  end
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

---@return string|nil
local function fzf_lua_dir()
  local places = {
    vim.env.FZF_LUA_DIR or "",
    root .. "/.deps/fzf-lua",
    vim.fn.fnamemodify(root, ":h") .. "/fzf-lua",
    vim.fs.normalize(vim.fn.stdpath("data")) .. "/lazy/fzf-lua",
    vim.tbl_get(vim.g.pickers_sheets_deps or {}, "fzf-lua") or "",
  }
  for _, dir in ipairs(places) do
    if dir ~= "" and vim.fn.isdirectory(dir .. "/lua/fzf-lua") == 1 then return dir end
  end
  return nil
end

local found = fzf_lua_dir()
if not found then
  print("n/a  fzf-lua is not to be found")
  return
end
vim.opt.runtimepath:append(vim.fs.normalize(found))

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail ~= nil and ("  → " .. vim.inspect(detail)) or ""))
  end
end

package.loaded["pickers.engines.fzf_version"] = { install = function() end }
local fzf = require("fzf-lua")
local config = require("fzf-lua.config")

local DOWN = "preview-page-down"
local history = vim.fs.normalize(vim.fn.tempname())

---A fresh `pickers.setup()`, as in a new session (the modules of pickers.nvim forget what they wrote).
---@param opts table|nil
---@param again boolean|nil  a second call of the same session
local function pickers_setup(opts, again)
  if not again then
    for name in pairs(package.loaded) do
      if name:match("^pickers") and name ~= "pickers.engines.fzf_version" then
        package.loaded[name] = nil
      end
    end
  end
  opts = vim.tbl_deep_extend("keep", opts or {}, { history = { dir = history } })
  require("pickers").setup(opts)
end

---What fzf-lua holds, a setting by its dotted name.
local function held(path)
  return vim.tbl_get(config.setup_opts, unpack(vim.split(path, ".", { plain = true })))
end

---The settings of `before` that are not the same any more.
local function lost(before)
  local out = {}
  local function walk(was, is, path)
    if type(was) == "table" then
      if type(is) ~= "table" then
        out[#out + 1] = path
        return
      end
      for key, value in pairs(was) do
        walk(value, is[key], path == "" and tostring(key) or (path .. "." .. tostring(key)))
      end
    elseif was ~= is then
      out[#out + 1] = path
    end
  end
  walk(before, config.setup_opts, "")
  -- `[1]`, the name of the profile the user loaded: its values are in the options, the name is not read again
  out = vim.tbl_filter(function(p)
    return p ~= "1" and not p:match("^1%.")
  end, out)
  table.sort(out)
  return out
end

local function copy()
  -- functions are compared by identity, so they are not copied
  return vim.deepcopy(config.setup_opts)
end

-- ── no setup() of the user's ────────────────────────────────────────────────
-- first, while fzf-lua has not been set up in this process: the profile `default` comes with the call
check("fzf-lua starts without options", next(config.setup_opts) == nil, config.setup_opts)

---Whether `action` is one fzf-lua runs: a function, or the table of the short bind on Windows.
local function bound(action)
  if type(action) == "table" then action = action.fn end
  return type(action) == "function"
end

---What the profile `default` brings, as fzf-lua resolves it.
local function default_look(label)
  local g = config.globals
  check(
    label .. ": the border of the profile",
    type(g.winopts.border) == "function",
    g.winopts.border
  )
  check(
    label .. ": the picker name in the title",
    g.files.winopts.title == " Files ",
    g.files.winopts
  )
  check(label .. ": <Esc> hides", type(held("defaults.enrich")) == "function", held("defaults"))
  local builtin = g.keymap.builtin
  check(
    label .. ": <M-Esc> aborts, pickers.nvim's key and fzf-lua's are there",
    builtin["<m-esc>"] == "abort"
      and builtin["<pagedown>"] == DOWN
      and builtin["<s-down>"] == DOWN
      and builtin["<f4>"] ~= nil,
    builtin
  )
  check(
    label .. ": the entry actions are there, enter still opens",
    bound((held("actions.files") or {})["alt-y"]) and g.actions.files["enter"] ~= nil,
    held("actions")
  )
end

pickers_setup()
default_look("no setup()")
local first = copy()
pickers_setup({ display = { cycle = true } }, true)
default_look("no setup(), a second pickers.setup()")
check("a second pickers.setup(): what the first one brought stays", #lost(first) == 0, lost(first))
pickers_setup()
default_look("no setup(), the modules loaded anew")
check("and nothing of it is lost there either", #lost(first) == 0, lost(first))

-- ── setup() of the user's with an empty table ───────────────────────────────
-- their `setup()` stores the profile's values itself, then changes of theirs come on top
fzf.setup({})
check("setup({}) leaves options behind", next(config.setup_opts) ~= nil, config.setup_opts)
fzf.setup(
  { winopts = { border = "double" }, keymap = { builtin = { true, ["<M-Esc>"] = "hide" } } },
  true
)
local mine = copy()
pickers_setup({ keys = { preview_scroll_down = false, preview_scroll_up = false } })
check("setup({}) first: every setting stays", #lost(mine) == 0, lost(mine))

-- ── settings of the user's ──────────────────────────────────────────────────
local enter = function() end
local enrich = function(o)
  return o
end
local USER = {
  winopts = {
    border = "double",
    title_pos = "left",
    preview = { border = "noborder", scrollbar = "float", title_pos = "left" },
  },
  keymap = { builtin = { true, ["<M-Esc>"] = "toggle-help" }, fzf = { ["ctrl-z"] = "abort" } },
  files = { winopts = { title = " Mine " } },
  lsp = { title_prefix = "X" },
  defaults = { enrich = enrich },
  actions = { files = { ["enter"] = enter } },
}
local function user_setup(extra)
  fzf.setup(vim.tbl_deep_extend("force", vim.deepcopy(USER), extra or {}))
  return copy()
end

local before = user_setup()
pickers_setup()
check("a table: every setting stays", #lost(before) == 0, lost(before))
check("a table: the entry actions arrive", bound((held("actions.files") or {})["alt-y"]))
check("a table: the scroll key arrives", held("keymap.builtin.<PageDown>") == DOWN)

-- pickers.nvim has no key to add, so nothing shields `keymap` with a copy of it
local NO_SCROLL = { keys = { preview_scroll_down = false, preview_scroll_up = false } }
before = user_setup()
pickers_setup(NO_SCROLL)
check("no key of pickers.nvim: every setting stays", #lost(before) == 0, lost(before))

pickers_setup({
  history = { enabled = true, fzf_scope = "patch" },
  display = { cycle = true, preview_wrap = true },
  find = { exclude = { "node_modules" } },
})
check("every feature on: every setting stays", #lost(before) == 0, lost(before))
check(
  "every feature on: each arrives",
  held("winopts.preview.wrap") == true
    and held("fzf_opts.--cycle") == true
    and held("fzf_opts.--history") ~= nil
    and held("files.fd_opts"):find("node_modules", 1, true) ~= nil,
  config.setup_opts
)

-- ── a profile of the user's ─────────────────────────────────────────────────
fzf.setup({ "max-perf", winopts = { border = "none" } })
before = copy()
pickers_setup()
check("a profile: every setting stays", #lost(before) == 0, lost(before))
local added = {}
for key in pairs(config.setup_opts) do
  if key ~= 1 and before[key] == nil then added[#added + 1] = key end
end
table.sort(added)
check("a profile: only pickers.nvim's own is added", vim.deep_equal(added, { "actions" }), added)
check("a profile: its border stays", held("winopts.border") == "none", held("winopts"))

fzf.setup({ "telescope" })
before = copy()
pickers_setup()
check("another profile: every setting stays", #lost(before) == 0, lost(before))

-- ── settings given as functions ─────────────────────────────────────────────
local own = {
  keymap = function()
    return { builtin = { true, ["<F9>"] = "toggle-preview" } }
  end,
  winopts = function()
    return { height = 0.33, preview = { layout = "vertical" } }
  end,
  fzf_opts = function()
    return { ["--info"] = "hidden", ["--cycle"] = false }
  end,
}
local FEATURES = {
  history = { enabled = true, fzf_scope = "patch" },
  display = { cycle = true, preview_wrap = true },
}

fzf.setup(vim.tbl_extend("force", {}, own))
pickers_setup()
check("functions, nothing to lay over them: the user's own stay", held("winopts") == own.winopts)
check("functions: fzf_opts too", held("fzf_opts") == own.fzf_opts)

local function functions_hold(label)
  local winopts, fzf_opts, keymap = held("winopts"), held("fzf_opts"), held("keymap")
  if
    not (
      type(winopts) == "function"
      and type(fzf_opts) == "function"
      and type(keymap) == "function"
    )
  then
    check(label .. ": still functions", false, config.setup_opts)
    return
  end
  local w, f, k = winopts({}), fzf_opts({}), keymap({})
  check(
    label .. ": winopts keeps the user's, the switch is on top",
    w.height == 0.33 and w.preview.layout == "vertical" and w.preview.wrap == true,
    w
  )
  check(
    label .. ": fzf_opts keeps the user's, history and the switch are on top",
    f["--info"] == "hidden" and f["--cycle"] == true and f["--history"] ~= nil,
    f
  )
  check(
    label .. ": keymap keeps the user's and gets the scroll key",
    k.builtin["<F9>"] == "toggle-preview" and k.builtin["<PageDown>"] == DOWN,
    k
  )
end

fzf.setup(vim.tbl_extend("force", {}, own))
pickers_setup(FEATURES)
functions_hold("functions")
pickers_setup(FEATURES, true)
functions_hold("a second pickers.setup()")

-- ── a second pickers.setup() ────────────────────────────────────────────────
before = user_setup()
pickers_setup({ display = { cycle = true } })
pickers_setup({ display = { cycle = false } }, true)
check("twice: every setting stays", #lost(before) == 0, lost(before))
check("twice: the later switch wins", held("fzf_opts.--cycle") == false, held("fzf_opts"))

-- ── the user's setup() after pickers.nvim ───────────────────────────────────
user_setup()
pickers_setup()
fzf.setup({ winopts = { border = "single" } }, true)
check("a later setup(.., true) of the user's: theirs is taken", held("winopts.border") == "single")
check("and pickers.nvim's stays", bound((held("actions.files") or {})["alt-y"]))

-- ── the keys on their own (pickers.keys.patch) ──────────────────────────────
before = user_setup()
pickers_setup({ keys = { enable = false } })
require("pickers.keys.adapters.fzf").patch(require("pickers.keys").resolve({}))
check("the keys on their own: every setting stays", #lost(before) == 0, lost(before))
check("the keys on their own: the scroll key arrives", held("keymap.builtin.<PageDown>") == DOWN)

-- ── <F1>: the cheatsheet of pickers.nvim, not fzf-lua's help ────────────────
---The action fzf-lua would run in its window for <F1>, nil or false when the key reaches fzf.
local function f1_window()
  local builtin = config.globals.keymap.builtin
  return builtin["<f1>"] or builtin["<F1>"]
end

user_setup()
pickers_setup()
check("<F1> reaches fzf, so the action of the cheatsheet runs", not f1_window(), f1_window())
check("the action stands on f1", type((held("actions.files") or {})["f1"]) == "function")

fzf.setup({ keymap = { builtin = { true, ["<F1>"] = "toggle-help" } } })
pickers_setup()
check("<F1> of the user's stays", f1_window() == "toggle-help", f1_window())

fzf.setup({ keymap = { builtin = { true } } })
pickers_setup({ keys = { cheatsheet = false } })
check("without a cheatsheet key <F1> stays fzf-lua's", f1_window() == "toggle-help", f1_window())

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
