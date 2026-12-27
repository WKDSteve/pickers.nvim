---@module 'tests.dir_literal_path_spec'
-- `:Pickers dir path=...`: a folder that is there under exactly this name is meant, `$NAME` and all.

-- luacheck: std +busted
---@diagnostic disable: undefined-global, duplicate-set-field

describe("dir with an explicit path", function()
  local command, dispatch, tmp, root

  before_each(function()
    command = require("pickers.command")
    dispatch = command.dispatch
    command.dispatch = function(_, source)
      root = source.roots[1]
    end
    root = nil
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp .. "/$PICKERS_SPEC_VAR", "p")
    vim.fn.mkdir(tmp .. "/value", "p")
    tmp = vim.fs.normalize(tmp, { expand_env = false })
    vim.uv.os_setenv("PICKERS_SPEC_VAR", "value")
  end)

  after_each(function()
    command.dispatch = dispatch
    vim.uv.os_unsetenv("PICKERS_SPEC_VAR")
    vim.fn.delete(tmp, "rf")
  end)

  local function run(path)
    require("pickers.actions.dir").run("path=" .. path, "files", {})
    return root
  end

  it("takes the folder of that name, not the one the variable names", function()
    assert.are.equal(tmp .. "/$PICKERS_SPEC_VAR", run(tmp .. "/$PICKERS_SPEC_VAR"))
  end)

  it("still expands the variable where no folder has that name", function()
    vim.fn.delete(tmp .. "/$PICKERS_SPEC_VAR", "d")
    assert.are.equal(tmp .. "/value", run(tmp .. "/$PICKERS_SPEC_VAR"))
  end)
end)
