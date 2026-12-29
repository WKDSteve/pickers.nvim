-- The preview of `lib.nvim.pick.list` on the real engines: the window and buffer a callback draws into, and
-- the one `on_close`. Each engine runs in an editor of its own; one that is not installed is `n/a`.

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

local SEEN = [[
  local out = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local first = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, 1, false)[1] or ""
    if first:find("PAINTED", 1, true) then out[#out + 1] = vim.trim(first) end
  end
  return table.concat(out, ",")
]]

---The height of the window the callback has drawn into.
local HEIGHT = [[
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    local first = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, 1, false)[1] or ""
    if first:find("PAINTED", 1, true) then return vim.api.nvim_win_get_height(w) end
  end
  return 0
]]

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
    { vim.v.progpath, "--embed", "--headless", "-n", "-i", "NONE", "-u", "NONE" },
    { rpc = true, cwd = root }
  )
  local function lua(code, args)
    return vim.rpcrequest(chan, "nvim_exec_lua", code, args or {})
  end
  local function key(k)
    vim.rpcrequest(chan, "nvim_input", k)
  end
  local function wait_for(want)
    local got
    vim.wait(5000, function()
      got = lua(SEEN)
      return got == want
    end, 50)
    return got
  end
  local function log()
    return lua([[return table.concat(_G.log, " | ")]])
  end

  local has_hook = lua(
    [[
      for _, p in ipairs(...) do vim.opt.rtp:prepend(p) end
      vim.o.columns, vim.o.lines = 160, 45
      local pick = require("lib.nvim.pick")
      return type(pick.preview_window) == "function"
    ]],
    { paths }
  )
  if not has_hook then
    vim.fn.jobstop(chan)
    return print("n/a  " .. engine .. ": this lib.nvim has no preview_window()")
  end

  local window = lua(
    [[
      require("pickers").setup({ engine = ... })
      local pick = require("lib.nvim.pick")
      _G.log = {}
      pick.list({
        items = { "one", "two" },
        preview = function(item, surface)
          table.insert(_G.log, "preview " .. item)
          if not surface.bufnr then return { lines = { "text " .. item } } end
          vim.bo[surface.bufnr].modifiable = true
          vim.api.nvim_buf_set_lines(surface.bufnr, 0, -1, false, { "PAINTED " .. item })
        end,
        on_close = function() table.insert(_G.log, "on_close") end,
        on_cancel = function() table.insert(_G.log, "cancel") end,
      })
      return pick.preview_window()
    ]],
    { engine }
  )
  check(engine .. ": preview_window()", window == (engine ~= "fzf"), tostring(window))

  if window then
    check(engine .. ": the callback paints the preview", wait_for("PAINTED one") == "PAINTED one")
    -- a picture has to be seen: snacks gave it four of the 45 lines
    local height = lua(HEIGHT)
    check(engine .. ": with room for a picture", height >= 15, height .. " lines")
    key("<Down>")
    check(engine .. ": and again for the next row", wait_for("PAINTED two") == "PAINTED two")
  else
    vim.wait(5000, function()
      return log():find("preview one", 1, true) ~= nil
    end, 50)
    check(
      engine .. ": the callback is asked for its text",
      log():find("preview one", 1, true),
      log()
    )
  end

  vim.wait(300)
  key("<Esc>")
  vim.wait(300)
  if not log():find("cancel", 1, true) then key("<Esc>") end
  vim.wait(5000, function()
    return log():find("cancel", 1, true) ~= nil
  end, 50)
  local _, closes = log():gsub("on_close", "")
  check(
    engine .. ": on_close once, before on_cancel",
    closes == 1 and log():find("on_close | cancel", 1, true),
    log()
  )

  -- a narrow editor and more rows than fit: the height of the list came out as a fraction, the picker broke and
  -- lib.nvim opened its own list, with a message
  if engine == "snacks" then
    lua([[
      vim.o.columns, vim.o.lines = 100, 44
      _G.log = {}
      vim.notify = function(msg) table.insert(_G.log, msg) end
      local items = {}
      for i = 1, 40 do items[i] = "row " .. i end
      require("lib.nvim.pick").list({
        items = items,
        preview = function(item, surface)
          vim.bo[surface.bufnr].modifiable = true
          vim.api.nvim_buf_set_lines(surface.bufnr, 0, -1, false, { "PAINTED " .. item })
        end,
      })
    ]])
    check("snacks: 40 rows in 100x44 are painted", wait_for("PAINTED row 1") == "PAINTED row 1")
    vim.wait(300)
    check("snacks: ... without a message", log() == "", log())
    local list = lua([[
      local shown = Snacks.picker.get()[1]
      local win = shown and shown.layout.wins.list
      return win and win:valid() and vim.api.nvim_win_get_height(win.win) or 0
    ]])
    check("snacks: ... in a list of snacks", list >= 10, list .. " lines")
  end
  vim.fn.jobstop(chan)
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
