-- `mark_key` of a `lib.nvim.pick` list on the real engines: one more key that marks the row and goes to the next one, at
-- once and also where a list of files has something on it; not in a list without marks. Each engine runs in an editor of
-- its own; one that is not installed is `n/a`.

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
    { vim.v.progpath, "--embed", "-n", "-i", "NONE", "-u", "NONE" },
    { rpc = true, cwd = root }
  )
  local function lua(code, args)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, args or {})
  end
  ---@param want any
  ---@param code string
  local function becomes(name, want, code)
    vim.wait(15000, function()
      return lua(code) == want
    end, 50)
    local got = lua(code)
    check(engine .. ": " .. name, got == want, vim.inspect(got))
  end

  ---@param opts string
  local function open(opts)
    lua([[_G.log, _G.at = {}, "" _G.open(]] .. opts .. ")")
    becomes("the list is there: " .. opts, "two", [[return _G.at]])
    vim.wait(300)
  end
  local function press(...)
    for _, key in ipairs({ ... }) do
      vim.rpcrequest(chan, "nvim_input", key)
      vim.wait(250)
      -- a longer key is still awaited: nothing else would be answered
      if vim.rpcrequest(chan, "nvim_get_mode").blocking then
        vim.rpcrequest(chan, "nvim_input", "<C-c>")
        vim.wait(250)
      end
    end
  end

  local ok, err = pcall(function()
    vim.rpcrequest(chan, "nvim_ui_attach", 100, 40, { rgb = true })
    lua(
      [[
        local paths, name = ...
        for _, p in ipairs(paths) do vim.opt.rtp:prepend(p) end
        vim.o.timeoutlen = 60000
        require("pickers").setup({ engine = name })
        _G.log, _G.at = {}, ""
        function _G.open(opts)
          local function told(what)
            return function(sel)
              local rows = vim.deepcopy(sel.items)
              table.sort(rows)
              table.insert(_G.log, what .. " " .. table.concat(rows, ","))
            end
          end
          _G.list = require("lib.nvim.pick").list(vim.tbl_extend("force", {
            items = { "one", "two", "three", "four" },
            cursor_key = "two",
            actions = { use = { key = "<Tab>", fn = told("tab") } },
            on_move = function(item) _G.at = item end,
            on_select = function(_, sel) told("chosen")(sel) end,
            on_cancel = function() table.insert(_G.log, "cancel") end,
          }, opts))
        end
      ]],
      { paths, engine }
    )
    local logged = [[return table.concat(_G.log, "|")]]

    open([[{ mark_key = "<C-r>" }]])
    press("<C-r>")
    becomes("the cursor goes on at once", "three", [[return _G.at]])
    press("<C-r>", "<Tab>")
    becomes("two rows are marked, <Tab> is the action", "tab three,two", logged)

    open([[{ mark_key = "<C-e>", marks = false }]])
    press("<C-e>", "<Tab>")
    becomes("not in a list without marks", "tab two", logged)

    open(
      [[{ mark_key = "<C-t>", location = function(item) return { path = vim.uv.cwd() .. "/" .. item } end }]]
    )
    press("<C-t>", "<C-t>", "<CR>")
    becomes("a list of files has another use for the key", "chosen three,two", logged)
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
