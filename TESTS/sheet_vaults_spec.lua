-- TESTS/sheet_vaults_spec.lua -- when the sheet pickers.user-collections is n/a: only while every missing folder
-- belongs to a vault that is not on the machine at all.
---@diagnostic disable: undefined-field
-- luacheck: std +busted

local this = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
local only_absent_vaults = dofile(vim.fs.dirname(this) .. "/sheets/_vaults.lua")

describe("the folders missing on this machine", function()
  local repos

  before_each(function()
    repos = vim.fn.tempname()
    vim.fn.mkdir(repos .. "/Notes", "p")
  end)

  after_each(function()
    vim.fn.delete(repos, "rf")
  end)

  ---@param ... string folders below `repos`
  ---@return boolean
  local function na(...)
    local collections = {}
    for _, dir in ipairs({ ... }) do
      collections[#collections + 1] = { name = dir, dir = repos .. "/" .. dir }
    end
    return only_absent_vaults({ repos_dir = repos, collections = collections })
  end

  it("are n/a when all of them belong to vaults that are not there", function()
    assert.is_true(na("Notes", "tasks-vault"))
    assert.is_true(na("Notes", "tasks-vault", "rules-vault/rulesets/lua"))
  end)

  it("are red when another folder is missing, too", function()
    assert.is_false(na("tasks-vault", "Notez"))
    assert.is_false(na("tasks-vault", "tasks-vault-old"))
  end)

  it("are red when only a folder of a vault that is there is missing", function()
    vim.fn.mkdir(repos .. "/rules-vault", "p")
    assert.is_false(na("rules-vault/rulesets/lua"))
    assert.is_false(na("tasks-vault", "rules-vault/rulesets/lua"))
  end)

  it("are red without the repositories' folder", function()
    vim.fn.delete(repos, "rf")
    assert.is_false(na("tasks-vault"))
  end)

  it("are none when everything is there: the sheet runs", function()
    assert.is_false(na("Notes"))
  end)
end)
