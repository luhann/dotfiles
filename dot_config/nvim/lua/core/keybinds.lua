-- More efficient keybindings
local map = vim.keymap.set

-- Better defaults
map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "Clear search highlights" })
map("n", "n", "nzzzv", { desc = "Next result (centered)" })
map("n", "N", "Nzzzv", { desc = "Prev result (centered)" })
map("n", "<leader>w", "<cmd>w<CR>", { desc = "Quick save" })
map("n", "<leader>q", "<cmd>q<CR>", { desc = "Quit" })
map({ "n", "x" }, "<leader>y", '"+y', { desc = "System copy" })
map({ "n", "x" }, "<leader>d", '"+d', { desc = "System delete" })
map("n", "<leader>p", '"+p', { desc = "System paste" })
map("x", "<leader>p", '"+P', { desc = "System paste (keep register)" })
map("n", "dd", function()
  if vim.api.nvim_get_current_line():match("^%s*$") then
    return '"_dd'
  else
    return "dd"
  end
end, { expr = true, desc = "Smart dd" })
Snacks.toggle.new({
  id = "wrap",
  name = "Line Wrap",
  get = function() return vim.wo.wrap end,
  set = function(state)
    -- window-local: `set wrap!` also flips the global value, which then leaks
    -- into every buffer opened afterwards
    if vim.bo.buftype == "" then vim.wo.wrap = state end
  end,
}):map("<leader>o", { mode = { "n", "x" } })
-- remap normal mode command to semi-colon
map("n", ";", ":")
map("n", ",", ";", { desc = "Repeat last f/t jump" })

-- F11 toggles spellcheck (window-local, so it doesn't leak into other splits or bigfiles)
Snacks.toggle.option("spell", { name = "Spelling" }):map("<F11>", { mode = { "n", "i" } })

-- File explorer
map("n", "<leader>e", function() Snacks.explorer() end, { desc = "Toggle explorer" })

-- Stay in visual mode when indenting
map("v", "<", "<gv", { desc = "Indent left" })
map("v", ">", ">gv", { desc = "Indent right" })

-- Move lines up/down
map("n", "<A-Down>", "<cmd>move .+1<CR>==", { desc = "Move line down" })
map("n", "<A-Up>", "<cmd>move .-2<CR>==", { desc = "Move line up" })
map("v", "<A-Down>", ":move '>+1<CR>gv=gv", { desc = "Move selection down" })
map("v", "<A-Up>", ":move '<-2<CR>gv=gv", { desc = "Move selection up" })

-- Centre view on half-page jumps
map("n", "<C-d>", "<C-d>zz", { desc = "Half-page down (centred)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Half-page up (centred)" })

-- Better window navigation
map("n", "<C-h>", "<C-w>h")
map("n", "<C-j>", "<C-w>j")
map("n", "<C-k>", "<C-w>k")
map("n", "<C-l>", "<C-w>l")

-- Terminal keybinds
-- distinct counts give each position its own persistent terminal to toggle
map("n", "<leader>th", function() Snacks.terminal.toggle(nil, { count = 1, win = { position = "bottom" } }) end,
  { desc = "Terminal Horizontal" })
map("n", "<leader>tv", function() Snacks.terminal.toggle(nil, { count = 2, win = { position = "right" } }) end,
  { desc = "Terminal Vertical" })
-- Keep <Esc> free for TUI apps (Claude Code, arf, fzf); snacks.terminal also
-- provides zero-delay double-<Esc> in shell splits
map("t", "<C-]>", [[<C-\><C-n>]], { desc = "Exit terminal mode" })

-- Replace submenu
map("n", "<leader>rs", ":%s/\\<<C-r><C-w>\\>/", { desc = "Search/Replace word under cursor" })
map("v", "<leader>r", [[:s/\%V]], { desc = "Search/Replace inside selection" })

-- UI / inspection toggles (live state shown in which-key)
Snacks.toggle.inlay_hints():map("<leader>ih")
Snacks.toggle.words():map("<leader>iw")
Snacks.toggle.dim():map("<leader>id")
Snacks.toggle.new({
  id = "math_preview",
  name = "Math Preview",
  get = function()
    local math_cfg = package.loaded["snacks.image"] and Snacks.image.config.math or Snacks.config.image.math
    return not math_cfg or math_cfg.enabled ~= false
  end,
  set = function(state)
    Snacks.config.image.math = Snacks.config.image.math or {}
    Snacks.config.image.math.enabled = state
    if package.loaded["snacks.image"] then
      Snacks.image.config.math.enabled = state
      if state then
        Snacks.image.doc.hover()
      else
        Snacks.image.doc.hover_close()
      end
    end
  end,
}):map("<leader>im")

-- Runs the 'makeprg' (default is 'make')
map("n", "<leader>m", "<cmd>make<CR>", { desc = "Build project" })

-- Standard LSP keybinds
map("n", "gd", function() Snacks.picker.lsp_definitions() end, { desc = "Go to definition" })
-- override nvim's default gr* LSP maps in place: a bare `gr` would be a prefix
-- of them all and stall on 'timeoutlen'
map("n", "grr", function() Snacks.picker.lsp_references() end, { desc = "Show references" })
map("n", "gri", function() Snacks.picker.lsp_implementations() end, { desc = "Go to implementation" })
map("n", "grt", function() Snacks.picker.lsp_type_definitions() end, { desc = "Go to type definition" })
-- K is left alone: nvim maps it to vim.lsp.buf.hover on attach, but only where
-- 'keywordprg' is still the default, so :help/man lookups survive elsewhere
map({ "n", "v" }, "<leader>lf", vim.lsp.buf.format, { desc = "Format code" })
Snacks.toggle.new({
  id = "format_on_save",
  name = "Format on Save",
  get = function() return not vim.g.disable_autoformat end,
  set = function(state) vim.g.disable_autoformat = not state end,
}):map("<leader>lF")
-- [d/]d are nvim defaults; the error-only variants take a count the same way
map("n", "[e", function() vim.diagnostic.jump({ count = -vim.v.count1, severity = vim.diagnostic.severity.ERROR }) end,
  { desc = "Previous error" })
map("n", "]e", function() vim.diagnostic.jump({ count = vim.v.count1, severity = vim.diagnostic.severity.ERROR }) end,
  { desc = "Next error" })
map("n", "<leader>xl", vim.diagnostic.open_float, { desc = "Show line diagnostics" })
Snacks.toggle.diagnostics():map("<leader>xt")

-- Picker keybinds
map("n", "<leader>ff", function() Snacks.picker.files() end, { desc = "Find files" })
map("n", "<leader>fg", function() Snacks.picker.grep() end, { desc = "Live grep" })
map("n", "<leader>fb", function() Snacks.picker.buffers() end, { desc = "Buffers" })
map("n", "<leader>fh", function() Snacks.picker.help() end, { desc = "Help tags" })
map("n", "<leader>fr", function() Snacks.picker.resume() end, { desc = "Resume last search" })
map({ "n", "x" }, "<leader>fw", function() Snacks.picker.grep_word() end, { desc = "Grep word or selection" })
map("n", "<leader>fo", function() Snacks.picker.recent() end, { desc = "Recent files" })
map("n", "<leader>fk", function() Snacks.picker.keymaps() end, { desc = "Keymaps" })
map("n", "<leader>sd", function() Snacks.picker.lsp_symbols() end, { desc = "Document Symbols" })
map("n", "<leader>sw", function() Snacks.picker.lsp_workspace_symbols() end, { desc = "Workspace Symbols" })
map("n", "<leader>si", function() Snacks.picker.lsp_incoming_calls() end, { desc = "Incoming calls" })
map("n", "<leader>so", function() Snacks.picker.lsp_outgoing_calls() end, { desc = "Outgoing calls" })
map("n", "<leader>xd", function() Snacks.picker.diagnostics_buffer() end,
  { desc = "Buffer diagnostics" })
map("n", "<leader>xw", function() Snacks.picker.diagnostics() end, { desc = "Workspace diagnostics" })
map("n", "<leader>fu", function() Snacks.picker.undo() end, { desc = "Undo history" })
-- nvim 0.12's undo tree in a split; open() toggles it
vim.cmd.packadd("nvim.undotree")
map("n", "<leader>u", function() require("undotree").open() end, { desc = "Toggle undo tree" })
-- a count (`3z=`) still takes the nth suggestion directly, as in stock vim
map("n", "z=", function()
  if vim.v.count > 0 then
    vim.cmd.normal({ vim.v.count .. "z=", bang = true })
  else
    Snacks.picker.spelling()
  end
end, { desc = "Spelling suggestions" })

-- VCS: repo-wide pickers (native jj inside .jj repos, git_* fallback elsewhere).
-- Hunk actions on the current buffer remain <leader>h*, set in gitsigns' on_attach.
map("n", "<leader>gl", function() require("core.jj").log() end, { desc = "VCS log" })
map("n", "<leader>gL", function() require("core.jj").log({ current_file = true }) end, { desc = "VCS log (file)" })
map("n", "<leader>gs", function() require("core.jj").status() end, { desc = "VCS status" })
map("n", "<leader>gd", function() require("core.jj").diff() end, { desc = "Changed hunks (repo)" })
map("n", "<leader>gp", function() Snacks.picker.gh_pr() end, { desc = "GitHub pull requests (open)" })
map("n", "<leader>gP", function() Snacks.picker.gh_pr({ state = "all" }) end, { desc = "GitHub pull requests (all)" })
map("n", "<leader>gi", function() Snacks.picker.gh_issue() end, { desc = "GitHub issues (open)" })
map("n", "<leader>gI", function() Snacks.picker.gh_issue({ state = "all" }) end, { desc = "GitHub issues (all)" })

-- Zen / split zoom
map("n", "<leader>z", function() Snacks.zen() end, { desc = "Toggle zen mode" })
map("n", "<leader>Z", function() Snacks.zen.zoom() end, { desc = "Toggle split zoom" })

-- Buffers
map("n", "<leader>bd", function() Snacks.bufdelete() end, { desc = "Delete buffer (keep layout)" })

-- LSP reference jumps (snacks.words)
map("n", "]r", function() Snacks.words.jump(vim.v.count1) end, { desc = "Next reference" })
map("n", "[r", function() Snacks.words.jump(-vim.v.count1) end, { desc = "Previous reference" })

-- AI CLI (sidekick.nvim); registered here rather than via lazy's `keys` so
-- :Lazy doesn't list every mapping on the unloaded row. require() still
-- lazy-loads the plugin on first use.
map({ "n", "t", "i", "x" }, "<c-.>", function() require("sidekick.cli").toggle() end, { desc = "AI: toggle CLI" })
map("n", "<leader>aa", function() require("sidekick.cli").toggle() end, { desc = "Toggle AI CLI" })
map("n", "<leader>as", function() require("sidekick.cli").select({ filter = { installed = true } }) end,
  { desc = "Select AI CLI" })
map("n", "<leader>ad", function() require("sidekick.cli").close() end, { desc = "Detach AI session" })
map({ "n", "x" }, "<leader>at", function() require("sidekick.cli").send({ msg = "{this}" }) end, { desc = "Send this" })
map("n", "<leader>af", function() require("sidekick.cli").send({ msg = "{file}" }) end, { desc = "Send file" })
map("x", "<leader>av", function() require("sidekick.cli").send({ msg = "{selection}" }) end, { desc = "Send selection" })
map({ "n", "x" }, "<leader>ap", function() require("sidekick.cli").prompt() end, { desc = "Select prompt" })
