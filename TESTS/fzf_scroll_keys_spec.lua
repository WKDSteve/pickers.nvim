-- Test code: a nil here (a require, a captured option) must crash and name it.
---@diagnostic disable: need-check-nil
-- pickers.nvim -- the preview scroll keys on fzf-lua next to what the user bound there
-- (pickers.keys.adapters.fzf): a key set in pickers.nvim, else the user's, else the default.
--
-- Run:
--   nvim -l TESTS/fzf_scroll_keys_spec.lua
--
-- No fzf-lua: the contribution gets the `setup_opts` fzf-lua would keep, and the result is folded
-- into them the way `fzf-lua.setup(.., true)` does (new values win). The real one is driven by the
-- sheet pickers-keys-scroll-fzf-lua.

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
    print("  FAIL " .. name .. (detail ~= nil and ("  → " .. vim.inspect(detail)) or ""))
  end
end

local config = require("pickers.config")
local keys = require("pickers.keys")
local adapter = require("pickers.keys.adapters.fzf")

local DOWN, UP = "preview-page-down", "preview-page-up"

---One `setup()` of pickers.nvim with `opts` on an fzf-lua that holds `setup_opts`.
---@return table setup_opts  what fzf-lua holds afterwards
---@return table|nil part
local function install(setup_opts, opts)
  config.reset()
  config.apply(opts or {})
  local before = vim.deepcopy(setup_opts)
  local part = adapter.contribute(keys.resolve(config.get()))({ setup_opts = setup_opts })
  check("the user's table is not changed in place", vim.deep_equal(before, setup_opts))
  if not part then return setup_opts, nil end
  return vim.tbl_deep_extend("keep", vim.deepcopy(part), setup_opts), part
end

local function with(builtin, extra)
  return vim.tbl_extend("force", { keymap = { builtin = builtin } }, extra or {})
end

-- ── nothing of the user's: the defaults ─────────────────────────────────────
local out = install(with({ true, ["<M-Esc>"] = "abort" }))
local b = out.keymap.builtin
check("default: PageDown and PageUp are added", b["<PageDown>"] == DOWN and b["<PageUp>"] == UP, b)
check("default: fzf-lua's inheritance stays", b[1] == true and b["<M-Esc>"] == "abort", b)

out = install({})
check(
  "no setup() at all: the keys, and fzf-lua's defaults with them",
  out.keymap.builtin["<PageDown>"] == DOWN and out.keymap.builtin[1] == true,
  out.keymap.builtin
)

-- ── the user's beats the default ────────────────────────────────────────────
for _, spelling in ipairs({ "<PageDown>", "<pagedown>", "<PAGEDOWN>" }) do
  out = install(with({ true, [spelling] = "toggle-preview" }))
  b = out.keymap.builtin
  check(
    "user's " .. spelling .. " keeps its meaning",
    b[spelling] == "toggle-preview" and (spelling == "<PageDown>" or b["<PageDown>"] == nil),
    b
  )
end
out = install(with({ true, ["<PageDown>"] = false }))
check("a key the user switched off stays off", out.keymap.builtin["<PageDown>"] == false)

out = install(with({ true, ["<c-d>"] = DOWN }))
b = out.keymap.builtin
check("the user's own scroll key stays", b["<c-d>"] == DOWN, b)
check("and the free default is added", b["<PageDown>"] == DOWN, b)

out = install({ keymap = { builtin = { true }, fzf = { ["page-down"] = "last" } } })
check("a key of keymap.fzf is taken", out.keymap.builtin["<PageDown>"] == nil, out.keymap.builtin)
check("keymap.fzf itself stays", out.keymap.fzf["page-down"] == "last")
out = install({ keymap = { builtin = { true }, fzf = { pgup = "first" } } })
check("fzf's short name pgup", out.keymap.builtin["<PageUp>"] == nil, out.keymap.builtin)
out = install(with({ true }, { actions = { files = { ["page-down"] = function() end } } }))
check("a key of an action is taken", out.keymap.builtin["<PageDown>"] == nil, out.keymap.builtin)

-- ── a key set in pickers.nvim beats the user's ──────────────────────────────
out = install(
  with({ true, ["<pagedown>"] = "toggle-preview" }),
  { keys = { preview_scroll_down = "<PageDown>" } }
)
b = out.keymap.builtin
check(
  "set in pickers.nvim, even to the default value: it wins, under the one spelling there is",
  b["<pagedown>"] == DOWN and b["<PageDown>"] == nil,
  b
)
out = install(with({ true, ["<c-d>"] = "hide" }), { keys = { preview_scroll_down = "<C-d>" } })
b = out.keymap.builtin
check("another spelling (<C-d>, <c-d>)", b["<c-d>"] == DOWN and b["<C-d>"] == nil, b)
out = install(
  { keymap = { builtin = { true }, fzf = { ["ctrl-d"] = "half-page-down" } } },
  { keys = { preview_scroll_down = "<C-d>" } }
)
check("set in pickers.nvim beats keymap.fzf", out.keymap.builtin["<C-d>"] == DOWN)
out = install(with({ true, ["<PageDown>"] = false }), { keys = { preview_scroll_down = false } })
check("`false` in pickers.nvim writes nothing", out.keymap.builtin["<PageDown>"] == false)

-- ── a table of the user's without `true` replaces fzf-lua's defaults ────────
out = install(with({ ["<F2>"] = "toggle-fullscreen" }))
check(
  "it stays a replacement",
  out.keymap.builtin[1] == nil and out.keymap.builtin["<F2>"] == "toggle-fullscreen",
  out.keymap.builtin
)

-- ── a second pickers.setup() ────────────────────────────────────────────────
out = install(with({ true }))
out = install(out, { keys = { preview_scroll_down = "<C-y>" } })
b = out.keymap.builtin
check("the earlier default is taken back", b["<PageDown>"] == false and b["<C-y>"] == DOWN, b)
out = install(out)
b = out.keymap.builtin
check("and comes again, not as a key the user switched off", b["<PageDown>"] == DOWN, b)
check("with the key of the call before taken back", b["<C-y>"] == false, b)

out = install(with({ true, ["<pagedown>"] = "toggle-preview" }), {
  keys = { preview_scroll_down = "<PageDown>" },
})
out = install(out)
check(
  "a setup() without that key gives the user's binding back",
  out.keymap.builtin["<pagedown>"] == "toggle-preview",
  out.keymap.builtin
)

out = install(with({ true, ["<PageDown>"] = "hide", ["<PageUp>"] = "toggle-help" }), {
  keys = { preview_scroll_down = "<PageDown>", preview_scroll_up = "<PageUp>" },
})
out = install(out)
b = out.keymap.builtin
check(
  "giving both back is a change of its own",
  b["<PageDown>"] == "hide" and b["<PageUp>"] == "toggle-help",
  b
)

out = install(with({ true }))
out.keymap.builtin["<PageDown>"] = "toggle-preview" -- a later fzf-lua.setup(.., true) of the user's
out = install(out)
check("what the user changed since is theirs", out.keymap.builtin["<PageDown>"] == "toggle-preview")

-- ── a `keymap` given as a function ──────────────────────────────────────────
local own = function()
  return { builtin = { true, ["<PageUp>"] = "hide" }, fzf = { true } }
end
out = install({ keymap = own })
local made = out.keymap()
check(
  "a function keeps what it gives",
  made.builtin["<PageUp>"] == "hide" and made.builtin["<PageDown>"] == DOWN and made.fzf[1] == true,
  made
)
out = install(out)
made = out.keymap()
check("also after a second installation", made.builtin["<PageDown>"] == DOWN, made)

-- ── nothing to add ──────────────────────────────────────────────────────────
local _, part =
  install(with({ true, ["<PageDown>"] = "hide", ["<PageUp>"] = "hide", ["<F1>"] = "toggle-help" }))
check("every key taken: no setup() is asked for", part == nil, part)

-- ── the cheatsheet names the keys in force ──────────────────────────────────
package.loaded["fzf-lua.defaults"] = {
  defaults = { keymap = { builtin = { ["<S-down>"] = DOWN, ["<S-up>"] = UP } } },
}
local function rows(builtin, opts)
  config.reset()
  config.apply(opts or {})
  package.loaded["fzf-lua.config"] = { setup_opts = with(builtin) }
  return adapter.cheatsheet_keys(keys.resolve(config.get()))
end

local r = rows({ true, ["<PageDown>"] = DOWN, ["<c-d>"] = DOWN, ["<PageUp>"] = "hide" })
check(
  "pickers.nvim's key first, then the user's and fzf-lua's",
  r.preview_scroll_down == "<PageDown> / <S-down> / <c-d>"
    or r.preview_scroll_down == "<PageDown> / <c-d> / <S-down>",
  r
)
check("a key with another meaning is not named", r.preview_scroll_up == "<S-up>", r)
check("no sideways scroll on fzf-lua", r.preview_scroll_left == false, r)
r = rows({ ["<c-d>"] = DOWN })
check(
  "without `true` fzf-lua's defaults are not there",
  r.preview_scroll_down == "<c-d>" and r.preview_scroll_up == false,
  r
)

package.loaded["fzf-lua.config"] = { setup_opts = with({ true, ["<c-d>"] = DOWN }) }
config.reset()
local cheatsheet = require("pickers.cheatsheet")
local text = table.concat(cheatsheet.lines(adapter.cheatsheet_keys(keys.resolve())), "\n")
check(
  "the panel leaves out the sideways rows",
  text:find("Scroll preview down", 1, true) ~= nil and not text:find("Scroll preview left", 1, true),
  text
)
package.loaded["fzf-lua.config"] = nil
check("without fzf-lua the rows are left alone", next(adapter.cheatsheet_keys({})) == nil)
-- a `keymap` function of the user's may read the options fzf-lua calls it with
package.loaded["fzf-lua.config"] = {
  setup_opts = {
    keymap = function(o)
      return { builtin = { true, ["<c-d>"] = o.scroll or DOWN } }
    end,
  },
}
local ok_fn, answered = pcall(adapter.cheatsheet_keys, keys.resolve())
check("a keymap function that reads its options does not raise", ok_fn, tostring(answered))
package.loaded["fzf-lua.config"] = nil
package.loaded["fzf-lua.defaults"] = nil
config.reset()

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
