---@module 'pickers.sources.types'
---@brief Source-related type definitions (scopes, resolved source, collections).

-- ###########################################################################
-- Scope identifier

---@alias Pickers.Scope
---| '"cwd"'        # Current working directory
---| '"config"'     # Neovim config directory (stdpath "config")
---| '"folder"'     # Interactively picked folder via engine dir-picker
---| '"repos"'      # One repo selected from REPOS_DIR
---| '"system"'     # Systemwide fd search (interactive query)
---| '"drives"'     # All mount points / drive letters
---| '"dir"'        # Depth / alias / explicit-path navigation

-- ###########################################################################
-- Source (result of a source module's get())

---@class Pickers.Source
---@field transform_query (fun(pattern: string): string)|nil  files: rewrites the typed text before it is matched (see Pickers.EngineOpts)
---@field roots          string[]      Absolute search-root directories
---@field prompt         string        Prompt prefix shown in the picker
---@field find_command   string[]|nil  Custom fd/find command (system scope)
---@field additional_args string[]|nil Extra rg/fzf-lua args (drives scope)
---@field find           Pickers.FindOpts|nil  Per-collection find override (files action only); merged over cfg.find, not replacing it
---@field on_select      fun(path: string)|nil  files action only: see `Pickers.EngineOpts.on_select`. Set by callers that pass a root themselves (`pickers.integrations.filetree`), never by a scope
---@field query          string|nil    Initial prompt text; set by `:Pickers ... ` callers that carry one (pickers.tabs)

-- ###########################################################################
-- Collection (user-defined named scope)

---@class Pickers.Collection
---@field name      string                               Unique scope name (e.g. "notes")
---@field dir       string                               Root directory
---@field prefix?   string|nil                           nil=direct root, ""=all subdirs, "xyz-"=filtered
---@field keys?     { files?: string, grep?: string, smart?: string, filegrep?: string }|nil  Optional keymaps
---@field only_git? boolean|nil                          Only show subdirs that contain .git
---@field exclude?  string[]|nil                         Subdir basenames to hide (exact match, applied alongside prefix/only_git)
---@field find?     Pickers.FindOpts|nil                 Override cfg.find for this collection's files action (merged over the global defaults)

return {}
