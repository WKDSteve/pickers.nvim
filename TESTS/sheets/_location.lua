-- TESTS/sheets/_location.lua -- what the sheets pickers.location-<engine> do in their child editor (not a sheet), the
-- same on every engine: a list of `lib.nvim.pick` whose rows are places in files (`location`). The preview shows the
-- line in the colours of the file, the engine's own keys for a split, a tab and the quickfix list open the place, a
-- file on another computer is not looked at, and a list without places says so on those keys. With a lib.nvim that
-- has no places the option counts for nothing, and the list answers as before.
-- A second part, for the sheets pickers.location-again-<engine>: the entry actions for a file (copy the path, reveal it,
-- open it in the background) ask for the place, and a list that the engine brings back answers again.
-- The steps run as a coroutine beside the editor, so that the keys typed here are read in between.

-- luacheck: globals vim

---How an engine is open and takes input, and its keys. `none`: what a key for a split does without places.
local ENGINES = {
  telescope = {
    open = function()
      return vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"
    end,
    split = "<C-x>",
    quickfix = "<C-q>",
    none = "says",
    own_key = function()
      local actions = require("telescope.actions")
      require("telescope").setup({
        defaults = { mappings = { i = { ["<M-z>"] = actions.file_vsplit } } },
      })
    end,
  },
  fzf = {
    open = function()
      -- fzf drops what is typed before it has drawn its counter, and while it still reads (a spinner beside the
      -- counter, or nothing read yet) a key finds no row
      if vim.bo.filetype ~= "fzf" or vim.fn.mode() ~= "t" then return false end
      local screen = _G.screen_text()
      for _, turn in ipairs({ "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }) do
        if screen:find(turn .. " %d+/%d+") then return false end
      end
      local total = screen:match("%d+/(%d+)")
      return total ~= nil and total ~= "0"
    end,
    split = "<C-s>",
    quickfix = "<M-q>",
    -- fzf is gone when a key runs: one with nothing to open is a dismissal
    closes = true,
    own_key = function()
      require("fzf-lua").setup({
        actions = { files = { true, ["alt-z"] = require("fzf-lua.actions").file_vsplit } },
      })
    end,
  },
  snacks = {
    open = function()
      return #_G.Snacks.picker.get() > 0 and vim.fn.mode() == "i"
    end,
    split = "<C-s>",
    quickfix = "<C-q>",
    none = "chooses",
    own_key = function()
      require("snacks").setup({
        picker = {
          enabled = true,
          win = { input = { keys = { ["<M-z>"] = { "edit_vsplit", mode = { "i", "n" } } } } },
        },
      })
    end,
  },
  native = {
    open = function()
      return vim.bo.filetype == "pickers_input" and vim.fn.mode() == "i"
    end,
    split = "<C-s>",
    none = "says",
    own_key = function() end,
  },
}

local dir = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")))
  .. "/location"
vim.fn.mkdir(dir, "p")
for _, name in ipairs({ "a.lua", "$HOME.lua" }) do
  local lines = {}
  for i = 1, 120 do
    lines[i] = ("local v%d = %d -- in %s"):format(i, i, name)
  end
  vim.fn.writefile(lines, dir .. "/" .. name)
end
vim.cmd.cd(dir)

-- Nothing may look at the other computer: every way there is noted, and answers nothing.
local looked, ends, asked, answer = {}, {}, 0, nil
local function guard(tbl, key)
  local real = tbl[key]
  tbl[key] = function(path, ...)
    if type(path) == "string" and path:find("nowhere-host", 1, true) then
      looked[#looked + 1] = key
      return nil
    end
    return real(path, ...)
  end
end
for _, key in ipairs({ "fs_stat", "fs_open", "fs_realpath" }) do
  guard(vim.uv, key)
end
guard(io, "open")
for _, key in ipairs({ "filereadable", "readfile", "isdirectory", "bufadd" }) do
  guard(vim.fn, key)
end

local ROWS = {
  { name = "first row", place = { file = "a.lua", lnum = 90, col = 7 } },
  { name = "money row", place = { file = "$HOME.lua", lnum = 5 } },
  { name = "far row", place = { file = "//nowhere-host/share/a.lua", lnum = 2 } },
  { name = "gone row", place = { file = "none.lua" } },
}

---@param what string
---@param cond fun(): any
local function wait(what, cond)
  local co, deadline = coroutine.running(), vim.uv.now() + 45000
  while not cond() do
    if vim.uv.now() > deadline then
      error(
        ("%s: not within 45 s; mode %s, %d windows; ends: %s; said: %s; the screen:\n%s"):format(
          what,
          vim.fn.mode(1),
          #vim.api.nvim_list_wins(),
          table.concat(ends, ", "),
          table.concat(_G.notes, " | "),
          _G.screen_text()
        )
      )
    end
    vim.defer_fn(function()
      assert(coroutine.resume(co))
    end, 50)
    coroutine.yield()
  end
end

---Until `cond()` holds for a moment: an engine still closes windows after the first that looks right.
---@param what string
---@param cond fun(): any
local function settled(what, cond)
  local since
  wait(what, function()
    if not cond() then
      since = nil
      return false
    end
    since = since or vim.uv.now()
    return vim.uv.now() - since >= 300
  end)
end

---@return boolean
local function no_fzf_buffer()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then return false end
  end
  return true
end

---@return boolean
local function no_picker()
  if vim.fn.mode() ~= "n" then return false end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" then return false end
  end
  return true
end

---@param name string
---@param part "places"|"again"
local function run(name, part)
  local engine = ENGINES[name]

  ---@param row integer
  ---@param more? table
  local function open(row, more)
    settled("the list before is gone", no_picker)
    vim.cmd("silent! tabonly! | silent! only! | enew! | silent! %bwipeout!")
    vim.fn.setqflist({}, "r")
    _G.notes, looked, ends, asked = {}, {}, {}, 0
    require("lib.nvim.pick").list(vim.tbl_extend("force", {
      title = "Places",
      items = ROWS,
      cursor_key = ROWS[row].name,
      key = function(item)
        return item.name
      end,
      format = function(item)
        return item.name
      end,
      location = function(item)
        return item.place
      end,
      on_select = function(item)
        ends[#ends + 1] = "select " .. item.name
      end,
      on_cancel = function(how)
        ends[#ends + 1] = "cancel " .. tostring(how)
      end,
    }, more or {}))
    settled("open", engine.open)
  end

  ---The list is over: the reports, the windows and where the cursor is.
  local function over(what, want)
    settled(what .. ": over", function()
      return no_picker() and #ends > 0
    end)
    local cur = vim.api.nvim_win_get_cursor(0)
    local at = vim.bo.buftype == "quickfix" and "quickfix"
      or ("%s %d %d"):format(vim.fs.basename(vim.api.nvim_buf_get_name(0)), cur[1], cur[2])
    _G.eq(
      { what, ends, #vim.api.nvim_list_wins(), #vim.api.nvim_list_tabpages(), at },
      { what, { want[1] }, want[2], want[3] or 1, want[4] or " 1 0" }
    )
  end

  ---A key that has nothing to open: it says why, and the list stays.
  local function refused(key, why)
    wait(key .. ": the reason", function()
      return _G.note_with(why)
    end)
    if not engine.closes then
      settled(key .. ": the list stays", engine.open)
      _G.eq({ key, ends, #_G.notes }, { key, {}, 1 })
      -- not <C-c>: it interrupts the steps, which run in the same editor
      vim.api.nvim_input("<Esc><Esc>")
    end
    over(key .. " refused", { "cancel nil", 1 })
  end

  ---The entry actions for a file. Nothing of the machine is used: no clipboard, no file manager.
  local function entry_actions()
    local copied, revealed = {}, {}
    ---@diagnostic disable-next-line: duplicate-set-field
    vim.fn.setreg = function(reg, text)
      if reg == "+" then copied[#copied + 1] = text end
    end
    require("pickers.entry_actions.system").LAUNCHERS.reveal = function(path)
      revealed[#revealed + 1] = path
      return true
    end
    require("pickers.config").get().keys.open_background_show = true

    ---@param key string
    ---@param cond fun(): any
    local function stays(key, cond)
      vim.api.nvim_input(key)
      wait(key, cond)
      settled(key .. ": the list stays", engine.open)
      _G.eq({ key, ends }, { key, {} })
    end
    local function dismiss(at)
      vim.api.nvim_input("<Esc><Esc>")
      over("dismissed", { "cancel nil", 1, 1, at })
    end

    open(1)
    stays("<C-y>", function()
      return #copied == 1
    end)
    stays("<M-x>", function()
      return #revealed == 1
    end)
    _G.eq({ copied, revealed }, { { dir .. "/a.lua" }, { dir .. "/a.lua" } })
    stays("<C-o>", function()
      return vim.fn.bufloaded(dir .. "/a.lua") == 1
    end)
    dismiss("a.lua 90 6")
    open(1)
    stays("<Tab><Tab><C-y>", function()
      return #copied == 2
    end)
    _G.eq(copied[2], dir .. "/a.lua\n" .. dir .. "/$HOME.lua")
    dismiss()

    -- another computer: its name is copied by its text, the rest asks
    require("lib.nvim.ui.dialog").yesno = function(_, _, cb)
      asked, answer = asked + 1, cb
    end
    copied, revealed = {}, {}
    open(3)
    stays("<C-y>", function()
      return #copied == 1
    end)
    stays("<M-y>", function()
      return #copied == 2
    end)
    stays("<M-t>", function()
      return _G.note_with("is not looked for")
    end)
    _G.eq(
      { copied, asked, looked },
      { { "//nowhere-host/share/a.lua", "//nowhere-host/share" }, 0, {} }
    )
    dismiss()
    for _, key in ipairs({ "<M-x>", "<C-o>" }) do
      open(3)
      vim.api.nvim_input(key)
      wait(key .. ": the question", function()
        return asked == 1
      end)
      over(key .. " on another computer", { "cancel nil", 1 })
      answer(false)
      _G.eq({ key, asked, looked, revealed }, { key, 1, {}, {} })
      answer(true)
      _G.eq({ key, #looked > 0, revealed }, { key, true, {} }) -- it is not there
    end

    if engine.none then
      copied = {}
      open(1, { location = false })
      for _, key in ipairs({ "<C-y>", "<M-x>", "<C-o>" }) do
        _G.notes = {}
        stays(key, function()
          return _G.note_with("this row has no file")
        end)
      end
      _G.eq({ copied, revealed }, { {}, {} })
      dismiss()
    end
  end

  ---The other entry actions for a file. Stand-ins only: nothing is started, no tree and no OCR of the machine.
  local function other_actions()
    local dialog_asks = function(_, _, cb)
      asked, answer = asked + 1, cb
    end
    require("lib.nvim.ui.dialog").yesno = dialog_asks
    local launched = {}
    require("pickers.entry_actions.system").LAUNCHERS.open = function(path)
      launched[#launched + 1] = vim.fs.normalize(path)
      return true
    end

    ---The key asks about the other computer, the list is over, and nothing was looked at.
    ---@param key string
    local function asks(key)
      open(3)
      vim.api.nvim_input(key)
      wait(key .. ": the question", function()
        return asked == 1
      end)
      over(key .. " on another computer", { "cancel nil", 1 })
      answer(false)
      _G.eq({ key, asked, looked }, { key, 1, {} })
    end

    ---A list without places: the row has no file.
    ---@param keys string[]
    local function without_places(keys)
      open(1, { location = false })
      for _, key in ipairs(keys) do
        _G.notes = {}
        vim.api.nvim_input(key)
        wait(key .. ": no file", function()
          return _G.note_with("this row has no file")
        end)
        settled(key .. ": the list stays", engine.open)
      end
      vim.api.nvim_input("<Esc><Esc>")
      settled("dismissed", function()
        return no_picker() and #ends > 0
      end)
    end

    -- the default program
    open(1)
    vim.api.nvim_input("<M-o>")
    wait("<M-o>", function()
      return #launched == 1
    end)
    settled("<M-o>: the list stays", engine.open)
    _G.eq({ launched, ends }, { { dir .. "/a.lua" }, {} })
    vim.api.nvim_input("<Esc><Esc>")
    over("dismissed", { "cancel nil", 1 })
    launched = {}
    asks("<M-o>")
    _G.eq(launched, {})
    -- create: the name prompt is a stand-in; beside the file of the row, never over one
    local typed = {}
    package.loaded["ui.kit"] = {
      input = function(o)
        typed[#typed + 1] = o.on_submit
      end,
    }
    ---@param entry string
    local function create(entry)
      open(1)
      typed = {}
      _G.notes = {}
      vim.api.nvim_input("<C-a>")
      over("<C-a>", { "cancel nil", 1 })
      wait("<C-a>: the name", function()
        return #typed == 1
      end)
      typed[1](entry)
    end
    create("made.lua")
    wait("the new file", function()
      return vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "made.lua"
    end)
    _G.eq(vim.fn.filereadable(dir .. "/made.lua"), 1)
    create("$HOME.lua")
    wait("a file that is there", function()
      return _G.note_with("already exists")
    end)
    _G.eq(vim.fn.readfile(dir .. "/$HOME.lua", "", 1), { "local v1 = 1 -- in $HOME.lua" })
    vim.fn.delete(dir .. "/made.lua")
    typed = {}
    asks("<C-a>")
    _G.eq(typed, {})
    -- the file tree: a stand-in that notes what it is asked to show
    local shown = {}
    package.loaded["lib.nvim.explorer"] = {
      can_reveal = function()
        return true
      end,
      reveal = function(path)
        shown[#shown + 1] = vim.fs.normalize(path)
        return true
      end,
    }
    open(1)
    vim.api.nvim_input("<M-s>")
    over("<M-s>", { "cancel nil", 1 })
    wait("<M-s>: the tree", function()
      return #shown == 1
    end)
    _G.eq(shown, { dir .. "/a.lua" })
    shown = {}
    asks("<M-s>")
    _G.eq(shown, {})
    -- OCR: stand-ins for images.nvim; a text file is refused by its name and the list stays
    local read = {}
    package.loaded["images.ocr"] = {
      available = function()
        return true
      end,
    }
    package.loaded["images"] = {
      ocr = function(path)
        read[#read + 1] = vim.fs.normalize(path)
        return true
      end,
    }
    package.loaded["pickers.integrations.images"] =
      vim.tbl_extend("force", require("pickers.integrations.images"), {
        is_image = function(path)
          return path:match("%.png$") ~= nil
        end,
      })
    vim.fn.writefile({ "png" }, dir .. "/pic.png")
    ROWS[#ROWS + 1] = { name = "picture row", place = { file = "pic.png" } }
    open(#ROWS)
    vim.api.nvim_input("<M-u>")
    over("<M-u>", { "cancel nil", 1 })
    wait("<M-u>: read", function()
      return #read == 1
    end)
    _G.eq(read, { dir .. "/pic.png" })
    read = {}
    open(1)
    _G.notes = {}
    vim.api.nvim_input("<M-u>")
    wait("<M-u>: no image", function()
      return _G.note_with("Not an image")
    end)
    settled("<M-u>: the list stays", engine.open)
    vim.api.nvim_input("<Esc><Esc>")
    over("dismissed", { "cancel nil", 1 })
    table.remove(ROWS)
    _G.eq(read, {})
    -- a Markdown link into the file behind the list, not into anything else
    local function note()
      return vim.api.nvim_buf_get_lines(0, 0, -1, false)
    end
    ---@param row integer
    ---@param want string
    local function links(row, want)
      settled("the list before is gone", no_picker)
      vim.cmd.edit({ args = { dir .. "/note.md" }, bang = true })
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "" })
      vim.bo.modified = false
      local buf = vim.api.nvim_get_current_buf()
      ends, looked, asked = {}, {}, 0
      require("lib.nvim.pick").list({
        title = "Places",
        items = ROWS,
        cursor_key = ROWS[row].name,
        key = function(item)
          return item.name
        end,
        format = function(item)
          return item.name
        end,
        location = function(item)
          return item.place
        end,
        on_cancel = function(how)
          ends[#ends + 1] = "cancel " .. tostring(how)
        end,
      })
      settled("open", engine.open)
      vim.api.nvim_input("<M-n>")
      wait("<M-n>: the link", function()
        return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == want
      end)
      vim.api.nvim_input("<Esc>")
      settled("out of insert", no_picker)
      _G.eq({ note(), ends, asked, looked }, { { want }, { "cancel nil" }, 0, {} })
      vim.bo.modified = false
    end
    links(1, "[a.lua](./a.lua)")
    links(3, "[a.lua](//nowhere-host/share/a.lua)")
    if engine.none then without_places({ "<M-o>", "<C-a>", "<M-s>", "<M-u>", "<M-n>" }) end
  end

  ---The engine brings a list back that is over.
  local function brought_back()
    local handle
    local real = require("lib.nvim.pick").list
    ---@diagnostic disable-next-line: duplicate-set-field
    require("lib.nvim.pick").list = function(...)
      handle = real(...)
      return handle
    end
    local function back()
      settled("the list before is gone", no_picker)
      _G.notes = {}
      require("pickers.builtins").run("resume")
      settled("brought back", engine.open)
    end
    ---@param want string[]
    local function round(want)
      settled("round " .. #want, function()
        return no_picker() and #ends >= #want
      end)
      _G.eq({ ends, _G.notes }, { want, {} })
    end
    ---@param why string
    local function is_over(why)
      local before = #ends
      back()
      vim.api.nvim_input("<CR>")
      wait(why, function()
        return _G.note_with(why)
      end)
      settled(why .. ": the list is gone", no_picker)
      _G.eq({ why, #ends }, { why, before })
    end

    open(1)
    vim.api.nvim_input("<C-v>")
    over("the first hit", { "cancel vsplit", 2, 1, "a.lua 90 6" })
    vim.cmd.cd("/")
    back()
    _G.eq(handle.is_closed(), false)
    vim.api.nvim_input("<C-v>")
    round({ "cancel vsplit", "cancel vsplit" })
    _G.eq(
      { vim.api.nvim_buf_get_name(0), vim.api.nvim_win_get_cursor(0), #vim.api.nvim_list_wins() },
      { dir .. "/a.lua", { 90, 6 }, 3 }
    )
    vim.cmd.cd(dir)
    back()
    vim.api.nvim_input("<Esc><Esc>")
    round({ "cancel vsplit", "cancel vsplit", "cancel nil" })
    back()
    -- One <CR> on fzf: a second one typed with it may still be unread when the list is brought back, and then chooses
    -- there. Nothing tells whether fzf has read it. That a list answers once is held by lib.nvim's own spec.
    vim.api.nvim_input(engine.closes and "<CR>" or "<CR><CR>")
    round({ "cancel vsplit", "cancel vsplit", "cancel nil", "select first row" })
    back()
    handle.close()
    settled("closed by its caller", no_picker)
    _G.eq({ handle.is_closed(), #ends }, { true, 4 })

    open(1, {
      actions = {
        mine = {
          key = "<M-k>",
          fn = function()
            ends[#ends + 1] = "action"
          end,
        },
      },
    })
    vim.api.nvim_input("<M-k>")
    round({ "action" })
    back()
    vim.api.nvim_input("<M-k>")
    round({ "action", "action" })
    back()
    -- its handle is that of the list on the screen: other rows close it and open it again
    handle.set_items({ ROWS[2] })
    wait("the other rows", function()
      return not _G.on_screen("first row")
    end)
    settled("open with other rows", engine.open)
    vim.api.nvim_input("<CR>")
    round({ "action", "action", "select money row" })

    open(1, {
      on_select = function()
        ends[#ends + 1] = "one"
        handle.close()
      end,
    })
    vim.api.nvim_input("<CR>")
    round({ "one" })
    is_over("answered already")

    open(1, { location = false })
    vim.api.nvim_input("<CR>")
    round({ "select first row" })
    is_over("answered already")

    open(1)
    vim.api.nvim_input("<Esc><Esc>")
    round({ "cancel nil" })
    -- fzf-lua forgets the window of the list that is open when an older fzf ends, and a forgotten list does not
    -- close on a choice: before a list is brought back, wait until fzf-lua is through with the dismissed one, which
    -- it shows by deleting that buffer (its job ends before that).
    if engine.closes then settled("fzf-lua is through with the dismissed list", no_fzf_buffer) end
    vim.cmd("new | wincmd p | close")
    is_over("the window this list was opened from is closed")
  end

  -- first: the setup of snacks counts once
  engine.own_key()
  _G.provider_setup(name)
  -- the preview float of the quickfix window is another feature, and would count as a list here
  require("pickers.config").get().quickfix.enabled = false
  if not pcall(require, "lib.nvim.pick.engines.place") then
    open(1)
    vim.api.nvim_input("<CR>")
    over("a lib.nvim without places", { "select first row", 1 })
    return
  end

  if part == "again" then
    require("pickers.entry_actions.patch").patch()
    entry_actions()
    other_actions()
    if name ~= "native" then brought_back() end
    return
  end

  -- the preview: the line, coloured, while the rows show their names
  open(1)
  wait("the place of the first row", function()
    return _G.on_screen("local v90 = 90 -- in a.lua")
  end)
  local coloured = vim.tbl_filter(function(win)
    local buf = vim.api.nvim_win_get_buf(win)
    return vim.api.nvim_buf_get_lines(buf, 89, 90, false)[1] == "local v90 = 90 -- in a.lua"
      and (vim.treesitter.highlighter.active[buf] ~= nil or vim.bo[buf].syntax == "lua")
  end, vim.api.nvim_list_wins())
  _G.eq({ "coloured", #coloured, vim.fn.bufnr("a.lua") }, { "coloured", 1, -1 })
  vim.api.nvim_input("<CR>")
  over("<CR>", { "select first row", 1 })

  open(2)
  wait("a file called $HOME.lua", function()
    return _G.on_screen("local v5 = 5 -- in $HOME.lua")
  end)
  vim.api.nvim_input("<C-v>")
  over("<C-v>", { "cancel vsplit", 2, 1, "$HOME.lua 5 0" })

  -- another computer: not looked at, asked about
  require("lib.nvim.ui.dialog").yesno = function(_, _, cb)
    asked, answer = asked + 1, cb
  end
  open(3)
  wait("where it is", function()
    return _G.on_screen("On another computer: nowhere-host")
  end)
  vim.api.nvim_input("<C-v>")
  over("a split on another computer", { "cancel vsplit", 1 })
  _G.eq({ asked, looked }, { 1, {} })
  answer(false)
  _G.eq({ looked, #vim.api.nvim_list_wins() }, { {}, 1 })

  for key, want in pairs({
    [engine.split] = { "cancel split", 2, 1, "a.lua 90 6" },
    ["<C-t>"] = { "cancel tab", 2, 2, "a.lua 90 6" },
    ["<M-z>"] = name ~= "native" and { "cancel vsplit", 2, 1, "a.lua 90 6" } or nil,
  }) do
    open(1)
    vim.api.nvim_input(key)
    over(key, want)
  end

  open(4)
  wait("why there is no preview", function()
    return _G.on_screen("(not there)")
  end)
  vim.api.nvim_input("<C-v>")
  refused("<C-v>", "not there")

  -- a key and a preview of the call are its own
  open(1, {
    preview = function(item)
      return { lines = { "own preview of " .. item.name } }
    end,
    actions = {
      mine = {
        key = "<C-v>",
        fn = function()
          ends[#ends + 1] = "action"
        end,
      },
    },
  })
  wait("the preview of the call", function()
    return _G.on_screen("own preview of first row")
  end)
  vim.api.nvim_input("<C-v>")
  over("the key of the call", { "action", 1 })

  ---@return string[]
  local function listed()
    return vim.tbl_map(function(entry)
      return ("%s:%d:%d:%s"):format(
        vim.fs.basename(vim.api.nvim_buf_get_name(entry.bufnr)),
        entry.lnum,
        entry.col,
        entry.text
      )
    end, vim.fn.getqflist())
  end
  if engine.quickfix then
    open(1)
    if engine.closes then vim.api.nvim_input("<Tab><Tab>") end
    vim.api.nvim_input(engine.quickfix)
    over("the quickfix list", { "cancel quickfix", 2, 1, "quickfix" })
    _G.eq(listed(), { "a.lua:90:7:first row", "$HOME.lua:5:1:money row" })
    _G.eq(looked, {})
    open(1, { items = { ROWS[4] } })
    vim.api.nvim_input(engine.quickfix)
    refused(engine.quickfix, "nothing to put in the quickfix list")
    _G.eq(listed(), {})
  end

  -- without places
  if engine.none then
    local plain = { location = false }
    open(1, plain)
    vim.api.nvim_input("<C-v>")
    if engine.none == "says" then
      refused("<C-v>", "no file")
    else
      over("<C-v> without places", { "select first row", 1 })
    end
    if engine.quickfix then
      open(1, plain)
      vim.api.nvim_input(engine.quickfix)
      refused(engine.quickfix, "nothing to put in the quickfix list")
      _G.eq(listed(), {})
      -- `select` has none either
      ends, _G.notes = {}, {}
      require("lib.nvim.pick").select({ "one", "two" }, { prompt = "Which" }, function(item)
        ends[#ends + 1] = "cancel " .. tostring(item)
      end)
      settled("the select", engine.open)
      vim.api.nvim_input(engine.quickfix)
      refused("select " .. engine.quickfix, "nothing to put in the quickfix list")
    end
  end
end

---Run the steps on the engine `name`; `_G.location_done()` is true once they are through and raises what failed.
---@param name "telescope"|"fzf"|"snacks"|"native"
---@param part? "places"|"again"
return function(name, part)
  local state = nil
  _G.location_done = function()
    if type(state) == "string" then error(state, 0) end
    return state == true
  end
  coroutine.wrap(function()
    local ok, err = xpcall(run, debug.traceback, name, part or "places")
    state = ok or tostring(err)
  end)()
end
