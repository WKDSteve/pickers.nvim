-- The action ocr_image on the real snacks, telescope and fzf-lua with the real images.nvim and tesseract
-- (abnahme-runde-pickers-nvim-im-echten-editor, "ocr_image im echten Picker"): on an image the key closes the picker
-- and the text is in a scratch split; on a text file the picker stays and one line says why. The cheatsheet names
-- the key only when both are there. No `feature`: no runner has tesseract with images.nvim beside it, and a skipped
-- feature sheet is red under CI.
local IMAGES = [[(function()
  for _, d in ipairs({ vim.fn.getcwd() .. "/.deps/images.nvim", (vim.env.REPOS_DIR or "") .. "/images.nvim" }) do
    if vim.uv.fs_stat(d .. "/TESTS/sheets/fixtures/hello.png") then return d end
  end
end)()]]

---The steps on one engine: a text file first (the picker stays), then the image.
---@param name string
---@param open string  expression: the picker is open and takes input
---@param close string
local function on(name, open, close)
  return {
    {
      lua = [[vim.cmd("silent! only!"); vim.cmd("enew!"); _G.notes = {}
      require("pickers.config").apply({ engine = "]]
        .. name
        .. [[", deps_popup = false })
      assert(select(2, require("pickers.engines").load("]]
        .. name
        .. [[")) == "]]
        .. name
        .. [[")]],
      note = name,
    },
    { input = ":Pickers cwd files<CR>" },
    {
      wait = [[_G.on_screen("plainq8.txt") and ]] .. open,
      timeout = 15000,
      note = "the files are listed",
    },
    { input = "plainq8" },
    { wait = [[_G.on_screen("plainq8.txt") and not _G.on_screen("imageq8.png")]], timeout = 5000 },
    { input = "<M-u>", note = "<M-u> on a text file" },
    {
      wait = [[_G.note_with("Not an image: plainq8.txt") ~= nil]],
      timeout = 10000,
      note = "one line says why nothing happens",
    },
    {
      wait = [[_G.on_screen("plainq8.txt") and ]] .. open,
      timeout = 10000,
      note = "the picker is still there",
    },
    { lua = close },
    { wait = [[not _G.on_screen("plainq8.txt") and vim.fn.mode() == "n"]], timeout = 5000 },
    { input = ":Pickers cwd files<CR>" },
    { wait = [[_G.on_screen("imageq8.png") and ]] .. open, timeout = 15000 },
    { input = "imageq8" },
    { wait = [[_G.on_screen("imageq8.png") and not _G.on_screen("plainq8.txt")]], timeout = 5000 },
    { input = "<M-u>", note = "<M-u> on the image" },
    {
      wait = [[vim.trim(table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")) == "HELLO"
        and vim.bo.buftype == "nofile" and #vim.api.nvim_tabpage_list_wins(0) == 2]],
      timeout = 30000,
      note = "the picker is closed, the text stands in a scratch split",
    },
  }
end

local steps = {
  {
    lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
    require("snacks").setup({ picker = { enabled = true } })
    require("telescope").setup({})
    require("pickers").setup({ engine = "snacks" })
    _G.no_ocr = require("pickers.entry_actions.ocr_image").available()
    _G.sheet_has_ocr = function()
      return table.concat(require("pickers.cheatsheet").lines(), "\n"):find("Read the text of the image", 1, true) ~= nil
    end]],
    note = "the three engines, images.nvim not yet on the runtimepath",
  },
  {
    expect = [[_G.no_ocr == false and _G.sheet_has_ocr() == false]],
    note = "without it the cheatsheet has no such row",
  },
  {
    lua = "vim.opt.rtp:append(" .. IMAGES .. [[); require("images").setup({})
    local fixture = ]] .. IMAGES .. [[ .. "/TESTS/sheets/fixtures/hello.png"
    _G.proj = vim.fs.normalize(vim.fn.tempname())
    vim.fn.mkdir(_G.proj, "p")
    assert(vim.uv.fs_copyfile(fixture, _G.proj .. "/imageq8.png"))
    vim.fn.writefile({ "text" }, _G.proj .. "/plainq8.txt")
    vim.cmd.cd(_G.proj)]],
    note = "images.nvim, a project of one image and one text file",
  },
  { expect = "_G.sheet_has_ocr()", note = "with it the cheatsheet names the key" },
}
local engines = {
  on(
    "snacks",
    [[#Snacks.picker.get() > 0 and vim.fn.mode() == "i"]],
    "for _, p in ipairs(Snacks.picker.get()) do p:close() end; vim.cmd.stopinsert()"
  ),
  on(
    "telescope",
    [[vim.bo.filetype == "TelescopePrompt" and vim.fn.mode() == "i"]],
    [[require("telescope.actions").close(vim.api.nvim_get_current_buf()); vim.cmd.stopinsert()]]
  ),
  on(
    "fzf",
    [[vim.bo.filetype == "fzf" and vim.fn.mode() == "t"]],
    [[vim.api.nvim_input("<Esc><Esc>")]]
  ),
}
for i = 1, #engines do
  for j = 1, #engines[i] do
    steps[#steps + 1] = engines[i][j]
  end
end

return {
  id = "pickers.ocr-image",
  title = "<M-u> reads the text out of the image under the cursor, on snacks, telescope and fzf-lua",
  task = "pickers.nvim/abnahme-runde-pickers-nvim-im-echten-editor",
  engine = "rpc",
  sizes = { { rows = 30, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("snacks.nvim", "plenary.nvim", "telescope.nvim", "fzf-lua")]],
      reason = "snacks.nvim, telescope.nvim or fzf-lua is not to be found",
    },
    { lua = IMAGES .. " ~= nil", reason = "no images.nvim checkout in .deps/ or under $REPOS_DIR" },
    {
      lua = [[vim.fn.executable("tesseract") == 1 and ("\n" .. vim.fn.system({ "tesseract", "--list-langs" })):find("\neng") ~= nil]],
      reason = "tesseract with English data is not installed",
    },
    { lua = [[vim.fn.executable("fzf") == 1]], reason = "fzf is not installed" },
    {
      lua = [[vim.fn.executable("fd") == 1 or vim.fn.executable("fdfind") == 1]],
      reason = "fd is not installed",
    },
  },
  steps = steps,
}
