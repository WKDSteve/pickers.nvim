--- `pickers.git_status_filtered.open` must not wait for git: the list opens from
--- the callback, and an answer nobody waits for any more does nothing. git is
--- stood in for by a fake `vim.system` that answers when the case says so, and
--- the cases count calls and order, not time. The cwd is an empty temp folder:
--- lib.nvim asks git one question more in a repository with an fsmonitor.

-- luacheck: std +busted
-- luacheck: globals vim

describe("pickers.git_status_filtered.open", function()
  local real_system, real_notify, real_mode, real_cwd, tmp
  local calls, waits, listed, told
  local engine = {
    pick_item = function(opts)
      listed[#listed + 1] = opts
    end,
  }

  --- Let everything scheduled so far run (the queue is first in, first out).
  local function drain()
    local done = false
    vim.schedule(function()
      done = true
    end)
    assert(vim.wait(5000, function()
      return done
    end))
  end

  ---@param i integer  Which git process, in the order they were started.
  local function answer(i, stdout, code, stderr)
    local call = assert(calls[i], "git process " .. i .. " was never started")
    if stderr and type(call.opts.stderr) == "function" then call.opts.stderr(nil, stderr) end
    call.on_exit({ code = code or 0, signal = 0, stdout = stdout, stderr = stderr or "" })
    drain()
  end

  --- Which git subcommand process `i` runs.
  local function verb(i)
    for _, v in ipairs({ "rev-parse", "status" }) do
      if vim.tbl_contains(calls[i].argv, v) then return v end
    end
  end

  local function open(opts)
    require("pickers.git_status_filtered").open(
      vim.tbl_extend("force", { engine_mod = engine }, opts or {})
    )
  end

  before_each(function()
    calls, waits, listed, told = {}, 0, {}, {}
    real_system, real_notify = vim.system, vim.notify
    real_mode, real_cwd = vim.api.nvim_get_mode, vim.fn.getcwd()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    vim.fn.chdir(tmp)
    vim.system = function(argv, opts, on_exit)
      local call = { argv = argv, opts = opts or {}, on_exit = on_exit }
      calls[#calls + 1] = call
      return {
        pid = 0,
        kill = function() end,
        is_closing = function()
          return true
        end,
        wait = function()
          -- a caller that blocks gets an answer, and is counted
          waits = waits + 1
          return { code = 0, signal = 0, stdout = "/repo\n", stderr = "" }
        end,
      }
    end
    vim.notify = function(msg)
      told[#told + 1] = msg
    end
  end)

  after_each(function()
    drain()
    vim.system, vim.notify = real_system, real_notify
    vim.api.nvim_get_mode = real_mode
    -- left first: Windows does not remove the folder a process is in
    vim.fn.chdir(real_cwd)
    vim.fn.delete(tmp, "rf")
  end)

  it("returns before git answers and opens the list from the callback", function()
    open()
    assert.are.equal(0, waits, "git was waited for")
    assert.are.equal(1, #calls)
    assert.are.equal("rev-parse", verb(1))
    assert.are.equal(0, #listed)

    answer(1, "/repo\n")
    assert.are.equal(2, #calls)
    assert.are.equal("status", verb(2))
    assert.are.equal(0, #listed, "the list opened before git status answered")

    answer(2, " M a.lua\0")
    assert.are.equal(1, #listed)
    assert.are.equal("/repo/a.lua", listed[1].items[4].file)
    assert.are.equal(0, waits)
  end)

  it("lets the newer of two calls win, whichever answers first", function()
    open()
    open({ filter = "staged" })
    assert.are.equal(2, #calls)

    answer(2, "/repo\n")
    answer(1, "/repo\n")
    assert.are.equal(3, #calls, "the older call still went on to git status")

    answer(3, "M  a.lua\0")
    assert.are.equal(1, #listed)
    assert.truthy(listed[1].prompt:find("staged only", 1, true))
  end)

  it("drops a status that arrives after a newer call", function()
    open()
    answer(1, "/repo\n")
    open({ filter = "unstaged" })
    answer(2, " M old.lua\0")
    assert.are.equal(0, #listed)
    answer(3, "/repo\n")
    answer(4, " M new.lua\0")
    assert.are.equal(1, #listed)
    assert.are.equal("new.lua", listed[1].items[4].path)
  end)

  local function says_it_moved_on()
    assert.are.equal(0, #listed)
    assert.are.equal(1, #told)
    assert.truthy(told[1]:find(":Pickers builtin git_status_filtered", 1, true))
  end

  it("opens nothing in another window, and says so", function()
    local first = vim.api.nvim_get_current_win()
    open()
    vim.cmd("new")
    local other = vim.api.nvim_get_current_win()
    answer(1, "/repo\n")
    answer(2, " M a.lua\0")
    says_it_moved_on()
    assert.are.equal(other, vim.api.nvim_get_current_win())
    vim.api.nvim_win_close(other, true)
    vim.api.nvim_set_current_win(first)
  end)

  it("opens nothing over another buffer in the same window, and says so", function()
    local before = vim.api.nvim_get_current_buf()
    open()
    answer(1, "/repo\n")
    local buf = vim.api.nvim_create_buf(true, true)
    vim.api.nvim_set_current_buf(buf)
    answer(2, " M a.lua\0")
    says_it_moved_on()
    vim.api.nvim_set_current_buf(before)
    vim.api.nvim_buf_delete(buf, { force = true })
  end)

  it("opens nothing for a user who started typing, and says so", function()
    open()
    answer(1, "/repo\n")
    vim.api.nvim_get_mode = function()
      return { mode = "i", blocking = false }
    end
    answer(2, " M a.lua\0")
    says_it_moved_on()
  end)

  it("opens for a user who left Insert mode since", function()
    vim.api.nvim_get_mode = function()
      return { mode = "i", blocking = false }
    end
    open()
    vim.api.nvim_get_mode = real_mode
    answer(1, "/repo\n")
    answer(2, " M a.lua\0")
    assert.are.equal(1, #listed)
    assert.are.equal(0, #told)
  end)

  it("opens for a user who came back before the answer", function()
    local first = vim.api.nvim_get_current_win()
    open()
    vim.cmd("new")
    local other = vim.api.nvim_get_current_win()
    answer(1, "/repo\n")
    vim.api.nvim_win_close(other, true)
    vim.api.nvim_set_current_win(first)
    answer(2, " M a.lua\0")
    assert.are.equal(1, #listed)
    assert.are.equal(0, #told)
  end)

  it("opens after a change of cwd: the user is still where they asked", function()
    local cwd = vim.fn.getcwd()
    open()
    vim.fn.chdir(vim.fn.fnamemodify(vim.fn.tempname(), ":p:h"))
    answer(1, "/repo\n")
    answer(2, " M a.lua\0")
    vim.fn.chdir(cwd)
    assert.are.equal(1, #listed)
    assert.are.equal("/repo/a.lua", listed[1].items[4].file)
  end)

  it("a filter row picked in a list that closes late still reopens it", function()
    open()
    answer(1, "/repo\n")
    answer(2, "M  a.lua\0")
    local staged
    for _, item in ipairs(listed[1].items) do
      if item.kind == "toggle" and item.filter == "staged" then staged = item end
    end

    -- the window of the list is still the current one when the call is made
    local buf = vim.api.nvim_create_buf(false, true)
    local list = vim.api.nvim_open_win(buf, true, {
      relative = "editor",
      row = 1,
      col = 1,
      width = 20,
      height = 3,
    })
    listed[1].on_select(staged)
    drain()
    assert.are.equal(3, #calls)
    vim.api.nvim_win_close(list, true)
    vim.api.nvim_buf_delete(buf, { force = true })
    answer(3, "/repo\n")
    answer(4, "M  a.lua\0")
    assert.are.equal(2, #listed)
    assert.truthy(listed[2].prompt:find("staged only", 1, true))
    assert.are.equal(0, #told)
  end)

  it("reports a directory outside any repository, as before", function()
    open()
    answer(1, "", 128, "fatal: not a git repository")
    assert.are.equal(1, #calls)
    assert.are.equal(1, #told)
    assert.truthy(told[1]:find("not inside a git repository", 1, true))
  end)

  it("reports a failed git status with git's reason", function()
    open()
    answer(1, "/repo\n")
    answer(2, "", 128, "fatal: index file corrupt")
    assert.are.equal(0, #listed)
    assert.are.equal(1, #told)
    assert.truthy(told[1]:find("index file corrupt", 1, true))
  end)
end)
