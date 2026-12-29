-- The handle of `lib.nvim.pick.list` on the real engines: every part is there, and `current` and `marked` say what is on
-- the screen. Each engine runs in an editor of its own; one that is not installed is `n/a`.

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
  ---What the handle says: the item under the cursor and the marked ones.
  local function says()
    return lua([[return tostring(_G.list.current()) .. ":" .. table.concat(_G.list.marked(), ",")]])
  end
  local function said(want, name)
    vim.wait(8000, function()
      return says() == want
    end, 50)
    vim.wait(300)
    check(engine .. ": " .. name, says() == want, says())
  end
  local function type_in(...)
    for _, k in ipairs({ ... }) do
      vim.rpcrequest(chan, "nvim_input", k)
      vim.wait(250)
    end
  end

  local ok, err = pcall(function()
    lua(
      [[
        local paths, name = ...
        for _, p in ipairs(paths) do vim.opt.rtp:prepend(p) end
        vim.o.columns, vim.o.lines = 100, 40
        require("pickers").setup({ engine = name })
        _G.list = require("lib.nvim.pick").list({
          items = { "one", "two", "three", "four" },
          key = function(item) return item end,
          cursor_key = "two",
          on_select = function() end,
        })
        _G.missing = {}
        for _, part in ipairs({ "set_items", "append", "done", "set_title", "current", "marked", "refresh", "close", "is_closed" }) do
          if type(_G.list[part]) ~= "function" then table.insert(_G.missing, part) end
        end
      ]],
      { paths, engine }
    )
    check(engine .. ": the handle is whole", lua([[return #_G.missing]]) == 0)
    if engine == "fzf" then
      vim.wait(2000)
      return said("nil:", "only fzf knows its cursor and its marks")
    end
    said("two:", "the row it opens on")
    type_in("three")
    said("three:", "the row the typed words leave")
    type_in("zz")
    said("nil:", "nothing matches")
    type_in("<BS>", "<BS>", "<BS>", "<BS>", "<BS>", "<BS>", "<BS>")
    vim.wait(300)
    lua([[_G.list.set_items({ "zero", "one", "two", "three", "four" }, { cursor_key = "three" })]])
    said("three:", "new rows and the row that is asked for")
    lua([[_G.list.set_title("Another")]])
    vim.wait(1500)
    said("three:", "another title, the same row")
    type_in("<Up>") -- to "two" or, where the first row is at the bottom, to "four"
    local there = says()
    check(engine .. ": a key moves it", there == "two:" or there == "four:", there)
    lua([[_G.list.set_items({ "minus", "zero", "one", "two", "three", "four" })]])
    vim.wait(1500)
    said(there, "new rows, the same row")
    type_in("<Tab>", "<Tab>")
    vim.wait(300)
    local marked = lua([[return _G.list.marked()]])
    local place = { minus = 1, zero = 2, one = 3, two = 4, three = 5, four = 6 }
    check(
      engine .. ": two marked, in the order of the list",
      #marked == 2 and place[marked[1]] < place[marked[2]],
      vim.inspect(marked)
    )
    type_in("<CR>")
    vim.wait(500)
    check(engine .. ": it is over", lua([[return _G.list.is_closed()]]))
    said("nil:", "nothing after the end")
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
