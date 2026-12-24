-- TESTS/sheets/_literal.lua -- what the sheets pickers.literal-<engine> do in their child editor (not a sheet), the
-- same on every real engine: the folder to search is really called `$PICKERS_SHEET`, and so is a folder in it, while
-- a variable of that name points at the folder next to it, which has a file under the same relative name. The
-- preview, the opened file, the quickfix list and the picked folder have to be the literal ones.
-- The steps run as a coroutine beside the editor, so that the keys typed here are read in between.

-- luacheck: globals vim

---How an engine is open and takes input, and its key for the quickfix list.
local ENGINES = {
  telescope = {
    open = function()
      return vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"
    end,
    quickfix = "<C-q>",
  },
  fzf = {
    open = function()
      -- fzf drops what is typed before it has drawn its counter
      return vim.bo.filetype == "fzf"
        and vim.fn.mode() == "t"
        and _G.screen_text():find("%d/%d") ~= nil
    end,
    quickfix = "<M-q>",
  },
  snacks = {
    open = function()
      return #_G.Snacks.picker.get() > 0 and vim.fn.mode() == "i"
    end,
    quickfix = "<C-q>",
  },
}

local LITERAL, OTHER = "needlek in the literal folder", "needlek in the other folder"

-- Both folders with `$PICKERS_SHEET/same.txt` in them; `lit` is the literal one.
local base = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")))
  .. "/literal"
local lit, empty = base .. "/$PICKERS_SHEET", base .. "/empty"
local lit_file = lit .. "/$PICKERS_SHEET/same.txt"
for file, text in pairs({
  [lit_file] = LITERAL,
  [base .. "/val/$PICKERS_SHEET/same.txt"] = OTHER,
  [base .. "/val/val/same.txt"] = OTHER,
  [empty .. "/nothing.md"] = "nothing",
}) do
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  vim.fn.writefile({ text }, file)
end
vim.env.PICKERS_SHEET = "val"
vim.cmd.cd(base)

---@param name string
---@return string
local function as_is(name)
  return (vim.fs.normalize(name, { expand_env = false }):gsub("/+$", ""))
end

---Until `cond()`; an error that names `what` and shows the screen after 45 s (a loaded machine takes 30 to start fzf).
---@param what string
---@param cond fun(): any
local function wait(what, cond)
  local co, deadline = coroutine.running(), vim.uv.now() + 45000
  while not cond() do
    if vim.uv.now() > deadline then
      error(
        ("%s: not within 45 s; said: %s; the screen:\n%s"):format(
          what,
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

---Until `cond()` holds for a quarter of a second: an engine still closes windows and changes the mode after the
---first moment that looks right, and a key typed then goes to the wrong place.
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
    return vim.uv.now() - since >= 250
  end)
end

---@return boolean
local function no_picker()
  if vim.fn.mode() ~= "n" then return false end
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(win).relative ~= "" then return false end
  end
  return true
end

---@param name "telescope"|"fzf"|"snacks"
local function run(name)
  local engine, adapter = ENGINES[name], require("pickers.engines." .. name)

  ---Open the picker, type and look at the preview.
  local function show(what, action, query, roots)
    settled(what .. ": the picker before is gone", no_picker)
    vim.cmd("silent! %bwipeout!")
    local source = { roots = roots, prompt = "Lit> " }
    require("pickers.command").dispatch(action, source, adapter)
    settled(what .. ": open", engine.open)
    vim.api.nvim_input(query)
    wait(what .. ": the preview of the literal file", function()
      assert(not _G.on_screen(OTHER), what .. ": the preview shows the file of the other folder")
      -- fzf-lua lists its notice about a missing flag of rg among the hits
      assert(not _G.on_screen("Added missing"), what .. ": a notice of fzf-lua is in the list")
      return _G.on_screen(LITERAL)
    end)
  end

  for _, case in ipairs({
    { "files", "files", "same", { lit } },
    { "grep", "grep", "needlek", { lit } },
    { "smart, by name", "smart", "same", { lit } },
    { "smart, by content", "smart", "needlek", { lit } },
    { "filegrep", "filegrep", "same", { lit } },
    { "files in two folders", "files", "same", { lit, empty } },
    { "grep in two folders", "grep", "needlek", { lit, empty } },
  }) do
    show(unpack(case))
    vim.api.nvim_input("<CR>")
    wait(case[1] .. ": a file is open", function()
      return vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= ""
    end)
    _G.eq({ case[1], as_is(vim.api.nvim_buf_get_name(0)) }, { case[1], lit_file })
    _G.eq(vim.fn.getline(1), LITERAL)
  end

  show("quickfix", "files", "same", { lit })
  vim.api.nvim_input(engine.quickfix)
  wait("quickfix: filled", function()
    return #vim.fn.getqflist() > 0
  end)
  local list = vim.fn.getqflist()
  _G.eq({ #list, as_is(vim.api.nvim_buf_get_name(list[1].bufnr)) }, { 1, lit_file })

  local dir
  wait("quickfix: the picker is gone", function()
    return vim.fn.mode() == "n"
  end)
  -- its preview is a float, too
  vim.cmd("silent! cclose")
  settled("quickfix: closed", no_picker)
  adapter.pick_dir({
    prompt = "Dir> ",
    cwd = lit,
    on_select = function(picked)
      dir = picked
    end,
  })
  settled("pick_dir: open", engine.open)
  wait("pick_dir: the folder is listed", function()
    return _G.on_screen("1/1") or _G.on_screen("1 / 1")
  end)
  -- telescope raises an error, for any folder, when it is picked before the preview has listed it
  if name == "telescope" then
    wait("pick_dir: the preview of the folder", function()
      -- not on the screen: the columns before the name can fill the window
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false)
        if table.concat(lines, "\n"):find("same.txt", 1, true) then return true end
      end
      return false
    end)
  end
  vim.api.nvim_input("<CR>")
  wait("pick_dir: picked", function()
    return dir
  end)
  _G.eq(as_is(dir), vim.fs.dirname(lit_file))
end

---Run the steps on the engine `name`; `_G.literal_done()` is true once they are through and raises what failed.
---@param name "telescope"|"fzf"|"snacks"
return function(name)
  local state = nil
  _G.literal_done = function()
    if type(state) == "string" then error(state, 0) end
    return state == true
  end
  coroutine.wrap(function()
    local ok, err = xpcall(run, debug.traceback, name)
    state = ok or tostring(err)
  end)()
end
