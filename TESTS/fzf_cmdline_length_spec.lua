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

describe("fzf-lua grep command line", function()
  it("stays under the cmd.exe limit with long program paths", function()
    local reason = not_here()
    if reason then
      print("n/a  " .. reason)
      return
    end
    local command = grep_command()
    print(("length %d, rpc.lua calls %d"):format(#command, select(2, command:gsub("rpc%.lua", ""))))
    -- the actions must still be there: a command without them would be short, too
    assert.truthy(command:find("alt-l", 1, true), "the entry actions are bound")
    assert.truthy(#command < LIMIT, ("%d characters"):format(#command))
  end)

  it("does not grow with every key that opens the list again", function()
    local reason = not_here()
    if reason then
      print("n/a  " .. reason)
      return
    end
    grep_command()
    local lengths = {}
    for i = 1, 8 do
      local resumed = command_of(function()
        -- the list ended on the key; the action opens it again
        local win = require("fzf-lua.utils").fzf_winobj()
        if win then win:close() end
        local open = require("fzf-lua.config").globals.actions.files["ctrl-o"]
        open.fn({ "README.md" }, require("fzf-lua.config").__resume_data.opts)
      end)
      lengths[i] = #resumed
      assert.truthy(#resumed < LIMIT, ("%d characters after %d keys"):format(#resumed, i))
    end
    print("lengths " .. table.concat(lengths, " "))
    assert.equals(lengths[2], lengths[8], "the line stays as long as it was")
  end)
end)

describe("fzf-lua entry actions of the setup", function()
  local has

  before_each(function()
    has = vim.fn.has
  end)

  after_each(function()
    vim.fn.has = has
    package.loaded["fzf-lua.utils"] = nil
  end)

  ---@param win32 0|1
  ---@return table<string, function|table>
  local function setup_actions(win32)
    vim.fn.has = function(feature)
      if feature == "win32" then return win32 end
      return has(feature)
    end
    return require("pickers.entry_actions.adapters.fzf").get_setup_actions()
  end

  it("are plain functions away from Windows", function()
    for key, action in pairs(setup_actions(0)) do
      assert.equals("function", type(action), key)
    end
  end)

  it("are bound short on Windows and close the window before they run", function()
    local closed = 0
    local open = true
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
    local actions = setup_actions(1)
    for key, action in pairs(actions) do
      assert.equals("table", type(action), key)
      assert.equals(true, action.reuse, key)
    end
    actions["alt-u"].fn({}, {})
    assert.equals(11, closed)
  end)

  it("still act in a list whose rows are places", function()
    local config = package.loaded["fzf-lua.config"]
    package.loaded["fzf-lua.config"] = { globals = { actions = { files = setup_actions(1) } } }
    local places = require("pickers.entry_actions.adapters.fzf").place_actions({}, function()
      return {}
    end)
    package.loaded["fzf-lua.config"] = config
    assert.truthy(places["alt-l"], "insert link")
    assert.truthy(places["ctrl-y"], "copy path")
  end)
end)

describe("fzf-lua entry actions that open the list again", function()
  it("drop what the runs before added to the options, in both forms of fzf-lua", function()
    local args = {
      "--bind=change:+reload:a",
      '--bind=^"zero:+execute-silent(old)^"',
      "--color=hl:-1",
      "--bind='zero:+execute-silent(newer)'",
      { prefix = "--bind=", value = "zero:+execute-silent(table)" },
      { prefix = "--bind=", value = "resize:+transform:b" },
      "--color=hl:-1",
    }
    local saved = { package.loaded["fzf-lua"], package.loaded["fzf-lua.config"] }
    local resumed = false
    package.loaded["fzf-lua"] = {
      resume = function()
        resumed = true
      end,
    }
    package.loaded["fzf-lua.config"] = { __resume_data = { opts = { _fzf_cli_args = args } } }
    -- the OCR key on a row without a file does nothing but open the list again
    require("pickers.entry_actions.adapters.fzf").get_actions()["alt-u"]({}, {})
    vim.wait(2000, function()
      return resumed
    end, 5)
    package.loaded["fzf-lua"], package.loaded["fzf-lua.config"] = saved[1], saved[2]
    assert.truthy(resumed)
    assert.same({
      "--bind=change:+reload:a",
      { prefix = "--bind=", value = "resize:+transform:b" },
      "--color=hl:-1",
    }, args)
  end)
end)
