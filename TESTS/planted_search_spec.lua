-- TESTS/planted_search_spec.lua -- the searches that run `fd` and `rg`: a `fd.exe` or `rg.exe` of the current
-- folder neither counts as installed nor is started; what is started is the program of $PATH, by its full path.
-- The planted files are empty, nothing is run.

-- luacheck: std +busted
-- luacheck: ignore 122 (the spec sets $PATH of this editor and puts it back)
---@diagnostic disable: undefined-global, duplicate-set-field

local windows = vim.fn.has("win32") == 1

describe("a search program of the current folder", function()
  local dir, project, bin, cwd, path, loaded, executable

  local function touch(file)
    assert(io.open(file, "w")):close()
  end

  local function stub(name, module)
    loaded[name] = { package.loaded[name] }
    package.loaded[name] = module
  end

  before_each(function()
    loaded = {}
    cwd, path = vim.fn.getcwd(), vim.env.PATH
    -- Vim counts a program of the current folder on a plain Windows, and does not where a shell has set
    -- NoDefaultCurrentDirectoryInExePath: the spec answers as the plain one does, on every machine
    executable = vim.fn.executable
    local real = executable
    vim.fn.executable = function(name)
      if vim.uv.fs_stat(name .. ".exe") then return 1 end
      return real(name)
    end
    dir = vim.fs.normalize(vim.fn.tempname())
    project, bin = dir .. "/project", dir .. "/bin"
    vim.fn.mkdir(project, "p")
    vim.fn.mkdir(bin, "p")
    touch(project .. "/fd.exe")
    touch(project .. "/rg.exe")
    vim.api.nvim_set_current_dir(project)
    vim.env.PATH = (bin:gsub("/", "\\"))
    require("lib.nvim.cross.executable").clear()
  end)

  after_each(function()
    for name, saved in pairs(loaded) do
      package.loaded[name] = saved[1]
    end
    vim.env.PATH = path
    vim.fn.executable = executable
    vim.api.nvim_set_current_dir(cwd)
    vim.fn.delete(dir, "rf")
    require("lib.nvim.cross.executable").clear()
  end)

  ---The program of $PATH, and not the one of the project.
  local function assert_ours(program, name)
    assert.are.equal((bin .. "/" .. name .. ".exe"):lower(), vim.fs.normalize(program):lower())
  end

  local function install(name)
    touch(bin .. "/" .. name .. ".exe")
    -- a miss is believed for a few seconds: asked again at once
    require("lib.nvim.cross.executable").clear()
  end

  it("does not count as installed", function()
    if not windows then return end
    local installed = require("pickers.installed")
    assert.is_false(installed("fd"))
    assert.is_false(installed("rg"))
    install("fd")
    assert.is_true(installed("fd"))
  end)

  it("is not what telescope's file list starts", function()
    if not windows then return end
    local cfg = { find = { native = true, exclude = { "node_modules" } } }
    local function command()
      local patch = require("pickers.find_native").contribute(cfg).telescope({})
      local find = patch and patch.pickers.find_files.find_command
      return find and find()
    end
    assert.is_nil(command())
    install("rg")
    assert_ours(command()[1], "rg")
  end)

  it("is not what the folder picker of telescope starts", function()
    if not windows then return end
    install("fd")
    local argv
    local noop = setmetatable({}, {
      __index = function()
        return function() end
      end,
    })
    stub("telescope.builtin", noop)
    stub("telescope.actions", noop)
    stub("telescope.actions.state", noop)
    stub("telescope.config", { values = noop })
    stub("telescope.finders", {
      new_oneshot_job = function(command)
        argv = command
        return {}
      end,
    })
    stub("telescope.pickers", {
      new = function()
        return { find = function() end }
      end,
    })
    stub("pickers.engines.telescope", nil)
    require("pickers.engines.telescope").pick_dir({ cwd = project, on_select = function() end })
    assert_ours(argv[1], "fd")
  end)

  it("is not what the system search starts", function()
    if not windows then return end
    install("fd")
    stub("ui.kit", {
      input = function(opts)
        opts.on_submit("init C:\\Windows")
      end,
    })
    stub("pickers.sources.system", nil)
    local source
    require("pickers.sources.system").get({}, function(got)
      source = got
    end)
    assert_ours(source.find_command[1], "fd")
  end)

  it("is not what a glob of lib.nvim.pick starts", function()
    if not windows then return end
    install("fd")
    local call
    local engines = require("pickers.engines")
    local probe, mouse = engines.probe, engines.ensure_mouse
    engines.probe = function()
      return {
        pick_files = function(opts)
          call = opts
        end,
      },
        "telescope"
    end
    engines.ensure_mouse = function() end
    local ok, err = pcall(require("pickers.pick_provider").provider.files, { glob = "*.lua" })
    engines.probe, engines.ensure_mouse = probe, mouse
    assert(ok, err)
    assert_ours(call.find_command[1], "fd")
  end)

  it("is not what the cmd.exe line of fzf-lua starts", function()
    if not windows then return end
    install("fd")
    local cmd
    stub("fzf-lua", {
      files = function(opts)
        cmd = opts.cmd
      end,
    })
    stub("pickers.engines.fzf", nil)
    require("pickers.engines.fzf").pick_files({ roots = { project, bin }, prompt = "Files> " })
    local program = cmd:match('^"([^"]+)"')
    assert.is_truthy(program, "the program is quoted: " .. cmd)
    assert_ours(program, "fd")
  end)
end)
