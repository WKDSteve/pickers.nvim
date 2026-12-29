---@module 'tests.system_quoted_path_spec'
-- The system-search prompt: a root with a space in it, written in double quotes, is one root.

-- luacheck: std +busted
---@diagnostic disable: undefined-global, duplicate-set-field

describe("system search prompt", function()
  local kit, drives, executable, typed, asked

  before_each(function()
    kit, drives = package.loaded["ui.kit"], package.loaded["pickers.sources.drives"]
    executable = vim.fn.executable
    vim.fn.executable = function()
      return 1
    end
    asked = 0
    package.loaded["ui.kit"] = {
      input = function(opts)
        opts.on_submit(typed)
      end,
    }
    package.loaded["pickers.sources.drives"] = {
      is_windows = function()
        return true
      end,
      roots = function(cb)
        asked = asked + 1
        cb({ "Z:/" })
      end,
    }
    package.loaded["pickers.sources.system"] = nil
  end)

  after_each(function()
    vim.fn.executable = executable
    package.loaded["ui.kit"], package.loaded["pickers.sources.drives"] = kit, drives
    package.loaded["pickers.sources.system"] = nil
  end)

  ---@param input string
  ---@return table source
  local function submit(input)
    typed = input
    local source
    require("pickers.sources.system").get({}, function(got)
      source = got
    end)
    return source
  end

  it("takes a quoted path with spaces as one root", function()
    local source = submit([["C:\Program Files" init .lua]])
    assert.are.same({ [[C:\Program Files]] }, source.roots)
    assert.are.same({
      require("pickers.start_argv")({ "fd" })[1],
      "init",
      [[C:\Program Files]],
      "--extension",
      "lua",
      "--hidden",
      "--follow",
    }, source.find_command)
  end)

  it("keeps a quoted name with spaces whole and a trailing backslash of a root", function()
    local source = submit([["my file" "D:\a b\"]])
    assert.are.same({ [[D:\a b\]] }, source.roots)
    assert.are.equal("my file", source.find_command[2])
  end)

  it("does not ask for the drives when a backslash path is named", function()
    submit([[init C:\Users]])
    assert.are.equal(0, asked)
  end)

  it("still asks for them when no path is named", function()
    local source = submit("init")
    assert.are.equal(1, asked)
    assert.are.same({ "Z:/" }, source.roots)
  end)
end)
