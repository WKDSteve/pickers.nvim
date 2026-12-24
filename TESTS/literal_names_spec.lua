-- TESTS/literal_names_spec.lua -- a folder that is really called `$NAME`, while a variable of that name is set: a
-- picker searches that folder and the history stays in its own, not in the one the value names. What the user types
-- or configures (`~`, `$VAR`) is resolved, exactly once. Engines and tools are stand-ins, no process is started.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- luacheck: std +busted

local VAR = "PICKERS_LITERAL_NAME"

describe("a folder called $NAME", function()
  local config = require("pickers.config")
  local tmp, literal, other, cwd

  before_each(function()
    tmp = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")))
      .. "/pickers-literal-"
      .. vim.uv.hrtime()
    literal, other = tmp .. "/$" .. VAR, tmp .. "/val"
    vim.fn.mkdir(literal, "p")
    vim.fn.mkdir(other, "p")
    vim.fn.setenv(VAR, "val")
    vim.fn.setenv(VAR .. "_BASE", literal)
    cwd = vim.uv.cwd()
    config.reset()
  end)

  after_each(function()
    vim.fn.setenv(VAR, vim.NIL)
    vim.fn.setenv(VAR .. "_BASE", vim.NIL)
    vim.uv.chdir(cwd)
    config.reset()
    vim.fn.delete(tmp, "rf")
  end)

  describe("as history.dir", function()
    ---@param dir string
    ---@return string
    local function history_dir(dir)
      config.apply({ history = { enabled = true, dir = dir } })
      return require("pickers.history").dir(config.get())
    end

    it("is reached through a variable, which is resolved once", function()
      assert.equals(literal .. "/history", history_dir("$" .. VAR .. "_BASE/history"))
      assert.equals(1, vim.fn.isdirectory(literal .. "/history"))
      assert.same({}, vim.fn.readdir(other))
    end)

    it("is not meant by a typed $VAR", function()
      assert.equals(other .. "/history", history_dir(literal .. "/history"))
      assert.same({}, vim.fn.readdir(literal))
    end)
  end)
end)
