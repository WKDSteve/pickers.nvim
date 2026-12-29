---@module 'pickers.engines.chunks'
---The parts of a row with highlights (`Pickers.Item.chunks`), as the engines need them.

local M = {}

---@param it any  An entry of `pick_item`.
---@return { [1]: integer, [2]: integer, [3]: string }[]|nil spans  0-based bytes of `text`, end exclusive. nil: nothing
---has a highlight, or the parts are not the text of the row.
function M.spans(it)
  if type(it) ~= "table" or type(it.chunks) ~= "table" then return nil end
  local spans, parts, col = {}, {}, 0
  for i, chunk in ipairs(it.chunks) do
    parts[i] = chunk[1]
    if chunk[2] and chunk[1] ~= "" then spans[#spans + 1] = { col, col + #chunk[1], chunk[2] } end
    col = col + #chunk[1]
  end
  return #spans > 0 and table.concat(parts) == it.text and spans or nil
end

return M
