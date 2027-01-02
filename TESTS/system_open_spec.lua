-- luacheck: std luajit+busted
---@diagnostic disable: duplicate-set-field, need-check-nil
-- TESTS/system_open_spec.lua -- on Windows and WSL a file and an address
-- goes to a program as one argument, never through one that reads it as command text (cmd.exe, wslview). Nothing is
-- started: the platform, `vim.system` and `jobstart` are replaced.

local URL = "https://example.com/ü?a=1&b=%20c#d"

---Run `fn` as on `os_name` ("windows"|"wsl"|"linux") and return the argv of what it started.
---@param os_name string
---@param fn fun()
---@return string[][]
local function started(os_name, fn)
  local seen = {}
  local real = {
    has = vim.fn.has,
    executable = vim.fn.executable,
    jobstart = vim.fn.jobstart,
    system = vim.system,
  }
  local names, saved = { "is_windows", "is_wsl", "is_macos" }, {}
  for _, name in ipairs(names) do
    saved[name] = package.loaded["lib.nvim.cross.platform." .. name]
    package.loaded["lib.nvim.cross.platform." .. name] = function()
      return name == "is_" .. os_name
    end
  end
  local flags =
    { win32 = os_name == "windows", wsl = os_name == "wsl", mac = false, macunix = false }
  vim.fn.has = function(feature)
    if flags[feature] ~= nil then return flags[feature] and 1 or 0 end
    return real.has(feature)
  end
  vim.fn.executable = function()
    return 1
  end
  vim.fn.jobstart = function(argv)
    seen[#seen + 1] = argv
    return 1
  end
  vim.system = function(argv)
    seen[#seen + 1] = argv
    return { pid = 1 }
  end
  local ok, err = pcall(fn)
  vim.fn.has, vim.fn.executable, vim.fn.jobstart, vim.system =
    real.has, real.executable, real.jobstart, real.system
  for _, name in ipairs(names) do
    package.loaded["lib.nvim.cross.platform." .. name] = saved[name]
  end
  if not ok then error(err, 0) end
  return seen
end

---What was started, the program by its name: lib.nvim names one of Windows with its folder where it finds it.
---@param argv string[]
---@return string[]
local function by_name(argv)
  local out = vim.deepcopy(argv)
  out[1] = out[1]:match("[^/\\]+$"):lower()
  return out
end

describe("pickers.system_open", function()
  it("hands an address over unchanged", function()
    for _, os_name in ipairs({ "windows", "wsl" }) do
      local seen = started(os_name, function()
        require("pickers.sources.github").open({ url = URL })
      end)
      assert.equals(1, #seen, os_name)
      assert.same({ "rundll32.exe", "url.dll,FileProtocolHandler", URL }, by_name(seen[1]), os_name)
    end
  end)

  it("hands a file over as a path", function()
    local dir = vim.fn.tempname() .. " & x"
    vim.fn.mkdir(dir, "p")
    local file = dir .. "/a&b.txt"
    vim.fn.writefile({ "x" }, file)
    local picker = {
      current = function()
        return { file = file }
      end,
    }
    local win = vim.api.nvim_get_current_win()
    local seen = started("windows", function()
      for _, item in ipairs(require("pickers.preview_mouse").menu_items(picker, "list", win)) do
        if item.name == "Open with system app" then item.cmd() end
      end
    end)
    vim.fn.delete(dir, "rf")
    assert.equals(1, #seen)
    local program = by_name(seen[1])[1]
    assert.is_true(program == "explorer.exe" or program == "rundll32.exe")
    assert.equals((file:gsub("/", "\\")), seen[1][#seen[1]])
  end)

  it("keeps vim.ui.open elsewhere", function()
    local real, got = vim.ui.open, nil
    vim.ui.open = function(target)
      got = target
      return {}
    end
    started("linux", function()
      require("pickers.sources.github").open({ url = URL })
    end)
    vim.ui.open = real
    assert.equals(URL, got)
  end)

  it("opens a file with $NAME in its name as itself elsewhere", function()
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, "p")
    -- the real vim.ui.open: it is what takes "$HOME" for a variable
    for _, name in ipairs({ dir .. "/$HOME.md", "$HOME.md" }) do
      local seen = started("linux", function()
        require("pickers.system_open")(name)
      end)
      local full = name == "$HOME.md" and (vim.uv.cwd() .. "/" .. name) or name
      assert.equals(1, #seen, name)
      assert.equals(vim.uri_from_fname((full:gsub("\\", "/"))), seen[1][#seen[1]], name)
    end
    vim.fn.delete(dir, "rf")
  end)
end)
