---@module 'pickers.engines.keep_cursor'
---@brief The cursor of the window behind a list stays where it was when the list is closed out of Insert mode.
---@description
--- The window behind has the focus before the Insert mode of the prompt ends, and the end of Insert mode moves the
--- cursor one character to the left there. Taken back right where it happens, from the place the cursor had at that
--- moment: a jump of the caller, before or after, stays. Call it in the step that closes the list; no-op outside of
--- Insert mode.

local api = vim.api

return function()
  if not api.nvim_get_mode().mode:find("^i") then return end
  local leaving = api.nvim_create_augroup("PickersKeepCursor", { clear = true })
  local win, buf, at
  api.nvim_create_autocmd("InsertLeavePre", {
    group = leaving,
    once = true,
    callback = function()
      win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
      at = api.nvim_win_get_cursor(win)
    end,
  })
  api.nvim_create_autocmd("InsertLeave", {
    group = leaving,
    once = true,
    callback = function()
      if at and api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf then
        pcall(api.nvim_win_set_cursor, win, at)
      end
    end,
  })
  -- a prompt that opened meanwhile goes on in Insert mode: its end is none of ours
  vim.schedule(function()
    pcall(api.nvim_del_augroup_by_id, leaving)
  end)
end
