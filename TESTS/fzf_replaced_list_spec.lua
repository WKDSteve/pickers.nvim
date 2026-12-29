-- TESTS/fzf_replaced_list_spec.lua -- a list that opens while another list of fzf-lua is open closes that one
-- first (`lib.nvim.pick.engines.fzf_lua.close_open`), so the older one hears of its end. fzf-lua would build the
-- new one into its window instead. Stand-ins for fzf-lua and the lib adapter; nothing is opened.

-- luacheck: std +busted
---@diagnostic disable: undefined-global, duplicate-set-field

local NAMES = {
  "fzf-lua",
  "lib.nvim.pick.engines.fzf_lua",
  "pickers.engines.fzf_version",
  "pickers.engines.fzf",
}

describe("an fzf-lua list over an open one", function()
  local saved, order

  before_each(function()
    saved, order = {}, {}
    for _, name in ipairs(NAMES) do
      saved[name] = { package.loaded[name] }
    end
    local function opened(what)
      return function()
        order[#order + 1] = what
      end
    end
    package.loaded["fzf-lua"] = {
      fzf_exec = opened("open"),
      files = opened("open"),
      live_grep = opened("open"),
      fzf_live = opened("open"),
    }
    package.loaded["pickers.engines.fzf_version"] = {
      install = function()
        return false
      end,
      ready = function()
        return true
      end,
    }
    package.loaded["lib.nvim.pick.engines.fzf_lua"] = { close_open = opened("close") }
    package.loaded["pickers.engines.fzf"] = nil
  end)

  after_each(function()
    for _, name in ipairs(NAMES) do
      package.loaded[name] = saved[name][1]
    end
  end)

  local calls = {
    pick_files = { roots = { "." }, prompt = "Files> " },
    live_grep = { roots = { "." }, prompt = "Grep> " },
    pick_item = { prompt = "Items> ", items = { "a" }, on_select = function() end },
    pick_dir = { prompt = "Folder> ", on_select = function() end },
  }

  for name, opts in pairs(calls) do
    it(("is closed before %s opens"):format(name), function()
      require("pickers.engines.fzf")[name](opts)
      assert.are.same({ "close", "open" }, order)
    end)
  end

  it("opens with a lib.nvim that cannot close it", function()
    package.loaded["lib.nvim.pick.engines.fzf_lua"] = {}
    require("pickers.engines.fzf").pick_dir(calls.pick_dir)
    assert.are.same({ "open" }, order)
  end)
end)
