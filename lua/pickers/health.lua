---@module 'pickers.health'
---@brief :checkhealth pickers — verify engines, CLI tools, config, and collections.

local M = {}

--- `ℹ️ INFO` reads faster than a bare `info()` line in a status list (adapter,
--- backend, engine) where the column itself carries information; a plain
--- fact (version, path, count) stays a bare `vim.health.info()`. Paired with
--- `after/syntax/checkhealth.vim` in lib.nvim (a hard dependency here, so it
--- ships for every consumer, not just this repo's own config), which colors
--- the `INFO` keyword the same as the built-in `OK`/`WARNING`/`ERROR` ones.
---@param msg string
local function note(msg)
  vim.health.info("ℹ️ INFO " .. msg)
end

--- Optional sibling plugins (engines and images.nvim are reported above). Each
--- is a soft dependency: a feature quietly degrades without it, so a missing
--- one is info, never a warning.
---@return nil
local function check_soft_dependencies()
  local deps = {
    { "fileops.ops.file", "fileops.nvim", "explorer refresh after browse-picker file changes" },
    { "gopath.env_shorten", "gopath.nvim", "$VAR-shortened paths in inserted markdown links" },
    { "mdview", "mdview.nvim", '"Preview in mdview" in the right-click menu of a picker' },
    {
      "gitsuite.features.blame",
      "gitsuite.nvim",
      '"Blame this line (gitsuite)" in the right-click menu of a picker',
    },
    { "lazy.core.config", "lazy.nvim", "engine patches wait for the plugin load event" },
  }
  for _, dep in ipairs(deps) do
    if pcall(require, dep[1]) then
      vim.health.ok(("%s found: %s"):format(dep[2], dep[3]))
    else
      vim.health.info(("%s not installed: %s unavailable"):format(dep[2], dep[3]))
    end
  end
  -- Not a module to require: whichever tree signed in at lib.nvim.explorer.
  if require("pickers.entry_actions.tree_reveal").available() then
    vim.health.ok(
      "a file tree that can reveal a path is registered: reveal_in_tree shows entries in it"
    )
  else
    vim.health.info(
      "no file tree that can reveal a path is loaded (filetree.nvim): reveal_in_tree only says so"
    )
  end
end

---The installed version of an engine against the guaranteed one
---(`pickers.engines.versions`). Another version is a warning, never an error:
---it may well work, it is only not what the tests ran against.
---@param engine "telescope"|"fzf"|"snacks"
---@return nil
local function check_engine_version(engine)
  local versions = require("pickers.engines.versions")
  local want = versions.ENGINES[engine]
  local st = versions.status(engine)
  local guaranteed = want.commit:sub(1, 8)
  if st.state == "guaranteed" then
    vim.health.ok(("%s %s is the guaranteed version"):format(want.name, guaranteed))
  elseif st.state == "other" then
    vim.health.warn(
      ("%s %s is not guaranteed: pickers.nvim is tested with %s"):format(
        want.name,
        st.installed:sub(1, 8),
        guaranteed
      ),
      { ('pin it in your plugin manager: commit = "%s"'):format(want.commit) }
    )
  else
    vim.health.info(
      ("%s: installed version unknown (no commit to read), guaranteed is %s"):format(
        want.name,
        guaranteed
      )
    )
  end
end

---Run all `:checkhealth pickers` sections: dependencies, picker engines, CLI
---tools, configuration, and collections.
function M.check()
  -- ── Dependency: lib.nvim ─────────────────────────────────────────────────
  vim.health.start("pickers.nvim — dependencies")

  if pcall(require, "lib.nvim.notify") then
    vim.health.ok("lib.nvim available")
  else
    vim.health.error("lib.nvim not found", { "Add 'WKDSteve/lib.nvim' as a dependency" })
  end

  -- lib.nvim.bindings.usercmd.composer: required -- the :Pickers command layer
  -- is built directly on it, like every other lib.nvim binding pickers.nvim
  -- uses (bindings/util.lua, bindings/autocmds.lua, engines/when_loaded.lua):
  -- lib.nvim is a hard dependency (plugin/pickers.lua's own bare require
  -- already makes that true), so there is no standalone/degraded mode to
  -- preserve. The module reference is kept so the final checkhealth() call
  -- below can reuse it instead of requiring it a second time.
  local ok_composer, composer = pcall(require, "lib.nvim.bindings.usercmd.composer")
  if ok_composer then
    vim.health.ok("lib.nvim.bindings.usercmd.composer available (:Pickers command layer)")
  else
    vim.health.error(
      ":Pickers will fail to register — lib.nvim.bindings.usercmd.composer not found",
      { "Add 'WKDSteve/lib.nvim' as a dependency" }
    )
  end

  -- ── Picker engines ────────────────────────────────────────────────────────
  vim.health.start("pickers.nvim — picker engines")

  local has_telescope = pcall(require, "telescope.builtin")
  local has_fzf = pcall(require, "fzf-lua")
  local has_snacks = pcall(require, "snacks.picker")

  if has_telescope then
    vim.health.ok("telescope.nvim available")
    check_engine_version("telescope")
  else
    note("telescope.nvim not found")
  end

  if has_fzf then
    vim.health.ok("fzf-lua available")
    check_engine_version("fzf")
  else
    note("fzf-lua not found")
  end

  if has_snacks then
    vim.health.ok("snacks.nvim (picker) available")
    check_engine_version("snacks")
  else
    note("snacks.nvim (picker) not found")
  end

  if require("pickers.config").get().engine == "native" then
    local native = require("pickers.engines.native")
    if native.available() then
      local _, fallback = native.fallback()
      vim.health.ok(
        "engine = native: lists of items are this plugin's own; files, grep, smart, directories and the "
          .. "builtins are answered by "
          .. (fallback or "no engine (none is installed)")
      )
    else
      vim.health.warn(
        "engine = native, but lib.nvim has no lib.nvim.pick.core: the engine is skipped",
        { "Update lib.nvim" }
      )
    end
  end

  if not has_telescope and not has_fzf and not has_snacks then
    vim.health.error(
      "No picker engine found",
      { "Install one of: telescope.nvim, fzf-lua, snacks.nvim" }
    )
  end

  -- ── lib.nvim.pick ─────────────────────────────────────────────────────────
  vim.health.start("pickers.nvim — lib.nvim.pick provider")
  local ok_pick, pick = pcall(require, "lib.nvim.pick")
  if not ok_pick or type(pick.available) ~= "function" then
    vim.health.info("this lib.nvim has no lib.nvim.pick: its consumers use their own fallback")
  else
    local ok_name, name = pcall(pick.available)
    if ok_name and name == "pickers" then
      vim.health.ok("pickers.nvim is registered as the provider of lib.nvim.pick")
    else
      vim.health.warn(
        "pickers.nvim is not the provider of lib.nvim.pick (provider: "
          .. tostring(ok_name and name or "unknown")
          .. ")",
        { "call require('pickers').setup()" }
      )
    end
  end

  -- ── CLI tools ─────────────────────────────────────────────────────────────
  vim.health.start("pickers.nvim — CLI tools")

  local has_rg = require("pickers.installed")("rg")
  local has_fd = require("pickers.installed")("fd") or require("pickers.installed")("fdfind")

  if has_rg then
    vim.health.ok("ripgrep (rg) found")
  else
    vim.health.warn("ripgrep (rg) not found — live_grep will not work", { "install ripgrep" })
  end

  if require("pickers.installed")("fd") then
    vim.health.ok("fd found")
  elseif require("pickers.installed")("fdfind") then
    vim.health.ok("fdfind found")
  else
    vim.health.warn(
      "fd / fdfind not found — system source and dir-picker will not work",
      { "install fd (fd-find on some distros)" }
    )
  end

  -- The smart action (see :help pickers-smart) needs BOTH rg and fd.
  if has_rg and has_fd then
    vim.health.ok("smart action ready (rg + fd both present)")
  else
    vim.health.warn(
      "smart action degraded — it needs BOTH rg and fd; the missing half is skipped"
    )
  end

  -- ── Configuration ─────────────────────────────────────────────────────────
  vim.health.start("pickers.nvim — configuration")

  local ok, cfg_mod = pcall(require, "pickers.config")
  if not ok then
    vim.health.error("pickers.config failed to load")
    return
  end

  local cfg = cfg_mod.get()
  vim.health.info("default engine: " .. tostring(cfg.engine))

  if cfg.repos_dir then
    if vim.fn.isdirectory(cfg.repos_dir) == 1 then
      vim.health.ok("repos_dir exists: " .. cfg.repos_dir)
    else
      vim.health.warn(
        "repos_dir set but not found: " .. cfg.repos_dir,
        { "Check the repos_dir path in pickers.setup()" }
      )
    end
  else
    vim.health.info("repos_dir not set — repos source unavailable")
  end

  local alias_count = 0
  for _ in pairs(cfg.depth_aliases) do
    alias_count = alias_count + 1
  end
  vim.health.info("depth_aliases: " .. alias_count .. " registered")

  if cfg.history.enabled then
    if has_telescope or has_fzf then
      vim.health.ok("history enabled (applies to telescope/fzf-lua)")
    end
    if has_snacks then
      vim.health.info(
        "history.enabled has no effect on snacks.nvim — its picker history is "
          .. "built-in and always-on (per-source file under stdpath('data')/snacks/), "
          .. "not configurable via pickers.nvim. See docs/configuration.md."
      )
    end
    if not has_telescope and not has_fzf and not has_snacks then
      vim.health.warn("history enabled but no engine found to apply it to")
    end
  end

  if has_fzf and cfg.keys and cfg.keys.enable ~= false then
    local ok_keys, keys_mod = pcall(require, "pickers.keys")
    if ok_keys then
      local skipped = keys_mod.fzf_skipped(cfg)
      if #skipped > 0 then
        vim.health.info(
          "fzf-lua cannot remap: "
            .. table.concat(skipped, ", ")
            .. " (horizontal preview scroll / history are fzf-native, fixed). "
            .. "See docs/keymaps.md."
        )
      end
    end
  end

  -- ── Image previews (images.nvim) ─────────────────────────────────────────
  -- Three separate answers, because the three causes need three different
  -- fixes: a switched-off integration, a missing plugin, and a terminal that
  -- cannot draw are not the same problem. See pickers.integrations.images.
  --
  -- The PDF half is reported as a fourth line under an active integration
  -- rather than as a state of its own: it needs everything above it PLUS a
  -- rasterizer, so it can only ever narrow the answer already given, and
  -- ":checkhealth images" is where the reason for a missing one lives.
  vim.health.start("pickers.nvim — image previews (images.nvim)")

  local ok_images, images = pcall(require, "pickers.integrations.images")
  if not ok_images then
    vim.health.error("pickers.integrations.images failed to load")
  elseif not images.enabled() then
    vim.health.info("switched off in setup(): images = { enabled = false }")
  elseif not pcall(require, "images.integrations.picker") then
    vim.health.info(
      "images.nvim not installed — image entries preview as text, as before. "
        .. "https://github.com/WKDSteve/images.nvim previews them as pictures."
    )
  elseif images.available() then
    vim.health.ok(
      "active on snacks and telescope (fzf-lua previews images through its own "
        .. "previewers.builtin.extensions — chafa/viu/ueberzug)"
    )
    -- A name, not a file: `is_pdf` judges the extension and asks images.nvim
    -- whether it has a rasterizer, and never touches the disk -- which makes
    -- it the capability probe as well as the per-entry question.
    if images.is_pdf("health.pdf") then
      vim.health.ok("PDF entries preview as their first page (images.nvim + pdfport.nvim)")
    else
      vim.health.info(
        "PDF entries still preview as text — a page needs pdfport.nvim and poppler's "
          .. "`pdftoppm`; run :checkhealth images for which of the two is missing"
      )
    end
  else
    vim.health.warn(
      "images.nvim is installed but reports that this terminal cannot draw — "
        .. "run :checkhealth images; images.nvim's `display.assume_supported = true` "
        .. "overrides the detection when it is wrong"
    )
  end

  -- ── Collections ───────────────────────────────────────────────────────────
  vim.health.start("pickers.nvim — collections")

  local collections = cfg.collections or {}
  if #collections == 0 then
    vim.health.info("No collections configured (optional — add them in setup())")
  else
    vim.health.info(#collections .. " collection(s) configured")
    for _, coll in ipairs(collections) do
      local label = coll.name .. " → " .. (coll.dir or "?")
      if vim.fn.isdirectory(coll.dir or "") == 1 then
        local detail = ""
        if coll.prefix ~= nil then
          detail = "  prefix=" .. (coll.prefix == "" and '""' or coll.prefix)
        end
        if coll.only_git then detail = detail .. "  only_git=true" end
        vim.health.ok(label .. detail)
      else
        vim.health.warn(
          label .. "  [directory not found]",
          { "Check this collection's dir in pickers.setup()" }
        )
      end
    end
  end

  vim.health.start("pickers.nvim — soft dependencies (all optional)")
  check_soft_dependencies()

  -- ── Declared tools (lib.nvim.deps) ──────────────────────────────────────
  -- pickers.nvim's own docs/install.json — the same rg/fd checks above, but
  -- with their declared `why` and a pointer to `:Lib deps show`. Does
  -- nothing if lib.nvim.deps is unavailable (older lib.nvim).
  local ok_deps, deps_health = pcall(require, "lib.nvim.deps.health")
  if ok_deps then
    vim.health.start("pickers.nvim — declared tools (lib.nvim.deps)")
    deps_health.report_for("pickers.nvim")
  end

  -- Already reported as missing above when absent -- skip rather than
  -- require() it again and crash the whole report a second time over the
  -- same cause.
  if ok_composer then composer.checkhealth("Pickers") end
end

return M
