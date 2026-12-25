-- TESTS/fixture_git_spec.lua -- the git calls of the test sheets (`_G.fixture_git`) read no git configuration of the
-- machine and follow none of git's pointers. A decoy stands in for both.
-- @cache-inputs TESTS/sheets/
---@diagnostic disable: need-check-nil, undefined-field
-- luacheck: std +busted
-- luacheck: globals vim

local tests =
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
local NAMES = {
  "HOME",
  "USERPROFILE",
  "XDG_CONFIG_HOME",
  "GIT_CONFIG_GLOBAL",
  "GIT_CONFIG_SYSTEM",
  "GIT_CONFIG_NOSYSTEM",
  "GIT_DIR",
}

describe("the git calls of the test sheets", function()
  it("read no git configuration of the machine and follow no pointer", function()
    local decoy = vim.fs.normalize(vim.fn.tempname()) .. "-decoy"
    local work = decoy .. "/work"
    vim.fn.mkdir(work, "p")
    vim.fn.writefile({ "[decoy]", "\tseen = yes" }, decoy .. "/.gitconfig")
    vim.fn.writefile({ "[decoy]", "\tsystem = yes" }, decoy .. "/system.gitconfig")
    local saved, proj = {}, _G.proj
    for _, name in ipairs(NAMES) do
      saved[name] = vim.env[name]
    end
    vim.env.HOME, vim.env.USERPROFILE, vim.env.XDG_CONFIG_HOME = decoy, decoy, decoy
    vim.env.GIT_CONFIG_GLOBAL, vim.env.GIT_CONFIG_NOSYSTEM, vim.env.GIT_DIR = nil, nil, nil
    vim.env.GIT_CONFIG_SYSTEM = decoy .. "/system.gitconfig"

    local control = vim.system({ "git", "config", "--list" }, { cwd = decoy, text = true }):wait()
    -- as in a git hook: the pointer names another repository
    vim.env.GIT_DIR = decoy .. "/real/.git"
    local ok, seen = pcall(function()
      dofile(tests .. "/sheets/_helpers.lua")
      _G.proj = work
      _G.fixture_git("init", "-q")
      return _G.fixture_git("config", "--list")
    end)
    local inited = vim.fn.isdirectory(work .. "/.git")
    local elsewhere = vim.fn.isdirectory(decoy .. "/real")

    for _, name in ipairs(NAMES) do
      vim.env[name] = saved[name]
    end
    _G.proj = proj
    vim.fn.delete(decoy, "rf")

    assert.is_truthy((control.stdout or ""):find("decoy.seen=yes", 1, true))
    assert.is_truthy((control.stdout or ""):find("decoy.system=yes", 1, true))
    assert.is_true(ok, tostring(seen))
    assert.equals(1, inited, "init in the folder of the fixture")
    assert.equals(0, elsewhere, "nothing went where $GIT_DIR points")
    assert.is_nil(seen:find("decoy.", 1, true), "fixture git read the machine's git config")
  end)
end)
