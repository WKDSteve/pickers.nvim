-- TESTS/literal_names_spec.lua -- a folder that is really called `$NAME`, while a variable of that name is set: a
-- picker searches that folder and the history stays in its own, not in the one the value names. What the user types
-- or configures (`~`, `$VAR`) is resolved, exactly once. Engines and tools are stand-ins, no process is started.
---@diagnostic disable: need-check-nil, undefined-field, duplicate-set-field
-- luacheck: std +busted

local VAR = "PICKERS_LITERAL_NAME"

describe("a folder called $NAME", function()
  local config = require("pickers.config")
  local tmp, literal, other, cwd

  before_each(function()
    tmp = vim.fs.normalize(vim.uv.fs_realpath(vim.fn.fnamemodify(vim.fn.tempname(), ":h")))
      .. "/pickers-literal-"
      .. vim.uv.hrtime()
    literal, other = tmp .. "/$" .. VAR, tmp .. "/val"
    vim.fn.mkdir(literal, "p")
    vim.fn.mkdir(other, "p")
    vim.fn.setenv(VAR, "val")
    vim.fn.setenv(VAR .. "_BASE", literal)
    cwd = vim.uv.cwd()
    config.reset()
  end)

  after_each(function()
    vim.fn.setenv(VAR, vim.NIL)
    vim.fn.setenv(VAR .. "_BASE", vim.NIL)
    vim.uv.chdir(cwd)
    config.reset()
    vim.fn.delete(tmp, "rf")
  end)

  describe("as history.dir", function()
    ---@param dir string
    ---@return string
    local function history_dir(dir)
      config.apply({ history = { enabled = true, dir = dir } })
      return require("pickers.history").dir(config.get())
    end

    it("is reached through a variable, which is resolved once", function()
      assert.equals(literal .. "/history", history_dir("$" .. VAR .. "_BASE/history"))
      assert.equals(1, vim.fn.isdirectory(literal .. "/history"))
      assert.same({}, vim.fn.readdir(other))
    end)

    it("is not meant by a typed $VAR", function()
      assert.equals(other .. "/history", history_dir(literal .. "/history"))
      assert.same({}, vim.fn.readdir(literal))
    end)
  end)

  describe("as the folder to search", function()
    ---@param name string
    ---@param ... any arguments of the source before the callback
    ---@return string root
    local function root_of(name, ...)
      local args, got = { ... }, nil
      args[#args + 1] = function(source)
        got = source
      end
      -- the engine: takes the first folder it offers
      args[#args + 1] = {
        pick_dir = function(opts)
          opts.on_select(literal)
        end,
        pick_item = function(opts)
          opts.on_select(opts.items[1])
        end,
      }
      require("pickers.sources." .. name).get(unpack(args))
      return got.roots[1]
    end

    it("is the working directory", function()
      -- not nvim_set_current_dir: that puts the variable in itself
      vim.uv.chdir(literal)
      assert.equals(literal, root_of("cwd", config.get()))
    end)

    it("is the configuration folder", function()
      local stdpath = vim.fn.stdpath
      vim.fn.stdpath = function()
        return literal
      end
      local ok, root = pcall(root_of, "config", config.get())
      vim.fn.stdpath = stdpath
      assert.is_true(ok, root)
      assert.equals(literal, root)
    end)

    it("is a picked folder", function()
      assert.equals(literal, root_of("folder", config.get()))
    end)

    it("is a collection, or a folder in one", function()
      config.apply({ collections = { { name = "lit", dir = "$" .. VAR .. "_BASE" } } })
      assert.equals(literal, root_of("collection", config.get().collections[1], config.get()))
      vim.fn.delete(other, "rf")
      local coll = { name = "all", dir = tmp, prefix = "" }
      assert.equals(literal, root_of("collection", coll, config.get()))
    end)

    it("is a repository", function()
      vim.fn.mkdir(literal .. "/.git")
      local repos = require("pickers.sources.repos")
      assert.equals(literal, repos.resolve({ repos_dir = tmp }, "$" .. VAR))
    end)

    it("is what another plugin asks the provider for", function()
      local engines = require("pickers.engines")
      local mouse, probe = engines.ensure_mouse, engines.probe
      local seen = {}
      local engine = {
        pick_files = function(opts)
          seen[#seen + 1] = opts.roots[1]
        end,
      }
      engines.ensure_mouse = function() end
      engines.probe = function()
        return engine, "telescope"
      end
      local ok, err = pcall(function()
        local provider = require("pickers.pick_provider").provider
        provider.files({ roots = { literal }, on_select = function() end })
        vim.uv.chdir(literal)
        provider.files({ on_select = function() end })
      end)
      engines.ensure_mouse, engines.probe = mouse, probe
      assert.is_true(ok, err)
      assert.same({ literal, literal }, seen)
    end)

    it("is the one smart and filegrep list", function()
      local search = require("pickers.smart.search")
      local job = require("pickers.smart.job")
      local listing, system, seen = search.listing, job.system, {}
      search.listing = function(root)
        seen[#seen + 1] = root
        return { root = root, rels = {}, names = {}, lower = {}, done = true, ok = true }
      end
      job.system = function(_, opts)
        seen[#seen + 1] = opts.cwd
        return true, { code = 1, signal = 0, stdout = "", stderr = "" }
      end
      local ok, err = pcall(function()
        search.prefetch({ literal }, {})
        assert.same({ literal }, seen)
        seen = {}
        search.collect({ roots = { literal }, query = "abc", find = {} })
        assert.is_true(#seen > 0)
        for _, root in ipairs(seen) do
          assert.equals(literal, root)
        end
        seen = {}
        require("pickers.filegrep").query("abc", { roots = { literal }, find = {} })
        assert.same({ literal }, seen)
      end)
      search.listing, job.system = listing, system
      assert.is_true(ok, err)
    end)
  end)

  describe("as the target of :Pickers dir", function()
    ---@param arg string
    ---@return string|nil root
    local function target(arg)
      local command = require("pickers.command")
      local dispatch, got = command.dispatch, nil
      command.dispatch = function(_, source)
        got = source.roots[1]
      end
      local ok, err = pcall(require("pickers.actions.dir").run, arg, "files", {})
      command.dispatch = dispatch
      assert.is_true(ok, err)
      return got
    end

    it("is the working directory, the folder above or the repository", function()
      vim.fn.mkdir(literal .. "/.git", "p")
      vim.fn.mkdir(literal .. "/sub", "p")
      vim.fn.mkdir(other .. "/sub", "p")
      vim.uv.chdir(literal .. "/sub")
      assert.equals(literal .. "/sub", target("0"))
      assert.equals(literal .. "/sub", target(" "))
      assert.equals(literal .. "/sub", target("cwd"))
      assert.equals(literal, target("1"))
      assert.equals(literal, target("git"))
    end)

    it("typed as a path, or by an alias, resolves $VAR once", function()
      config.apply({
        depth_aliases = {
          work = function()
            return "$" .. VAR .. "_BASE"
          end,
        },
      })
      assert.equals(literal, target("path=$" .. VAR .. "_BASE"))
      assert.equals(other, target("path=" .. literal))
      assert.equals(literal, target("work"))
      assert.equals(vim.fs.normalize("~"), target("path=~"))
    end)
  end)

  describe("in the hands of an engine", function()
    local literal_mod = require("pickers.engines.literal")
    local names = { "$" .. VAR, "a$" .. VAR, "a`b`", "[ab]", "{a,b}", "a b", "ä~1", "a%b", "#a" }
    if vim.fn.has("win32") == 0 then vim.list_extend(names, { "a*b", "a?b", 'a"b', "a\nb" }) end

    it("is not expanded where it is on disk", function()
      local wrapped = literal_mod.wrap(vim.fs.normalize)
      for _, name in ipairs(names) do
        local path = tmp .. "/" .. name .. "/file"
        vim.fn.mkdir(vim.fs.dirname(path), "p")
        -- a file that is still to be created
        assert.equals(path, vim.fs.normalize(wrapped(path), { expand_env = false }))
        vim.fn.writefile({ name }, path)
        assert.equals(path, vim.fs.normalize(wrapped(path), { expand_env = false }))
      end
      -- once is enough
      assert.equals(wrapped, literal_mod.wrap(wrapped))
    end)

    it("is not expanded by fzf-lua, with either separator", function()
      local mods, saved = { "fzf-lua.libuv", "fzf-lua.utils" }, {}
      for _, mod in ipairs(mods) do
        saved[mod] = package.loaded[mod]
      end
      -- what the two functions of fzf-lua do
      local libuv, utils = { expand = vim.fn.expand }, {}
      utils.pcall_expand = function(path)
        return vim.fn.expand((path:gsub("%-", "\\-")))
      end
      package.loaded["fzf-lua.libuv"], package.loaded["fzf-lua.utils"] = libuv, utils
      literal_mod.install("fzf-lua")
      for _, mod in ipairs(mods) do
        package.loaded[mod] = saved[mod]
      end
      local seps = vim.fn.has("win32") == 1 and { "/", "\\" } or { "/" }
      for _, name in ipairs({ "$" .. VAR, "a-b$" .. VAR, "[id]-x", "[a-b]", "{a,b}", "a`b`" }) do
        local path = tmp .. "/" .. name .. "/c-d.txt"
        vim.fn.mkdir(vim.fs.dirname(path), "p")
        vim.fn.writefile({ name }, path)
        for _, sep in ipairs(seps) do
          for _, expand in ipairs({ libuv.expand, utils.pcall_expand }) do
            local got = expand((path:gsub("/", sep)))
            assert.equals(path, vim.fs.normalize(got, { expand_env = false }))
          end
        end
      end
    end)

    it("is expanded where a variable or `~` is meant", function()
      local wrapped = literal_mod.wrap(vim.fs.normalize)
      assert.equals(literal .. "/x", wrapped("$" .. VAR .. "_BASE/x"))
      assert.equals(vim.fs.normalize("~/x"), wrapped("~/x"))
      vim.fn.delete(literal, "rf")
      assert.equals(other .. "/x", wrapped(literal .. "/x"))
    end)

    it("is the one pickers.nvim opens itself", function()
      for _, name in ipairs(names) do
        local path = tmp .. "/" .. name .. ".txt"
        vim.fn.writefile({ "text" }, path)
        for _, cmd in ipairs({ "edit", "vsplit" }) do
          literal_mod.edit(path, cmd)
          local shown = vim.api.nvim_buf_get_name(0)
          assert.equals(path, vim.fs.normalize(shown, { expand_env = false }))
          vim.cmd("silent! only | bwipeout!")
        end
      end
    end)

    it("is opened by telescope through its buffer", function()
      local mods, saved = { "telescope.actions.set", "telescope.actions.state" }, {}
      for _, mod in ipairs(mods) do
        saved[mod] = package.loaded[mod]
      end
      local pre
      local entry = { path = literal .. "/file" }
      package.loaded["telescope.actions.set"] = {
        edit = {
          enhance = function(_, opts)
            pre = opts.pre
          end,
        },
      }
      package.loaded["telescope.actions.state"] = {
        get_selected_entry = function()
          return entry
        end,
      }
      vim.fn.writefile({ "text" }, entry.path)
      local ok, err = pcall(function()
        assert.is_true(literal_mod.telescope_mappings(nil)(1, function() end))
        pre()
        local shown = vim.api.nvim_buf_get_name(entry.bufnr)
        assert.equals(entry.path, vim.fs.normalize(shown, { expand_env = false }))
        -- an ordinary name stays telescope's business
        entry = { path = tmp .. "/plain name.txt" }
        pre()
        assert.is_nil(entry.bufnr)
      end)
      for _, mod in ipairs(mods) do
        package.loaded[mod] = saved[mod]
      end
      assert.is_true(ok, err)
    end)

    it("is opened by telescope through its buffer where Windows misses the name", function()
      local platform = "lib.nvim.cross.platform.is_windows"
      local mods, saved = { "telescope.actions.set", "telescope.actions.state", platform }, {}
      for _, mod in ipairs(mods) do
        saved[mod] = package.loaded[mod]
      end
      local pre, entry, windows
      package.loaded["telescope.actions.set"] = {
        edit = {
          enhance = function(_, opts)
            pre = opts.pre
          end,
        },
      }
      package.loaded["telescope.actions.state"] = {
        get_selected_entry = function()
          return entry
        end,
      }
      package.loaded[platform] = function()
        return windows
      end
      local function opened(path, on_windows)
        windows, entry = on_windows, { path = path }
        pre()
        return entry.bufnr
      end
      local ok, err = pcall(function()
        literal_mod.telescope_mappings(nil)(1, function() end)
        for i, c in ipairs({ "&", "(", ")", ";", "^", "`" }) do
          local folder = tmp .. "/" .. c .. "dir" .. i
          vim.fn.mkdir(folder .. "/sub", "p")
          -- the name itself, and a folder in the middle of the path
          for _, path in ipairs({ tmp .. "/" .. c .. "file" .. i, folder .. "/sub/file.txt" }) do
            vim.fn.writefile({ "text" }, path)
            local buf = opened(path, true)
            assert.is_not_nil(buf, path)
            local shown = vim.api.nvim_buf_get_name(buf)
            assert.equals(path, vim.fs.normalize(shown, { expand_env = false }))
            vim.cmd("bwipeout! " .. buf)
            -- elsewhere telescope opens it itself; a backtick is taken literally everywhere
            if c ~= "`" then assert.is_nil(opened(path, false), path) end
          end
        end
        -- in the middle of a name such a character is read, and a file that is not there stays telescope's business
        local within = tmp .. "/a(b)&c;d^e.txt"
        vim.fn.writefile({ "text" }, within)
        assert.is_nil(opened(within, true))
        assert.is_nil(opened(tmp .. "/(missing)/file.txt", true))
      end)
      for _, mod in ipairs(mods) do
        package.loaded[mod] = saved[mod]
      end
      assert.is_true(ok, err)
    end)
  end)
end)
