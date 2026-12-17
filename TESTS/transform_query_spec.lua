-- TESTS/transform_query_spec.lua — `source.transform_query`: what a file picker
-- matches may differ from what was typed. The action hands it to the engine,
-- snacks rewrites the filter's pattern (not the input), telescope the prompt it
-- matches.
---@diagnostic disable: need-check-nil, undefined-field
-- luacheck: std +busted

local function upper(s)
  return s:upper()
end

---@param name string
---@param fake table
---@param body fun()
local function with_module(name, fake, body)
  local saved = package.loaded[name]
  package.loaded[name] = fake
  local ok, err = pcall(body)
  package.loaded[name] = saved
  assert(ok, err)
end

describe("transform_query", function()
  it("is handed from the source to the engine by the files action", function()
    require("pickers").setup({})
    local seen
    require("pickers.actions.files").run({
      roots = { "." },
      prompt = "P> ",
      transform_query = upper,
    }, {
      pick_files = function(o)
        seen = o
      end,
    })
    assert.equals(upper, seen.transform_query)
  end)

  it("rewrites the pattern snacks matches, only when given", function()
    local seen = {}
    with_module("snacks.picker", {
      files = function(o)
        seen[#seen + 1] = o
      end,
    }, function()
      local engine = require("pickers.engines.snacks")
      engine.pick_files({ roots = { "." }, prompt = "P", transform_query = upper })
      engine.pick_files({ roots = { "." }, prompt = "P" })
    end)
    local filter = { pattern = "abc" }
    seen[1].filter.transform(nil, filter)
    assert.equals("ABC", filter.pattern)
    assert.is_nil(seen[2].filter)
  end)
end)
