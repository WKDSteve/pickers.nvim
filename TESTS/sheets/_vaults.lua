-- TESTS/sheets/_vaults.lua -- for the `requires` of pickers-user-collections.sheet.lua (not a sheet itself): the
-- vaults are repositories that not every machine has, and a collection in one that is not there is no defect.
-- Covered by TESTS/sheet_vaults_spec.lua.

-- luacheck: globals vim

local VAULTS = { "tasks-vault", "rules-vault" }

---Whether folders of `cfg` are missing and every missing one belongs to a vault that is not on this machine at all.
---A folder missing in a vault that is there, or anywhere else, is a defect: false.
---@param cfg { repos_dir?: string, collections: { dir: string }[] }
---@return boolean
return function(cfg)
  local repos = cfg.repos_dir
  if not repos or vim.fn.isdirectory(repos) ~= 1 then return false end

  ---@param dir string
  ---@return boolean
  local function in_absent_vault(dir)
    for _, name in ipairs(VAULTS) do
      local vault = repos .. "/" .. name
      -- lstat: a link to nowhere is there, and broken
      if (dir .. "/"):sub(1, #vault + 1) == vault .. "/" then
        return vim.uv.fs_lstat(vault) == nil
      end
    end
    return false
  end

  local missing = 0
  for _, coll in ipairs(cfg.collections) do
    if vim.fn.isdirectory(coll.dir) ~= 1 then
      if not in_absent_vault(coll.dir) then return false end
      missing = missing + 1
    end
  end
  return missing > 0
end
