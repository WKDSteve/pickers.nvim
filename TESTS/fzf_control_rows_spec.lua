-- pickers.nvim -- a row with bytes fzf would change (escape sequence, backspace, SO/SI, invalid UTF-8) still selects
-- its item. fzf-lua is a stand-in that hands the row back the way fzf does.
--
-- Run:
--   nvim -l TESTS/fzf_control_rows_spec.lua

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fs.normalize(vim.fn.fnamemodify(vim.fn.fnamemodify(this, ":p:h"), ":h"))
vim.opt.runtimepath:prepend(root)
for _, dir in ipairs({
  vim.env.LIB_NVIM_DIR,
  vim.env.LIB_NVIM_PATH,
  root .. "/.deps/lib.nvim",
  root .. "/../lib.nvim",
}) do
  if dir and vim.fn.isdirectory(dir) == 1 then
    vim.opt.runtimepath:append(vim.fs.normalize(dir))
    break
  end
end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail ~= nil and ("  -> " .. vim.inspect(detail)) or ""))
  end
end

-- what fzf does to a line before it prints it back
local function as_fzf_returns(line)
  line = line:gsub("\27%[[0-9;]*[A-Za-z]", "")
  line = line:gsub("[^\t]\8", ""):gsub("[\14\15]", "")
  return (
    line:gsub("[\128-\255]+", function(run)
      return (vim.iconv(run, "utf-8", "utf-8") and run) or "\239\191\189"
    end)
  )
end

local sent, actions
package.loaded["fzf-lua"] = {
  fzf_exec = function(lines, opts)
    sent, actions = lines, opts.actions
  end,
}
local fzf = require("pickers.engines.fzf")

local cases = {
  { "escape sequence", "red \27[31mword\27[0m" },
  { "backspace", "ab\8c" },
  { "shift out and in", "a\14b\15c" },
  { "invalid UTF-8", "bad \255 byte" },
  { "a cut character", "half \195" },
}
for _, case in ipairs(cases) do
  for _, with_file in ipairs({ false, true }) do
    local item = { text = case[2], file = with_file and "x.lua" or nil }
    local chosen
    fzf.pick_item({
      prompt = "p",
      items = { item },
      on_select = function(it)
        chosen = it
      end,
    })
    local name = case[1] .. (with_file and " with a file" or "")
    check(name .. ": a row was sent", sent and sent[1] ~= nil)
    actions["default"]({ as_fzf_returns(sent[1]) })
    check(name .. ": selects its item", chosen == item, chosen)
  end
end

local kept = "gr\195\188n \226\130\172 \240\159\153\130\tx"
local seen
fzf.pick_item({
  prompt = "p",
  items = { kept },
  on_select = function(it)
    seen = it
  end,
})
check("well-formed text is shown as it is", sent[1] == kept:gsub("\t", " "), sent[1])
actions["default"]({ sent[1] })
check("and selects its item", seen == kept, seen)

print(("\n%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
