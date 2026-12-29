-- TESTS/browse_trailing_dot_spec.lua -- Windows drops a dot or a blank at the end of a name: `notes.` reaches the
-- file `notes`. A file of such a name is in a folder listing, and deleting or renaming it must not touch the
-- neighbour. The file is made through the `\\?\` prefix, which keeps the name as it is.

-- luacheck: std +busted
---@diagnostic disable: undefined-global

describe("browse on a name that ends in a dot or a blank", function()
  local dir, preload, loaded

  before_each(function()
    preload, loaded = package.preload["fileops.ops.file"], package.loaded["fileops.ops.file"]
    -- the fallback of this plugin, without fileops.nvim
    package.loaded["fileops.ops.file"] = nil
    package.preload["fileops.ops.file"] = function()
      error("not installed")
    end
    dir = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(dir, "p")
  end)

  after_each(function()
    package.preload["fileops.ops.file"], package.loaded["fileops.ops.file"] = preload, loaded
    for _, name in ipairs(vim.fn.has("win32") == 1 and { "notes.", "notes " } or {}) do
      vim.uv.fs_unlink([[\\?\]] .. dir:gsub("/", "\\") .. "\\" .. name)
    end
    vim.fn.delete(dir, "rf")
  end)

  local function long(name)
    return [[\\?\]] .. dir:gsub("/", "\\") .. "\\" .. name
  end

  local function write(path)
    local fd = assert(vim.uv.fs_open(path, "w", 420))
    vim.uv.fs_close(fd)
  end

  for _, name in ipairs({ "notes.", "notes " }) do
    it(("leaves the neighbour of %q alone"):format(name), function()
      if vim.fn.has("win32") ~= 1 then
        print("n/a  only Windows drops a dot or a blank at the end of a name")
        return
      end
      write(dir .. "/notes")
      write(long(name))
      local browse = require("pickers.browse")

      local ok, err = browse.delete(dir .. "/" .. name)
      assert.is_false(ok)
      assert.is_truthy(err:find("another file", 1, true), err)
      assert.is_not_nil(vim.uv.fs_lstat(dir .. "/notes"), "the neighbour is gone")

      ok = browse.rename(dir .. "/" .. name, dir .. "/moved")
      assert.is_false(ok)
      assert.is_not_nil(vim.uv.fs_lstat(dir .. "/notes"), "the neighbour was renamed")
      assert.is_nil(vim.uv.fs_lstat(dir .. "/moved"))
    end)
  end

  it("still deletes an ordinary name", function()
    write(dir .. "/notes")
    assert.is_true((require("pickers.browse").delete(dir .. "/notes")))
    assert.is_nil(vim.uv.fs_lstat(dir .. "/notes"))
  end)
end)
