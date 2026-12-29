-- cmd.exe refuses a command line over 8191 characters: fzf-lua then ends fzf with code 1 and no list appears. Under
-- fzf-lua's default `hide` profile every function action becomes an `execute-silent` bind that carries the full paths
-- of nvim and rpc.lua, so each entry action of pickers.nvim costs a few hundred characters. This spec builds the
-- command of the real fzf-lua grep with long program paths and measures it. Windows only, like the limit.

local LIMIT = 8191

-- as long as an nvim unpacked under a user profile
local NVIM =
  "C:/Users/firstname.lastname/AppData/Local/Programs/neovim-portable/nvim-win64-v0.12.0/bin/nvim.exe"
local FZF_LUA = "C:/Users/firstname.lastname/AppData/Local/nvim-data/lazy/fzf-lua"

---@return string? reason
local function not_here()
  if vim.fn.has("win32") ~= 1 then return "the cmd.exe limit exists only on Windows" end
  if not (vim.g.pickers_sheets_deps or {})["fzf-lua"] then return "fzf-lua is not available" end
  if vim.fn.executable("fzf") ~= 1 then return "fzf is not installed" end
  if vim.fn.executable("rg") ~= 1 then return "rg is not installed" end
end

---`cmd` as one line. An fzf-lua that starts fzf through cmd.exe hands over the words of that line; a newer one hands
---over the program and its arguments (no cmd.exe, so no limit there), which make up the same line.
---@param cmd string[]|table
---@return string
local function one_line(cmd)
  local spawn = cmd.__win_spawn
  if not spawn then return table.concat(cmd, " ") end
  return table.concat({ spawn.bin, unpack(spawn.args) }, " ")
end

---Runs `start` and hands back the command line fzf-lua then builds. The long program paths stand in for the whole
---call, and nothing is really started.
---@param start fun()
---@return string
local function command_of(start)
  local command
  local old_bin, old_dir = vim.env.FZF_LUA_NVIM_BIN, vim.g.fzf_lua_directory
  vim.fn.setenv("FZF_LUA_NVIM_BIN", NVIM)
  vim.g.fzf_lua_directory = FZF_LUA .. "/lua/fzf-lua"
  _G.fzf_jobstart = function(cmd)
    command = one_line(cmd)
    return 1
  end
  local ok, err = pcall(function()
    start()
    vim.wait(5000, function()
      return command ~= nil
    end, 10)
  end)
  _G.fzf_jobstart = nil
  vim.fn.setenv("FZF_LUA_NVIM_BIN", old_bin or vim.NIL)
  vim.g.fzf_lua_directory = old_dir
  assert(ok, err)
  return assert(command, "fzf-lua started nothing")
end

---The command line fzf-lua builds for a `pickers.engines.fzf` grep.
---@return string
local function grep_command()
  vim.opt.rtp:append(vim.g.pickers_sheets_deps["fzf-lua"])
  local fzf = require("fzf-lua")
  local contribution = require("pickers.entry_actions.patch").contribute()["fzf-lua"]
  fzf.setup(contribution({}), true)
  return command_of(function()
    require("pickers.engines.fzf").live_grep({ prompt = "Grep> " })
  end)
end

-- ── Checks ──────────────────────────────────────────────────────────────────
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

---Runs one group of checks; an error in it is a failed check, and the groups behind it still run.
---@param name string
---@param body fun()
local function group(name, body)
  local ok, err = pcall(body)
  if not ok then check(name .. ": does not raise", false, tostring(err)) end
end

-- ── The command line of the real fzf-lua ────────────────────────────────────
local reason = not_here()
if reason then
  print("n/a  " .. reason)
else
  group("grep command line", function()
    local command = grep_command()
    print(("length %d, rpc.lua calls %d"):format(#command, select(2, command:gsub("rpc%.lua", ""))))
    -- the actions must still be there: a command without them would be short, too
    check("grep: the entry actions are bound", command:find("alt-l", 1, true))
    check("grep: under the cmd.exe limit", #command < LIMIT, ("%d characters"):format(#command))
  end)

  group("eight keys", function()
    local lengths = {}
    local longest = 0
    for i = 1, 8 do
      local resumed = command_of(function()
        -- the list ended on the key; the action opens it again
        local win = require("fzf-lua.utils").fzf_winobj()
        if win then win:close() end
        local open = require("fzf-lua.config").globals.actions.files["ctrl-o"]
        open.fn({ "README.md" }, require("fzf-lua.config").__resume_data.opts)
      end)
      lengths[i] = #resumed
      longest = math.max(longest, #resumed)
    end
    local seen = table.concat(lengths, " ")
    print("lengths " .. seen)
    check("eight keys: every line under the cmd.exe limit", longest < LIMIT, seen)
    -- the ids of fzf-lua in the line gain a digit now and then; a bind left over is a few hundred characters
    check("eight keys: the line stays as long as it was", lengths[8] - lengths[2] < 50, seen)
  end)
end

-- ── The form of the setup actions ───────────────────────────────────────────
local has = vim.fn.has

---@param win32 0|1
---@return table<string, function|table>
local function setup_actions(win32)
  vim.fn.has = function(feature)
    if feature == "win32" then return win32 end
    return has(feature)
  end
  local ok, actions = pcall(function()
    return require("pickers.entry_actions.adapters.fzf").get_setup_actions()
  end)
  vim.fn.has = has
  assert(ok, actions)
  return actions
end

group("away from Windows", function()
  local wrong = {}
  for key, action in pairs(setup_actions(0)) do
    if type(action) ~= "function" then wrong[#wrong + 1] = key end
  end
  check("away from Windows: plain functions", #wrong == 0, table.concat(wrong, ","))
end)

group("on Windows", function()
  local closed, open = 0, true
  local saved = package.loaded["fzf-lua.utils"]
  package.loaded["fzf-lua.utils"] = {
    fzf_winobj = function()
      if not open then return nil end
      return {
        close = function()
          closed, open = closed + 1, false
        end,
      }
    end,
    clear_CTX = function()
      closed = closed + 10
    end,
  }
  -- the action opens the list again a moment later (`vim.defer_fn`): that belongs to this group
  local saved_fzf, resumed = package.loaded["fzf-lua"], false
  package.loaded["fzf-lua"] = {
    resume = function()
      resumed = true
    end,
  }
  local ok, err = pcall(function()
    local actions = setup_actions(1)
    local wrong = {}
    for key, action in pairs(actions) do
      if type(action) ~= "table" or action.reuse ~= true then wrong[#wrong + 1] = key end
    end
    check("on Windows: every action is bound short", #wrong == 0, table.concat(wrong, ","))
    actions["alt-u"].fn({}, {})
    check(
      "on Windows: the window is closed and the context cleared",
      closed == 11,
      tostring(closed)
    )
    vim.wait(5000, function()
      return resumed
    end, 5)
  end)
  package.loaded["fzf-lua.utils"], package.loaded["fzf-lua"] = saved, saved_fzf
  assert(ok, err)
end)

group("rows that are places", function()
  local actions = setup_actions(1)
  local saved = package.loaded["fzf-lua.config"]
  package.loaded["fzf-lua.config"] = { globals = { actions = { files = actions } } }
  local ok, places = pcall(function()
    return require("pickers.entry_actions.adapters.fzf").place_actions({}, function()
      return {}
    end)
  end)
  package.loaded["fzf-lua.config"] = saved
  assert(ok, places)
  check("places: insert link still acts", places["alt-l"])
  check("places: copy path still acts", places["ctrl-y"])
end)

-- ── What a resume drops ─────────────────────────────────────────────────────
group("a resume", function()
  local args = {
    "--bind=change:+reload:a",
    '--bind=^"zero:+execute-silent(old)^"',
    "--color=hl:-1",
    "--bind='zero:+execute-silent(newer)'",
    { prefix = "--bind=", value = "zero:+execute-silent(table)" },
    { prefix = "--bind=", value = "resize:+transform:b" },
    "--color=hl:-1",
  }
  local saved_fzf, saved_config = package.loaded["fzf-lua"], package.loaded["fzf-lua.config"]
  local resumed = 0
  package.loaded["fzf-lua"] = {
    resume = function()
      resumed = resumed + 1
    end,
  }
  package.loaded["fzf-lua.config"] = { __resume_data = { opts = { _fzf_cli_args = args } } }
  -- the OCR key on a row without a file does nothing but open the list again
  local ok, err = pcall(function()
    require("pickers.entry_actions.adapters.fzf").get_actions()["alt-u"]({}, {})
    vim.wait(5000, function()
      return resumed > 0
    end, 5)
  end)
  package.loaded["fzf-lua"], package.loaded["fzf-lua.config"] = saved_fzf, saved_config
  assert(ok, err)
  -- 2 = the reopening of an earlier group came in here, and its own one runs after the stand-ins are gone
  check("a resume: the list is opened again, once", resumed == 1, tostring(resumed))
  check(
    "a resume: the entries of the runs before are gone, in both forms of fzf-lua",
    vim.deep_equal(args, {
      "--bind=change:+reload:a",
      { prefix = "--bind=", value = "resize:+transform:b" },
      "--color=hl:-1",
    }),
    vim.inspect(args)
  )
end)

print(string.format("\n%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
