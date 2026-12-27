-- TESTS/link_named_rename_spec.lua -- the buffers of a file that is renamed in the browser, when they were opened through
-- a link to its folder.
--
-- Windows leaves the link in the name of the buffer. Elsewhere Neovim resolves it, unless the link was not there yet when
-- the buffer was loaded: so the buffers are loaded first and the link is made afterwards, and no name is made up here.
-- (Making the link between naming and loading ends in E812 on Neovim 0.13, with an empty buffer.)
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted
-- luacheck: globals vim

local api, uv = vim.api, vim.uv
local browse = require("pickers.browse")

local root, real, link, cwd, notify
local said ---@type string[]

---The key of a buffer's name: which entry it is, whatever leads to it.
---@param buf integer
---@return string
local function entry(buf)
  return require("lib.nvim.fs.entry_key")(api.nvim_buf_get_name(buf))
end

---@param buf integer
---@return string[]
local function lines(buf)
  return api.nvim_buf_get_lines(buf, 0, -1, false)
end

---Buffers for these paths below `root`, those through the link with the link in their name: they are loaded while
---`link` is still a plain folder with the same files, which the link then replaces.
---@param ... string
---@return integer ...
local function open(...)
  local bufs = {}
  for i, tail in ipairs({ ... }) do
    local within = tail:match("^/link(/.*)$")
    if within then
      vim.fn.mkdir(vim.fs.dirname(link .. within), "p")
      vim.fn.writefile(vim.fn.readfile(real .. within), link .. within)
    end
    bufs[i] = vim.fn.bufadd(root .. tail)
    vim.bo[bufs[i]].buflisted = true
    vim.fn.bufload(bufs[i])
  end
  vim.fn.delete(link, "rf")
  local made, why = uv.fs_symlink(real, link, { dir = true, junction = true })
  if not made then
    print("n/a  this system lets the account make no link to a folder: " .. tostring(why))
    return nil
  end
  return unpack(bufs)
end

---The names that were asked for while `body` runs, as they were given.
---@param body fun()
---@return table<integer, string>
local function names_given(body)
  local given, set_name = {}, api.nvim_buf_set_name
  api.nvim_buf_set_name = function(buf, name)
    given[buf] = vim.fs.normalize(name)
    return set_name(buf, name)
  end
  local ok, err = pcall(body)
  api.nvim_buf_set_name = set_name
  assert(ok, err)
  return given
end

describe("browse.rename and a file opened through a link", function()
  before_each(function()
    cwd, notify, said = vim.fn.getcwd(), vim.notify, {}
    vim.notify = function(msg)
      said[#said + 1] = tostring(msg)
    end
    root = vim.fn.tempname()
    vim.fn.mkdir(root .. "/real/old/sub", "p")
    root = vim.fs.normalize(assert(uv.fs_realpath(root)))
    real, link = root .. "/real", root .. "/link"
    vim.fn.writefile({ "disk" }, real .. "/a.txt")
    vim.fn.writefile({ "deep" }, real .. "/old/sub/d.txt")
  end)

  after_each(function()
    vim.notify = notify
    -- Windows deletes no folder a process works in
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    vim.cmd("silent! %bwipeout!")
    if not uv.fs_unlink(link) then uv.fs_rmdir(link) end
    vim.fn.delete(root, "rf")
  end)

  for _, by in ipairs({ "/real", "/link" }) do
    it("follows a file that is renamed in " .. by, function()
      local buf = open("/link/a.txt")
      if not buf then return end
      local given = names_given(function()
        assert.is_true((browse.rename(root .. by .. "/a.txt", root .. by .. "/b.txt")))
      end)
      assert.equals(link .. "/b.txt", given[buf], "it keeps the way it was opened")
      assert.equals(real .. "/b.txt", entry(buf))
      assert.same({}, said)
      -- the next :w writes the new file, not the old one again
      api.nvim_buf_set_lines(buf, 0, -1, false, { "saved" })
      api.nvim_buf_call(buf, function()
        vim.cmd("silent write")
      end)
      assert.same({ "saved" }, vim.fn.readfile(real .. "/b.txt"))
      assert.is_nil(uv.fs_lstat(real .. "/a.txt"))
    end)

    it("follows a folder that is renamed in " .. by, function()
      local buf = open("/link/old/sub/d.txt")
      if not buf then return end
      local given = names_given(function()
        assert.is_true((browse.rename(root .. by .. "/old", root .. by .. "/new")))
      end)
      assert.equals(link .. "/new/sub/d.txt", given[buf], "it keeps the way it was opened")
      assert.equals(real .. "/new/sub/d.txt", entry(buf))
    end)
  end

  it("unsaved changes stay, and stay unsaved", function()
    local buf, deep = open("/link/a.txt", "/link/old/sub/d.txt")
    if not buf then return end
    for _, b in ipairs({ buf, deep }) do
      api.nvim_buf_set_lines(b, 0, -1, false, { "unsaved" })
    end
    assert.is_true((browse.rename(real .. "/a.txt", real .. "/b.txt")))
    assert.is_true((browse.rename(real .. "/old", real .. "/new")))
    assert.equals(real .. "/b.txt", entry(buf))
    assert.equals(real .. "/new/sub/d.txt", entry(deep))
    for _, b in ipairs({ buf, deep }) do
      assert.same({ "unsaved" }, lines(b))
      assert.is_true(vim.bo[b].modified)
    end
    assert.same({ "disk" }, vim.fn.readfile(real .. "/b.txt"))
  end)

  it("two buffers of one file: the one with unsaved changes follows, the other is named", function()
    for _, dirty in ipairs({ 1, 2 }) do
      local from = ("/f%d.txt"):format(dirty)
      vim.fn.writefile({ "disk" }, real .. from)
      if dirty == 2 then uv.fs_unlink(link) end
      local bufs = { open("/real" .. from, "/link" .. from) }
      if not bufs[1] then return end
      if bufs[1] == bufs[2] then
        print("n/a  Neovim made one buffer of the two names")
        return
      end
      said = {}
      api.nvim_buf_set_lines(bufs[dirty], 0, -1, false, { "unsaved" })
      assert.is_true((browse.rename(real .. from, real .. "/new" .. dirty .. ".txt")))
      local other = bufs[3 - dirty]
      assert.equals(real .. "/new" .. dirty .. ".txt", entry(bufs[dirty]))
      assert.same({ "unsaved" }, lines(bufs[dirty]))
      assert.is_true(vim.bo[bufs[dirty]].modified)
      -- Neovim refuses a second buffer of one file (E95); where it does not, both have followed
      assert.is_true(api.nvim_buf_is_valid(other))
      assert.same({ "disk" }, lines(other))
      if entry(other) ~= real .. "/new" .. dirty .. ".txt" then
        assert.equals(1, #said)
        assert.matches("buffer " .. other .. " keeps the old name", said[1])
      end
    end
  end)

  it("two buffers with unsaved changes: no text is lost, and it is said", function()
    local a, b = open("/real/a.txt", "/link/a.txt")
    if not a or a == b then return end
    api.nvim_buf_set_lines(a, 0, -1, false, { "one" })
    api.nvim_buf_set_lines(b, 0, -1, false, { "two" })
    assert.is_true((browse.rename(real .. "/a.txt", real .. "/b.txt")))
    assert.same({ { "one" }, { "two" } }, { lines(a), lines(b) })
    assert.is_true(vim.bo[a].modified and vim.bo[b].modified)
    if entry(a) ~= entry(b) then assert.matches("and its unsaved changes", said[1]) end
  end)

  it("a rename that fails changes no buffer", function()
    local buf, deep = open("/link/a.txt", "/link/old/sub/d.txt")
    if not buf then return end
    local before = { api.nvim_buf_get_name(buf), api.nvim_buf_get_name(deep) }
    vim.fn.writefile({ "there" }, real .. "/there.txt")
    assert.is_false((browse.rename(real .. "/a.txt", real .. "/there.txt")))
    assert.is_false((browse.rename(real .. "/a.txt", real .. "/no/such/folder.txt")))
    assert.is_false((browse.rename(real .. "/old", real .. "/no/such/folder")))
    assert.same(before, { api.nvim_buf_get_name(buf), api.nvim_buf_get_name(deep) })
  end)

  it("the file that a renamed link leads to keeps its buffer", function()
    if not uv.fs_symlink(real .. "/a.txt", real .. "/ln.txt") then
      print("n/a  this system lets the account make no link to a file")
      return
    end
    local buf = open("/real/a.txt")
    if not buf then return end
    local before = api.nvim_buf_get_name(buf)
    assert.is_true((browse.rename(real .. "/ln.txt", real .. "/ln2.txt")))
    assert.equals(before, api.nvim_buf_get_name(buf))
  end)

  it("a renamed link to a folder takes along what was opened through it", function()
    local buf = open("/link/a.txt")
    if not buf then return end
    local given = names_given(function()
      assert.is_true((browse.rename(link, root .. "/link2")))
    end)
    link = root .. "/link2"
    assert.equals(link .. "/a.txt", given[buf])
    assert.equals(real .. "/a.txt", entry(buf))
  end)
end)
