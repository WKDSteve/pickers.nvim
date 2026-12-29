-- `on_move` of `lib.nvim.pick.list` on the real engines, in an editor that is too narrow for telescope's preview: the
-- row the list opens on, every other one after it, nothing after the end. Each engine runs in an editor of its own;
-- one that is not installed is `n/a`.

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local deps = vim.g.pickers_sheets_deps or {}

local passed, failed = 0, 0

---@param name string
---@param cond any
---@param detail string|nil
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. detail) or ""))
  end
end

local lib_file = vim.api.nvim_get_runtime_file("lua/lib/nvim/pick/init.lua", false)[1]
local lib = lib_file and vim.fs.normalize(lib_file):gsub("/lua/lib/nvim/pick/init%.lua$", "")

---The libraries an engine needs beside lib.nvim and pickers.nvim.
local NEEDS = {
  native = {},
  snacks = { "snacks.nvim" },
  telescope = { "plenary.nvim", "telescope.nvim" },
  fzf = { "fzf-lua" },
}

---@param engine string
local function run(engine)
  local paths = { root, lib }
  for _, dep in ipairs(NEEDS[engine]) do
    if not deps[dep] then return print("n/a  " .. engine .. ": " .. dep .. " is not there") end
    paths[#paths + 1] = deps[dep]
  end
  if engine == "fzf" and vim.fn.executable("fzf") ~= 1 then
    return print("n/a  fzf is not installed")
  end

  local chan = vim.fn.jobstart(
    { vim.v.progpath, "--embed", "--headless", "-n", "-i", "NONE", "-u", "NONE" },
    { rpc = true, cwd = root }
  )
  local function lua(code, args)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, args or {})
  end
  local function log()
    return lua([[return table.concat(_G.log, " ")]])
  end
  ---Wait for the log to be `want`, and a while for what must not come after it.
  local function said(want, name)
    vim.wait(15000, function()
      return log() == want
    end, 50)
    vim.wait(400)
    check(engine .. ": " .. name, log() == want, log())
  end

  local ok, err = pcall(function()
    lua(
      [[
        local paths, name = ...
        for _, p in ipairs(paths) do vim.opt.rtp:prepend(p) end
        vim.o.columns, vim.o.lines = 100, 40
        require("pickers").setup({ engine = name })
        _G.log = {}
        local function add(word)
          return function(item) table.insert(_G.log, word .. (item or "")) end
        end
        _G.list = require("lib.nvim.pick").list({
          items = { "one", "two", "three" },
          cursor_key = "two",
          on_move = function(item) add("")(item or "nil") end,
          on_select = add("select-"),
          on_cancel = add("cancel"),
        })
      ]],
      { paths, engine }
    )
    said("two", "the row it opens on, and no other on the way there")
    lua([[_G.list.set_items({ "zero", "two", "three", "four" }, { cursor_key = "two" })]])
    vim.wait(1500)
    said("two", "new rows open the list again, the same one is under the cursor")
    vim.rpcrequest(chan, "nvim_input", "three")
    said("two three", "the row the typed words leave")
    vim.rpcrequest(chan, "nvim_input", "zzqq")
    said("two three nil", "nothing matches: nil, once")
    vim.rpcrequest(chan, "nvim_input", "<BS><BS><BS><BS>")
    said("two three nil three", "the same row again when it is back")
    ---fzf tells it from a process of its own, a moment later: until nothing has come for a while.
    local function settled()
      local before
      vim.wait(15000, function()
        local same = before == log()
        before = log()
        return same
      end, 900)
    end
    for _, k in ipairs({ "<C-w>", "<Down>", "<Up>" }) do
      vim.rpcrequest(chan, "nvim_input", k)
      settled()
    end
    local moves = vim.split(log(), " ")
    check(engine .. ": keys move it, too", #moves > 3, log())
    vim.rpcrequest(chan, "nvim_input", "<CR>")
    said(
      log():gsub(" select%-.*", "") .. " select-" .. moves[#moves],
      "the choice is the last row that was told, and nothing comes after it"
    )
  end)
  vim.fn.jobstop(chan)
  if not ok then error(err, 0) end
end

if not lib then
  print("n/a  lib.nvim is not on the runtimepath")
else
  for _, engine in ipairs({ "native", "snacks", "telescope", "fzf" }) do
    local ok, err = pcall(run, engine)
    if not ok then check(engine .. ": does not raise", false, tostring(err)) end
  end
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
