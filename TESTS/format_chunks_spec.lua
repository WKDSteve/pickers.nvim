---@diagnostic disable: need-check-nil, duplicate-set-field
-- pickers.nvim -- the highlights of `format` chunks in a `lib.nvim.pick.list`: what
-- the provider puts on a row, and what the telescope and snacks adapters draw from
-- it, on stand-ins (no framework, no network, no real picker).
--
-- Run:
--   nvim -l TESTS/format_chunks_spec.lua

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

vim.notify = function() end

-- ── the provider: what a row carries ────────────────────────────────────────
local rows ---@type table[]
local recording = {
  pick_item = function(opts)
    rows = opts.items
  end,
}
local engines = require("pickers.engines")
local real_probe, real_mouse = engines.probe, engines.ensure_mouse
engines.probe = function()
  return recording, "telescope"
end
engines.ensure_mouse = function() end

local pick = require("lib.nvim.pick")
check("register signs in", require("pickers.pick_provider").register() == true)

local function row(chunks, extra)
  local o = vim.tbl_extend("force", {
    items = { "item" },
    format = function()
      return chunks
    end,
  }, extra or {})
  pick.list(o).close()
  return rows[1]
end

local painted = row({ { "12 ", "Number" }, { "" }, { "a\tb" }, { " é", "Comment" } })
check("the text is the joined chunks on one line", painted.text == "12 a b é", painted.text)
check(
  "the row carries the pieces with their highlights",
  vim.deep_equal(painted.chunks, { { "12 ", "Number" }, { "a b" }, { " é", "Comment" } }),
  vim.inspect(painted.chunks)
)
local split = row({ { "a\t", "Number" }, { "\nb" } })
check(
  "blanks on both sides of a border stay with their piece",
  split.text == "a  b" and split.text == split.chunks[1][1] .. split.chunks[2][1],
  vim.inspect(split)
)
local plain = row({ { "a\t" }, { "\nb", "" } })
check("without a highlight there are no pieces", plain.chunks == nil and plain.text == "a b")
local searched = row({ { "shown", "Title" } }, {
  text = function()
    return "words"
  end,
})
check("the matched text stays beside them", searched.ordinal == "words" and searched.chunks ~= nil)

engines.probe, engines.ensure_mouse = real_probe, real_mouse

local items = {
  { text = "12 a é", chunks = { { "12 ", "Number" }, { "a" }, { " é", "Comment" } } },
  { text = "plain" },
}

-- ── telescope ───────────────────────────────────────────────────────────────
do
  local finder
  package.loaded["telescope.builtin"] = {}
  package.loaded["telescope.pickers"] = {
    new = function(_, o)
      finder = o.finder
      return { find = function() end }
    end,
  }
  package.loaded["telescope.finders"] = {
    new_table = function(o)
      return o
    end,
  }
  package.loaded["telescope.config"] = {
    values = {
      generic_sorter = function()
        return {}
      end,
    },
  }
  package.loaded["telescope.actions"] = {}
  package.loaded["telescope.actions.state"] = {}
  package.loaded["telescope.previewers"] = {}
  package.loaded["telescope.previewers.utils"] = {}
  require("pickers.engines.telescope").pick_item({
    items = items,
    prompt = "T",
    on_select = function() end,
  })

  local entry = finder.entry_maker(items[1])
  local text, highlights
  if type(entry.display) == "function" then
    text, highlights = entry.display(entry)
  end
  check("telescope: the display is the text", text == "12 a é", vim.inspect(entry.display))
  -- bytes, 0-based, end exclusive: "é" is two of them
  check(
    "telescope: the highlights sit on their pieces",
    vim.deep_equal(highlights, { { { 0, 3 }, "Number" }, { { 4, 7 }, "Comment" } }),
    vim.inspect(highlights)
  )
  check("telescope: the typed words are matched against the text", entry.ordinal == "12 a é")
  check(
    "telescope: a row without pieces stays a string",
    finder.entry_maker(items[2]).display == "plain"
  )
end

-- ── snacks ──────────────────────────────────────────────────────────────────
do
  local format_item
  package.loaded["snacks.picker"] = {
    select = function(_, o)
      format_item = o.format_item
    end,
  }
  require("pickers.engines.snacks").pick_item({
    items = items,
    prompt = "S",
    on_select = function() end,
  })

  check("snacks: the matched line is the text", format_item(items[1]) == "12 a é")
  local drawn = format_item(items[1], true)
  check(
    "snacks: the drawn row is the pieces",
    vim.deep_equal(drawn, items[1].chunks),
    vim.inspect(drawn)
  )
  if type(drawn) == "table" then drawn[1][1] = "changed" end
  check("snacks: and they are copies", items[1].chunks[1][1] == "12 ")
  check("snacks: a row without pieces is drawn as its text", format_item(items[2], true) == "plain")
  check("snacks: a plain string stays one", format_item("s", true) == "s")
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
