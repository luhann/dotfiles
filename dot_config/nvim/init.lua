-- 24-bit colour
vim.opt.termguicolors = true

-- Example using a list of specs with the default options
vim.g.mapleader = " "       -- Make sure to set `mapleader` before lazy so your mappings are correct
vim.g.maplocalleader = "\\" -- Same for `maplocalleader`

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
  vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable", -- latest stable release
    lazypath,
  })
end
vim.opt.rtp:prepend(lazypath)


require("lazy").setup({
  -- UI/Appearance
  {
    -- after first paint: building the bar is ~5ms of startup otherwise
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    config = function() require("plugins.galactus") end,
  },
  { "nvim-tree/nvim-web-devicons", lazy = true },

  -- Editor enhancements
  {
    "folke/which-key.nvim",
    event = "VeryLazy",
    init = function()
      vim.o.timeoutlen = 300
    end,
    opts = {
      spec = {
        { "<leader>a", group = "ai" },
        { "<leader>b", group = "buffer" },
        { "<leader>f", group = "find" },
        { "<leader>g", group = "vcs (jj/git)" },
        { "<leader>h", group = "hunk" },
        { "<leader>i", group = "toggles" },
        { "<leader>l", group = "lsp" },
        { "<leader>s", group = "symbols" },
        { "<leader>t", group = "terminal" },
        { "<leader>x", group = "diagnostics" },
      },
    },
  },
  {
    -- picker (replaces telescope) and explorer (replaces nvim-tree)
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = {
      bigfile = {
        -- mirrors snacks' own hook, minus the mini.* flags, plus spell:
        -- 'spell' is set globally and is pure overhead on a 7MB data file
        setup = function(ctx)
          if vim.fn.exists(":NoMatchParen") ~= 0 then
            vim.cmd([[NoMatchParen]])
          end
          Snacks.util.wo(0, { foldmethod = "manual", statuscolumn = "", conceallevel = 0, spell = false })
          vim.b.completion = false
          vim.schedule(function()
            if vim.api.nvim_buf_is_valid(ctx.buf) then
              vim.bo[ctx.buf].syntax = ctx.ft
            end
          end)
        end,
      },
      explorer = {},
      gh = {
        -- match the 128-column editor width rather than the 80-col default
        diff = { wrap = 128 },
        config = function()
          -- snacks.gh hardcodes GitHub's light-theme hexes for these four base groups
          vim.schedule(function()
            local c = require("patroclus").colors
            Snacks.util.set_hl({
              Green = { fg = c.sage },
              Purple = { fg = c.plum },
              Gray = { fg = c.muted },
              Red = { fg = c.red },
            }, { prefix = "SnacksGh" })
          end)
        end,
      },
      image = {
        -- hover float on CursorMoved rather than inline virtual lines: a dense
        -- .tex/.Rnw paper otherwise compiles dozens of inline formulas at once
        -- and shifts buffer lines as the cursor enters and leaves math nodes
        doc = { inline = false, float = true },
        -- LaTeX \includegraphics{figures/foo} omits the extension
        resolve = function(file, src)
          if vim.fn.fnamemodify(src, ":e") == "" and not src:find("^%w%w+://") then
            local base = vim.fs.dirname(file) .. "/" .. src
            for _, ext in ipairs({ ".pdf", ".png", ".jpg", ".jpeg", ".webp" }) do
              if vim.fn.filereadable(base .. ext) == 1 then return base .. ext end
            end
          end
        end,
        convert = {
          magick = {
            math = { "-density", 192, "{src}[{page}]", "-trim", "+repage" },
          },
        },
        math = {
          latex = {
            packages = { "amsmath", "amssymb", "amsfonts", "amscd", "bm", "mathrsfs", "mathtools", "siunitx" },
            -- article + geometry rather than standalone.cls (absent from the slim
            -- TeX Live install); magick -trim crops to the ink bounding box anyway.
            -- Operators from patroclus.sty (which itself needs LuaLaTeX/fontspec)
            -- are predeclared with \providecommand so imported .rnw chapters work.
            tpl = [[
              \documentclass[12pt]{article}
              \usepackage[paperwidth=15cm,paperheight=30cm,margin=0.5cm]{geometry}
              \usepackage{${packages}}
              \pagestyle{empty}
              \providecommand{\alr}{\operatorname{alr}}
              \providecommand{\clr}{\operatorname{clr}}
              \providecommand{\ilr}{\operatorname{ilr}}
              \providecommand{\rclr}{\operatorname{rclr}}
              \providecommand{\Var}{\operatorname{Var}}
              \providecommand{\Cov}{\operatorname{Cov}}
              \providecommand{\closure}{\mathscr{C}}
              \begin{document}
              ${header}
              { \${font_size} \selectfont
                \color[HTML]{${color}}
              ${content}}
              \end{document}]],
          },
        },
        config = function()
          local envs = require("snacks.image.terminal").envs()
          if not (envs[1] and envs[1].name == "rio") then
            table.insert(envs, 1, {
              name = "rio",
              terminal = "rio",
              env = { TERM_PROGRAM = "rio" },
              supported = true,
              placeholders = true,
            })
          end
          vim.schedule(function()
            Snacks.util.set_hl({ Math = { fg = require("patroclus").colors.headline } }, { prefix = "SnacksImage" })
          end)
        end,
      },
      input = {},
      notifier = {},
      quickfile = {},
      scope = {},
      -- normal mode only: the default also fires a documentHighlight request
      -- on every typing pause in insert and cmdline mode
      words = { modes = { "n" } },
      terminal = {},
      zen = {
        -- dim links to DiagnosticUnnecessary (Comment italic) and dims outside
        -- a 20-line scope, which turns prose and papers mostly italic grey
        toggles = { dim = false },
        win = {
          -- 128 text columns (matching colorcolumn = 129) plus sign/number gutter
          width = 136,
          -- solid black margins so underlying splits don't bleed through
          backdrop = { transparent = false },
        },
      },
      picker = {
        sources = {
          explorer = {
            -- the sidebar preset has a 40-column minimum; drop it so 15% applies
            layout = { layout = { width = 0.15, min_width = 20 } },
            -- the list takes <C-j>/<C-k> to move by default; give them back
            -- to window switching, as in every other window
            win = { list = { keys = { ["<c-j>"] = false, ["<c-k>"] = false } } },
          },
        },
      },
    },
  },

  {
    -- sign column + hunk counts. The GitSigns* highlight groups are already
    -- defined by the patroclus colorscheme.
    "lewis6991/gitsigns.nvim",
    event = { "BufReadPre", "BufNewFile" },
    opts = {
      on_attach = function(buf)
        local gs = require("gitsigns")
        local function map(mode, lhs, rhs, desc)
          vim.keymap.set(mode, lhs, rhs, { buffer = buf, desc = desc })
        end
        local function range() return { vim.fn.line("."), vim.fn.line("v") } end

        map("n", "]h", function() gs.nav_hunk("next") end, "Next hunk")
        map("n", "[h", function() gs.nav_hunk("prev") end, "Previous hunk")
        map("n", "<leader>hs", gs.stage_hunk, "Stage hunk")
        map("n", "<leader>hr", gs.reset_hunk, "Reset hunk")
        map("x", "<leader>hs", function() gs.stage_hunk(range()) end, "Stage selection")
        map("x", "<leader>hr", function() gs.reset_hunk(range()) end, "Reset selection")
        map("n", "<leader>hS", gs.stage_buffer, "Stage buffer")
        map("n", "<leader>hR", gs.reset_buffer, "Reset buffer")
        map("n", "<leader>hp", gs.preview_hunk_inline, "Preview hunk")
        map("n", "<leader>hb", function() gs.blame_line({ full = true }) end, "Blame line")
        map("n", "<leader>hd", gs.diffthis, "Diff buffer against index")
        map({ "o", "x" }, "ih", gs.select_hunk, "Inner hunk")
      end,
    },
  },
  {
    "folke/sidekick.nvim",
    cmd = "Sidekick",
    opts = {
      -- Copilot LSP Next Edit Suggestions; off when using CLI agents alone
      nes = { enabled = false },
      cli = {
        tools = {
          agy = { cmd = { "agy" } },
        },
      },
    },
  },

  -- Language support
  {
    -- main branch only installs parsers; highlight/indent are started below
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local ts = require("nvim-treesitter")
      local languages = {
        -- prose and documents
        "markdown", "markdown_inline", "latex", "rnoweb", "typst", "vimdoc",
        -- languages
        "r", "python", "rust", "c", "lua", "haskell", "bash", "fish",
        -- web (zola templates, patroclus stylesheets)
        "html", "css", "scss",
        -- data and config
        "csv", "tsv", "json", "yaml", "toml", "xml", "ini",
        "hyprlang", "rasi", "ssh_config", "just", "make",
        -- version control. jjdescription for the colocated jj repos
        "diff", "gitcommit", "gitignore", "jjdescription",
        -- injected into string literals elsewhere
        "regex",
      }
      -- The manifest's rnoweb (bamonroe, untouched since 2022) ships a parser.c
      -- older than its grammar.js: a labelled chunk with options, as in
      -- <<setup, include=FALSE>>=, is an ERROR after which every chunk parses
      -- as LaTeX. This fork regenerates it, renames nodes (no rinline), so its
      -- own queries replace the bundled ones; chunk folds live in
      -- queries/rnoweb/folds.scm. Installs re-fire TSUpdate, so this sticks.
      vim.api.nvim_create_autocmd("User", {
        group = vim.api.nvim_create_augroup("treesitter_parsers", { clear = true }),
        pattern = "TSUpdate",
        callback = function()
          require("nvim-treesitter.parsers").rnoweb.install_info = {
            url = "https://github.com/urtzienriquez/tree-sitter-rnoweb",
            revision = "6628935f629000e06a01dab792c4f0309c8086bd",
            queries = "queries",
          }
        end,
      })
      -- Run on a fresh host (or to pull injected-only parsers like
      -- markdown_inline and regex that never fire FileType); regular startups
      -- skip scanning all 33 parsers and let the FileType hook install on demand.
      vim.api.nvim_create_user_command("TSInstallDeclared", function()
        ts.install(languages)
      end, { desc = "Install all declared treesitter parsers" })

      local declared = {}
      for _, lang in ipairs(languages) do
        declared[lang] = true
      end

      local function attach(buf, lang)
        if not (vim.api.nvim_buf_is_valid(buf) and pcall(vim.treesitter.start, buf, lang)) then
          return false
        end
        vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        return true
      end

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("treesitter", { clear = true }),
        callback = function(ev)
          local lang = vim.treesitter.language.get_lang(ev.match)
          -- only ever install what is declared above: installing anything
          -- merely *available* meant opening a stray filetype git-cloned and
          -- compiled a parser mid-session
          if not attach(ev.buf, lang) and lang and declared[lang] then
            ts.install(lang):await(vim.schedule_wrap(function() attach(ev.buf, lang) end))
          end
        end,
      })
    end
  },
  {
    "R-nvim/R.nvim",
    lazy = false,
    -- Its filetype plugins (R, Rmd, Quarto, Rnoweb, Typst...) run make and R
    -- on first use; without R that's only errors, e.g. on the rescue stick.
    -- cond, not enabled, so :Lazy clean keeps it installed there.
    cond = vim.fn.executable("R") == 1,
    config = function()
      -- Create a table with the options to be passed to setup()
      ---@type RConfigUserOpts
      local opts = {
        hook = {
          on_filetype = function()
            vim.api.nvim_buf_set_keymap(0, "n", "<Enter>", "<Plug>RDSendLine", {})
            vim.api.nvim_buf_set_keymap(0, "v", "<Enter>", "<Plug>RSendSelection", {})
          end
        },
        R_args = { "--quiet", "--no-save" },
        R_app = "arf",
        R_cmd = "R",
        bracketed_paste = true,
        min_editor_width = 72,
        rconsole_width = 78,
        objbr_mappings = {                                -- Object browser keymap
          c = 'class',                                    -- Call R functions
          ['<localleader>gg'] = 'head({object}, n = 15)', -- Use {object} notation to write arbitrary R code.
          v = function()
            -- Run lua functions
            require('r.browser').toggle_view()
          end
        },
        disable_cmds = {
          "RClearConsole",
          "RCustomStart",
          "RSPlot",
          "RSaveClose",
        },
      }
      -- Check if the environment variable "R_AUTO_START" exists.
      -- If using fish shell, you could put in your config.fish:
      -- alias r "R_AUTO_START=true nvim"
      if vim.env.R_AUTO_START == "true" then
        opts.auto_start = "on startup"
        opts.objbr_auto_start = true
      end
      require("r").setup(opts)
    end,

  },

  -- LSP/Completion
  { "neovim/nvim-lspconfig", lazy = false },
  {
    -- Configures lua_ls with the Neovim runtime lazily, per module actually
    -- used, instead of indexing the whole runtime up front
    "folke/lazydev.nvim",
    ft = "lua",
    opts = {
      library = {
        -- Hyprland's own lua_ls stubs for hl.*, loaded only for buffers that
        -- use it. The path is simply absent on hosts without Hyprland 0.55+.
        { path = "/usr/share/hypr/stubs", words = { "hl%." } },
      },
    },
  },
  {
    "saghen/blink.cmp",
    version = '1.*',
    -- The fuzzy matcher is built here from source and blink's Cargo.lock,
    -- not downloaded prebuilt from GitHub, whose checksum comes from the same
    -- release. Its build.rs replaces a download's version file with the
    -- commit built. Without cargo (shard1) nothing is built and the Lua
    -- matcher is used.
    build = vim.fn.executable("cargo") == 1 and "cargo build --release --locked" or nil,
    -- Loading it runs git against its checkout, ~10ms.
    -- A server that attaches before the first insert is offered nvim's own
    -- completion capabilities, which lack only blink's resolve/insert-mode
    -- extras.
    event = { "InsertEnter", "CmdlineEnter" },
    opts = {
      keymap = { preset = 'super-tab' },
      -- off by default; the patroclus colorscheme already styles the window
      signature = { enabled = true },
      fuzzy = {
        implementation = vim.fn.executable("cargo") == 1 and "rust" or "lua",
        prebuilt_binaries = { download = false },
      },
      sources = {
        default = { "lazydev", "lsp", "path", "snippets", "buffer" },
        providers = {
          lazydev = {
            name = "LazyDev",
            module = "lazydev.integrations.blink",
            -- make lazydev completions top priority
            score_offset = 100,
          },
        },
      },
    },
  }
}, {
  performance = {
    rtp = {
      -- Bundled plugins never used here. netrw: the snacks explorer replaces it.
      disabled_plugins = { "gzip", "netrwPlugin", "tarPlugin", "tutor", "zipPlugin" },
    },
  },
})

vim.lsp.inlay_hint.enable(true)

vim.lsp.config("jarl", {
  cmd = { 'jarl', 'server' },
  filetypes = { 'r', 'rmd', 'quarto' },
  root_dir = function(bufnr, on_dir)
    on_dir(vim.fs.root(bufnr, { 'jarl.toml', 'DESCRIPTION', '.jj', '.git' }) or vim.uv.os_homedir())
  end,
  on_attach = function(client, bufnr)
    -- Tell Neovim NOT to use Jarl for general file formatting
    client.server_capabilities.documentFormattingProvider = false
    client.server_capabilities.documentRangeFormattingProvider = false
  end,
})

vim.lsp.config("lua_ls", {
  settings = {
    Lua = {
      -- runtime/library setup is handled lazily by lazydev.nvim
      workspace = {
        checkThirdParty = false,
      },
      telemetry = {
        enable = false,
      },
    },
  },
})

local trust = require("core.trust")
vim.api.nvim_create_user_command("Trust", function() trust.manage() end, {
  desc = "Manage trusted workspaces for gated language servers",
})

local cargo_workspaces = {}
vim.lsp.config("rust_analyzer", {
  -- only in trusted folders: see lua/core/trust.lua
  root_dir = trust.guard({
    name = "rust_analyzer",
    bins = { "cargo" },
    risk = "rust-analyzer will run its build scripts, proc macros and cargo config",
    library_dirs = function()
      local home = vim.uv.os_homedir()
      local cargo = vim.env.CARGO_HOME or home .. "/.cargo"
      local rustup = vim.env.RUSTUP_HOME or home .. "/.rustup"
      return { cargo .. "/registry/src", cargo .. "/git/checkouts", rustup .. "/toolchains", "/usr/lib/rust" }
    end,
    detect = function(fname)
      local crate = vim.fs.root(fname, "Cargo.toml")
      local folder = crate or vim.fs.root(fname, { "rust-project.json", ".jj", ".git" }) or vim.fs.dirname(fname)
      return folder, crate
    end,
    resolve = function(fname, _, crate, on_dir)
      if not crate then
        return on_dir(vim.fs.root(fname, "rust-project.json") or vim.fs.root(fname, { ".jj", ".git" }))
      end
      if cargo_workspaces[crate] then return on_dir(cargo_workspaces[crate]) end
      -- run in the crate, so its own rust-toolchain.toml picks the toolchain
      vim.system({ "cargo", "metadata", "--no-deps", "--format-version", "1" }, { cwd = crate, text = true },
        vim.schedule_wrap(function(out)
          if out.code ~= 0 then
            vim.notify(("rust-analyzer: cargo metadata failed in %s\n%s"):format(crate, out.stderr), vim.log.levels.WARN)
            return
          end
          local root = vim.json.decode(out.stdout).workspace_root
          cargo_workspaces[crate] = root and vim.fs.normalize(root) or crate
          on_dir(cargo_workspaces[crate])
        end))
    end,
  }),
  capabilities = {
    experimental = { serverStatusNotification = true },
  },
  commands = {
    -- The Run and Test code lenses. Client-local, so it wins over the global
    -- handler lspconfig installs, which blocks the UI until cargo exits.
    ["rust-analyzer.runSingle"] = function(command)
      local run = command.arguments[1].args
      -- absent optional fields arrive as JSON null (vim.NIL), which is truthy
      local function given(value, kind) return type(value) == kind and value or nil end
      local cmd = vim.list_extend({ given(run.overrideCargo, "string") or "cargo" }, run.cargoArgs)
      local args = given(run.executableArgs, "table")
      if args and #args > 0 then
        table.insert(cmd, "--")
        vim.list_extend(cmd, args)
      end
      -- not interactive: no insert mode, and the output stays up on exit
      Snacks.terminal.open(cmd, {
        cwd = given(run.cwd, "string"),
        env = given(run.environment, "table"),
        interactive = false,
        win = { position = "bottom" },
      })
    end,
  },
  settings = {
    ["rust-analyzer"] = {
      cargo = {
        allFeatures = true,
      },
      check = {
        command = "clippy",
        features = "all",
        allTargets = true,
        onSave = true,
      },
      diagnostics = {
        styleLints = { enable = true }
      },
      inlayHints = {
        enable = true,
      },
      -- Run and test lenses only. The debug and reference lenses call
      -- client commands (debugSingle, showReferences) nothing here provides.
      lens = {
        debug = { enable = false },
        implementations = { enable = false },
        references = {
          adt = { enable = false },
          enumVariant = { enable = false },
          method = { enable = false },
          trait = { enable = false },
        },
      },
    }
  }
})

vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("rust_analyzer", { clear = true }),
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not client or client.name ~= "rust_analyzer" then return end

    -- Lenses are enabled per buffer, so only servers that opt in here (and hls
    -- below) show them.
    vim.lsp.codelens.enable(true, { bufnr = ev.buf })
    vim.lsp.on_type_formatting.enable(true, { client_id = client.id })

    local function request(method, handler)
      client:request(method, vim.lsp.util.make_position_params(0, client.offset_encoding), handler, ev.buf)
    end
    vim.keymap.set("n", "<leader>rd", function()
      request("experimental/externalDocs", function(_, url)
        -- a URL, or { web, local } from a server that knows of local docs
        if url then vim.ui.open(type(url) == "table" and (url["local"] or url.web) or url) end
      end)
    end, { buffer = ev.buf, desc = "Rust: open docs for symbol" })
    vim.keymap.set("n", "<leader>rm", function()
      request("rust-analyzer/expandMacro", function(_, result)
        if result then
          vim.lsp.util.open_floating_preview(vim.split(result.expansion, "\n"), "rust", { border = "rounded" })
        end
      end)
    end, { buffer = ev.buf, desc = "Rust: expand macro" })
  end,
})

vim.lsp.config("hls", {
  -- gated like rust-analyzer: runs cabal/stack Setup.hs, Template Haskell and
  -- hie.yaml bios programs. Ready for when "hls" is enabled below.
  root_dir = trust.guard({
    name = "hls",
    bins = { "haskell-language-server-wrapper", "haskell-language-server" },
    risk = "hls will run cabal/stack, Template Haskell and hie.yaml bios programs",
    library_dirs = function()
      local home = vim.uv.os_homedir()
      local cabal = vim.env.CABAL_DIR or home .. "/.cabal"
      return {
        cabal .. "/packages",
        cabal .. "/store",
        vim.env.STACK_ROOT or home .. "/.stack",
        (vim.env.GHCUP_INSTALL_BASE_PREFIX or home) .. "/.ghcup",
      }
    end,
    detect = function(fname)
      -- files only: ghcup's ~/.cabal directory would otherwise match %.cabal$
      local project = vim.fs.root(fname, function(name, path)
        if name == "hie.yaml" or name == "stack.yaml" or name == "cabal.project" or name == "package.yaml"
          or name:match("%.cabal$") ~= nil then
          local st = vim.uv.fs_stat(path .. "/" .. name)
          return st ~= nil and st.type == "file"
        end
        return false
      end)
      local folder = project or vim.fs.root(fname, { ".jj", ".git" }) or vim.fs.dirname(fname)
      return folder, project or vim.fs.dirname(fname)
    end,
  }),
})

-- hls lenses show the inferred signature above unannotated bindings; grx
-- (nvim's default codelens.run map) inserts it
vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("hls", { clear = true }),
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not client or client.name ~= "hls" then return end
    vim.lsp.codelens.enable(true, { bufnr = ev.buf })
  end,
})

vim.lsp.config("texlab", {
  filetypes = { "rnoweb", "tex", "plaintex", "bib" },
})

vim.lsp.config("tinymist", {
  filetypes = { "typst" },
  settings = {
    formatterMode = "typstyle",
    exportPdf = "onSave",
    semanticTokens = "disable"
  }
})

vim.lsp.enable({
  "air",
  "jarl",
  -- "hls", -- paused; already gated via core.trust above when re-enabled
  "lua_ls",
  "rust_analyzer",
  "texlab",
  "tinymist",
  "ty",
  "ruff",
})

-- Format on save, for the servers whose output is the project's formatter.
-- Everything else stays manual on <leader>lf.
local format_on_save = { rust_analyzer = true, ruff = true, air = true, tinymist = true }
local format_group = vim.api.nvim_create_augroup("format_on_save", { clear = true })
vim.api.nvim_create_autocmd("LspAttach", {
  group = format_group,
  callback = function(ev)
    local client = vim.lsp.get_client_by_id(ev.data.client_id)
    if not (client and format_on_save[client.name]) then return end
    -- one per buffer: a restarted server replaces its predecessor's
    vim.api.nvim_clear_autocmds({ group = format_group, buffer = ev.buf })
    vim.api.nvim_create_autocmd("BufWritePre", {
      group = format_group,
      buffer = ev.buf,
      callback = function()
        if vim.g.disable_autoformat or vim.b[ev.buf].disable_autoformat then return end
        -- format() complains when the client has gone; just skip then
        if vim.lsp.buf_is_attached(ev.buf, client.id) then
          vim.lsp.buf.format({ bufnr = ev.buf, id = client.id, timeout_ms = 1000 })
        end
      end,
    })
  end,
})

vim.diagnostic.config({
  -- no `format`: supplying one deepcopies every diagnostic on each redraw,
  -- and the default already renders `message`
  virtual_text = { virt_text_pos = "eol_right_align" },
  underline = true,
  float = { border = "rounded", source = "if_many" },
})

-- Diagnostic virtual text is coloured by the patroclus colorscheme.

vim.opt.undofile = true
vim.opt.swapfile = false
vim.opt.writebackup = false

-- first column past the 128 line width air and ruff format to
vim.opt.colorcolumn = "129"
vim.opt.showmatch = true
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.scrolloff = 8
vim.opt.signcolumn = "yes"
vim.opt.spell = true
vim.opt.spelllang = "en_gb"
vim.opt.spellsuggest = "best"
vim.opt.pumheight = 10
-- :s also lists every line it will change in a split, off-screen ones too
vim.opt.inccommand = "split"

vim.opt.expandtab = true
vim.opt.tabstop = 2
vim.opt.shiftwidth = 2
vim.opt.updatetime = 250
vim.opt.autoread = true
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "TermLeave" }, {
  group = vim.api.nvim_create_augroup("autoread", { clear = true }),
  callback = function()
    -- :checktime is E11 in the command-line window (q:)
    if vim.fn.getcmdwintype() == "" then vim.cmd.checktime() end
  end,
})

-- Briefly highlight yanked text
vim.api.nvim_create_autocmd("TextYankPost", {
  group = vim.api.nvim_create_augroup("highlight_yank", { clear = true }),
  callback = function() vim.hl.on_yank() end,
})

-- :q in the last real window would leave the explorer sidebar behind, and
-- closing that hits E444, which snacks dodges with a :vsplit that brings the
-- buffer back. Close the sidebar first so :q quits.
vim.api.nvim_create_autocmd("QuitPre", {
  group = vim.api.nvim_create_augroup("sidebar_quit", { clear = true }),
  callback = function()
    local cur = vim.api.nvim_get_current_win()
    if vim.api.nvim_win_get_config(cur).relative ~= "" then return end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if win ~= cur and vim.api.nvim_win_get_config(win).relative == "" and not vim.w[win].snacks_layout then
        return -- another real window remains, so :q only closes this one
      end
    end
    for _, picker in ipairs(Snacks.picker.get()) do
      picker.layout:close() -- picker:close() runs too late, after :q has finished
    end
  end,
})

vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.wrap = false

vim.opt.foldmethod = "expr"
vim.opt.foldexpr = "v:lua.vim.treesitter.foldexpr()"
vim.opt.foldenable = false
vim.opt.foldnestmax = 4

-- patroclus: generated from ~/dev/patroclus/design.yaml, so the editor,
-- the statusline and the terminal all read from one palette.
vim.cmd.colorscheme("patroclus")

-- Neovim 0.12 built-ins: redesigned cmdline/message/pager UI and :DiffTool
require("vim._core.ui2").enable()
vim.cmd.packadd("nvim.difftool")

-- core functionality
require("core.keybinds")
require("core.linenumbers")
require("core.filetypes")
