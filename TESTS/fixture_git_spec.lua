-- TESTS/fixture_git_spec.lua -- the git calls of the test sheets (`_G.fixture_git`) read no global git configuration
-- of the machine. A decoy home with a marked configuration stands in for it.
-- @cache-inputs TESTS/sheets/
---@diagnostic disable: need-check-nil, undefined-field
-- luacheck: std +busted
-- luacheck: globals vim

local tests =
  vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
local NAMES = { "HOME", "USERPROFILE", "XDG_CONFIG_HOME", "GIT_CONFIG_GLOBAL" }

describe("the git calls of the test sheets", function()
  it("read no global configuration of the machine", function()
    local decoy = vim.fs.normalize(vim.fn.tempname()) .. "-decoy"
    vim.fn.mkdir(decoy, "p")
    vim.fn.writefile({ "[decoy]", "\tseen = yes" }, decoy .. "/.gitconfig")
    local saved, proj = {}, _G.proj
    for _, name in ipairs(NAMES) do
      saved[name] = vim.env[name]
    end
    vim.env.HOME, vim.env.USERPROFILE, vim.env.XDG_CONFIG_HOME = decoy, decoy, decoy
    vim.env.GIT_CONFIG_GLOBAL = nil

    local control = vim
      .system({ "git", "config", "--get", "decoy.seen" }, { cwd = decoy, text = true })
      :wait()
    dofile(tests .. "/sheets/_helpers.lua")
    _G.proj = decoy
    local ok, seen = pcall(_G.fixture_git, "config", "--get", "decoy.seen")

    for _, name in ipairs(NAMES) do
      vim.env[name] = saved[name]
    end
    _G.proj = proj
    vim.fn.delete(decoy, "rf")

    assert.equals("yes", vim.trim(control.stdout or ""))
    assert.is_false(ok, "fixture git read the global configuration: " .. tostring(seen))
  end)
end)
