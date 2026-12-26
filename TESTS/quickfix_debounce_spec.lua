---@module 'tests.quickfix_debounce_spec'
-- The quickfix preview waits for the cursor to rest: moves close together end in one preview.

-- luacheck: std +busted
---@diagnostic disable: undefined-global, duplicate-set-field

describe("quickfix preview debounce", function()
  it("shows one preview for moves close together, none after the list is wiped", function()
    local quickfix = require("pickers.quickfix")
    vim.fn.setqflist({ { filename = "a.txt", lnum = 1 }, { filename = "b.txt", lnum = 1 } })
    vim.cmd("copen")
    local qfbuf = vim.api.nvim_get_current_buf()
    local real, calls = quickfix.preview, 0
    quickfix.preview = function()
      calls = calls + 1
    end
    quickfix.attach(qfbuf)
    local function moved()
      vim.api.nvim_exec_autocmds("CursorMoved", { buffer = qfbuf })
    end

    moved()
    moved()
    local ran = vim.wait(2000, function()
      return calls > 0
    end, 5)
    vim.wait(100)
    local first = calls

    moved()
    vim.cmd("cclose")
    vim.api.nvim_buf_delete(qfbuf, { force = true })
    vim.wait(200)
    quickfix.preview = real
    vim.fn.setqflist({})

    assert.is_true(ran)
    assert.are.equal(1, first)
    assert.are.equal(first, calls)
  end)
end)
