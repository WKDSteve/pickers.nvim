-- TESTS/audit_spec.lua -- defects found by reading the plugin module by module, one case each (what went
-- wrong for the user is said in the case). Engines are stand-ins; files live in a temp folder.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- luacheck: std +busted

local tmp

---@param rel string
---@return string
local function at(rel)
  return tmp .. "/" .. rel
end

---Runs `body` with `fakes` in `package.loaded` and `drop` loaded anew, and puts everything back.
---@param fakes table<string, any>
---@param drop string[]
---@param body fun()
local function with_modules(fakes, drop, body)
  local saved = {}
  for name in pairs(fakes) do
    saved[name] = package.loaded[name] or false
  end
  for _, name in ipairs(drop) do
    saved[name] = package.loaded[name] or false
    package.loaded[name] = nil
  end
  for name, fake in pairs(fakes) do
    package.loaded[name] = fake
  end
  local ok, err = pcall(body)
  for name, old in pairs(saved) do
    package.loaded[name] = old or nil
  end
  assert(ok, err)
end

before_each(function()
  tmp = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")))
    .. "/pickers-audit-"
    .. vim.uv.hrtime()
  vim.fn.mkdir(tmp, "p")
  require("pickers.config").reset()
end)

after_each(function()
  vim.cmd("silent! %bwipeout!")
  vim.fn.delete(tmp, "rf")
end)

describe("browse", function()
  local browse = require("pickers.browse")

  it(
    "new file: the buffer in the current window keeps its name (fileops.nvim installed)",
    function()
      vim.fn.writefile({ "main" }, at("main.lua"))
      vim.cmd.edit(at("main.lua"))
      local main = vim.api.nvim_get_current_buf()
      local fake = {
        -- what fileops does: it names the CURRENT buffer
        edit_new = function(path)
          vim.api.nvim_buf_set_name(0, path)
          return true
        end,
        notify_change = function() end,
      }
      with_modules({ ["fileops.ops.file"] = fake }, {}, function()
        assert.is_true(browse.new_file(at("new.lua")))
      end)
      assert.equals(at("main.lua"), vim.api.nvim_buf_get_name(main))
      assert.equals(at("new.lua"), vim.api.nvim_buf_get_name(0))
      assert.same({ "" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    end
  )
end)

describe("browse.new_dir", function()
  it("a file of that name is reported, not raised", function()
    local browse = require("pickers.browse")
    vim.fn.writefile({ "x" }, at("name"))
    local ok, made = pcall(browse.new_dir, at("name"))
    assert.is_true(ok, tostring(made))
    assert.is_false(made)
    assert.equals(1, vim.fn.filereadable(at("name")))
  end)
end)

describe("browse.rename", function()
  local browse = require("pickers.browse")

  it("does not overwrite a link whose target is gone", function()
    vim.fn.writefile({ "x" }, at("file"))
    if not vim.uv.fs_symlink(at("nowhere"), at("link")) then
      print("n/a  this user may not create a link here")
      return
    end
    local ok = browse.rename(at("file"), at("link"))
    assert.is_false(ok)
    assert.equals("link", vim.uv.fs_lstat(at("link")).type)
    assert.equals(1, vim.fn.filereadable(at("file")))
  end)
end)

describe("browse.rename and open buffers", function()
  local browse = require("pickers.browse")

  it("a buffer below a renamed folder follows it", function()
    vim.fn.mkdir(at("old"))
    vim.fn.mkdir(at("old-other"))
    vim.fn.writefile({ "x" }, at("old/f.txt"))
    vim.fn.writefile({ "y" }, at("old-other/g.txt"))
    vim.cmd.edit(at("old-other/g.txt"))
    local other = vim.api.nvim_get_current_buf()
    vim.cmd.edit(at("old/f.txt"))
    assert.is_true((browse.rename(at("old"), at("new"))))
    assert.equals(at("new/f.txt"), vim.api.nvim_buf_get_name(0))
    assert.equals(at("old-other/g.txt"), vim.api.nvim_buf_get_name(other))
  end)
end)

describe("browse and the spelling of paths", function()
  local browse = require("pickers.browse")
  local windows = vim.fn.has("win32") == 1

  it("a buffer opened in another case follows its renamed folder on Windows", function()
    if not windows then
      print("n/a  the case of a path counts here")
      return
    end
    vim.fn.mkdir(at("Old"))
    vim.fn.writefile({ "x" }, at("Old/f.txt"))
    vim.cmd.edit(tmp:lower() .. "/old/f.txt")
    assert.is_true((browse.rename(at("Old"), at("New"))))
    local name = vim.fs.normalize(vim.api.nvim_buf_get_name(0))
    -- the folders before it stay as they were written when the file was opened
    assert.equals(at("New/f.txt"):lower(), name:lower())
    assert.equals("/New/f.txt", name:sub(-#"/New/f.txt"))
  end)

  it("a rename that changes the case only is one", function()
    vim.fn.writefile({ "x" }, at("Readme.md"))
    local ok, err = browse.rename(at("Readme.md"), at("README.md"))
    assert.is_true(ok, tostring(err))
    local names = {}
    for name in vim.fs.dir(tmp) do
      names[#names + 1] = name
    end
    assert.same({ "README.md" }, names)
  end)

  it("a hard link of the new name is an entry of its own, not the file in another case", function()
    vim.fn.writefile({ "x" }, at("Readme.md"))
    if vim.uv.fs_lstat(at("README.md")) then
      print("n/a  the case of a path does not count here")
      return
    end
    assert(vim.uv.fs_link(at("Readme.md"), at("README.md")))
    local ok, err = browse.rename(at("Readme.md"), at("README.md"))
    assert.is_false(ok)
    assert.matches("^exists", err)
  end)

  it("the root of a drive lists the root, not the working directory", function()
    if not windows then
      print("n/a  no drives here")
      return
    end
    local drive = tmp:sub(1, 2)
    vim.fn.writefile({ "x" }, at("only-here.txt"))
    local cwd = vim.fn.getcwd()
    vim.cmd.cd(vim.fn.fnameescape(tmp))
    local listed = browse.entries(drive .. "/", { actions = false })
    vim.cmd.cd(vim.fn.fnameescape(cwd))
    assert.is_true(#listed > 0)
    for _, e in ipairs(listed) do
      assert.not_equals("only-here.txt", e.text)
    end
  end)

  it("a scratch buffer below a renamed folder keeps its text", function()
    vim.fn.mkdir(at("old"))
    vim.fn.writefile({ "disk" }, at("old/f.txt"))
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, at("old/f.txt"))
    vim.api.nvim_set_option_value("buftype", "nofile", { buf = buf })
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "scratch" })
    vim.api.nvim_set_option_value("modified", false, { buf = buf })
    assert.is_true((browse.rename(at("old"), at("new"))))
    assert.same({ "scratch" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it("a new file below something that is no folder is reported, not raised", function()
    vim.fn.writefile({ "x" }, at("name"))
    local ok, made = pcall(browse.new_file, at("name/sub/f.txt"))
    assert.is_true(ok, tostring(made))
    assert.is_false(made)
  end)

  it("a variable typed after :Pickers browse is expanded", function()
    local got
    with_modules({
      ["pickers.browse"] = {
        open = function(dir)
          got = dir
        end,
      },
    }, {}, function()
      vim.fn.setenv("PICKERS_AUDIT", tmp)
      require("pickers").setup({})
      vim.cmd("Pickers browse $PICKERS_AUDIT/sub")
      vim.fn.setenv("PICKERS_AUDIT", vim.NIL)
    end)
    assert.equals(at("sub"), got)
  end)
end)

describe("browse.rename and :w", function()
  local browse = require("pickers.browse")

  it("the next :w of the renamed file is not refused", function()
    vim.fn.writefile({ "x" }, at("a.txt"))
    vim.cmd.edit(at("a.txt"))
    assert.is_true((browse.rename(at("a.txt"), at("b.txt"))))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "changed" })
    local ok, err = pcall(vim.cmd, "write")
    assert.is_true(ok, tostring(err))
    assert.same({ "changed" }, vim.fn.readfile(at("b.txt")))
  end)

  it("unsaved changes survive the rename", function()
    vim.fn.writefile({ "x" }, at("a.txt"))
    vim.cmd.edit(at("a.txt"))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
    assert.is_true((browse.rename(at("a.txt"), at("b.txt"))))
    assert.same({ "unsaved" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    assert.is_true(vim.bo.modified)
  end)
end)

describe("entry actions on fzf-lua", function()
  local ICON = "\239\130\156\226\128\130" -- an icon and fzf-lua's separator (U+2002)

  ---The part of fzf-lua's own `path.entry_to_file` these rows need.
  local fake_path = {
    entry_to_file = function(line, o)
      local rest = line:gsub("^.*\226\128\130", "")
      local file, lnum = rest:match("^(.-):(%d+):")
      return { path = o.cwd .. "/" .. (file or rest), line = tonumber(lnum) or 0 }
    end,
  }

  ---@param key string
  ---@param line string
  ---@param o table
  ---@return string|nil
  local function copied(key, line, o)
    local got, resumed
    local fakes = {
      ["fzf-lua.path"] = fake_path,
      ["fzf-lua"] = {
        resume = function()
          resumed = true
        end,
      },
      ["pickers.entry_actions.path_copy"] = setmetatable({
        run = function(_, paths)
          got = paths[1]
        end,
      }, { __index = require("pickers.entry_actions.path_copy") }),
    }
    with_modules(fakes, { "pickers.entry_actions.adapters.fzf" }, function()
      require("pickers.entry_actions.adapters.fzf").get_actions()[key]({ line }, o)
      vim.wait(1000, function()
        return resumed
      end, 5)
    end)
    return got
  end

  it("a file name with a space is taken whole, below the picker's own root", function()
    assert.equals(at("my file.txt"), copied("ctrl-y", ICON .. "my file.txt", { cwd = tmp }))
    assert.equals(at("sub/my file.txt"), copied("ctrl-y", "sub/my file.txt", { cwd = tmp }))
  end)

  it("a grep row gives its file, not a word of the matched text", function()
    assert.equals(at("a.lua"), copied("ctrl-y", ICON .. "a.lua:12:3:local x = 1", { cwd = tmp }))
    assert.equals(at("a.lua"), copied("ctrl-y", "a.lua:12:3:\treturn x", { cwd = tmp }))
  end)

  it("the hidden file of a list row still counts", function()
    assert.equals(at("b c.lua"), copied("ctrl-y", "[ M] b c.lua\t" .. at("b c.lua"), { cwd = "/" }))
  end)

  it("the window behind the list is the one of the run", function()
    -- fzf-lua has cleared its own context by then
    local wins = {}
    local fakes = {
      ["fzf-lua"] = { resume = function() end },
      ["fzf-lua.path"] = fake_path,
      ["fzf-lua.utils"] = { __CTX = function() end },
      ["pickers.entry_actions.path_copy"] = setmetatable({
        run = function(_, _, opts)
          wins[#wins + 1] = opts.win
        end,
      }, { __index = require("pickers.entry_actions.path_copy") }),
      ["pickers.entry_actions.open_background"] = {
        run = function(_, opts)
          wins[#wins + 1] = opts.win
        end,
      },
    }
    with_modules(fakes, { "pickers.entry_actions.adapters.fzf" }, function()
      local actions = require("pickers.entry_actions.adapters.fzf").get_actions()
      local o = { cwd = tmp, __CTX = { winid = 77, bufnr = 1 } }
      actions["alt-j"]({ "a.lua" }, o)
      actions["ctrl-o"]({ "a.lua" }, o)
      vim.wait(100) -- both open the list again a moment later
    end)
    assert.same({ 77, 77 }, wins)
  end)

  it("create file asks in the folder of the row", function()
    local got
    local fakes = {
      ["fzf-lua.path"] = fake_path,
      ["pickers.entry_actions.create_file"] = {
        run = function(path)
          got = path
        end,
      },
    }
    with_modules(fakes, { "pickers.entry_actions.adapters.fzf" }, function()
      local actions = require("pickers.entry_actions.adapters.fzf").get_actions()
      actions["ctrl-a"]({ "sub dir/f.txt" }, { cwd = tmp })
      vim.wait(1000, function()
        return got ~= nil
      end, 5)
    end)
    assert.equals(at("sub dir/f.txt"), got)
  end)
end)

describe("quickfix filter", function()
  local quickfix = require("pickers.quickfix")

  ---@param title string
  ---@param names string[]
  local function new_list(title, names)
    local items = {}
    for i, name in ipairs(names) do
      items[i] = { filename = at(name), lnum = 1, text = name }
    end
    vim.fn.setqflist({}, " ", { title = title, items = items })
  end

  ---`zf`, "text contains <term>".
  ---@param term string
  local function type_filter(term)
    local select, input = vim.ui.select, vim.ui.input
    vim.ui.select = function(choices, _, cb)
      for _, c in ipairs(choices) do
        if c.field == "text" and not c.negate then return cb(c) end
      end
    end
    vim.ui.input = function(_, cb)
      cb(term)
    end
    local ok, err = pcall(quickfix.filter)
    vim.ui.select, vim.ui.input = select, input
    assert(ok, err)
  end

  it("the first filter typed into a list is applied", function()
    new_list("A", { "one", "two", "three" })
    vim.cmd("copen")
    type_filter("two")
    assert.equals(1, #vim.fn.getqflist())
    quickfix.restore()
    assert.equals(3, #vim.fn.getqflist())
  end)

  it("so is the first one after the list was replaced, without the old clauses", function()
    new_list("A", { "one", "two" })
    vim.cmd("copen")
    type_filter("two")
    vim.fn.setqflist({}, "r", { title = "B", items = { { text = "x1" }, { text = "x2" } } })
    type_filter("x2")
    assert.equals(1, #vim.fn.getqflist())
  end)

  it("restore leaves another list alone that was changed as often", function()
    new_list("A", { "one", "two" })
    vim.cmd("copen")
    type_filter("two")
    local tick = vim.fn.getqflist({ changedtick = 0 }).changedtick
    new_list("B", { "other" })
    while vim.fn.getqflist({ changedtick = 0 }).changedtick < tick do
      vim.fn.setqflist({}, "a", { title = "B" })
    end
    assert.equals(tick, vim.fn.getqflist({ changedtick = 0 }).changedtick)
    quickfix.restore()
    local now = vim.fn.getqflist({ title = 0, items = 0 })
    assert.equals("B", now.title)
    assert.equals("other", now.items[1].text)
  end)
end)

describe("the folder picker", function()
  it("telescope: the absolute path fd prints is not joined onto the cwd again", function()
    vim.fn.mkdir(at("sub"))
    local spec, picked, act, selected
    local fakes = {
      ["telescope.builtin"] = {},
      ["telescope.pickers"] = {
        new = function(_, s)
          spec = s
          return { find = function() end }
        end,
      },
      ["telescope.finders"] = {
        new_oneshot_job = function(_, o)
          return o
        end,
      },
      ["telescope.config"] = {
        values = { file_sorter = function() end, file_previewer = function() end },
      },
      ["telescope.actions"] = {
        close = function() end,
        select_default = {
          replace = function(_, fn)
            act = fn
          end,
        },
      },
      ["telescope.actions.state"] = {
        get_current_picker = function()
          return {
            get_selection = function()
              -- `fd --type d . <absolute cwd>` prints absolute paths
              return selected and spec.finder.entry_maker(at("sub") .. "/")
            end,
          }
        end,
        -- one global for all pickers: the entry of the last one
        get_selected_entry = function()
          return { path = at("other") }
        end,
      },
    }
    local executable = vim.fn.executable
    vim.fn.executable = function()
      return 1
    end
    local ok, err = pcall(with_modules, fakes, { "pickers.engines.telescope" }, function()
      require("pickers.engines.telescope").pick_dir({
        cwd = tmp,
        on_select = function(path)
          picked = path
        end,
      })
      spec.attach_mappings(0, function() end)
      act(0)
      assert.is_nil(picked, "an early <CR> does not take the last picker's folder")
      selected = true
      act(0)
    end)
    vim.fn.executable = executable
    assert(ok, err)
    assert.equals(at("sub"), picked)
  end)

  it("fzf-lua: the icon in front of a row is not part of the folder", function()
    local picked
    local fakes = {
      ["fzf-lua"] = {
        files = function(o)
          o.actions["default"]({ "\239\129\187\226\128\130sub dir/" }, { cwd = tmp })
        end,
      },
      ["fzf-lua.path"] = {
        entry_to_file = function(line, o)
          return { path = o.cwd .. "/" .. line:gsub("^.*\226\128\130", "") }
        end,
      },
      ["pickers.engines.fzf_version"] = {
        install = function()
          return false
        end,
      },
    }
    with_modules(fakes, { "pickers.engines.fzf" }, function()
      require("pickers.engines.fzf").pick_dir({
        cwd = tmp,
        on_select = function(path)
          picked = path
        end,
      })
    end)
    assert.equals(at("sub dir"), picked)
  end)
end)

describe("pick_item on fzf-lua", function()
  ---What fzf gets, and what comes back for row `n`.
  ---@param items (string|table)[]
  ---@param n integer
  ---@return string[] lines
  ---@return any picked
  ---@return string|nil preview
  local function pick(items, n)
    local lines, picked, preview
    local fakes = {
      ["fzf-lua"] = {
        fzf_exec = function(l, o)
          lines = l
          if o.preview then preview = o.preview({ l[n] }) end
          o.actions["default"]({ l[n] }, {})
        end,
      },
      ["pickers.engines.fzf_version"] = {
        install = function()
          return false
        end,
      },
    }
    with_modules(fakes, { "pickers.engines.fzf" }, function()
      require("pickers.engines.fzf").pick_item({
        prompt = "P",
        items = items,
        on_select = function(item)
          picked = item
        end,
      })
    end)
    return lines, picked, preview
  end

  it("a text of several lines is one row, and the item comes back", function()
    local item = { text = "first\nsecond" }
    local lines, picked = pick({ item, "other" }, 1)
    assert.equals("first second", lines[1])
    assert.equals(item, picked)
  end)

  it("a tab in the text does not hide the file behind it", function()
    vim.fn.writefile({ "content" }, at("f.txt"))
    local item = { text = "f.txt:3:\tlocal x", file = at("f.txt") }
    local lines, picked, preview = pick({ item }, 1)
    assert.equals("f.txt:3: local x\t" .. at("f.txt"), lines[1])
    assert.equals(item, picked)
    assert.equals("content", preview)
  end)

  it("two rows of one file that read the same stay two", function()
    vim.fn.writefile({ "content" }, at("f.txt"))
    local a = { text = "return x", file = at("f.txt"), lnum = 3 }
    local b = { text = "return x", file = at("f.txt"), lnum = 9 }
    local lines, picked, preview = pick({ a, b }, 1)
    assert.are_not.equal(lines[1], lines[2])
    assert.equals(3, picked.lnum)
    assert.equals("content", preview)
    -- the entry actions read the file out of such a row, too
    assert.equals(at("f.txt"), require("pickers.entry_actions.extract.fzf")({ lines[1] }))
  end)
end)

describe("a generated preview", function()
  local pm = require("pickers.preview_modes")

  ---The lines of `spec`, put into a buffer as telescope and snacks do.
  ---@param spec Pickers.PreviewSpec
  ---@return string[]
  local function drawn(spec)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, spec.lines)
    return vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  end

  it("a line with a break in it is two lines, not an error", function()
    local state = pm.new({
      items = { "x" },
      preview = function()
        return { lines = { "a\nb", 3 }, ft = "text" }
      end,
    })
    local spec = state:spec("x")
    assert.same({ "a", "b", "3" }, drawn(spec))
    assert.equals("text", spec.ft)
  end)

  it("an error message of several lines is shown", function()
    local state = pm.new({
      items = { "x" },
      preview = function()
        error("first\nsecond", 0)
      end,
    })
    assert.same({ "preview failed: first", "second" }, drawn(state:spec("x")))
  end)

  it("the lines of an item's own previews, too", function()
    local item = { text = "x", previews = { normal = { lines = { "a\nb" } } } }
    assert.same({ "a", "b" }, drawn(pm.new({ items = { item } }):spec(item)))
  end)
end)

describe("the mouse menu", function()
  local mouse = require("pickers.preview_mouse")

  ---@param items table[]
  ---@param label string
  local function click(items, label)
    local picker = {
      close = function() end,
      current = function() end,
      items = function()
        return items
      end,
    }
    for _, entry in ipairs(mouse.menu_items(picker, "list", vim.api.nvim_get_current_win())) do
      if entry.name == label or entry.label == label then
        return (entry.cmd or entry.action or entry.fn)()
      end
    end
    error("no such entry: " .. label)
  end

  it("all entries in a new buffer: an entry of several lines is one line there", function()
    click({ { text = "a\nb" }, { text = "c" } }, "Open all entries in a new buffer")
    vim.wait(1000, function()
      return vim.api.nvim_buf_line_count(0) > 1
    end, 5)
    assert.same({ "a b", "c" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  end)
end)

describe("a double click in the preview", function()
  it("jumps to the clicked line of a file with CRLF line ends", function()
    local mouse = require("pickers.preview_mouse")
    vim.fn.writefile({ "one\r", "two\r", "three\r" }, at("dos.txt"), "b")
    -- telescope and fzf-lua split the preview at \r\n: its lines have no \r
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one", "two", "three" })
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_cursor(win, { 3, 0 })
    local asked
    local find = mouse.find_picker
    mouse.find_picker = function()
      return { preview = { item = { file = at("dos.txt"), pos = { 1, 0 } } } }
    end
    local dialog = {
      yesno = function(q)
        asked = q
      end,
    }
    local ok, err = pcall(with_modules, { ["lib.nvim.ui.dialog"] = dialog }, {}, function()
      mouse.preview_double_click(win)
    end)
    mouse.find_picker = find
    assert(ok, err)
    assert.truthy(asked:find("dos.txt:3", 1, true), asked)
  end)
end)

describe("a $NAME in a file name", function()
  local LIT = "$HOME.txt"

  it("is not replaced by the environment variable", function()
    local report = require("pickers.engines.report")
    assert.equals("/r/" .. LIT, report.absolute(LIT, "/r"))
    local mouse = require("pickers.preview_mouse")
    assert.equals("/r/" .. LIT, mouse.item_path({ file = "/r/" .. LIT }))
  end)

  it("the browser opens a folder called so", function()
    local browse = require("pickers.browse")
    vim.fn.mkdir(at("$HOME"))
    vim.fn.writefile({ "x" }, at("$HOME/f.txt"))
    local texts = vim.tbl_map(function(e)
      return e.text
    end, browse.entries(at("$HOME"), { actions = false }))
    assert.is_true(vim.tbl_contains(texts, "f.txt"), vim.inspect(texts))
  end)
end)

describe("letters outside ASCII", function()
  it("match whatever their case, as ASCII ones do", function()
    local score = require("pickers.smart.score")
    local w = { filename = 1, content = 1, both = 1 }
    assert.is_number(score.score_file("übersicht", "docs/Übersicht.md", w))
    assert.is_number(score.score_file("ÜBERSICHT", "docs/übersicht.md", w))
  end)

  it("smart and filegrep find the file by its name", function()
    vim.fn.writefile({ "x" }, at("Übersicht.md"))
    vim.fn.writefile({ "x" }, at("other.md"))
    local search = require("pickers.smart.search")
    local entry = {
      root = tmp,
      rels = { "Übersicht.md", "other.md" },
      names = { "Übersicht.md", "other.md" },
      lower = { ("Übersicht.md"):lower(), "other.md" },
      done = true,
      ok = true,
    }
    local listing = search.listing
    search.listing = function()
      return entry
    end
    local ok, files = pcall(search.listed, tmp, {}, "übers", 100)
    local ok2, exact = pcall(search.listed, tmp, {}, "Übers", 100)
    search.listing = listing
    assert(ok and ok2)
    assert.equals(1, #files)
    assert.equals("Übersicht.md", files[1].path)
    assert.equals(1, #exact)
  end)

  it("the quickfix filter, too", function()
    local refine = require("pickers.refine")
    local keep = refine.predicate({ { field = "t", term = "übers" } }, {
      t = function(item)
        return item
      end,
    })
    assert.is_true(keep("Übersicht"))
  end)
end)

describe("copy the folder of an entry", function()
  it("a folder gives its parent, not itself", function()
    local windows_root = vim.fn.has("win32") == 1 and tmp:sub(1, 3) or nil
    local copy = require("pickers.entry_actions.path_copy")
    vim.fn.mkdir(at("sub"))
    vim.fn.writefile({ "x" }, at("sub/f.txt"))
    assert.equals(tmp, copy.build("dirname", at("sub")))
    assert.equals(tmp, copy.build("dirname", at("sub") .. "/"))
    assert.equals(at("sub"), copy.build("dirname", at("sub/f.txt")))
    local top = windows_root or "/"
    assert.equals(top, copy.build("dirname", top))
  end)
end)

describe(":PickersRepeat", function()
  ---Dispatches `:Pickers <fargs>` and repeats it; what the engine got both times.
  ---@param opts table
  ---@return table first
  ---@return table again
  local function twice(opts)
    local calls = {}
    local engine = {
      pick_files = function(o)
        calls[#calls + 1] = o
      end,
    }
    local engines = {
      load = function()
        return engine
      end,
    }
    with_modules({ ["pickers.engines"] = engines }, { "pickers.last" }, function()
      require("pickers.command").handle(opts)
      require("pickers.last").run()
    end)
    return calls[1], calls[2]
  end

  it("keeps the search flags of the command", function()
    local first, again = twice({ fargs = { "cwd", "files", "all" } })
    assert.is_true(first.find.no_ignore)
    assert.same(first.find, again.find)
  end)

  it("starts with an empty prompt, as documented", function()
    local first, again = twice({ fargs = { "cwd", "files" }, query = "typed" })
    assert.equals("typed", first.query)
    assert.is_nil(again.query)
  end)
end)

describe("the tab title", function()
  it("is in the prompt of every action", function()
    local prompts = {}
    local function keep(o)
      prompts[#prompts + 1] = o.prompt
    end
    local engine = { pick_files = keep, live_grep = keep, smart = keep }
    local tabs = {
      title_suffix = function()
        return " [2/3 cwd x]"
      end,
    }
    local search = setmetatable({ prefetch = function() end }, {
      __index = require("pickers.smart.search"),
    })
    with_modules({ ["pickers.tabs"] = tabs, ["pickers.smart.search"] = search }, {}, function()
      for _, action in ipairs({ "files", "grep", "smart" }) do
        require("pickers.actions." .. action).run({ roots = { tmp }, prompt = "P> " }, engine)
      end
    end)
    assert.same({ "P>  [2/3 cwd x]", "P>  [2/3 cwd x]", "P>  [2/3 cwd x]" }, prompts)
  end)
end)

describe("the drives", function()
  ---@param stdout string
  ---@return string[]
  local function roots(stdout)
    local got, cmd
    local system, isdirectory = vim.system, vim.fn.isdirectory
    vim.system = function(argv, _, cb)
      cmd = argv
      cb({ code = 0, signal = 0, stdout = stdout })
    end
    vim.fn.isdirectory = function()
      return 1
    end
    local function no()
      return false
    end
    local ok, err = pcall(with_modules, {
      ["lib.nvim.cross.platform.is_wsl"] = no,
      ["lib.nvim.cross.platform.is_windows"] = no,
    }, { "pickers.sources.drives" }, function()
      local drives = require("pickers.sources.drives")
      drives.clear()
      drives.roots(function(r)
        got = r
      end)
      vim.wait(1000, function()
        return got ~= nil
      end, 5)
      drives.clear()
    end)
    vim.system, vim.fn.isdirectory = system, isdirectory
    assert(ok, err)
    -- GNU df: "options -P and --output are mutually exclusive"
    assert.is_false(vim.tbl_contains(cmd, "-P"))
    return got
  end

  it("leaves out pseudo file systems and mounts below another one", function()
    local head = "Type     Mounted on\n"
    assert.same(
      { "/" },
      roots(head .. "tmpfs /run\next4 /\nvfat /boot/efi\nexfat /media/my disk\n")
    )
    assert.same({ "/" }, roots(head .. "overlay /\next4 /data\n"))
    assert.same(
      { "/data", "/data2", "/my disk" },
      roots(head .. "ext4 /data2\nproc /proc\next4 /data/in\next4 /data\nexfat /my disk\n")
    )
  end)

  it("takes the fixed list when df does not know the option", function()
    assert.same({ "/", "/Volumes", "/media", "/mnt" }, roots(""))
  end)
end)
