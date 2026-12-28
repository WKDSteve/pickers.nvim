-- luacheck: std +busted
-- An entry action that keeps the list open (here ctrl-o) closes fzf-lua's window for a moment and resumes it. That
-- close is no dismissal: `on_cancel` must not run, or the caller's one end is used up and the later choice is lost.

describe("fzf entry actions that keep the list", function()
  local old_resume

  before_each(function()
    old_resume = package.loaded["fzf-lua"]
    package.loaded["fzf-lua"] = { resume = function() end }
    package.loaded["fzf-lua.path"] = {
      entry_to_file = function(line)
        return { path = line }
      end,
    }
  end)

  after_each(function()
    package.loaded["fzf-lua"] = old_resume
    package.loaded["fzf-lua.path"] = nil
  end)

  local function settle()
    vim.wait(150, function()
      return false
    end)
  end

  it("ctrl-o does not report a dismissal, and a later close still does", function()
    require("pickers.config").apply({ engine = "fzf", deps_popup = false })
    local told = 0
    local outcome = require("pickers.engines.outcome").new(function()
      told = told + 1
    end)
    local ctrl_o = require("pickers.entry_actions.adapters.fzf").get_actions()["ctrl-o"]

    -- as fzf-lua does it: the window goes, then the action runs in the same turn
    outcome.closed()
    ctrl_o({ vim.fn.getcwd() .. "/README.md" }, {})
    settle()
    assert.equals(0, told)

    -- the list is back and dismissed by hand
    outcome.closed()
    settle()
    assert.equals(1, told)
  end)

  it(
    "F1 opens the cheatsheet without reporting a dismissal, and a later close still does",
    function()
      require("pickers.config").apply({ engine = "fzf", deps_popup = false })
      local old_cheatsheet = package.loaded["pickers.cheatsheet"]
      local shown = 0
      package.loaded["pickers.cheatsheet"] = {
        show = function()
          shown = shown + 1
        end,
      }
      local told = 0
      local outcome = require("pickers.engines.outcome").new(function()
        told = told + 1
      end)
      local f1 = require("pickers.entry_actions.adapters.fzf").get_actions()["f1"]

      outcome.closed()
      f1({}, {})
      vim.wait(300, function()
        return shown > 0
      end)
      package.loaded["pickers.cheatsheet"] = old_cheatsheet
      assert.equals(1, shown)
      assert.equals(0, told)

      outcome.closed()
      settle()
      assert.equals(1, told)
    end
  )
end)
