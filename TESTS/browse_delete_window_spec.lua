-- TESTS/browse_delete_window_spec.lua -- the browser's delete goes by name after a question: what takes the place of
-- the chosen entry while the question is open stays. Without fileops, where the delete is `vim.fn.delete(path, "rf")`.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted
-- luacheck: globals vim

local uv = vim.uv
local browse = require("pickers.browse")

local DIALOG, FILEOPS = "lib.nvim.ui.dialog", "fileops.ops.file"

local root, notify, dialog, fileops
local said ---@type string[]

---Choose "delete" and the entry `name`, run `meanwhile` while the question is open, then say yes.
---@param name string
---@param meanwhile fun(path: string)
local function delete_after(name, meanwhile)
  local picks = 0
  local engine = {
    pick_item = function(spec)
      picks = picks + 1
      -- 1: the browser, 2: "Delete which?"; after that the browser opens again and nothing is chosen
      for _, item in ipairs(spec.items) do
        if
          (picks == 1 and item.action == "delete")
          or (picks == 2 and item.path == root .. "/" .. name)
        then
          spec.on_select(item)
          return
        end
      end
    end,
  }
  package.loaded[DIALOG] = {
    yesno = function(_, _, answered)
      meanwhile(root .. "/" .. name)
      answered(true)
    end,
  }
  browse.open(root, { engine_mod = engine })
end

describe("browse: delete and what happens while the question is open", function()
  before_each(function()
    notify, said = vim.notify, {}
    dialog, fileops = package.loaded[DIALOG], package.loaded[FILEOPS]
    package.loaded[FILEOPS] = true -- no table: the browser takes its own delete
    vim.notify = function(msg)
      said[#said + 1] = tostring(msg)
    end
    root = vim.fn.tempname()
    vim.fn.mkdir(root, "p")
    root = vim.fs.normalize(assert(uv.fs_realpath(root)))
    vim.fn.writefile({ "old" }, root .. "/a.txt")
  end)

  after_each(function()
    vim.notify = notify
    package.loaded[DIALOG], package.loaded[FILEOPS] = dialog, fileops
    vim.fn.delete(root, "rf")
  end)

  it("deletes what is still the entry that was asked about", function()
    delete_after("a.txt", function() end)
    assert.is_nil(uv.fs_lstat(root .. "/a.txt"))
  end)

  it("keeps a file that was written there meanwhile, and says why", function()
    delete_after("a.txt", function(path)
      assert(uv.fs_unlink(path))
      vim.fn.writefile({ "something new and longer" }, path)
    end)
    assert.are.same({ "something new and longer" }, vim.fn.readfile(root .. "/a.txt"))
    assert.is_truthy(table.concat(said, "\n"):find("not what the question was about", 1, true))
  end)

  it("keeps a folder that took the place of the file, with what is in it", function()
    delete_after("a.txt", function(path)
      assert(uv.fs_unlink(path))
      vim.fn.mkdir(path, "p")
      vim.fn.writefile({ "kept" }, path .. "/inner.txt")
    end)
    assert.are.same({ "kept" }, vim.fn.readfile(root .. "/a.txt/inner.txt"))
    assert.is_truthy(table.concat(said, "\n"):find("not what the question was about", 1, true))
  end)
end)
