---@module 'pickers.config.DEFAULTS'
---@brief Default configuration values.
---@see pickers.types

---@type Pickers.Config
local M = {
  engine = "auto",
  -- engine = "native": this plugin's own list (a prompt and the matching rows, drawn here; matching by
  -- lib.nvim.pick.core with fzf's syntax). It answers lists of items; files, grep, smart, directories and the
  -- builtins go to `fallback` until they are its own. See pickers.engines.native.
  native = {
    width = 0.8, -- share of the editor (0..1), or columns
    height = 0.6, -- share of the editor (0..1), or lines
    prompt = "top", -- "top": the best row is right below the prompt; "bottom"
    limit = 300, -- rows kept in order; further down the list is ordered as it is scrolled to
    budget_ms = 6, -- a slice of filtering may take this long before keys get their turn
    sync_ms = 300, -- <CR> waits this long for a list that is still being filtered
    scheme = "default", -- scoring, as fzf's --scheme: "default" or "path"
    fallback = "auto", -- the engine for what the native one does not have: "auto"|"telescope"|"fzf"|"snacks"
    keys = {
      down = { "<C-n>", "<Down>" },
      up = { "<C-p>", "<Up>" },
      page_down = { "<C-f>" },
      page_up = { "<C-b>" },
      mark = { "<Tab>" },
      mark_up = { "<S-Tab>" },
      confirm = { "<CR>" },
      close = { "<Esc>" },
      -- what was typed into this list before (only with history.enabled); <C-p>/<C-n> are up and down here
      history_back = { "<C-Up>" },
      history_forward = { "<C-Down>" },
      layout = { "<M-p>" }, -- the next of `layouts`
      menu = {}, -- the menu of the row, as a right click on it opens; no key by default
    },
    counter = true, -- "12/340" in the frame of the prompt: matching rows of all rows
    -- How a list is arranged: "default" (the preview beside the rows), "vertical" (the preview above them),
    -- "select" (no preview, the smaller window of `select`). The `layout` key steps through `layouts`.
    layout = "default",
    layouts = { "default", "vertical", "select" },
    select = { width = 0.5, height = 0.4 },
    -- The preview of a list whose rows have one. It scrolls with keys.preview_scroll_down / _up (which page
    -- the list when it has no preview) and switches its mode with <M-c>, as on every engine.
    preview = {
      width = 0.5, -- share of the list's width
      height = 0.5, -- share of the list's height, in the "vertical" layout
      max_bytes = 1048576, -- of a file, the first megabyte is read
      max_line_len = 2000, -- of a line, this many bytes are shown
      debounce_ms = 40, -- the first preview at once, a following one after this long without a new row
    },
  },
  -- One-time "which CLI tools does this plugin want, and why" popup on
  -- first setup() after install (via lib.nvim.deps). false disables it for
  -- this plugin specifically, right here in the spec passed to setup() —
  -- no vim.g needed. See README.
  deps_popup = true,
  -- all three engines (snacks, telescope, fzf-lua): double click in the preview
  -- jumps to the line (after a confirmation), right click in the preview or the list opens a context menu
  -- (open in split/tab, copy, gopath, copy/export the list). See
  -- pickers.preview_mouse. false disables both.
  preview_mouse = true,
  -- The "insert Markdown link(s)" entry action (keys.markdown_link_insert,
  -- pickers.entry_actions.link_insert): writes the selected entries as
  -- `[name](path)` into the window behind the picker and puts the cursor into
  -- the first link.
  link_insert = {
    -- How the link path is spelled: "buffer" (relative to the target buffer's
    -- directory, `./x`/`../x`), "cwd", "absolute", or "env" (`$REPOS_DIR/…`,
    -- `$NVIM_CONFIG_DIR/…` or any root of lib.nvim's `fs.roots` registry, via
    -- gopath.nvim's shorten_path when installed; "buffer" for a file under no
    -- known root).
    path = "buffer",
    -- lib.nvim.markdown.link_cursor: the cursor goes where the link still needs
    -- typing (empty title, else the path) and into insert mode.
    cursor = {
      enable = true, -- false: cursor behind the inserted text
      startinsert = true, -- enter insert mode afterwards
      path_cursor = "end", -- in a filled path: "end" or "start"
    },
  },
  -- Placeholder; the real value (via lib.nvim's env snapshot, `repo_base` is
  -- `nil` when unset) is resolved once in config/init.lua's M.get(), right
  -- after this table is deep-copied — keeps requiring DEFAULTS.lua alone free
  -- of that read, so this module stays pure data (LUA-06).
  repos_dir = nil,
  collections = {},

  depth_aliases = {
    cwd = function()
      return vim.uv.cwd() or vim.fn.getcwd()
    end,
    home = function()
      return vim.uv.os_homedir() or vim.fn.expand("~")
    end,
    root = function()
      local path = vim.uv.cwd() or vim.fn.getcwd()
      while true do
        local parent = vim.fs.dirname(path)
        if parent == path then return path end
        path = parent
      end
    end,
    git = function()
      -- not `vim.fs.find`: it reads a folder called `$NAME` as a variable
      local cwd = vim.uv.cwd() or vim.fn.getcwd()
      local path = cwd:gsub("\\", "/")
      while true do
        local stat = vim.uv.fs_stat((path:gsub("/$", "")) .. "/.git")
        if stat and stat.type == "directory" then return path end
        local parent = vim.fs.dirname(path)
        if parent == path then return cwd end
        path = parent
      end
    end,
  },

  keymaps = {
    enable = true,
    cwd_files = nil,
    cwd_grep = "<leader>li",
    config_files = "<leader>fc",
    config_grep = "<leader>gc",
    folder_files = "<leader>fb",
    dir_pick = "<leader>dp",
    -- File explorer / browser on the active engine (snacks' tree explorer,
    -- telescope-file-browser, ...). See pickers.builtins "explorer".
    explorer = "<leader>.",
    -- Opt-in, nil (disabled) by default -- same as cwd_files.
    repos_files = nil,
    repos_grep = nil,
    system_files = nil,
    -- Smart action (combined grep + find files). Opt-in, nil by default -- the
    -- key is unopinionated like cwd_files; pick one in your own setup().
    cwd_smart = nil,
    config_smart = nil,
    folder_smart = nil,
    -- Files picker whose prompt also accepts `grep=<pattern>` ("akronyms
    -- grep=NWBC": path contains akronyms AND content matches NWBC). Without a
    -- `grep=` it behaves like cwd_files, so it can be the everyday picker.
    -- Opt-in, nil by default. See pickers.filegrep.
    cwd_filegrep = nil,
    -- "Find all" escape hatch: forces hidden+no_ignore+follow for this one
    -- search only, regardless of configured find.* defaults. Opt-in, nil by
    -- default -- same as cwd_files. Equivalent to `:Pickers cwd files all`.
    cwd_find_all = nil,
    -- Back into the prompt of a list of the native engine that lost the focus (a click outside, <C-w>w).
    -- Opt-in, nil by default; the same as require("pickers").focus().
    focus_list = nil,
  },

  -- Declarative mappings: one flat surface listing every picker action by
  -- name (<scope>_<files|grep|smart|find_all>, or any pickers.builtins
  -- name), each with an lhs and an optional per-entry engine override.
  -- Empty by default -- a second, more flexible surface alongside the fixed
  -- `keymaps` fields above, not a replacement for them. See pickers.mappings.
  mappings = {},

  -- File-listing behaviour for the built-in file pickers (config/cwd/folder/
  -- repos/collections). Ignored for the `system` scope, which builds its own fd
  -- command. no_ignore stays false so per-repo .gitignore rules keep working
  -- (e.g. generated data dirs); flip it to true to also list ignored files.
  find = {
    hidden = true,
    no_ignore = false,
    follow = true,
    exclude = nil,
    -- Opt-in: also exclude lib.nvim's shared ignore list (lib.nvim.fs.ignore.
    -- list: .git, node_modules, build, dist, *.log, ...) -- one list for every
    -- engine instead of one hand-kept copy per engine config.
    ignore_list = false,
    -- Apply `exclude` to the engines' NATIVE pickers too (:FzfLua files/grep,
    -- :Telescope find_files/live_grep, Snacks.picker files/grep), not only to
    -- the calls pickers.nvim makes itself. A no-op while `exclude` is empty;
    -- false keeps the engines' own config untouched. See pickers.find_native.
    native = true,
  },

  usercmds = {
    enable = true,
  },

  -- Unified in-picker keys namespace: preview scroll + native history
  -- navigation (patched globally into telescope/fzf-lua/snacks) plus the
  -- create_file/open_background/cheatsheet entry actions (patched in too, your
  -- own bindings winning -- see pickers.entry_actions.patch). See pickers.keys.
  --   Each action takes a single lhs, a list of lhs, or `false` to unbind it.
  --   fzf-lua only binds the vertical preview scroll and the fixed ctrl-a/
  --   ctrl-o entry actions (horizontal scroll, history, and
  --   remapping the entry-action keys are all fzf-native/fixed) — a
  --   documented capability gap.
  keys = {
    enable = true,
    preview_scroll_down = "<PageDown>",
    preview_scroll_up = "<PageUp>",
    preview_scroll_left = "<C-Left>",
    preview_scroll_right = "<C-Right>",
    history_back = "<C-p>",
    history_forward = "<C-n>",
    create_file = "<C-a>",
    open_background = { "<S-CR>", "<C-o>" },
    -- Opt-in, false by default: open_background only preloads the buffer
    -- (bufadd+bufload, matching the old per-engine behaviour exactly). Flip
    -- to true to also display -- not focus -- the selected entry in the
    -- window behind the picker, so it's already showing there once you
    -- close or switch away from the picker. Focus always stays in the
    -- picker; see pickers.entry_actions.open_background.
    open_background_show = false,
    -- Opt-in, false (unbound) by default -- fzf-lua ships this natively on
    -- <F4>, snacks on <A-p>; only telescope has no default key for its
    -- existing toggle_preview action.
    preview_toggle = false,
    -- Open the selected entry in a split/vsplit/new tab. All three engines
    -- already ship the primitive natively; unified here for a consistent
    -- lhs across engines (fzf-lua's ctrl-s/ctrl-v/ctrl-t are fixed/native
    -- and not remapped, same class as its history keys).
    split = "<C-s>",
    vsplit = "<C-v>",
    tab = "<C-t>",
    -- Double-click a result to open it, same as <CR>. snacks already binds
    -- this natively; telescope has no default mouse mapping at all, so this
    -- is the actual gap it closes. fzf-lua's own fzf binary handles mouse
    -- clicks itself, outside keymap.builtin -- same capability-gap class as
    -- its history keys (see pickers.keys.adapters.fzf).
    mouse_confirm = "<2-LeftMouse>",
    -- Read-only panel listing every bound key in this table (pickers.cheatsheet).
    -- "<C-/>", not "<C-?>": every picker prompt starts in insert mode, where a
    -- raw "?" just searches for a literal question mark, and Neovim resolves
    -- "<C-?>" to the same byte (0x7F/DEL) that Backspace sends in many
    -- terminals -- that would fire the cheatsheet on every backspace instead.
    -- "<M-?>" (Alt-Shift-/) has no such problem. fzf-lua's binding is fixed
    -- (f1) regardless of this value, same class as its ctrl-a/ctrl-o
    -- entry actions above.
    cheatsheet = { "<C-/>", "<M-?>" },
    -- Curated subset of filetree.nvim's path-copy family, applied to the
    -- selected picker entries (the multi-selection when there is one, else the
    -- current entry) -- see pickers.entry_actions.path_copy. Every action has
    -- a direct Ctrl/Alt key (works in the prompt, which is always in insert
    -- mode) plus filetree.nvim's own chords, which bind in normal mode only
    -- (see pickers.keys.modes_for). Fixed on fzf-lua (ctrl-y/alt-y/alt-v/
    -- alt-t/alt-e/alt-j/alt-l; fzf's bind syntax has no chords, see
    -- pickers.entry_actions.adapters.fzf).
    copy_absolute = { "<C-y>", "[a", "[f" }, -- absolute path(s); "[f" = the file list
    copy_dirname = { "<M-y>", "]a" }, -- absolute parent directory
    copy_env_rooted = { "<M-v>", "[e" }, -- $REPOS_DIR/... form
    copy_project_root = { "<M-t>", "[R" }, -- absolute project root (.git)
    copy_project_relative = { "<M-e>", "]R" }, -- relative to the project root
    copy_buffer_relative = { "<M-j>", "]b" }, -- relative to the open buffer
    markdown_link = { "<M-l>", "ML", "MM" }, -- [name](path); "MM" = the marked ones
    -- Same links, but INSERTED into the window behind the picker (closes the
    -- picker, cursor lands in the first link, insert mode) -- see `link_insert`.
    markdown_link_insert = { "<M-n>", "MI" },
    -- Hand the current entry to the OS (pickers.entry_actions.system): open
    -- with the default application / reveal in the file manager.
    open_system = { "<M-o>", "<leader>sm" },
    reveal_in_manager = { "<M-x>", "<leader>fm" },
    -- Show the current entry in the file tree (pickers.entry_actions.tree_reveal):
    -- closes the picker, the tree opens with its cursor on the entry. Does
    -- something only when a tree that can reveal a path is loaded
    -- (filetree.nvim, through lib.nvim.explorer).
    reveal_in_tree = { "<M-s>", "<leader>ft" },
    -- Read the text of an image entry (pickers.entry_actions.ocr_image): images.nvim's OCR (tesseract), the
    -- text in a scratch split; closes the picker. Does something only for an image, with images.nvim and
    -- tesseract there.
    ocr_image = { "<M-u>", "<leader>io" },
    -- Opt-in, false (unbound) by default: cycle the targets of a tab group (pickers.tabs) from inside a picker,
    -- next / previous. Bind one or both to a key to use them.
    tab_next = false,
    tab_prev = false,
  },

  -- Native picker-history file(s) under stdpath("data")/pickers.nvim/history.
  -- Disabled by default. See pickers.history.
  --   fzf_scope only affects fzf-lua (telescope's history is a process-wide
  --   singleton with no per-call scoping — see pickers.history for details):
  --     "plugin" - per-provider files (files/grep/item), pickers.nvim's own
  --                calls only, no external setup() call.
  --     "global" - pickers.nvim exports history.fzf_opts()/telescope_opts()
  --                for you to merge into your own setup() calls yourself.
  --     "patch"  - pickers.nvim calls fzf-lua's/telescope's setup() itself so
  --                your own (and any other) fzf-lua/telescope usage inherits it.
  history = {
    enabled = false,
    fzf_scope = "plugin",
    dir = nil,
    limit = 200,
  },

  -- Live result count shown in the prompt title (e.g. "Find Files (128)").
  -- Telescope-only, disabled by default -- fzf-lua and snacks.nvim both
  -- already show a position/total counter natively. See pickers.result_count.
  result_count = {
    enabled = false,
    -- How often the count is re-read, in ms. A poll rather than an event:
    -- telescope has no hook that fires when the match count changes. Only
    -- runs while a picker is open, and only when `enabled`.
    interval_ms = 150,
  },

  -- Smart action: runs rg (content) and fd (filenames) for the same live query
  -- and merges both into ONE list ranked by a shared scorer, so hits interleave
  -- by relevance regardless of source. See pickers.smart.
  --   weights.filename - multiplier for the filename-match component
  --   weights.content  - multiplier for the grep content-match component
  --   weights.both     - flat bonus for a file that ALSO has grep hits
  --   limit            - max merged results kept after ranking
  --   timeout          - per-command (rg/fd) time limit in ms (the editor does
  --                      not wait for it: the search runs beside it)
  --   debounce         - ms after the last keystroke before a search starts;
  --                      a newer keystroke cancels the running search
  --   frecency         - opt-in recency/frequency ranking boost, off by default
  --   dedup_grep_rows  - collapse multiple grep hits per file to the best
  --                      line, off by default
  smart = {
    weights = {
      filename = 1.0,
      content = 1.0,
      both = 25,
    },
    limit = 2000,
    timeout = 3000,
    debounce = 30,
    frecency = {
      enabled = false,
      weight = 1.0,
      dir = nil, -- default: stdpath("data") .. "/pickers.nvim"
    },
    dedup_grep_rows = false,
  },

  -- Long-path display shortening. Cosmetic only, off by default -- pure
  -- pass-through to each engine's own native mechanism (telescope
  -- path_display={"shorten"}, fzf-lua path_shorten=true). snacks already
  -- truncates to fit the available column width by default, no toggle needed.
  display = {
    path_shorten = false,
    -- Opt-in switches, nil = the engine keeps its own default. Patched onto
    -- every engine's global config, so native pickers follow too. See
    -- pickers.display_native for the per-engine mapping.
    path_adaptive = nil,
    cycle = nil,
    prompt_top = nil,
    preview_wrap = nil,
  },

  -- Image previews in the preview window, via images.nvim (a soft dependency:
  -- nothing here needs it, and nothing here fails without it). On by default,
  -- but only ever ACTIVE when images.nvim is installed and the terminal can
  -- actually draw -- otherwise every engine keeps its own previewer, exactly
  -- as before. enabled = false keeps the text preview even then.
  --   A .pdf entry previews as its first page on this same switch, whenever
  --   images.nvim can rasterize one (pdfport.nvim + poppler's pdftoppm, both
  --   reached by images.nvim and never by this plugin). WHICH page and at what
  --   resolution is images.nvim's own `pdf = { … }`; this only turns the whole
  --   integration off.
  --   snacks/telescope: wired. fzf-lua: not -- its builtin previewer has no
  --   per-call Lua hook and ships image support of its own
  --   (previewers.builtin.extensions = chafa/viu/ueberzug).
  -- See pickers.integrations.images.
  images = {
    enabled = true,
    -- Telescope, pdfport.nvim installed: a PDF that cannot be drawn as an
    -- image previews as extracted text instead of binary noise (lazy, first
    -- PDF preview). See pickers.integrations.pdf_text.
    pdf_text = true,
  },

  -- filetree.nvim's `f` / `gr` (find files / grep in a tree node's directory)
  -- run through this plugin when it is installed: filetree hands the directory
  -- over instead of driving a picker of its own. On by default (opt-OUT); off
  -- here means filetree falls back to its own backends. filetree.nvim has the
  -- matching switch on its side (`integrations.pickers`).
  -- See pickers.integrations.filetree.
  filetree = {
    enabled = true,
  },

  -- Tab groups (pickers.tabs): named lists of `:Pickers` argument strings
  -- cycled from inside a picker with the opt-in `keys.tab_next`/`tab_prev`,
  -- the typed query carried along. `:Pickers tabs <group>` opens one.
  tabs = {
    groups = {
      default = { "cwd files", "cwd grep", "builtin buffers" },
      git = { "builtin git_branches", "builtin git_log", "builtin git_stash" },
    },
  },

  -- The quickfix/location window, upgraded in place: a preview float that
  -- follows the cursor and the pickers.refine filter stack over the list
  -- (`zf` refine, `zF` restore, `p` preview on/off). Buffer-local, from a
  -- `FileType qf` autocmd; no engine involved. See pickers.quickfix.
  quickfix = {
    enabled = true,
    preview = {
      enabled = true,
      height = 12,
      context = 4,
      border = "rounded",
      delay_ms = 40,
    },
    keys = {
      filter = "zf",
      restore = "zF",
      toggle_preview = "p",
    },
  },
}

return M
