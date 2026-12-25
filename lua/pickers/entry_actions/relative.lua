---@module 'pickers.entry_actions.relative'
---@brief A path as it is written from a folder or from the cwd, also when a link leads to it.
---@description
--- Neovim resolves the folder of a buffer's name and the cwd, except on Windows, while an entry keeps the spelling of the
--- search root. With a link on one of the two sides they have no common start: the neighbour of the open file would be
--- written as `../../link/dir/b.md`. So where the entry as written leads out of the base, the base and the folders of
--- the entry are resolved, too, and the way with the fewest `..` is taken. A path below the base is never looked at on
--- disk, nor is one on another computer.

local normkey = require("lib.nvim.fs.normkey")
local relpath = require("lib.nvim.fs.relpath")

local M = {}

---@param rel string
---@return integer steps  how many folders `rel` climbs; an absolute path climbs out of everything
local function climbs(rel)
  if rel:match("^%a:/") or rel:sub(1, 1) == "/" then return math.huge end
  local n = 0
  for part in rel:gmatch("[^/]+") do
    if part ~= ".." then break end
    n = n + 1
  end
  return n
end

---@param abs string
---@param base string
---@return string
local function shortest(abs, base)
  local best = relpath(abs, base)
  local steps = climbs(best)
  if steps == 0 or best == "." or abs:find("^[/\\][/\\]") then return best end

  local path = abs:gsub("\\", "/"):gsub("(.)/+$", "%1")
  local real_base = base
  if not base:find("^[/\\][/\\]") then
    real_base = normkey(base)
    local rel = relpath(abs, real_base)
    if climbs(rel) < steps then
      best, steps = rel, climbs(rel)
    end
  end
  -- From the folder of the entry upwards: each one resolved with the rest as it is written, so a link further down
  -- stays in the text.
  local cut = path:match("^.*()/")
  while cut and cut > 1 and steps > 0 do
    local folder = path:sub(1, cut - 1)
    if folder:match("^%a:$") then break end
    local real = vim.uv.fs_realpath(folder)
    if real then
      local entry = (real:gsub("\\", "/"):gsub("/$", "")) .. path:sub(cut)
      for _, from in ipairs({ base, real_base }) do
        local rel = relpath(entry, from)
        if climbs(rel) < steps then
          best, steps = rel, climbs(rel)
        end
      end
    end
    cut = folder:match("^.*()/")
  end
  return best
end

---`abs` relative to the folder `base`, a descendant marked with an explicit `./` (a bare `docs/X.md` resolves against
---the reader's cwd in some renderers).
---@param abs string
---@param base string
---@return string
function M.dotted(abs, base)
  local rel = shortest(abs, base)
  -- An absolute result means "no relative form exists" (different drives).
  if rel:match("^%a:/") or rel:sub(1, 1) == "/" then return rel end
  if rel == "." or rel == ".." or rel:match("^%.%.?/") then return rel end
  return "./" .. rel
end

---`abs` relative to the cwd, unchanged when it is not below it.
---@param abs string
---@return string
function M.to_cwd(abs)
  local rel = vim.fn.fnamemodify(abs, ":.")
  if rel ~= abs then return rel end
  local short = shortest(abs, vim.fn.getcwd())
  if short == "." or climbs(short) > 0 then return abs end
  return short .. (abs:match("[/\\]$") or "")
end

return M
