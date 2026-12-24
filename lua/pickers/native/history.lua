---@module 'pickers.native.history'
---@brief What was typed into the native engine's lists, kept per source across sessions.
---@description
--- One file per source under `history.dir` (`pickers.history.dir`), one query per line, oldest first. A source
--- is the name a list is opened under (its title): the list of buffers has its own queries, the list of tasks
--- its own. Kept only with `history.enabled`, at most `history.limit` queries per source; a query that is
--- typed again moves to the end.
---
--- The file is named after the source, without what changes from one opening to the next (a count in
--- brackets: "Files (23)"). A name that loses letters on the way (anything but ASCII letters and digits) gets a
--- short hash of the whole name, so that two sources in another script do not share one file.

local M = {}

---The file name of a source: its letters and digits, the rest as dashes.
---@param source string
---@return string
function M.slug(source)
  -- a count in brackets is not part of the name: "Files (23)", "Grep (3/120)"
  local name = vim.trim((source:gsub("%s*%([%d%s/.,]+%)", "")))
  if name == "" then name = source end
  local slug = name:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
  -- %w is ASCII here: every other letter is gone from the slug
  local lost = slug == "" or name:find("[\128-\255]") ~= nil
  if slug == "" then slug = "list" end
  slug = slug:sub(1, 80)
  if lost then slug = slug .. "-" .. vim.fn.sha256(name):sub(1, 8) end
  return slug
end

---@return boolean
function M.enabled()
  local cfg = require("pickers.config").get()
  return type(cfg.history) == "table" and cfg.history.enabled == true
end

---@param source string
---@return string
function M.path(source)
  local cfg = require("pickers.config").get()
  return require("pickers.history").dir(cfg) .. "/native-" .. M.slug(source) .. ".txt"
end

---The queries of `source`, oldest first. Empty without `history.enabled`.
---@param source string|nil
---@return string[]
function M.load(source)
  if not source or not M.enabled() then return {} end
  local fd = io.open(M.path(source), "rb")
  if not fd then return {} end
  local data = fd:read("*a") or ""
  fd:close()
  local out = {}
  for line in data:gmatch("[^\r\n]+") do
    out[#out + 1] = line
  end
  return out
end

---Remember `query` as the newest of `source`.
---@param source string|nil
---@param query string
---@return boolean written
function M.add(source, query)
  if not source or not M.enabled() then return false end
  query = (query:gsub("[\r\n]+", " "))
  if vim.trim(query) == "" then return false end
  local limit = tonumber(require("pickers.config").get().history.limit) or 200
  local kept = {}
  for _, old in ipairs(M.load(source)) do
    if old ~= query then kept[#kept + 1] = old end
  end
  kept[#kept + 1] = query
  local from = math.max(1, #kept - limit + 1)
  -- beside the file, then over it: a list that is closed while Neovim exits never leaves half a history
  local ok, write = pcall(require, "lib.nvim.fs.write.atomic")
  if not ok then return false end
  return (write(M.path(source), table.concat(kept, "\n", from) .. "\n", { mkdirp = true })) == true
end

return M
