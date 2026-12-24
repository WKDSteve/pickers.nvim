---@diagnostic disable: need-check-nil
-- pickers.nvim -- `pickers.engines.versions`: one guaranteed version per foreign engine, pinned by
-- `plugin_spec`, reported by `:checkhealth pickers`, read by `.testing.lua`, named in the docs.
-- An engine is a folder with a hand-written `.git` here; no real engine and no git process is needed.
--
-- Run:  nvim -l TESTS/engine_versions_spec.lua

local this = debug.getinfo(1, "S").source:sub(2)
local root = vim.fn.fnamemodify(vim.fn.fnamemodify(this, ":p:h"), ":h")
vim.opt.runtimepath:append(root)
local lib = vim.fn.fnamemodify(root, ":h") .. "/lib.nvim"
if vim.env.LIB_NVIM_PATH and vim.fn.isdirectory(vim.env.LIB_NVIM_PATH) == 1 then
  lib = vim.env.LIB_NVIM_PATH
elseif vim.env.REPOS_DIR and vim.fn.isdirectory(vim.env.REPOS_DIR .. "/lib.nvim") == 1 then
  lib = vim.env.REPOS_DIR .. "/lib.nvim"
end
if vim.fn.isdirectory(lib) == 1 then vim.opt.runtimepath:append(lib) end

local passed, failed = 0, 0
local function check(name, cond, detail)
  if cond then
    passed = passed + 1
    print("  ok   " .. name)
  else
    failed = failed + 1
    print("  FAIL " .. name .. (detail and ("  → " .. tostring(detail)) or ""))
  end
end

---@param path string
---@param text string
local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

---@param path string
---@return string
local function read(path)
  local f = assert(io.open(path, "rb"))
  local text = f:read("*a")
  f:close()
  return text
end

local versions = require("pickers.engines.versions")
local OTHER = ("0123456789"):rep(4)
local ENGINES = { "telescope", "fzf", "snacks" }

-- ── the table and everything that repeats it ────────────────────────────────
local project = dofile(root .. "/.testing.lua")
local checkouts = {}
for _, c in ipairs(project.ci.workflow.checkouts) do
  checkouts[c.repo] = c.ref
end
local engines_doc = read(root .. "/docs/FEATURES/ENGINES.md")
local workflow = read(root .. "/.github/workflows/ci.yml")
for _, engine in ipairs(ENGINES) do
  local want = versions.ENGINES[engine]
  check(engine .. ": a full sha", want.commit:match("^%x+$") ~= nil and #want.commit == 40)
  check(engine .. ": the CI checks out the guaranteed commit", checkouts[want.repo] == want.commit)
  check(
    engine .. ": the generated workflow holds it too",
    workflow:find(want.commit, 1, true) ~= nil
  )
  check(engine .. ": the docs name it", engines_doc:find(want.commit, 1, true) ~= nil)
end
check(
  "plenary: the CI checks out the commit of the table",
  checkouts[versions.PLENARY.repo] == versions.PLENARY.commit
)

-- ── plugin_spec pins ────────────────────────────────────────────────────────
local plugin_spec = require("pickers.plugin_spec").plugin_spec
for _, engine in ipairs(ENGINES) do
  local want = versions.ENGINES[engine]
  local spec = plugin_spec({ own_engine = true, engine = engine })
  check(engine .. ": plugin_spec installs the repo of the table", spec[1][1] == want.repo)
  check(engine .. ": plugin_spec pins the guaranteed commit", spec[1].commit == want.commit)
  check(engine .. ": pickers.nvim itself is not pinned", spec[2].commit == nil)
  local free = plugin_spec({ own_engine = true, engine = engine, pin_engine = false })
  check(engine .. ": pin_engine = false leaves the version open", free[1].commit == nil)
end

-- ── status() and :checkhealth ───────────────────────────────────────────────
local base = vim.fs.normalize(vim.fn.tempname())
local saved_rtp = vim.o.runtimepath

-- a repository around the engines, as with dotfiles under git: its commit is never the engine's
write(base .. "/.git/HEAD", OTHER .. "\n")
write(base .. "/.git/config", "[core]" .. "\n")
vim.fn.mkdir(base .. "/.git/objects", "p")
vim.fn.mkdir(base .. "/.git/refs", "p")

---An installed engine: its marker file, and a detached HEAD at `sha` (none: no git checkout).
---@param engine string
---@param sha string|nil
local function install(engine, sha)
  local dir = ("%s/%s-%s"):format(base, engine, sha and sha:sub(1, 8) or "plain")
  write(dir .. "/" .. versions.ENGINES[engine].module, "return {}")
  if sha then
    write(dir .. "/.git/HEAD", sha .. "\n")
    write(dir .. "/.git/config", "[core]\n\trepositoryformatversion = 0\n")
    vim.fn.mkdir(dir .. "/.git/objects", "p")
    vim.fn.mkdir(dir .. "/.git/refs", "p")
  end
  vim.opt.runtimepath:append(dir)
end

---Every report line of `:checkhealth pickers` that names `plugin`.
---@param plugin string
---@return { kind: string, msg: string, advice: any }[]
local function health_lines(plugin)
  local lines, real = {}, {}
  for _, kind in ipairs({ "ok", "info", "warn", "error" }) do
    real[kind] = vim.health[kind]
    rawset(vim.health, kind, function(msg, advice)
      if msg:find(plugin, 1, true) then
        lines[#lines + 1] = { kind = kind, msg = msg, advice = advice }
      end
    end)
  end
  package.loaded["pickers.health"] = nil
  local ok, err = pcall(function()
    require("pickers.health").check()
  end)
  for kind, fn in pairs(real) do
    rawset(vim.health, kind, fn)
  end
  check("checkhealth runs through (" .. plugin .. ")", ok, err)
  return lines
end

---@param lines { kind: string, msg: string }[]
---@param kind string
---@param text string
---@return table|nil
local function line_with(lines, kind, text)
  for _, l in ipairs(lines) do
    if l.kind == kind and l.msg:find(text, 1, true) then return l end
  end
  return nil
end

local REQUIRED = { telescope = "telescope.builtin", fzf = "fzf-lua", snacks = "snacks.picker" }

for _, engine in ipairs(ENGINES) do
  local want = versions.ENGINES[engine]
  local short = want.commit:sub(1, 8)

  vim.api.nvim_set_option_value("runtimepath", saved_rtp, {})
  check(engine .. ": not installed is `missing`", versions.status(engine).state == "missing")
  check(
    engine .. ": not installed, no word about a version",
    line_with(health_lines(want.name), "warn", "guaranteed") == nil
  )

  package.loaded[REQUIRED[engine]] = {}

  install(engine, want.commit)
  local st = versions.status(engine)
  check(
    engine .. ": the guaranteed commit is recognised",
    st.state == "guaranteed" and st.installed == want.commit,
    vim.inspect(st)
  )
  check(
    engine .. ": checkhealth says ok",
    line_with(health_lines(want.name), "ok", short .. " is the guaranteed version") ~= nil
  )

  vim.api.nvim_set_option_value("runtimepath", saved_rtp, {})
  install(engine, OTHER)
  st = versions.status(engine)
  check(
    engine .. ": another commit is `other`",
    st.state == "other" and st.installed == OTHER,
    vim.inspect(st)
  )
  local lines = health_lines(want.name)
  local warning = line_with(lines, "warn", "is not guaranteed")
  check(
    engine .. ": checkhealth warns and names both versions",
    warning ~= nil
      and warning.msg:find(OTHER:sub(1, 8), 1, true) ~= nil
      and warning.msg:find(short, 1, true) ~= nil
  )
  check(
    engine .. ": the advice holds the commit to pin",
    warning ~= nil and vim.inspect(warning.advice):find(want.commit, 1, true) ~= nil
  )
  check(engine .. ": a deviation is no error", line_with(lines, "error", "") == nil)

  vim.api.nvim_set_option_value("runtimepath", saved_rtp, {})
  install(engine, nil)
  check(engine .. ": a copy without git is `unknown`", versions.status(engine).state == "unknown")
  check(
    engine .. ": checkhealth only informs then",
    line_with(health_lines(want.name), "info", "installed version unknown") ~= nil
  )

  package.loaded[REQUIRED[engine]] = nil
end

vim.api.nvim_set_option_value("runtimepath", saved_rtp, {})
vim.fn.delete(base, "rf")

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
