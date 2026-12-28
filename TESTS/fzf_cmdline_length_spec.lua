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

---The command line fzf-lua builds for a `pickers.engines.fzf` grep.
---@return string
local function grep_command()
  vim.opt.rtp:append(vim.g.pickers_sheets_deps["fzf-lua"])
  local fzf = require("fzf-lua")
  local contribution = require("pickers.entry_actions.patch").contribute()["fzf-lua"]
  fzf.setup(contribution({}), true)

  local command
  local old_bin, old_dir = vim.env.FZF_LUA_NVIM_BIN, vim.g.fzf_lua_directory
  vim.fn.setenv("FZF_LUA_NVIM_BIN", NVIM)
  vim.g.fzf_lua_directory = FZF_LUA .. "/lua/fzf-lua"
  _G.fzf_jobstart = function(cmd)
    command = one_line(cmd)
    return 1
  end
  local ok, err = pcall(function()
    require("pickers.engines.fzf").live_grep({ prompt = "Grep> " })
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
