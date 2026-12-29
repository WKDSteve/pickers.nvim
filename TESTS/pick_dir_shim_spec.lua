-- TESTS/pick_dir_shim_spec.lua -- the folder picker when `fd` is a `.cmd` (npm installs it so on Windows): the folder is
-- an argument of fd there, and cmd.exe runs what follows a `&` in it. Such a folder is refused as smart and filegrep
-- refuse such a prompt. Windows and the engines are stand-ins, no process is started.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted

describe("pick_dir and a .cmd shim of fd", function()
  local dir, saved, messages, started
  local windows, found
  local orig_system, orig_executable

  local MODULES = {
    "pickers.smart.search",
    "pickers.engines.snacks",
    "pickers.engines.telescope",
    "lib.nvim.notify",
    "lib.nvim.cross.executable",
    "lib.nvim.cross.platform.is_windows",
    "snacks.picker",
    "telescope.builtin",
    "telescope.pickers",
    "telescope.finders",
    "telescope.config",
    "telescope.actions",
    "telescope.actions.state",
  }

  before_each(function()
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir, "p")
    saved, messages, started, windows, found = {}, {}, {}, true, "fd.cmd"
    for _, name in ipairs(MODULES) do
      saved[name], package.loaded[name] = package.loaded[name], nil
    end
    local function none() end
    package.loaded["lib.nvim.notify"] = {
      create = function()
        return {
          error = function(msg)
            messages[#messages + 1] = msg
          end,
          warn = none,
          info = none,
        }
      end,
    }
    package.loaded["lib.nvim.cross.platform.is_windows"] = function()
      return windows
    end
    package.loaded["lib.nvim.cross.executable"] = {
      path = function()
        return dir .. "/" .. found
      end,
    }
    package.loaded["snacks.picker"] = {
      select = none,
      get = function()
        return {}
      end,
    }
    package.loaded["telescope.builtin"] = {}
    package.loaded["telescope.pickers"] = {
      new = function()
        return { find = none }
      end,
    }
    package.loaded["telescope.finders"] = {
      new_oneshot_job = function(argv)
        started[#started + 1] = argv
      end,
    }
    package.loaded["telescope.config"] = {
      values = { file_sorter = none, file_previewer = none },
    }
    package.loaded["telescope.actions"] = {}
    package.loaded["telescope.actions.state"] = {}
    orig_system, orig_executable = vim.system, vim.fn.executable
    vim.system = function(argv)
      started[#started + 1] = argv
      return {}
    end
    vim.fn.executable = function(name)
      return name == "fd" and 1 or 0
    end
  end)

  after_each(function()
    vim.system, vim.fn.executable = orig_system, orig_executable
    for _, name in ipairs(MODULES) do
      package.loaded[name] = saved[name]
    end
    vim.fn.delete(dir, "rf")
  end)

  ---@param files string[]
  ---@param lookup string  the one the lookup of `fd` names
  local function installed(files, lookup)
    found = lookup
    for _, name in ipairs(files) do
      vim.fn.writefile({ "" }, dir .. "/" .. name)
    end
  end

  for _, engine in ipairs({ "snacks", "telescope" }) do
    ---@param cwd string
    local function pick(cwd)
      require("pickers.engines." .. engine).pick_dir({ cwd = cwd, on_select = function() end })
    end

    it(engine .. ": a folder cmd.exe would read is refused with the reason", function()
      installed({ "fd.cmd" }, "fd.cmd")
      for i, char in ipairs({ "&", "|", "<", ">", "^", "%", "!" }) do
        pick("C:/work/a" .. char .. "b")
        assert.equals(0, #started, char)
        assert.equals(i, #messages, char)
        assert.truthy(messages[i]:find("a folder path containing", 1, true), messages[i])
        assert.truthy(messages[i]:find("install fd.exe", 1, true), messages[i])
      end
    end)

    it(engine .. ": also when the lookup names the shell script npm puts beside it", function()
      installed({ "fd", "fd.cmd" }, "fd")
      pick("C:/work/a&b")
      assert.equals(0, #started)
      assert.equals(1, #messages)
    end)

    it(engine .. ": any other folder is searched through the shim", function()
      installed({ "fd.cmd" }, "fd.cmd")
      pick("C:/work/a b (1)")
      assert.equals(1, #started)
      assert.equals("C:/work/a b (1)", started[1][#started[1]])
      assert.same({}, messages)
    end)

    it(engine .. ": an fd.exe gets every folder as before", function()
      installed({ "fd", "fd.exe", "fd.cmd" }, "fd.exe")
      pick("C:/work/a&b")
      found = "fd" -- the shell script is named, the .exe beside it is what starts
      pick("C:/work/a&b")
      assert.equals(2, #started)
      assert.equals("C:/work/a&b", started[2][#started[2]])
      assert.same({}, messages)
    end)

    it(engine .. ": not on Windows nothing is refused", function()
      windows = false
      installed({ "fd", "fd.cmd" }, "fd")
      pick("/work/a&b")
      assert.same(
        { "fd", "--type", "d", "--hidden", "--follow", "--exclude", ".git", ".", "/work/a&b" },
        started[1]
      )
      assert.same({}, messages)
    end)
  end
end)
