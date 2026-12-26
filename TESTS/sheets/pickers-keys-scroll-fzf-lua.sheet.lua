-- Feature pickers.keys (TESTS/sheets/features.lua) on the real fzf-lua: what the user bound in fzf-lua's own
-- `keymap.builtin` stays valid next to the preview scroll keys of pickers.nvim. A key set in `keys.preview_scroll_*`
-- wins over it, the default of pickers.nvim does not. The keys are typed in `:FzfLua files`, past pickers.nvim.
-- Needs fzf-lua and the programs fzf and fd; the workflow provides them.

-- `user`: the user's `keymap.builtin`; `keys`: what pickers.setup() is given; `fzf`: the user's `keymap.fzf`
local function session(user, keys, fzf)
  return ([[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")
_G.proj = vim.fs.normalize(vim.fn.tempname())
vim.fn.mkdir(_G.proj, "p")
local lines = {}
for i = 1, 300 do lines[i] = ("row%%03d"):format(i) end
vim.fn.writefile(lines, _G.proj .. "/long.txt")
vim.cmd.cd(_G.proj)
vim.cmd("runtime! plugin/fzf-lua.lua")
require("fzf-lua").setup({ keymap = { builtin = %s, fzf = %s } })
require("pickers").setup({ engine = "fzf", keys = %s })
_G.open = function() return vim.bo.filetype == "fzf" and vim.fn.mode() == "t" end
_G.top = function() return _G.on_screen("row001") end
_G.scrolled = function() return not _G.on_screen("row001") and _G.screen_text():find("row%%d%%d%%d") ~= nil end
_G.hidden = function() return _G.screen_text():find("row%%d%%d%%d") == nil end]]):format(
    user,
    fzf or "{ true }",
    keys
  )
end

local OPEN = [[_G.open() and _G.on_screen("long.txt") and _G.top()]]

local steps = {}

---Close the list and start a fresh editor, from the second case on.
local function fresh()
  if #steps == 0 then return end
  steps[#steps + 1] = { input = "<Esc>", note = "close the list" }
  steps[#steps + 1] = { wait = "vim.bo.filetype ~= 'fzf'", timeout = 10000, note = "closed" }
  steps[#steps + 1] = { restart = true, note = "a fresh editor" }
end

---The steps of one editor: open the list, type `key`, wait for `want`, leave.
local function case(note, user, keys, key, want)
  fresh()
  steps[#steps + 1] = { lua = session(user, keys), note = note }
  steps[#steps + 1] = { input = ":FzfLua files<CR>", note = "fzf-lua's own command" }
  steps[#steps + 1] =
    { wait = OPEN, timeout = 15000, note = "the preview shows the top of the file" }
  steps[#steps + 1] = { input = key, note = "type " .. key }
  steps[#steps + 1] = { wait = want, timeout = 10000, note = note }
end

case(
  "a key the user gave another meaning keeps it",
  [[{ true, ["<PageDown>"] = "toggle-preview" }]],
  "{}",
  "<PageDown>",
  "_G.hidden()"
)
case(
  "a key the user switched off stays off",
  [[{ true, ["<PageDown>"] = false }]],
  "{}",
  "<PageDown>",
  "_G.later(1500) and _G.top()"
)
case(
  "the user's own scroll key works",
  [[{ true, ["<c-d>"] = "preview-page-down" }]],
  "{}",
  "<C-d>",
  "_G.scrolled()"
)
case(
  "a free default key of pickers.nvim is added",
  [[{ true, ["<c-d>"] = "preview-page-down" }]],
  "{}",
  "<PageDown>",
  "_G.scrolled()"
)
case(
  "a key set in pickers.nvim wins",
  [[{ true, ["<pagedown>"] = "toggle-preview" }]],
  [[{ preview_scroll_down = "<PageDown>" }]],
  "<PageDown>",
  "_G.scrolled()"
)

return {
  id = "pickers.keys-scroll-fzf-lua",
  feature = "pickers.keys",
  title = "the user's keys in fzf-lua stay valid next to the preview scroll keys of pickers.nvim",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("fzf-lua")]],
      reason = "fzf-lua is not to be found",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "the program fzf is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = steps,
}
