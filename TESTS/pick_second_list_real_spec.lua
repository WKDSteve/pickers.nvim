-- A list of `lib.nvim.pick` over an open one, on the real engines: the second appears, and each of them ends exactly
-- once. Each engine runs in an editor of its own; one that is not installed is `n/a`.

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
  ---What was told, in the order of the lists: which engine closes a list and which leaves it behind is its own.
  local function log()
    return lua([[local t = vim.deepcopy(_G.log) table.sort(t) return table.concat(t, " ")]])
  end
  ---Wait for the log to be `want`, and a while for what must not come after it.
  local function said(want, name)
    vim.wait(15000, function()
      return log() == want
    end, 50)
    vim.wait(400)
    check(engine .. ": " .. name, log() == want, log())
  end
  ---The text of all windows.
  local function shows(text)
    local there = vim.wait(15000, function()
      return lua(
        [[
          for _, w in ipairs(vim.api.nvim_list_wins()) do
            local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false)
            if table.concat(lines, "\n"):find(..., 1, true) then return true end
          end
          return false
        ]],
        { text }
      )
    end, 50)
    vim.wait(500) -- the keys of the list are there a moment after its rows
    return there
  end
  local function floats()
    return lua([[
      return #vim.tbl_filter(function(w)
        return vim.api.nvim_win_get_config(w).relative ~= ""
      end, vim.api.nvim_list_wins())
    ]])
  end
  ---Dismiss what is left on the screen.
  local function dismiss()
    for _ = 1, 6 do
      if floats() == 0 then return end
      vim.rpcrequest(chan, "nvim_input", "<Esc>")
      vim.wait(500)
    end
  end

  local ok, err = pcall(function()
    lua(
      [[
        local paths, name = ...
        for _, p in ipairs(paths) do vim.opt.rtp:prepend(p) end
        vim.o.columns, vim.o.lines = 100, 40
        require("pickers").setup({ engine = name })
        _G.log = {}
        function _G.open(n)
          local function add(word)
            return function(item) table.insert(_G.log, n .. "-" .. word .. (item or "")) end
          end
          _G[n] = require("lib.nvim.pick").list({
            items = { n .. "-one", n .. "-two" },
            on_select = add("select-"),
            on_cancel = add("cancel"),
            on_close = add("close"),
          })
        end
        open("a")
      ]],
      { paths, engine }
    )
    check(engine .. ": the first list", shows("a-two"))
    lua([[open("b")]])
    check(engine .. ": the second list is there, over the open one", shows("b-two"))
    vim.rpcrequest(chan, "nvim_input", "two")
    vim.wait(500)
    vim.rpcrequest(chan, "nvim_input", "<CR>")
    vim.wait(800)
    dismiss()
    said("a-cancel a-close b-close b-select-b-two", "each of the two ends once")
    check(engine .. ": both handles know", lua([[return a.is_closed() and b.is_closed()]]))

    -- both in one step, before the first has been drawn
    lua([[_G.log = {} open("c") open("d")]])
    if engine == "telescope" then
      -- it types the "A" it goes to Insert mode with into the prompt of the second, also without lib.nvim: no row is left
      vim.wait(1000)
    else
      check(engine .. ": the second of two in one step is there", shows("d-two"))
    end
    dismiss()
    said("c-cancel c-close d-cancel d-close", "each of these two ends once, too")

    if engine == "snacks" and vim.fn.executable("fd") == 1 then
      local folders = vim.fn.tempname()
      vim.fn.mkdir(folders .. "/the-only-folder", "p")
      lua([[_G.log = {} open("f")]])
      shows("f-two")
      lua(
        [[require("pickers.engines.snacks").pick_dir({ prompt = "Folder", cwd = ..., on_select = function() end })]],
        -- one folder only: of many, fd's order decides which rows are on the screen
        { folders }
      )
      check("snacks: the folder list is there, over an open list", shows("the-only-folder"))
      local mode = vim.rpcrequest(chan, "nvim_get_mode").mode
      check("snacks: and it is typed into", mode == "i", mode)
      dismiss()
      said("f-cancel f-close", "and the open list ends once")
      vim.fn.delete(folders, "rf")
    end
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
