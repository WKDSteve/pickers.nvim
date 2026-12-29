-- TESTS/fzf_double_esc_spec.lua -- the second <Esc> in an fzf-lua list: <C-c> goes to the channel of the terminal
-- (`'channel'`, which is 0 without one), and the window closes when nothing answers. A stand-in for fzf-lua hands
-- over the window options.

-- luacheck: std +busted
-- luacheck: ignore 122 (the spec stands in for nvim_chan_send and puts it back)
---@diagnostic disable: undefined-global, duplicate-set-field

local NAMES = { "fzf-lua", "pickers.engines.fzf_version", "pickers.engines.fzf" }

describe("the second <Esc> of an fzf-lua list", function()
  local saved, on_create, win, buf

  before_each(function()
    saved = {}
    for _, name in ipairs(NAMES) do
      saved[name] = { package.loaded[name] }
    end
    package.loaded["fzf-lua"] = {
      files = function(opts)
        on_create = opts.winopts.on_create
      end,
    }
    package.loaded["pickers.engines.fzf_version"] = {
      install = function()
        return false
      end,
      ready = function()
        return true
      end,
    }
    package.loaded["pickers.engines.fzf"] = nil
    require("pickers.engines.fzf").pick_dir({ on_select = function() end })
    buf = vim.api.nvim_create_buf(false, true)
    win = vim.api.nvim_open_win(
      buf,
      true,
      { relative = "editor", row = 1, col = 1, width = 20, height = 5 }
    )
  end)

  after_each(function()
    pcall(vim.api.nvim_win_close, win, true)
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
    for _, name in ipairs(NAMES) do
      package.loaded[name] = saved[name][1]
    end
  end)

  local function escape()
    on_create()
    vim.fn.maparg("<Esc>", "n", false, true).callback()
  end

  -- without `b:terminal_job_id` the channel is still the one of the buffer. The program is an editor that waits.
  it("sends <C-c> to the channel of the terminal", function()
    local job = vim.fn.jobstart({ vim.v.progpath, "--clean", "--headless" }, { term = true })
    vim.b[buf].terminal_job_id = nil
    local sent, send = {}, vim.api.nvim_chan_send
    vim.api.nvim_chan_send = function(id, data)
      sent[#sent + 1] = { id, data }
    end
    local ok, err = pcall(escape)
    vim.api.nvim_chan_send = send
    vim.fn.jobstop(job)
    assert(ok, err)
    assert.are.same({ { job, "\3" } }, sent)
  end)

  it("closes the window at once without a terminal", function()
    escape()
    assert.is_true(vim.wait(200, function()
      return not vim.api.nvim_win_is_valid(win)
    end, 5))
  end)
end)
