-- Generic workspace trust gate for language servers and tools that execute
-- project-controlled code (build scripts, proc macros, cargo rustc-wrappers,
-- cabal/stack Setup.hs, Template Haskell, hie.yaml bios programs).
--
-- Pre-trust root detection (`spec.detect`) must only inspect the filesystem;
-- any tool invocation (`cargo metadata`, server startup) waits until trust is
-- granted, either permanently (one canonical path per line in stdpath("state"))
-- or for the current Neovim session.
local M = {}

local trust_file = vim.fn.stdpath("state") .. "/trusted"
local default_folders = {
  "~/dotfiles",
  "~/dev",
}

local session_trusted = {} -- folder -> true (this session only)
local refused = {}         -- folder -> true (answered "Not this session")
local waiting = {}         -- folder -> { labels = {}, risks = {}, starts = {} }
local gated_servers = {}   -- lsp client name -> spec

local function canon(path)
  local norm = vim.fs.normalize(path)
  return vim.uv.fs_realpath(norm) or norm
end

local function read_saved()
  if not vim.uv.fs_stat(trust_file) then return {} end
  local out, seen = {}, {}
  for _, line in ipairs(vim.fn.readfile(trust_file)) do
    line = vim.trim(line)
    if line ~= "" then
      local c = canon(line)
      if not seen[c] then
        seen[c] = true
        out[#out + 1] = c
      end
    end
  end
  return out
end

local function write_saved(folders)
  vim.fn.mkdir(vim.fn.stdpath("state"), "p")
  vim.fn.writefile(folders, trust_file)
end

local function save_permanent(folder)
  folder = canon(folder)
  local saved = read_saved()
  if not vim.tbl_contains(saved, folder) then
    saved[#saved + 1] = folder
    write_saved(saved)
  end
  session_trusted[folder] = nil
  refused[folder] = nil
end

function M.is_trusted(dir)
  dir = canon(dir)
  for folder in pairs(session_trusted) do
    if vim.fs.relpath(folder, dir) then return true end
  end
  for _, raw in ipairs(default_folders) do
    local real = vim.uv.fs_realpath(vim.fs.normalize(raw))
    if real and vim.fs.relpath(real, dir) then return true end
  end
  for _, folder in ipairs(read_saved()) do
    if vim.fs.relpath(folder, dir) then return true end
  end
  return false
end

local function attach_open_buffers(folder)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" and vim.fs.relpath(folder, canon(name)) then
        pcall(vim.api.nvim_exec_autocmds, "FileType", { group = "nvim.lsp.enable", buffer = buf })
      end
    end
  end
end

local function stop_clients_under(folder)
  for name in pairs(gated_servers) do
    for _, client in ipairs(vim.lsp.get_clients({ name = name })) do
      local root = client.config.root_dir and canon(client.config.root_dir)
      if root and vim.fs.relpath(folder, root) and not M.is_trusted(root) then
        client:stop()
      end
    end
  end
end

local function ask(folder)
  local entry = waiting[folder]
  if not entry then return end
  local names = table.concat(entry.labels, ", ")
  local risks = table.concat(entry.risks, "; ")
  Snacks.picker.select({
    ("Trust permanently: %s"):format(risks),
    "Trust for this session only",
    "Not this session",
  }, {
    prompt = ("Start %s in %s?"):format(names, vim.fn.fnamemodify(folder, ":~")),
  }, function(_, idx)
    local cur = waiting[folder]
    waiting[folder] = nil
    -- Escape decides nothing: the next buffer from the folder asks again
    if idx == 3 then
      refused[folder] = true
      return
    end
    if idx ~= 1 and idx ~= 2 then return end
    if idx == 1 then
      save_permanent(folder)
    else
      session_trusted[folder] = true
      refused[folder] = nil
    end
    for _, start in ipairs(cur and cur.starts or {}) do start() end
  end)
end

--- Gate an arbitrary callback behind workspace trust for `folder`.
---@param folder string
---@param opts { name: string, risk?: string }
---@param on_trusted fun()
function M.check(folder, opts, on_trusted)
  folder = canon(folder)
  if M.is_trusted(folder) then return on_trusted() end
  if refused[folder] then return end

  local entry = waiting[folder]
  local risk = opts.risk or ("runs project-controlled code for " .. opts.name)
  if entry then
    if not vim.tbl_contains(entry.labels, opts.name) then
      entry.labels[#entry.labels + 1] = opts.name
    end
    if not vim.tbl_contains(entry.risks, risk) then
      entry.risks[#entry.risks + 1] = risk
    end
    entry.starts[#entry.starts + 1] = on_trusted
    return
  end

  waiting[folder] = {
    labels = { opts.name },
    risks = { risk },
    starts = { on_trusted },
  }
  -- out of the FileType autocmd this runs in, so the picker can take focus
  vim.schedule(function() ask(folder) end)
end

local function has_any_bin(bins)
  if not bins or #bins == 0 then return true end
  for _, bin in ipairs(bins) do
    if vim.fn.executable(bin) == 1 then return true end
  end
  return false
end

local function library_root(client_name, library_dirs, fname)
  if not library_dirs then return nil end
  local dirs = type(library_dirs) == "function" and library_dirs() or library_dirs
  for _, dir in ipairs(dirs) do
    local norm = vim.uv.fs_realpath(vim.fs.normalize(dir))
    if norm and vim.fs.relpath(norm, fname) then
      local clients = vim.lsp.get_clients({ name = client_name })
      return clients[#clients] and clients[#clients].config.root_dir
    end
  end
end

---@class core.trust.Spec
---@field name string LSP server name
---@field risk string Explanation shown in the trust prompt
---@field bins? string[] Required executables; skips silently when none are installed
---@field library_dirs? string[]|fun():string[] Dependency/stdlib dirs that join an active client without prompting
---@field detect fun(fname: string): (string, any) Pure filesystem root lookup (no subprocesses)
---@field resolve? fun(fname: string, folder: string, ctx: any, on_dir: fun(root?: string)) Post-trust root resolver

--- Build a `vim.lsp.config` `root_dir` function gated by workspace trust.
---@param spec core.trust.Spec
function M.guard(spec)
  gated_servers[spec.name] = spec
  return function(bufnr, on_dir)
    if not has_any_bin(spec.bins) then return end
    local fname = vim.api.nvim_buf_get_name(bufnr)
    if fname == "" then return end
    fname = canon(fname)

    local lib = library_root(spec.name, spec.library_dirs, fname)
    if lib then return on_dir(lib) end

    local folder, ctx = spec.detect(fname)
    if not folder then return end
    folder = canon(folder)

    M.check(folder, spec, function()
      if spec.resolve then
        spec.resolve(fname, folder, ctx, on_dir)
      else
        on_dir(ctx or folder)
      end
    end)
  end
end

local function current_candidate_folder()
  local bufname = vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) or ""
  local start = bufname ~= "" and canon(bufname) or canon(vim.uv.cwd() or ".")
  for _, spec in pairs(gated_servers) do
    if bufname ~= "" then
      local ft = vim.bo.filetype
      local cfg = vim.lsp.config[spec.name]
      if cfg and cfg.filetypes and vim.tbl_contains(cfg.filetypes, ft) then
        local folder = spec.detect(start)
        if folder then return canon(folder) end
      end
    end
  end
  return canon(vim.fs.root(start, function(name, path)
    if name == "Cargo.toml" or name == "rust-project.json"
      or name == "hie.yaml" or name == "stack.yaml" or name == "cabal.project" or name == "package.yaml"
      or name == ".jj" or name == ".git" then
      return true
    end
    if name:match("%.cabal$") then
      local st = vim.uv.fs_stat(path .. "/" .. name)
      return st ~= nil and st.type == "file"
    end
    return false
  end) or (bufname ~= "" and vim.fs.dirname(start) or start))
end

local KIND_HL = {
  untrusted = "DiagnosticWarn",
  session = "SnacksPickerGitBranch",
  saved = "DiagnosticOk",
  default = "SnacksPickerDimmed",
}

function M.manage()
  Snacks.picker.pick({
    title = "Workspace Trust",
    layout = { preset = "select", layout = { max_width = 80 } },
    finder = function()
      local items, seen = {}, {}
      local cur = current_candidate_folder()
      if cur and not M.is_trusted(cur) then
        seen[cur] = true
        items[#items + 1] = {
          kind = "untrusted",
          folder = cur,
          current = true,
          refused = refused[cur] or false,
          text = "untrusted " .. vim.fn.fnamemodify(cur, ":~"),
        }
      end
      local session_list = vim.tbl_keys(session_trusted)
      table.sort(session_list)
      for _, folder in ipairs(session_list) do
        if not seen[folder] then
          seen[folder] = true
          items[#items + 1] = {
            kind = "session",
            folder = folder,
            current = folder == cur,
            text = "session " .. vim.fn.fnamemodify(folder, ":~"),
          }
        end
      end
      for _, folder in ipairs(read_saved()) do
        if not seen[folder] then
          seen[folder] = true
          items[#items + 1] = {
            kind = "saved",
            folder = folder,
            current = folder == cur,
            text = "saved " .. vim.fn.fnamemodify(folder, ":~"),
          }
        end
      end
      for _, raw in ipairs(default_folders) do
        local folder = canon(raw)
        if not seen[folder] then
          seen[folder] = true
          items[#items + 1] = {
            kind = "default",
            folder = folder,
            current = folder == cur,
            text = "default " .. vim.fn.fnamemodify(raw, ":~"),
          }
        end
      end
      return items
    end,
    format = function(item)
      local a = Snacks.picker.util.align
      local ret = {
        { a("[" .. item.kind .. "]", 12), KIND_HL[item.kind] or "Normal" },
        { " " },
        { vim.fn.fnamemodify(item.folder, ":~"), item.kind == "default" and "SnacksPickerDimmed" or "SnacksPickerFile" },
      }
      if item.current then
        ret[#ret + 1] = { " (current)", "SnacksPickerComment" }
      end
      if item.refused then
        ret[#ret + 1] = { " [refused]", "DiagnosticError" }
      end
      return ret
    end,
    confirm = function(picker, item)
      if not item then return end
      if item.kind == "untrusted" then
        save_permanent(item.folder)
        attach_open_buffers(item.folder)
        Snacks.notify(("Trusted %s permanently"):format(vim.fn.fnamemodify(item.folder, ":~")), { title = "Trust" })
        picker:find()
      elseif item.kind == "session" then
        session_trusted[item.folder] = nil
        refused[item.folder] = true
        stop_clients_under(item.folder)
        Snacks.notify(("Revoked session trust for %s"):format(vim.fn.fnamemodify(item.folder, ":~")), { title = "Trust" })
        picker:find()
      elseif item.kind == "saved" then
        local short = vim.fn.fnamemodify(item.folder, ":~")
        Snacks.picker.util.confirm(("Revoke trust for `%s`?"):format(short), function()
          local kept = vim.tbl_filter(function(f) return f ~= item.folder end, read_saved())
          write_saved(kept)
          refused[item.folder] = true
          stop_clients_under(item.folder)
          Snacks.notify(("Revoked trust for %s"):format(short), { title = "Trust" })
          if not picker.closed then picker:find() end
        end)
      else
        Snacks.notify.info("Default folders are configured in lua/core/trust.lua", { title = "Trust" })
      end
    end,
    actions = {
      trust_session = function(picker, item)
        if not item then return end
        if item.kind ~= "untrusted" then
          Snacks.notify.info("Already trusted", { title = "Trust" })
          return
        end
        session_trusted[item.folder] = true
        refused[item.folder] = nil
        attach_open_buffers(item.folder)
        Snacks.notify(("Trusted %s for this session"):format(vim.fn.fnamemodify(item.folder, ":~")), { title = "Trust" })
        picker:find()
      end,
      trust_promote = function(picker, item)
        if not item or item.kind ~= "session" then return end
        save_permanent(item.folder)
        Snacks.notify(("Saved %s permanently"):format(vim.fn.fnamemodify(item.folder, ":~")), { title = "Trust" })
        picker:find()
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-s>"] = { "trust_session", mode = { "n", "i" }, desc = "Trust for this session" },
          ["<c-p>"] = { "trust_promote", mode = { "n", "i" }, desc = "Promote session trust to permanent" },
          ["<c-x>"] = { "confirm", mode = { "n", "i" }, desc = "Revoke / toggle trust" },
        },
      },
      list = {
        keys = {
          ["d"] = { "confirm", desc = "Revoke trust" },
          ["s"] = { "trust_session", desc = "Trust for this session" },
          ["p"] = { "trust_promote", desc = "Promote to permanent" },
        },
      },
    },
  })
end

return M
