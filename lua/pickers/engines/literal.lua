---@module 'pickers.engines.literal'
---@brief A path that is on disk under exactly this name is not expanded by an engine.
---@description
--- telescope, fzf-lua and snacks each send the paths of a picker through one function of their own that puts the
--- value of a variable in for `$NAME` (fzf-lua's also expands wildcards): the folder to search, the file to preview,
--- the entries themselves. A folder that is really called `$NAME` became another one on some of these ways, so a list
--- came from one folder and the preview or the opened file from the other.
---
--- `install(engine)` wraps that function. An absolute path that exists as it stands comes back unexpanded; for one
--- that is about to be created, the nearest folder that exists decides. Everything else (`~`, `$VAR/x`,
--- `/home/$USER/x`) is expanded as before. Installing again does nothing.

local M = {}

-- What an engine's expansion gives a meaning, and the byte that stands in for it meanwhile.
local SPECIAL = "[%$%*%?%[%]{}`]"
local STAND_IN = {
  ["$"] = "\1",
  ["*"] = "\2",
  ["?"] = "\3",
  ["["] = "\4",
  ["]"] = "\5",
  ["{"] = "\6",
  ["}"] = "\7",
  ["`"] = "\8",
}
local BACK = {}
for char, byte in pairs(STAND_IN) do
  BACK[byte] = char
end

---Whether `path` names a file or folder as it stands.
---@param path any
---@return boolean
function M.is_literal(path)
  if type(path) ~= "string" or not path:find(SPECIAL) then return false end
  if not path:match("^[/\\]") and not path:match("^%a:[/\\]") then return false end
  local prefix = path:gsub("[/\\]+$", "")
  while prefix:find(SPECIAL) do
    if vim.uv.fs_lstat(prefix) then return true end
    local parent = prefix:match("^(.*)[/\\][^/\\]*$")
    if not parent or parent == prefix then return false end
    prefix = parent
  end
  return false
end

---@type table<function, true>
local wrapped = setmetatable({}, { __mode = "k" })

---The separators `vim.fn.expand()` answers with, nothing else of it. Not even a path with stand-ins may go through it
---on Windows: it drops a backslash in front of a control character and keeps the one fzf-lua puts before a `-`.
---@param path string
---@return string
local function own_separators(path)
  if package.config:sub(1, 1) == "/" or vim.o.shellslash then return path end
  return (path:gsub("/", "\\"))
end

---`expand` that leaves the name of a literal path alone (its slashes are still tidied up).
---@param expand fun(path: string, ...: any): string
---@param tidy (fun(path: string): string)|nil  for a literal path instead of `expand`, where that is `vim.fn.expand()`
---@return fun(path: string, ...: any): string
function M.wrap(expand, tidy)
  if wrapped[expand] then return expand end
  local function literal(path, ...)
    if not M.is_literal(path) then return expand(path, ...) end
    if tidy then return tidy(path) end
    return (expand((path:gsub(SPECIAL, STAND_IN)), ...):gsub("[\1-\8]", BACK))
  end
  wrapped[literal] = true
  return literal
end

---@type table<string, fun()>
local INSTALL = {
  telescope = function()
    local utils = require("telescope.utils")
    -- absent in a telescope older than the guaranteed one
    if utils.path_expand then utils.path_expand = M.wrap(utils.path_expand) end
  end,
  ["fzf-lua"] = function()
    local libuv, utils = require("fzf-lua.libuv"), require("fzf-lua.utils")
    libuv.expand = M.wrap(libuv.expand, own_separators)
    utils.pcall_expand = M.wrap(utils.pcall_expand, own_separators)
  end,
  snacks = function()
    require("snacks")
    -- snacks' name for `vim` (a copy of it before Neovim 0.11): replaced by one with its own `fs`, so that
    -- `vim.fs.normalize` itself stays as it is
    local svim = rawget(_G, "svim")
    local normalize = M.wrap(svim.fs.normalize)
    if normalize == svim.fs.normalize then return end
    local fs = setmetatable({ normalize = normalize }, { __index = svim.fs })
    rawset(_G, "svim", setmetatable({ fs = fs }, { __index = svim }))
  end,
}

---Make `engine` take existing paths literally. An engine that is not there, or looks different, is left alone.
---@param engine "telescope"|"fzf-lua"|"snacks"
function M.install(engine)
  pcall(INSTALL[engine])
end

---Open `path` as it stands. `fnameescape()` does not: Windows has no escape for a `$`, and a name with a line break
---is two commands.
---@param path string
---@param cmd string|nil  "edit" (default), "split", "vsplit" or "tabedit"
function M.edit(path, cmd)
  vim.api.nvim_cmd(
    { cmd = cmd or "edit", args = { path }, magic = { file = false, bar = false } },
    {}
  )
end

-- A name that begins with one of these, behind a separator of an `:edit` argument. plenary, which telescope sends the
-- path through, writes every separator as `\` on Windows.
local AFTER_SEPARATOR = "[/\\][&%(%);%^`]"

---Whether `path` is a file that Windows misses behind the `\` in front of such a name (a folder's or its own).
---@param path any
---@return boolean
local function missed_on_windows(path)
  return type(path) == "string"
    and path:find(AFTER_SEPARATOR) ~= nil
    and require("lib.nvim.cross.platform.is_windows")()
    and vim.uv.fs_lstat(path) ~= nil
end

---telescope opens an entry with `:edit {name}`, and Windows has no escape for a `$` there, nor reads a name that
---begins with `` ` `` `&` `(` `)` `;` `^` behind a `\`. An entry that carries a buffer is opened by the number of it.
---For the `attach_mappings` of a picker.
---@param orig (fun(prompt_bufnr: integer, map: function): boolean|nil)|nil
---@return fun(prompt_bufnr: integer, map: function): boolean|nil
function M.telescope_mappings(orig)
  return function(prompt_bufnr, map)
    pcall(function()
      require("telescope.actions.set").edit:enhance({
        pre = function()
          -- telescope-selection: this is the entry telescope's own default action is about to open
          local entry = require("telescope.actions.state").get_selected_entry()
          local path = entry and not entry.bufnr and (entry.path or entry.filename)
          if path and (M.is_literal(path) or missed_on_windows(path)) then
            entry.bufnr = vim.fn.bufadd(path)
          end
        end,
      })
    end)
    if orig then return orig(prompt_bufnr, map) end
    return true
  end
end

return M
