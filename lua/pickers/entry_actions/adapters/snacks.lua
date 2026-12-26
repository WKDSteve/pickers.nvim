---@module 'pickers.entry_actions.adapters.snacks'
---@brief snacks.nvim entry-action registrations: create_file + open_background +
---cheatsheet + path_copy (copy_absolute/copy_dirname/copy_env_rooted/
---copy_project_root/copy_project_relative/copy_buffer_relative/markdown_link)
---+ system (open_system/reveal_in_manager) + tree_reveal (reveal_in_tree).
---@description
--- Two-part registration, matching Snacks.picker's own convention: named
--- actions via `get_actions()` (merged into `opts.actions`), plus separate
--- key -> action-name bindings via `get_keys()` (merged into `win.list.keys`)
--- and `get_input_keys()` (merged into `win.input.keys`).
---
--- Both windows are required, not just the list: a snacks picker opens with
--- focus in the INPUT window (insert mode), so a list-only binding is
--- unreachable while typing a query -- the key falls through to whatever the
--- input window has bound, i.e. plain `confirm`. Snacks' own defaults bind
--- `<CR>` in both windows for exactly this reason (`snacks.picker.config
--- .defaults`: input `{ "confirm", mode = { "n", "i" } }` + list `"confirm"`),
--- so entry actions must mirror that.
---
--- The two getters differ in binding FORM, not just target: snacks' list
--- window is normal-mode only and takes the bare-string form, while the input
--- window needs the mode-qualified table form -- same split as
--- `pickers.keys.adapters.snacks`.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions.adapters.snacks]")
local extract = require("pickers.entry_actions.extract.snacks")
local create_file = require("pickers.entry_actions.create_file")
local open_background = require("pickers.entry_actions.open_background")
local path_copy = require("pickers.entry_actions.path_copy")
local link_insert = require("pickers.entry_actions.link_insert")
local system = require("pickers.entry_actions.system")
local tree_reveal = require("pickers.entry_actions.tree_reveal")
local ocr_image = require("pickers.entry_actions.ocr_image")
local entry_place = require("pickers.entry_actions.place")

local M = {}

---@internal
---The window behind the picker, also when it is closed by now. `picker.main` is the same window as long as that is
---open; for a closed one snacks looks for another, and a split nobody asked for would take its place.
---@param picker any
---@return integer|nil
local function origin_win(picker)
  if not picker then return nil end
  local main = rawget(picker, "_main")
  return type(main) == "table" and main.win or picker.main
end

---@internal
---Open the keymap cheatsheet. Does NOT close the picker -- a snacks picker
---is a plain Neovim float same as the cheatsheet panel, so it opens on top
---and hands focus back on close (same reasoning as open_background).
local function do_cheatsheet()
  require("pickers.cheatsheet").show()
end

---@internal
---@param picker any
---@param item any
local function do_create_file(picker, item)
  local ctx = entry_place.get(picker)
  if ctx then return entry_place.create(ctx, item and item.idx, origin_win(picker)) end
  local path = extract(item)
  if not path then
    notify.warn("No valid path found")
    return
  end
  ---@diagnostic disable-next-line: undefined-field
  picker:close()
  create_file.run(path)
end

---@internal
---The rows of a list of places that `items` are (the position `select` gave each entry), in the order of the list.
---@param items table[]
---@return integer[]
local function rows_of(items)
  local rows = vim.tbl_map(function(it)
    return it.idx
  end, items)
  table.sort(rows)
  return rows
end

---@internal
---Closing from insert mode leaves the cursor of the window behind one column to the left (snacks makes that window
---the current one before the `stopinsert` of the prompt takes effect), and a link would go in there. Ask before the
---list closes; the returned function puts the cursor back, when the window still shows the same buffer.
---@param win integer|nil
---@return fun()
local function keep_column(win)
  local shown = win and vim.api.nvim_win_is_valid(win)
  local buf = shown and vim.api.nvim_win_get_buf(win)
  local cursor = shown and vim.api.nvim_win_get_cursor(win)
  return function()
    if cursor and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
      pcall(vim.api.nvim_win_set_cursor, win, cursor)
    end
  end
end

---@internal
---Path-copy entry action (see pickers.entry_actions.path_copy) on the
---multi-selection when there is one, else the current item -- what
---`picker:selected({ fallback = true })` already answers. Does NOT close the
---picker -- same non-disruptive "stay in place" behavior as filetree.nvim's
---own path_copy/markdown_links features.
---@param fmt string
---@return fun(picker: any, item: any)
local function do_copy(fmt)
  return function(picker, item)
    ---@diagnostic disable-next-line: undefined-field
    local items = picker and picker:selected({ fallback = true }) or {}
    if #items == 0 and item then items = { item } end

    local ctx = entry_place.get(picker)
    if ctx then
      return entry_place.copy(ctx, rows_of(items), fmt, origin_win(picker))
    end

    local paths = {}
    for _, it in ipairs(items) do
      local path = extract(it)
      if path then paths[#paths + 1] = path end
    end
    path_copy.run(fmt, paths, { win = origin_win(picker) })
  end
end

---@internal
---Insert the selected entries as Markdown links into the window behind the
---picker (see pickers.entry_actions.link_insert). Unlike the copy actions this
---CLOSES the picker: the text goes into the window behind it, and insert mode
---must end up there rather than in a prompt that is about to disappear.
---@param picker any
---@param item any
local function do_link_insert(picker, item)
  ---@diagnostic disable-next-line: undefined-field
  local items = picker and picker:selected({ fallback = true }) or {}
  if #items == 0 and item then items = { item } end

  local ctx = entry_place.get(picker)
  if ctx then
    local win = origin_win(picker)
    local restore = keep_column(win)
    return entry_place.link(ctx, rows_of(items), win, restore)
  end

  local paths = {}
  for _, it in ipairs(items) do
    local path = extract(it)
    if path then paths[#paths + 1] = path end
  end
  ---@diagnostic disable-next-line: undefined-field
  local win = origin_win(picker)
  local place = link_insert.place(win)
  local restore = keep_column(win)

  if picker then
    ---@diagnostic disable-next-line: undefined-field
    picker:close()
  end
  -- After the close: the picker's windows are gone and focus is back.
  vim.schedule(function()
    restore()
    link_insert.run(paths, place)
  end)
end

---@internal
---System entry action (see pickers.entry_actions.system) on the current item.
---@param action "open"|"reveal"
---@return fun(picker: any, item: any)
local function do_system(action)
  return function(picker, item)
    local ctx = entry_place.get(picker)
    if ctx then
      local run = action == "reveal" and entry_place.reveal or entry_place.launch
      return run(ctx, item and item.idx)
    end
    system.run(action, extract(item))
  end
end

---@internal
---Read the text of the current item with images.nvim's OCR (see
---pickers.entry_actions.ocr_image). CLOSES the picker, but only once the action
---can run: a refusal (no OCR, not an image) leaves it open.
---@param picker any
---@param item any
local function do_ocr_image(picker, item)
  local ctx = entry_place.get(picker)
  if ctx then return entry_place.ocr(ctx, item and item.idx, origin_win(picker)) end
  local abs = ocr_image.target(extract(item))
  if not abs then return end
  if picker then
    ---@diagnostic disable-next-line: undefined-field
    picker:close()
  end
  vim.schedule(function()
    ocr_image.run(abs)
  end)
end

---@internal
---Show the current item in the file tree (see
---pickers.entry_actions.tree_reveal). CLOSES the picker, but only once the
---action can run: a refusal (no tree, no path) leaves it open.
---@param picker any
---@param item any
local function do_tree_reveal(picker, item)
  local ctx = entry_place.get(picker)
  if ctx then return entry_place.tree(ctx, item and item.idx, origin_win(picker)) end
  local abs = tree_reveal.target(extract(item))
  if not abs then return end
  if picker then
    ---@diagnostic disable-next-line: undefined-field
    picker:close()
  end
  vim.schedule(function()
    tree_reveal.run(abs)
  end)
end

---@internal
---@param picker any
---@param item any
local function do_open_background(picker, item)
  local ctx = entry_place.get(picker)
  if ctx then return entry_place.background(ctx, item and item.idx, origin_win(picker)) end
  local path = extract(item)
  if not path then
    notify.warn("No valid path found")
    return
  end
  ---@diagnostic disable-next-line: undefined-field
  local pos = item and item.pos
  ---@diagnostic disable-next-line: undefined-field
  open_background.run(path, { win = origin_win(picker), pos = pos })
  -- Do NOT close picker - that's the point of background open
end

---Named actions table for `Snacks.picker` `opts.actions`, `desc` included.
---Snacks' own `?` → `toggle_help_input`/`toggle_help_list` (native, bound by
---default -- see `Snacks.win:toggle_help()`) reads real buffer keymaps and
---shows each one's `desc`; a plain function here would still work but the
---panel would fall back to the raw action name with underscores turned to
---spaces ("create file") instead of `pickers.cheatsheet.DESCRIPTIONS`' fuller
---text ("Create file/folder") -- reused here, not retyped, so the two panels
---(this native one and `pickers.cheatsheet`'s own) never drift apart.
---@return table<string, { action: function, desc: string }> actions
function M.get_actions()
  if require("pickers.config").get().keys.enable == false then return {} end

  local desc = require("pickers.cheatsheet").DESCRIPTIONS

  local actions = {
    create_file = { action = do_create_file, desc = desc.create_file },
    open_background = { action = do_open_background, desc = desc.open_background },
    cheatsheet = { action = do_cheatsheet, desc = desc.cheatsheet },
    [link_insert.ACTION] = { action = do_link_insert, desc = desc[link_insert.ACTION] },
    [tree_reveal.ACTION] = { action = do_tree_reveal, desc = desc[tree_reveal.ACTION] },
    [ocr_image.ACTION] = { action = do_ocr_image, desc = desc[ocr_image.ACTION] },
  }
  for fmt, action_name in pairs(path_copy.ACTION_FOR) do
    actions[action_name] = { action = do_copy(fmt), desc = desc[action_name] }
  end
  for action, action_name in pairs(system.ACTION_FOR) do
    actions[action_name] = { action = do_system(action), desc = desc[action_name] }
  end
  return actions
end

---Every entry action's name, in binding order.
---@return string[]
local function action_names()
  local names = { "create_file", "open_background", "cheatsheet" }
  for _, fmt in ipairs(path_copy.FORMAT_ORDER) do
    names[#names + 1] = path_copy.ACTION_FOR[fmt]
  end
  names[#names + 1] = link_insert.ACTION
  for _, action_name in pairs(system.ACTION_FOR) do
    names[#names + 1] = action_name
  end
  names[#names + 1] = tree_reveal.ACTION
  names[#names + 1] = ocr_image.ACTION
  return names
end

---Key -> action-name bindings for `win.list.keys` (bare-string form; the
---snacks list window is normal-mode only), honouring `pickers.keys`' resolved
---config for every entry action.
---
---The same lhs are ALSO bound in `get_input_keys()` below -- see that
---function's doc for why the list window alone is not enough.
---@return table<string, string> keys
function M.get_keys()
  local resolved = require("pickers.keys").resolve()
  local keys = {}

  for _, action_name in ipairs(action_names()) do
    for _, key in ipairs((resolved[action_name] or {}).lhs or {}) do
      keys[key] = action_name
    end
  end

  return keys
end

---Key -> action-name bindings for `win.input.keys`, in snacks'
---mode-qualified form so the actions are reachable while the prompt has focus
---(which is where every picker starts). Modes come from
---`pickers.keys.modes_for`: a direct Ctrl/Alt key binds in insert AND normal
---mode, a filetree-style chord (`[a`, `ML`, `<leader>sm`) in normal mode only
---so it never swallows typed characters.
---
---The list-only `get_keys()` cannot cover the input window: snacks' input and
---list windows are two separate buffers with two separate key tables, and
---pressing `<Esc>` in the input window (insert mode) does not move focus to
---the list -- plain Neovim `<Esc>` behavior just drops the INPUT buffer into
---ITS OWN normal mode (snacks' own default `win.input.keys["<Esc>"] = "cancel"`
---carries no `mode` field, so it only fires there, not in insert -- see
---snacks' own comment: "to close the picker on ESC instead of going to normal
---mode, add..."). This is unlike telescope, which has a single prompt buffer
---whose normal mode IS `mappings.n` (see
---`pickers.entry_actions.adapters.telescope`).
---@return table<string, { [1]: string, mode: string[] }> keys
function M.get_input_keys()
  local keys_mod = require("pickers.keys")
  local resolved = keys_mod.resolve()
  local keys = {}

  for _, action_name in ipairs(action_names()) do
    local spec = resolved[action_name]
    if spec then
      for _, key in ipairs(spec.lhs or {}) do
        keys[key] = { action_name, mode = vim.deepcopy(keys_mod.modes_for(spec, key)) }
      end
    end
  end

  return keys
end

return M
