-- chezmoi templates keep the base extension's filetype: dot_gitconfig.tmpl
-- stays `template`, but .chezmoi.yaml.tmpl becomes `yaml`.
--
-- Resolved during detection rather than patched afterwards in a FileType
-- autocmd, which had to reassign 'filetype' mid-event (re-triggering FileType,
-- and looping outright on a name like foo.template.tmpl). Patterns with
-- non-negative priority are matched ahead of the `tmpl = 'template'` extension
-- rule, and returning nil here falls back to it.
vim.filetype.add({
  pattern = {
    ['.*/dotfiles/.*%.tmpl'] = function(path)
      return path:match('%.([^%./]+)%.tmpl$')
    end,
  },
})

-- Auto-set compiler for specific languages
local compiler_group = vim.api.nvim_create_augroup("filetypes_compiler", { clear = true })

vim.api.nvim_create_autocmd("FileType", {
  group = compiler_group,
  pattern = { "c", "cpp" },
  callback = function() vim.opt_local.makeprg = "make" end,
})

vim.api.nvim_create_autocmd("FileType", {
  group = compiler_group,
  pattern = "haskell",
  -- cabal inside a project, otherwise compile the lone file with ghc. Both
  -- compiler files bring a GHC errorformat, so :make fills the quickfix list.
  callback = function()
    -- files only: ghcup's ~/.cabal directory would otherwise match
    local in_project = vim.fs.find(function(name)
      return name == "cabal.project" or name:match("%.cabal$") ~= nil
    end, {
      upward = true,
      type = "file",
      path = vim.fs.dirname(vim.api.nvim_buf_get_name(0)),
      limit = 1,
    })[1]
    if in_project then
      vim.cmd.compiler("cabal")
    else
      vim.cmd.compiler("ghc")
      -- objects out of the source dir; -Wall since lone files have no cabal
      -- ghc-options (hls still needs an OPTIONS_GHC pragma to see it)
      vim.opt_local.makeprg = "ghc -Wall -outputdir .ghc-build %"
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  group = compiler_group,
  pattern = "python",
  callback = function() vim.opt_local.makeprg = "python3 %" end, -- Runs current file
})

vim.api.nvim_create_autocmd("FileType", {
  group = compiler_group,
  pattern = "rust",
  callback = function()
    -- Bundled compiler/cargo.vim brings rustc/cargo errorformat for quickfix
    vim.cmd.compiler("cargo")
    vim.opt_local.makeprg = "cargo build"
  end,
})

