-- TESTS/linked_folder_spec.lua -- entries of a search root that is reached through a link, written from a buffer or the
-- cwd: Neovim resolves the folder of both, the entry keeps the spelling of the root.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- luacheck: std +busted

describe("an entry below a linked folder", function()
  local path_copy = require("pickers.entry_actions.path_copy")
  local link_insert = require("pickers.entry_actions.link_insert")
  local tmp, real, link, cwd, start, buf, linked, why

  before_each(function()
    cwd = vim.fn.getcwd()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp .. "/real/p/sub", "p")
    vim.fn.mkdir(tmp .. "/real/other", "p")
    vim.fn.mkdir(tmp .. "/elsewhere/deep", "p")
    tmp = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)), { expand_env = false })
    real, link = tmp .. "/real", tmp .. "/link"
    for _, name in ipairs({ "/p/a.md", "/p/b.md", "/p/sub/c.md", "/other/x.md" }) do
      vim.fn.writefile({ "x" }, real .. name)
    end
    vim.fn.writefile({ "x" }, tmp .. "/elsewhere/deep/e.md")
    linked, why = vim.uv.fs_symlink(real, link, { dir = true, junction = true })
    if linked then
      vim.uv.fs_symlink(tmp .. "/elsewhere/deep", real .. "/p/ext", { dir = true, junction = true })
    end
    start = vim.api.nvim_get_current_buf()
    buf = vim.fn.bufadd(real .. "/p/a.md")
    vim.api.nvim_set_current_buf(buf)
  end)

  after_each(function()
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.api.nvim_set_current_buf(start)
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.fn.delete(tmp, "rf")
  end)

  ---@return boolean
  local function no_links()
    if not linked then
      print("n/a  this system lets the account make no link to a folder: " .. tostring(why))
    end
    return not linked
  end

  local WANT = {
    ["/p/b.md"] = "./b.md",
    ["/p/sub/c.md"] = "./sub/c.md",
    ["/other/x.md"] = "../other/x.md",
    ["/p/ext/e.md"] = "./ext/e.md", -- a link below the buffer's folder stays a name
  }

  it("is copied relative to the open buffer", function()
    if no_links() then return end
    for entry, want in pairs(WANT) do
      for _, root in ipairs({ real, link }) do
        local got = path_copy.build("buffer_relative", root .. entry, { win = 0 })
        assert.equals(want, got, root .. entry)
      end
    end
  end)

  it("is inserted as a link relative to the open buffer", function()
    if no_links() then return end
    for entry, want in pairs(WANT) do
      for _, root in ipairs({ real, link }) do
        assert.equals(want, link_insert.target(root .. entry, buf, "buffer"), root .. entry)
      end
    end
  end)

  it("is written relative to the cwd", function()
    if no_links() then return end
    vim.cmd.cd(vim.fn.fnameescape(real .. "/p"))
    for _, root in ipairs({ real, link }) do
      assert.equals("sub/c.md", link_insert.target(root .. "/p/sub/c.md", buf, "cwd"), root)
      assert.equals(
        "[c.md](sub/c.md)",
        path_copy.build("markdown_link", root .. "/p/sub/c.md"),
        root
      )
      -- outside of it the path stays whole, as it is written
      assert.equals(root .. "/other/x.md", link_insert.target(root .. "/other/x.md", buf, "cwd"))
    end
  end)

  -- Windows leaves the link in the name of a buffer and in the cwd: then the base has the link, not the entry.
  it("is written short from a folder that is reached through a link", function()
    if no_links() then return end
    local relative = require("pickers.entry_actions.relative")
    for entry, want in pairs(WANT) do
      for _, root in ipairs({ real, link }) do
        assert.equals(want, relative.dotted(root .. entry, link .. "/p"), root .. entry)
      end
    end
    vim.cmd.cd(vim.fn.fnameescape(link .. "/p"))
    local getcwd = vim.fn.getcwd
    vim.fn.getcwd = function()
      return link .. "/p"
    end
    local ok, err = pcall(function()
      for _, root in ipairs({ real, link }) do
        -- what Neovim itself shortens has the separator of the system; the callers write `/`
        local short = relative.to_cwd(root .. "/p/sub/c.md")
        assert.equals("sub/c.md", (short:gsub(vim.pesc(package.config:sub(1, 1)), "/")), root)
        assert.equals(root .. "/other/x.md", relative.to_cwd(root .. "/other/x.md"), root)
      end
    end)
    vim.fn.getcwd = getcwd
    assert.is_true(ok, err)
  end)

  it("is not looked at on disk below the buffer's folder, nor on another computer", function()
    local looked, realpath = {}, vim.uv.fs_realpath
    vim.uv.fs_realpath = function(path, ...)
      looked[#looked + 1] = path
      return realpath(path, ...)
    end
    local ok, err = pcall(function()
      local relative = require("pickers.entry_actions.relative")
      assert.equals("./b.md", relative.dotted(real .. "/p/b.md", real .. "/p"))
      relative.dotted("//pickers-spec.invalid/share/b.md", real .. "/p")
      relative.dotted("//pickers-spec.invalid/share/b.md", "//pickers-spec.invalid/share/p")
    end)
    vim.uv.fs_realpath = realpath
    assert.is_true(ok, err)
    assert.same({}, looked)
  end)
end)
