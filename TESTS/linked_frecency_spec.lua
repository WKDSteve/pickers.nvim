-- TESTS/linked_frecency_spec.lua -- a visited file ranks higher whatever leads to it: opened through a link to its folder
-- and found below the real one, or the other way round. Windows keeps the link in the name of a buffer.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted

describe("smart.frecency and a linked folder", function()
  local frecency = require("pickers.smart.frecency")
  local tmp, real, link, cfg, linked, why

  before_each(function()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp .. "/real/sub", "p")
    tmp = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)), { expand_env = false })
    real, link = tmp .. "/real", tmp .. "/link"
    linked, why = vim.uv.fs_symlink(real, link, { dir = true, junction = true })
    cfg = { smart = { frecency = { enabled = true, weight = 1.0, dir = tmp .. "/store" } } }
    frecency._reset_cache()
  end)

  after_each(function()
    frecency._reset_cache()
    if linked and not vim.uv.fs_unlink(link) then vim.uv.fs_rmdir(link) end
    vim.fn.delete(tmp, "rf")
  end)

  it("finds the visit by either name", function()
    if not linked then
      print("n/a  this system lets the account make no link to a folder: " .. tostring(why))
      return
    end
    for i, by in ipairs({ real, link }) do
      local tail = ("/sub/%d.lua"):format(i)
      frecency.record(cfg, by .. tail)
      for _, root in ipairs({ real, link }) do
        local path, never = root .. tail, root .. "/sub/never.lua"
        assert.is_true(frecency.score(cfg, path) > 0, path)
        for _, roots in ipairs({ { root }, { root .. "/" }, { tmp .. "/other", root } }) do
          local bonus = frecency.lookup(cfg, { never, path }, roots)
          assert.is_true((bonus[path] or 0) > 0, path)
          assert.is_nil(bonus[never])
        end
        assert.is_true((frecency.lookup(cfg, { path })[path] or 0) > 0, path)
      end
    end
  end)

  it("resolves the search roots only, not the folder of each candidate", function()
    if not linked then return end
    local looked, realpath = 0, vim.uv.fs_realpath
    local paths = {}
    for i = 1, 50 do
      paths[i] = ("%s/dir%d/a.lua"):format(link, i)
    end
    vim.uv.fs_realpath = function(...)
      looked = looked + 1
      return realpath(...)
    end
    local ok, err = pcall(frecency.lookup, cfg, paths, { link })
    vim.uv.fs_realpath = realpath
    assert.is_true(ok, err)
    assert.equals(1, looked)
  end)
end)
