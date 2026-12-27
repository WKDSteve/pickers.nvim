---@module 'tests.quickfix_list_stack_spec'
-- Every list of the quickfix stack shares one buffer: filtering one list must not lose the full entries of another.

-- luacheck: std +busted
---@diagnostic disable: undefined-global

describe("quickfix refine across the list stack", function()
  local quickfix = require("pickers.quickfix")

  local function clause(term)
    local h = quickfix.handle(vim.api.nvim_get_current_buf())
    h.stack[#h.stack + 1] = { field = "text", term = term, mode = "substr", negate = false }
  end

  local function texts()
    local out = {}
    for i, item in ipairs(vim.fn.getqflist()) do
      out[i] = item.text
    end
    return table.concat(out, ",")
  end

  local function list(title, ...)
    local items = {}
    for i, text in ipairs({ ... }) do
      items[i] = { filename = "a.txt", lnum = i, text = text }
    end
    vim.fn.setqflist({}, " ", { title = title, items = items })
  end

  before_each(function()
    vim.fn.setqflist({}, "f")
    list("A", "one", "two")
    list("B", "red", "blue")
    vim.cmd("copen")
  end)

  after_each(function()
    vim.cmd("cclose")
    vim.fn.setqflist({}, "f")
  end)

  it("restores the older list after the newer one was filtered and restored", function()
    vim.cmd("silent colder")
    quickfix.apply()
    clause("one")
    quickfix.apply()
    assert.are.equal("one", texts())

    vim.cmd("silent cnewer")
    quickfix.restore()
    assert.are.equal("red,blue", texts())

    vim.cmd("silent colder")
    quickfix.restore()
    assert.are.equal("one,two", texts())
  end)

  it("keeps the filter of each list apart", function()
    vim.cmd("silent colder")
    quickfix.apply()
    clause("one")
    quickfix.apply()

    vim.cmd("silent cnewer")
    quickfix.apply()
    assert.are.equal("red,blue", texts())
    clause("blue")
    quickfix.apply()
    assert.are.equal("blue", texts())

    vim.cmd("silent colder")
    quickfix.restore()
    assert.are.equal("one,two", texts())
    vim.cmd("silent cnewer")
    quickfix.restore()
    assert.are.equal("red,blue", texts())
  end)

  it("forgets the original of a list another writer replaced", function()
    quickfix.apply()
    clause("red")
    quickfix.apply()
    vim.fn.setqflist({}, "r", { items = { { filename = "a.txt", lnum = 1, text = "new" } } })
    quickfix.restore()
    assert.are.equal("new", texts())
  end)
end)
