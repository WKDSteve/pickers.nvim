---@module 'pickers.native.actions'
---@brief The actions of the native engine's lists: one table for the keys, the entry actions and the cheatsheet.
---@description
--- The other engines get these actions patched into their global configuration (`pickers.keys.patch`,
--- `pickers.entry_actions.patch`), one adapter per engine. The native list is this plugin's own, so it reads
--- one table instead: `M.TABLE` names every action by its `pickers.keys` name, `M.keys()` turns the table into
--- the keys of a list (the lhs come from `pickers.keys.resolve()`, so `keys.*` of the configuration counts
--- here as everywhere), and `M.lines()` is the cheatsheet of that very list.
---
--- An action acts on the marked rows when there are any, else on the row under the cursor (the copy actions),
--- or on the row under the cursor alone (everything that opens something). A row without a file has nothing
--- to open or copy: the action says so and the list stays as it is.
---
--- The query history (`history_back`/`history_forward`) and the layouts (`layout`) are the view's own
--- (`pickers.native.view`); the cheatsheet lists them from here. Not in the table, because the native list has
--- nothing behind them: `preview_toggle`, `tab_next`/`tab_prev`.

local notify = require("lib.nvim.notify").create("[pickers.native]")

local M = {}

---What an action is called with.
---@class Pickers.Native.ActionCtx
---@field view Pickers.Native.View
---@field item any|nil  The row under the cursor.
---@field path string|nil  Its file, absolute.
---@field line integer|nil  The line of the item in that file.
---@field paths string[]  The files of the marked rows, else of the row under the cursor.
---@field origin integer  The window the list was opened from; it can be closed by now.
---@field close fun()  Close the list as an action that was taken (no cancel is reported).

---One action of a list.
---@class Pickers.Native.Action
---@field name string  The `pickers.keys` name: its lhs is `keys.<name>` of the configuration.
---@field desc string
---@field quick boolean?  Acts on no row: does not wait for the list to finish filtering.
---@field run fun(ctx: Pickers.Native.ActionCtx)

---@param item any
---@return string|nil path
---@return integer|nil line
local function file_of(item)
  if type(item) ~= "table" then return nil, nil end
  local path = require("pickers.preview_mouse").item_path(item)
  if not path then return nil, nil end
  return path, type(item.line) == "number" and item.line or nil
end

---The path the action needs, or a word about its absence.
---@param ctx Pickers.Native.ActionCtx
---@return string|nil
local function need_path(ctx)
  if not ctx.path then notify.warn("this row has no file") end
  return ctx.path
end

---Close the list, then open the file of the row with `cmd`.
---@param cmd string
---@return fun(ctx: Pickers.Native.ActionCtx)
local function open_with(cmd)
  return function(ctx)
    if ctx.view.open_place then return ctx.view.open_place(cmd) end
    local path, line = need_path(ctx), ctx.line
    if not path then return end
    ctx.close()
    vim.schedule(function()
      require("pickers.preview_mouse").open_file(path, line, cmd)
    end)
  end
end

---The places of the rows, for a list that has them.
---@param ctx Pickers.Native.ActionCtx
---@return Pickers.EntryPlaces|nil
local function places_of(ctx)
  local places = ctx.view.places
  return places and { places = places, close = ctx.view.close, before = ctx.view.before } or nil
end

---@param fmt string
---@return fun(ctx: Pickers.Native.ActionCtx)
local function copy_as(fmt)
  return function(ctx)
    local places = places_of(ctx)
    if places then
      return require("pickers.entry_actions.place").copy(
        places,
        ctx.view.selection(),
        fmt,
        ctx.origin
      )
    end
    if #ctx.paths == 0 then
      notify.warn("this row has no file")
      return
    end
    require("pickers.entry_actions.path_copy").run(fmt, ctx.paths, { win = ctx.origin })
  end
end

---@param action "open"|"reveal"
---@return fun(ctx: Pickers.Native.ActionCtx)
local function system(action)
  return function(ctx)
    local places = places_of(ctx)
    if places then
      local place = require("pickers.entry_actions.place")
      local run = action == "reveal" and place.reveal or place.launch
      return run(places, ctx.item)
    end
    local path = need_path(ctx)
    if path then require("pickers.entry_actions.system").run(action, path) end
  end
end

---An action of another module that refuses on its own (`target`) and needs the list closed to run.
---@param modname string
---@param on_place string?  its function of `pickers.entry_actions.place`, for a list of places
---@return fun(ctx: Pickers.Native.ActionCtx)
local function closing(modname, on_place)
  return function(ctx)
    local places = on_place and places_of(ctx)
    if places then
      return require("pickers.entry_actions.place")[on_place](places, ctx.item, ctx.origin)
    end
    local path = need_path(ctx)
    if not path then return end
    local mod = require(modname)
    local abs = mod.target(path)
    if not abs then return end -- it has said why
    ctx.close()
    vim.schedule(function()
      mod.run(abs)
    end)
  end
end

---@param name string
---@return string
local function describe(name)
  return require("pickers.cheatsheet").DESCRIPTIONS[name] or name
end

---The table, in the order the cheatsheet lists it.
---@return Pickers.Native.Action[]
local function build()
  local path_copy = require("pickers.entry_actions.path_copy")
  ---@type Pickers.Native.Action[]
  local out = {}
  ---@param name string
  ---@param run fun(ctx: Pickers.Native.ActionCtx)
  ---@param quick boolean?
  local function add(name, run, quick)
    out[#out + 1] = { name = name, desc = describe(name), run = run, quick = quick }
  end

  add("cheatsheet", function(ctx)
    require("pickers.cheatsheet").show({ lines = M.lines(ctx.view) })
  end, true)
  add("open_background", function(ctx)
    local places = places_of(ctx)
    if places then
      return require("pickers.entry_actions.place").background(places, ctx.item, ctx.origin)
    end
    local path = need_path(ctx)
    if not path then return end
    require("pickers.entry_actions.open_background").run(path, {
      win = ctx.origin,
      pos = ctx.line and { ctx.line, 0 } or nil,
    })
  end)
  add("split", open_with("split"))
  add("vsplit", open_with("vsplit"))
  add("tab", open_with("tabedit"))
  add("create_file", function(ctx)
    local places = places_of(ctx)
    if places then
      return require("pickers.entry_actions.place").create(places, ctx.item, ctx.origin)
    end
    local path = need_path(ctx)
    if not path then return end
    ctx.close()
    require("pickers.entry_actions.create_file").run(path)
  end)
  for _, fmt in ipairs(path_copy.FORMAT_ORDER) do
    add(path_copy.ACTION_FOR[fmt], copy_as(fmt))
  end
  add(require("pickers.entry_actions.link_insert").ACTION, function(ctx)
    local places = places_of(ctx)
    if places then
      return require("pickers.entry_actions.place").link(places, ctx.view.selection(), ctx.origin)
    end
    if #ctx.paths == 0 then
      notify.warn("this row has no file")
      return
    end
    local link_insert = require("pickers.entry_actions.link_insert")
    local paths, place = ctx.paths, link_insert.place(ctx.origin)
    ctx.close()
    vim.schedule(function()
      link_insert.run(paths, place)
    end)
  end)
  local system_names = {}
  for action, name in pairs(require("pickers.entry_actions.system").ACTION_FOR) do
    system_names[#system_names + 1] = { name, action }
  end
  table.sort(system_names, function(a, b)
    return a[1] < b[1]
  end)
  for _, pair in ipairs(system_names) do
    add(pair[1], system(pair[2]))
  end
  add(
    require("pickers.entry_actions.tree_reveal").ACTION,
    closing("pickers.entry_actions.tree_reveal", "tree")
  )
  add(
    require("pickers.entry_actions.ocr_image").ACTION,
    closing("pickers.entry_actions.ocr_image", "ocr")
  )
  add("preview_scroll_left", function(ctx)
    ctx.view.scroll_preview(-1, true)
  end, true)
  add("preview_scroll_right", function(ctx)
    ctx.view.scroll_preview(1, true)
  end, true)
  return out
end

local built ---@type Pickers.Native.Action[]|nil

---Every action of a native list.
---@return Pickers.Native.Action[]
function M.table()
  built = built or build()
  return built
end

---@param name string
---@return Pickers.Native.Action|nil
function M.get(name)
  for _, action in ipairs(M.table()) do
    if action.name == name then return action end
  end
  return nil
end

---What an action of `view` acts on right now.
---@param view Pickers.Native.View
---@param close (fun(view: Pickers.Native.View))?
---@return Pickers.Native.ActionCtx
function M.context(view, close)
  local item = view.current()
  local path, line = file_of(item)
  local paths = {}
  for _, row in ipairs(view.selection()) do
    local p = file_of(row)
    if p then paths[#paths + 1] = p end
  end
  return {
    view = view,
    item = item,
    path = path,
    line = line,
    paths = paths,
    origin = view.opened_from,
    close = function()
      if close then
        close(view)
      else
        view.close()
      end
    end,
  }
end

---Run the action `name` on `view`.
---@param name string
---@param view Pickers.Native.View
---@param close (fun(view: Pickers.Native.View))?
---@return boolean ran  false: no such action
function M.run(name, view, close)
  local action = M.get(name)
  if not action or view.is_closed() then return false end
  action.run(M.context(view, close))
  return true
end

---One spelling for a key: `<c-y>` and `<C-y>` are the same press, and a list must not bind both.
---@param lhs string
---@return string
function M.canon(lhs)
  return vim.fn.keytrans(vim.api.nvim_replace_termcodes(lhs, true, true, true))
end

---The lhs of a resolved action that a prompt can bind: one key press. A chord (`[a`, `ML`) would be typed
---into the query, the prompt is always in insert mode.
---@param spec { lhs: string[] }|nil
---@return string[]
local function direct(spec)
  local keys = require("pickers.keys")
  local out = {}
  for _, lhs in ipairs(spec and spec.lhs or {}) do
    if keys.is_direct(lhs) then out[#out + 1] = lhs end
  end
  return out
end

---The table as keys of a list. Empty with `keys.enable = false`.
---@param opts? { close?: fun(view: Pickers.Native.View), taken?: table<string, any> }  `taken`: lhs the list binds itself.
---@return Pickers.Native.Key[]
function M.keys(opts)
  opts = opts or {}
  local resolved = require("pickers.keys").resolve()
  local taken = {}
  for lhs in pairs(opts.taken or {}) do
    taken[M.canon(lhs)] = true
  end
  ---@type Pickers.Native.Key[]
  local out = {}
  for _, action in ipairs(M.table()) do
    for _, lhs in ipairs(direct(resolved[action.name])) do
      if not taken[M.canon(lhs)] then
        taken[M.canon(lhs)] = true -- two actions on one key: the first of the table has it
        out[#out + 1] = {
          key = lhs,
          desc = action.desc,
          quick = action.quick,
          action = action.name,
          fn = function(view)
            action.run(M.context(view, opts.close))
          end,
        }
      end
    end
  end
  return out
end

---Names of the list's own movements for the cheatsheet.
local MOVES = {
  { "down", "Next row" },
  { "up", "Previous row" },
  { "page_down", "A screen down" },
  { "page_up", "A screen up" },
  { "mark", "Mark the row, then down" },
  { "mark_up", "Mark the row, then up" },
  { "history_back", "Previous query of this list (with history.enabled)" },
  { "history_forward", "Next query of this list" },
  { "layout", "Next layout" },
  { "menu", "Menu of the row" },
  { "confirm", "Choose" },
  { "close", "Close" },
}

---Actions that have no key by default and are listed all the same, with the option that binds them.
local UNBOUND = { menu = "native.keys.menu" }

---The cheatsheet of `view`: what its keys do, read from the keys it has.
---@param view Pickers.Native.View
---@return string[]
function M.lines(view)
  local cfg = require("pickers.config").get()
  local resolved = require("pickers.keys").resolve()
  ---@type { [1]: string, [2]: { [1]: string, [2]: string }[] }[]
  local groups = {}

  local list = {}
  for _, move in ipairs(MOVES) do
    local lhs = ((cfg.native or {}).keys or {})[move[1]]
    -- the history keys do nothing without a history
    if move[1]:find("^history_") and not require("pickers.native.history").enabled() then
      lhs = nil
    end
    if type(lhs) == "string" then lhs = { lhs } end
    if type(lhs) == "table" and #lhs > 0 then
      list[#list + 1] = { table.concat(lhs, " / "), move[2] }
    elseif UNBOUND[move[1]] then
      list[#list + 1] = { "(not bound)", move[2] .. " (" .. UNBOUND[move[1]] .. ")" }
    end
  end
  local back = (cfg.keymaps or {}).focus_list
  list[#list + 1] = {
    type(back) == "string" and back ~= "" and back or "(not bound)",
    "Back into this list from another window (keymaps.focus_list)",
  }
  groups[#groups + 1] = { "List", list }

  -- the keys of this very list: what its caller bound
  local own, by_action = {}, {}
  for _, key in ipairs(view.keys()) do
    if key.action then
      by_action[key.action] = by_action[key.action] or {}
      table.insert(by_action[key.action], key.key)
    else
      own[#own + 1] = { key.key, key.desc or "" }
    end
  end
  groups[#groups + 1] = { "This list", own }

  local actions = {}
  for _, action in ipairs(M.table()) do
    local lhs = by_action[action.name]
    if lhs then actions[#actions + 1] = { table.concat(lhs, " / "), action.desc } end
  end
  groups[#groups + 1] = { "Actions", actions }

  local pv = {}
  if view.windows().preview then
    for _, name in ipairs({ "preview_scroll_down", "preview_scroll_up" }) do
      local lhs = direct(resolved[name])
      if #lhs > 0 then pv[#pv + 1] = { table.concat(lhs, " / "), describe(name) } end
    end
  end
  groups[#groups + 1] = { "Preview", pv }

  local mouse = {}
  if cfg.preview_mouse ~= false then
    mouse[#mouse + 1] = { "click", "Put the cursor on the row" }
    local dbl = resolved.mouse_confirm
    if dbl and #dbl.lhs > 0 then
      mouse[#mouse + 1] = { table.concat(dbl.lhs, " / "), "Choose the row" }
    end
    mouse[#mouse + 1] = { "wheel", "Move through the list, scroll the preview" }
    mouse[#mouse + 1] = { "right click", "Menu of the row or of the preview" }
  end
  groups[#groups + 1] = { "Mouse", mouse }

  local widest = 0
  for _, group in ipairs(groups) do
    for _, row in ipairs(group[2]) do
      widest = math.max(widest, vim.fn.strdisplaywidth(row[1]))
    end
  end
  local lines = {}
  for _, group in ipairs(groups) do
    if #group[2] > 0 then
      lines[#lines + 1] = ""
      lines[#lines + 1] = " " .. group[1]
      for _, row in ipairs(group[2]) do
        local pad = (" "):rep(widest - vim.fn.strdisplaywidth(row[1]))
        lines[#lines + 1] = "  " .. row[1] .. pad .. "  " .. row[2]
      end
    end
  end
  vim.list_extend(lines, {
    "",
    "  Tab marks rows; the copy actions then take all of them.",
    "  q / <Esc>  close",
  })
  return lines
end

return M
