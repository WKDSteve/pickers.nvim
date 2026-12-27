---@module 'pickers.entry_actions.create_file'
---@brief Engine-agnostic create-file/folder wrapper.
---@description
--- Shared core behind every picker's "create file/folder" entry action:
--- notify + vim.ui.input prompt + lib.nvim.fs.create_entry, opening newly
--- created files in the current window. Picker-library specifics
--- (entry-path extraction, closing/deferring the picker) live in the
--- sibling extract/*.lua and adapters/*.lua modules — this module only
--- needs the already-extracted `path`.

local notify = require("lib.nvim.notify").create("[pickers.entry_actions.create_file]")
local create_entry_core = require("lib.nvim.fs.create_entry")

local fn = vim.fn

local M = {}

---Create file or directory, notify, and open newly created files.
---@internal
---@param parent_dir string Parent directory path
---@param name string Name of file/folder to create
---@param open? fun(path: string)
local function create_entry(parent_dir, name, open)
  local ok, kind, path_or_err = create_entry_core(parent_dir, name)
  -- The path and the error share one slot, so the guard has to cover both: a
  -- failure that comes back without a message would otherwise hand `nil` to
  -- `notify.error`, which is the one call that must not fail here.
  if not ok or not path_or_err then
    notify.error(path_or_err or ("Could not create '" .. name .. "'"))
    return
  end

  if kind == "directory" then
    notify.info(("Directory created: %s"):format(fn.fnamemodify(path_or_err, ":t")))
  else
    notify.info(("File created: %s"):format(fn.fnamemodify(path_or_err, ":t")))
    vim.schedule(function()
      (open or require("pickers.engines.literal").edit)(path_or_err)
    end)
  end
end

---Resolve the parent directory to create in from a selected path (file or dir).
---@internal
---@param path string
---@return string parent_dir
local function parent_dir_of(path)
  if fn.isdirectory(path) == 1 then return path end
  return fn.fnamemodify(path, ":h")
end

---Prompt for a name and create it inside `path`'s directory. Called by each
---engine adapter after it has already extracted `path` from the selected
---entry. Always schedules the `vim.ui.input` prompt (matching the previous
---per-picker behavior) so it appears after the current picker has finished
---closing; callers that need a longer delay (e.g. fzf-lua's terminal-buffer
---picker) should defer their own call to `M.run` on top of this.
---@param path string Selected entry's path (file or directory)
---@param opts? { open?: fun(path: string) }  What opens a new file; default: `:edit` in the current window.
function M.run(path, opts)
  if not path or path == "" then
    notify.warn("No valid path found")
    return
  end

  path = fn.fnamemodify(path, ":p")

  local parent_dir = parent_dir_of(path)
  if not parent_dir or parent_dir == "" then
    notify.error("Could not determine parent directory")
    return
  end

  vim.schedule(function()
    require("pickers.ui.input").ask({
      title = "Create in " .. fn.fnamemodify(parent_dir, ":~:.") .. " (/ for folder): ",
      default = "",
      on_submit = function(input)
        if not input or input == "" then return end
        create_entry(parent_dir, input, opts and opts.open)
      end,
    })
  end)
end

return M
