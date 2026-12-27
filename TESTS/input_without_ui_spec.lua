-- TESTS/input_without_ui_spec.lua — the two prompts (new file, system search) work without ui.nvim: they ask with
-- `vim.ui.input`, and a dismissed prompt is told as one.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted

describe("a prompt without ui.nvim", function()
  local saved_kit, saved_preload, saved_input

  before_each(function()
    saved_kit, saved_preload, saved_input =
      package.loaded["ui.kit"], package.preload["ui.kit"], vim.ui.input
    package.loaded["ui.kit"] = nil
    package.preload["ui.kit"] = function()
      error("no ui.nvim")
    end
    package.loaded["pickers.ui.input"] = nil
  end)
  after_each(function()
    package.loaded["ui.kit"], package.preload["ui.kit"], vim.ui.input =
      saved_kit, saved_preload, saved_input
    package.loaded["pickers.ui.input"] = nil
  end)

  ---@param answer string|nil
  local function ask(answer)
    local seen, told = {}, {}
    vim.ui.input = function(opts, done)
      seen = opts
      done(answer)
    end
    require("pickers.ui.input").ask({
      title = "Name: ",
      default = "a",
      on_submit = function(input)
        told[#told + 1] = "submit " .. input
      end,
      on_cancel = function()
        told[#told + 1] = "cancel"
      end,
    })
    return seen, told
  end

  it("hands the typed text over, with the title as prompt", function()
    local seen, told = ask("x y")
    assert.are.equal("Name: ", seen.prompt)
    assert.are.equal("a", seen.default)
    assert.are.same({ "submit x y" }, told)
  end)

  it("tells a dismissed prompt once", function()
    local _, told = ask(nil)
    assert.are.same({ "cancel" }, told)
  end)

  it("is what creating a file asks with", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    vim.ui.input = function(_, done)
      done("made.txt")
    end
    local opened
    require("pickers.entry_actions.create_file").run(dir .. "/", {
      open = function(path)
        opened = path
      end,
    })
    vim.wait(1000, function()
      return opened ~= nil
    end, 10)
    assert.are.equal(1, vim.fn.filereadable(dir .. "/made.txt"))
    vim.fn.delete(dir, "rf")
  end)
end)
