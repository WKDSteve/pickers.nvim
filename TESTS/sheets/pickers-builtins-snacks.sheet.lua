-- Feature pickers.builtins (TESTS/sheets/features.lua) on the real snacks: git_branches asks the real git and switches the
-- branch, lsp_definitions lists what a language server answers (a server inside the editor: two definitions), and
-- git_log_line, which only snacks has, opens (what telescope says to it: pickers-builtins-missing-telescope).
-- Needs snacks.nvim and git; the workflow checks snacks out.
return {
  id = "pickers.builtins-snacks",
  feature = "pickers.builtins",
  title = ":Pickers builtin git_branches, lsp_definitions and git_log_line on snacks",
  engine = "rpc",
  sizes = { { rows = 30, cols = 140 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim")]],
      reason = "snacks.nvim is not to be found",
    },
    { lua = [[vim.fn.executable("git") == 1]], reason = "git is not installed" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("snacks").setup({ picker = { enabled = true } })
      require("pickers").setup({ engine = "snacks" })
      _G.blame_project()
      _G.fixture_git("branch", "-M", "trunkq1")
      _G.fixture_git("branch", "featureq2")
  _G.picker_open = function()
    if #Snacks.picker.get() > 0 and vim.fn.mode() == "i" then return true end
    if #_G.notes > 0 then error(table.concat(_G.notes, " | "), 0) end
    return false
  end
  _G.close_pickers = function()
    for _, p in ipairs(Snacks.picker.get()) do p:close() end
    vim.cmd.stopinsert()
    return true
  end]],
      note = "a repository with the branches trunkq1 and featureq2",
    },
    { input = ":Pickers builtin git_branches<CR>", note = "the branches" },
    {
      wait = [[_G.on_screen("trunkq1") and _G.on_screen("featureq2")]],
      timeout = 15000,
      note = "both are listed",
    },
    { wait = "_G.picker_open()", timeout = 5000, note = "the picker takes input" },
    { input = "featureq2", note = "narrow to one" },
    { wait = [[not _G.on_screen("trunkq1")]], timeout = 10000, note = "it is the only row" },
    { steady = 300, note = "the list has settled" },
    { input = "<CR>", note = "take it" },
    {
      wait = [[_G.fixture_git("branch", "--show-current") == "featureq2"]],
      timeout = 10000,
      note = "git is on that branch",
    },
    { wait = [[#Snacks.picker.get() == 0]], timeout = 5000, note = "the picker is closed" },

    {
      lua = [[vim.cmd.edit("src/alpha.lua")
      local uri = vim.uri_from_fname(vim.fs.normalize(vim.uv.fs_realpath(_G.proj .. "/beta.txt")))
      local function at(line)
        return { uri = uri, range = { start = { line = line, character = 0 }, ["end"] = { line = line, character = 4 } } }
      end
      _G.asked = {}
      vim.lsp.start({
        name = "sheet",
        root_dir = _G.proj,
        cmd = function()
          local closing = false
          return {
            request = function(method, _, reply)
              _G.asked[#_G.asked + 1] = method
              if method == "initialize" then
                reply(nil, { capabilities = { definitionProvider = true } })
              elseif method == "textDocument/definition" then
                reply(nil, { at(0), at(2) })
              else
                reply(nil, nil)
              end
              return true, #_G.asked
            end,
            notify = function() return true end,
            is_closing = function() return closing end,
            terminate = function() closing = true end,
          }
        end,
      })]],
      note = "a file with a language server that knows two definitions",
    },
    {
      wait = [[#vim.lsp.get_clients({ bufnr = 0, method = "textDocument/definition" }) == 1]],
      note = "it is attached",
    },
    { input = ":Pickers builtin lsp_definitions<CR>", note = "the definitions" },
    {
      wait = [[_G.on_screen("beta line one") and _G.on_screen("beta line three")]],
      timeout = 15000,
      note = "both are listed with their line",
    },
    {
      expect = [[vim.tbl_contains(_G.asked, "textDocument/definition")]],
      note = "the server was asked",
    },
    { wait = "_G.picker_open()", timeout = 5000, note = "the picker takes input" },
    { input = "three", note = "narrow to the second" },
    { steady = 300, note = "the list has settled" },
    { input = "<CR>", note = "go there" },
    {
      wait = [[vim.fs.basename(vim.api.nvim_buf_get_name(0)) == "beta.txt" and vim.api.nvim_win_get_cursor(0)[1] == 3]],
      timeout = 10000,
      note = "the cursor is on the third line of beta.txt",
    },

    { lua = "_G.notes = {}", note = "the message of the checkout is read" },
    { input = ":Pickers builtin git_log_line<CR>", note = "a builtin only snacks has" },
    { wait = "_G.picker_open()", timeout = 15000, note = "opens on snacks" },
    { lua = "_G.close_pickers()", note = "close it" },
  },
}
