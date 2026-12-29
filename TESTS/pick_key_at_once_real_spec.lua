-- A key of a `lib.nvim.pick` list on the real telescope: it does not wait for a longer one that begins with it, neither
-- one of telescope nor one of the user's telescope setup or of all buffers. `n/a` without telescope.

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

local function run()
  local paths = { root, lib }
  for _, dep in ipairs({ "plenary.nvim", "telescope.nvim" }) do
    if not deps[dep] then return print("n/a  " .. dep .. " is not there") end
    paths[#paths + 1] = deps[dep]
  end
  local chan = vim.fn.jobstart(
    { vim.v.progpath, "--embed", "--headless", "-n", "-i", "NONE", "-u", "NONE" },
    { rpc = true, cwd = root }
  )
  local function lua(code, args)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, args or {})
  end
  local ok, err = pcall(function()
    lua(
      [[
        for _, p in ipairs(...) do vim.opt.rtp:prepend(p) end
        vim.o.timeoutlen = 60000
        vim.keymap.set({ "n", "i" }, "<C-g>x", "<Nop>")
        require("telescope").setup({ defaults = { mappings = { i = { ["<C-b>y"] = "close" }, n = { ["<C-b>z"] = "close" } } } })
        require("pickers").setup({ engine = "telescope" })
        _G.ran = {}
        function _G.open(actions)
          _G.list = require("lib.nvim.pick").list({ items = { "one", "two" }, actions = actions, on_select = function() end })
        end
        function _G.action(key)
          return { key = key, fn = function() table.insert(_G.ran, key) end }
        end
      ]],
      { paths }
    )
    ---@param setup string
    local function open(setup)
      lua(setup)
      vim.wait(10000, function()
        return lua([[return vim.api.nvim_get_mode().mode == "i" and _G.list.current() ~= nil]])
      end, 50)
    end
    for _, key in ipairs({ "<C-r>", "<C-b>", "<C-g>" }) do
      for _, first in ipairs({ "", "<Esc>" }) do
        open(([[_G.ran = {} open({ x = action("%s") })]]):format(key))
        if first ~= "" then
          vim.rpcrequest(chan, "nvim_input", first)
          vim.wait(300)
        end
        vim.rpcrequest(chan, "nvim_input", key)
        local there = vim.wait(3000, function()
          return vim.rpcrequest(chan, "nvim_get_mode").blocking == false
            and #lua("return _G.ran") == 1
        end, 20)
        check(
          key .. (first == "" and " in Insert mode" or " in Normal mode") .. " acts at once",
          there
        )
        if not there then
          -- the longer one is still awaited
          vim.rpcrequest(chan, "nvim_input", "<C-c><Esc><Esc>")
          vim.wait(300)
        end
        lua("_G.list.close()")
        vim.wait(200)
      end
    end
    open([[open({ x = action("<C-t>") })]])
    local longer = lua([[return vim.fn.maparg("<C-r><C-w>", "i") ~= ""]])
    check("a list without such a key keeps the longer ones", longer)
  end)
  vim.fn.jobstop(chan)
  if not ok then error(err, 0) end
end

if not lib then
  print("n/a  lib.nvim is not on the runtimepath")
else
  local ok, err = pcall(run)
  if not ok then check("does not raise", false, tostring(err)) end
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
