---@module 'pickers.browse.buffers'
---@brief The open buffers of a file or folder that is renamed.
---@description
--- A buffer can have another name for the same file: Windows keeps the link it was opened through, elsewhere Neovim
--- resolves the folder. A buffer that is missed keeps the old name, and its next `:w` writes the old file again.

local entry_key = require("lib.nvim.fs.entry_key")
local literal = require("lib.nvim.fs.literal")
local same_path = require("lib.nvim.fs.same_path")

local WINDOWS = vim.fn.has("win32") == 1
-- a name and the separators around it: elsewhere than on Windows a backslash is part of the name
local PART = WINDOWS and "()[^/\\]+()" or "()[^/]+()"

local M = {}

---@class Pickers.MovedBuffer
---@field buf integer
---@field name string  the name it had
---@field to string    the one it gets

---@internal
---@param path string
---@return string
local function absolute(path)
  path = literal.absolute(path)
  if WINDOWS then path = path:gsub("\\", "/") end
  return (path:gsub("(.)[/\\]+$", "%1"))
end

---The buffers of the entry `from`, and of the files below it when it is a folder, with the name each one has once
---`from` is `to`. Call it before the entry is renamed: afterwards nothing can be looked up under the old name.
---
---A buffer keeps the way it was opened: `link/old/a.md` becomes `link/new/a.md`. The entry itself is not resolved, so a
---link that is renamed leaves the buffer of the file it leads to alone.
---@param from string
---@param to string
---@param folders? table<string, string>  see `lib.nvim.fs.entry_key`
---@return Pickers.MovedBuffer[]
function M.plan(from, to, folders)
  folders = folders or {}
  from, to = absolute(from), absolute(to)
  local old, new = entry_key(from, folders), entry_key(to, folders)
  local old_name, new_name = vim.fs.basename(old), vim.fs.basename(new)
  local stays = same_path(old:sub(1, -#old_name - 1), new:sub(1, -#new_name - 1))

  ---@param name string
  ---@return string|nil
  local function renamed(name)
    -- the entry is a part of the name, whatever leads to it
    for first, after in name:gmatch(PART) do
      if
        same_path(name:sub(first, after - 1), old_name)
        and same_path(entry_key(name:sub(1, after - 1), folders), old)
      then
        return (stays and name:sub(1, first - 1) .. new_name or to) .. name:sub(after)
      end
    end
    -- opened through a link that leads below the entry: that link will be dead
    local key = entry_key(name, folders)
    if key:find("^[/\\]", #old + 1) and same_path(key:sub(1, #old), old) then
      return to .. key:sub(#old + 1)
    end
    return nil
  end

  local plan = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    local moved = name ~= "" and renamed(name)
    if moved then plan[#plan + 1] = { buf = buf, name = name, to = moved } end
  end
  return plan
end

---@internal
---@param buf integer
---@return integer
local function rank(buf)
  if vim.bo[buf].modified then return 1 end
  return vim.api.nvim_buf_is_loaded(buf) and 2 or 3
end

---Give the buffers of `plan` their new names, after the entry was renamed. One with unsaved changes keeps them; the
---others are read again, because Vim refuses `:w` (E13) in a buffer that was not read under its name.
---
---Two buffers can show one file, one opened through a link and one not. Neovim gives its new name to one of them only
---(E95): to the one with unsaved changes, if there is one.
---@param plan Pickers.MovedBuffer[]
---@return string[] left  a line for each buffer that still has the old name
function M.follow(plan)
  local order = {}
  for i, item in ipairs(plan) do
    if vim.api.nvim_buf_is_valid(item.buf) then
      order[#order + 1] = { item = item, rank = rank(item.buf), i = i }
    end
  end
  table.sort(order, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.i < b.i
  end)

  local left = {}
  for _, entry in ipairs(order) do
    local buf, item = entry.item.buf, entry.item
    -- an autocommand, or the new name of the buffer before, may have taken it away
    if vim.api.nvim_buf_is_valid(buf) then
      local bo = vim.bo[buf]
      local loaded = vim.api.nvim_buf_is_loaded(buf)
      if not pcall(vim.api.nvim_buf_set_name, buf, item.to) then
        if loaded or bo.buflisted then
          left[#left + 1] = ("buffer %d keeps the old name %s%s: another buffer has %s"):format(
            buf,
            item.name,
            bo.modified and " and its unsaved changes" or "",
            item.to
          )
        end
      elseif loaded and not bo.modified and bo.buftype == "" then
        -- only what is a file: a scratch buffer of a plugin has text that is nowhere else
        pcall(vim.api.nvim_buf_call, buf, function()
          vim.cmd("silent! keepalt edit")
        end)
      end
    end
  end
  return left
end

return M
