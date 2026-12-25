-- TESTS/old_lib_spec.lua -- a lib.nvim that does not have `lib.nvim.fs.entry_key` yet, or that one and not
-- `lib.nvim.fs.moved_buffers`: the functions that need it are off and say so, everything else goes on. The missing
-- module is a loader that fails like `require` does.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted
-- luacheck: globals vim

local MISSING = "lib.nvim.fs.entry_key"
local USERS = {
  MISSING,
  "pickers",
  "pickers.needs_lib",
  "pickers.smart",
  "pickers.smart.frecency",
  "pickers.browse",
  "lib.nvim.fs.moved_buffers",
}

describe("a lib.nvim without " .. MISSING, function()
  local dir, notify, said, kept, called

  before_each(function()
    dir, notify, said, kept = vim.fn.tempname(), vim.notify, {}, {}
    called = vim.g.pickers_nvim_setup_called
    vim.fn.mkdir(dir, "p")
    vim.notify = function(msg)
      said[#said + 1] = tostring(msg)
    end
    for _, name in ipairs(USERS) do
      kept[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    package.preload[MISSING] = function()
      error(("module '%s' not found:"):format(MISSING), 0)
    end
  end)

  after_each(function()
    vim.notify = notify
    package.preload[MISSING] = nil
    for _, name in ipairs(USERS) do
      package.loaded[name] = kept[name]
    end
    require("pickers.config").reset()
    vim.g.pickers_nvim_setup_called = called
    vim.fn.delete(dir, "rf")
  end)

  ---@return string[]
  local function about_lib()
    return vim.tbl_filter(function(msg)
      return msg:find(MISSING, 1, true) ~= nil
    end, said)
  end

  it("setup() goes through with smart.frecency on, and it is said once", function()
    local opts = { deps_popup = false, smart = { frecency = { enabled = true, dir = dir } } }
    require("pickers").setup(opts)
    require("pickers").setup(opts)
    assert.equals(1, #about_lib(), vim.inspect(said))
    assert.matches("smart%.frecency is off", about_lib()[1])

    -- the search goes on, without the bonus
    local search = require("pickers.smart.search")
    local collect = search.collect
    search.collect = function()
      return { { abspath = dir .. "/a.lua", path = "a.lua", root = dir } }, {}, {}
    end
    local ok, items = pcall(require("pickers.smart").query, "a", { roots = { dir }, find = {} })
    search.collect = collect
    assert.is_true(ok, tostring(items))
    assert.equals(1, #items)
    assert.equals(1, #about_lib(), "not again with every key")
  end)

  it("setup() says nothing when smart.frecency is off", function()
    require("pickers").setup({ deps_popup = false })
    assert.same({}, about_lib())
  end)

  it("a rename in the browser is refused before anything is touched", function()
    vim.fn.writefile({ "x" }, dir .. "/a.md")
    for _ = 1, 2 do
      local ok, err = require("pickers.browse").rename(dir .. "/a.md", dir .. "/b.md")
      assert.is_false(ok)
      assert.matches(vim.pesc(MISSING), err)
      assert.matches("update lib.nvim", err)
    end
    assert.is_truthy(vim.uv.fs_lstat(dir .. "/a.md"))
    assert.is_nil(vim.uv.fs_lstat(dir .. "/b.md"))
    assert.same({}, about_lib(), "the caller shows the reason, it is not said a second time")
  end)

  it("the same when only lib.nvim.fs.moved_buffers is missing", function()
    local name = "lib.nvim.fs.moved_buffers"
    package.preload[MISSING] = nil
    package.preload[name] = function()
      error(("module '%s' not found:"):format(name), 0)
    end
    vim.fn.writefile({ "x" }, dir .. "/a.md")
    local ran, ok, err = pcall(require("pickers.browse").rename, dir .. "/a.md", dir .. "/b.md")
    package.preload[name] = nil
    assert.is_true(ran, tostring(ok))
    assert.is_false(ok)
    assert.matches(vim.pesc(name), err)
    assert.matches("update lib.nvim", err)
    assert.is_truthy(vim.uv.fs_lstat(dir .. "/a.md"))
    assert.is_nil(vim.uv.fs_lstat(dir .. "/b.md"))
  end)

  it("another error is not taken for an old lib.nvim", function()
    package.loaded["pickers.smart.frecency"] = nil
    package.preload["pickers.smart.frecency"] = function()
      error("something else", 0)
    end
    local ok, err = pcall(require("pickers.needs_lib").load, "pickers.smart.frecency")
    package.preload["pickers.smart.frecency"] = nil
    assert.is_false(ok)
    assert.matches("something else", err)
  end)
end)
