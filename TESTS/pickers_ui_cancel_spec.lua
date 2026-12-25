-- TESTS/pickers_ui_cancel_spec.lua — the action, scope and directory lists say that they were
-- dismissed: the callback gets nil, exactly once, whichever surface shows the list. The lists of the
-- kit are the real ones, closed with their keys. Without the kit `vim.ui.select` shows them, which
-- snacks, fzf-lua and telescope-ui-select replace: they answer nil for a dismissed list.
---@diagnostic disable: duplicate-set-field
-- luacheck: std +busted

local LISTS = {
  ["pickers.ui.action_picker"] = { first = "files" },
  ["pickers.ui.scope_picker"] = { first = "cwd" },
  ["pickers.ui.dir_nav_picker"] = { first = "home", cfg = { depth_aliases = { home = "~" } } },
}

describe("a dismissed list", function()
  local saved_kit, saved_select, saved_preload

  before_each(function()
    saved_kit, saved_select = package.loaded["ui.kit"], vim.ui.select
    saved_preload = package.preload["ui.kit"]
    for name in pairs(LISTS) do
      package.loaded[name] = nil
    end
  end)
  after_each(function()
    package.loaded["ui.kit"], vim.ui.select = saved_kit, saved_select
    package.preload["ui.kit"] = saved_preload
    for name in pairs(LISTS) do
      package.loaded[name] = nil
    end
  end)

  ---@param name string
  ---@return string[] answers
  local function open(name)
    local answers = {}
    local function callback(choice)
      answers[#answers + 1] = choice == nil and "cancelled" or choice
    end
    local list = require(name)
    if LISTS[name].cfg then
      list.open(LISTS[name].cfg, callback)
    else
      list.open(callback)
    end
    return answers
  end

  ---The kit may answer in a later turn: wait for it, and a little longer for one too many.
  ---@param answers string[]
  local function settled(answers)
    vim.wait(1000, function()
      return #answers > 0
    end, 5)
    vim.wait(30)
    return answers
  end

  ---@param keys string
  local function press(keys)
    vim.api.nvim_feedkeys(vim.keycode(keys), "x", false)
  end

  for name, expect in pairs(LISTS) do
    local short = name:match("[%w_]+$")

    it(short .. ": the kit, by key or by closing its window", function()
      package.loaded["ui.kit"] = require("lib.nvim.ui.kit")
      for how, dismiss in pairs({
        ["<Esc>"] = function()
          press("<Esc>")
        end,
        q = function()
          press("q")
        end,
        [":close"] = function()
          vim.api.nvim_win_close(0, true)
        end,
      }) do
        local before = vim.api.nvim_get_current_win()
        local answers = open(name)
        assert.is_false(before == vim.api.nvim_get_current_win(), "the list is open")
        dismiss()
        assert.same({ "cancelled" }, settled(answers), how)
      end

      local answers = open(name)
      press("<CR>")
      assert.same({ expect.first }, settled(answers), "a pick is no cancel")
    end)

    it(short .. ": vim.ui.select, and what replaces it", function()
      package.loaded["ui.kit"] = nil
      package.preload["ui.kit"] = function()
        error("no ui.nvim")
      end
      for _, later in ipairs({ false, true }) do
        for _, pick in ipairs({ false, true }) do
          vim.ui.select = function(items, _, on_choice)
            local function answer()
              if pick then
                on_choice(items[1], 1)
              else
                on_choice(nil)
              end
            end
            if later then
              vim.schedule(answer)
            else
              answer()
            end
          end
          assert.same({ pick and expect.first or "cancelled" }, settled(open(name)))
        end
      end
    end)
  end

  it("dir_nav_picker: the path that is asked for after the list", function()
    package.loaded["ui.kit"] = require("lib.nvim.ui.kit")
    local answers = open("pickers.ui.dir_nav_picker")
    press("G<CR>")
    vim.wait(1000, function()
      return vim.bo.buftype == "prompt" or vim.fn.mode() == "i" or #answers > 0
    end, 5)
    vim.wait(30)
    assert.same({}, answers, "the list was answered, the question is open")
    press("<Esc><Esc>")
    assert.same({ "cancelled" }, settled(answers))
  end)
end)
