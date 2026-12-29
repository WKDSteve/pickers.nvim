-- The highlights of `format` in a list of `lib.nvim.pick`, on the real engines: the parts of a row are drawn in their
-- colours, and the row is still found, followed and chosen by its plain text. Each engine runs in an editor of its own;
-- one that is not installed is `n/a`.

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local deps = vim.g.pickers_sheets_deps or {}

local passed, failed = 0, 0

---@param name string
---@param cond any
---@param detail string|nil
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  -> " .. detail) or ""))
  end
end

local lib_file = vim.api.nvim_get_runtime_file("lua/lib/nvim/pick/init.lua", false)[1]
local lib = lib_file and vim.fs.normalize(lib_file):gsub("/lua/lib/nvim/pick/init%.lua$", "")

---The libraries an engine needs beside lib.nvim and pickers.nvim.
local NEEDS = {
  native = {},
  snacks = { "snacks.nvim" },
  telescope = { "plenary.nvim", "telescope.nvim" },
  fzf = { "fzf-lua" },
}

---@param engine string
local function run(engine)
  local paths = { root, lib }
  for _, dep in ipairs(NEEDS[engine]) do
    if not deps[dep] then return print("n/a  " .. engine .. ": " .. dep .. " is not there") end
    paths[#paths + 1] = deps[dep]
  end
  if engine == "fzf" and vim.fn.executable("fzf") ~= 1 then
    return print("n/a  fzf is not installed")
  end

  local chan = vim.fn.jobstart(
    { vim.v.progpath, "--embed", "-n", "-i", "NONE", "-u", "NONE" },
    { rpc = true, cwd = root }
  )
  local function lua(code, args)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, args or {})
  end
  ---@param want any
  ---@param code string
  local function becomes(name, want, code)
    vim.wait(15000, function()
      return lua(code) == want
    end, 50)
    local got = lua(code)
    check(engine .. ": " .. name, got == want, vim.inspect(got))
  end

  local ok, err = pcall(function()
    vim.rpcrequest(chan, "nvim_ui_attach", 100, 40, { rgb = true })
    lua(
      [[
        local paths, name = ...
        for _, p in ipairs(paths) do vim.opt.rtp:prepend(p) end
        vim.o.termguicolors = true
        vim.api.nvim_set_hl(0, "SpecRed", { fg = "#fa0102" })
        vim.api.nvim_set_hl(0, "SpecBlue", { fg = "#0304fb" })
        vim.api.nvim_set_hl(0, "SpecLink", { link = "SpecBlue" })
        require("pickers").setup({ engine = name })
        _G.log, _G.at = {}, ""
        ---The foreground of the first letter of `text`, in the grid of the window that shows it.
        function _G.colour(text)
          vim.cmd.redraw()
          for grid = 2, 60 do
            for row = 0, vim.o.lines - 1 do
              local cells, line = {}, {}
              for col = 0, vim.o.columns - 1 do
                local ok, cell = pcall(vim.api.nvim__inspect_cell, grid, row, col)
                if not ok or not cell[1] then break end
                cells[#cells + 1], line[#line + 1] = cell, cell[1]
              end
              local at = table.concat(line):find(text, 1, true)
              if at then
                local bytes = 0
                for n, cell in ipairs(cells) do
                  if bytes == at - 1 then return ("%06x"):format((cell[2] or {}).foreground or 0) end
                  bytes = bytes + #line[n]
                end
              end
            end
          end
          return "not there"
        end
        _G.list = require("lib.nvim.pick").list({
          items = { "first", "second", "third" },
          format = function(item)
            return { { "* " }, { item, "SpecRed" }, { "\t" }, { "tag-" .. item, "SpecLink" }, { " none", "SpecMissing" } }
          end,
          on_move = function(item) _G.at = item end,
          on_select = function(item, sel) table.insert(_G.log, item .. " " .. #sel.items) end,
        })
      ]],
      { paths, engine }
    )
    becomes("a part in its colour", "fa0102", [[return colour("third")]])
    becomes("a linked group", "0304fb", [[return colour("tag-third")]])
    vim.wait(500)
    vim.rpcrequest(chan, "nvim_input", "second")
    becomes("the words find the row, the cursor is told", "second", [[return _G.at]])
    vim.rpcrequest(chan, "nvim_input", "<CR>")
    becomes("and it is chosen", "second 1", [[return table.concat(_G.log, "|")]])
  end)
  vim.fn.jobstop(chan)
  if not ok then error(err, 0) end
end

-- parts that are not the text of the row
do
  local spans = require("pickers.engines.chunks").spans
  check(
    "parts and text",
    vim.deep_equal(spans({ text = "a b", chunks = { { "a", "X" }, { " b" } } }), { { 0, 1, "X" } })
  )
  check("other parts than the text", spans({ text = "a b", chunks = { { "a", "X" } } }) == nil)
  check("no highlight", spans({ text = "a", chunks = { { "a" } } }) == nil)
  check("a plain string", spans("a") == nil)
end

if not lib then
  print("n/a  lib.nvim is not on the runtimepath")
else
  for _, engine in ipairs({ "native", "snacks", "telescope", "fzf" }) do
    local ok, err = pcall(run, engine)
    if not ok then check(engine .. ": does not raise", false, tostring(err)) end
  end
end

print(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
