-- Jujutsu pickers for snacks.picker, falling back to git_* outside .jj repos.
--
-- Finders omit --ignore-working-copy so opening a picker snapshots freshly
-- saved buffer edits once asynchronously; previewers pass --ignore-working-copy
-- so scrolling through revisions or files never re-scans the working tree.
local M = {}

local LOG_TPL = table.concat({
  "change_id.shortest()",
  "change_id.short(8)",
  "commit_id.short(12)",
  'if(current_working_copy, "@", if(immutable, "◆", "○"))',
  'concat(if(empty, "E", ""), if(conflict, "C", ""), if(divergent, "D", ""))',
  'bookmarks.map(|b| b.name()).join(", ")',
  "committer.timestamp().ago()",
  "author.name()",
  "description.first_line()",
}, ' ++ "\\x1f" ++ ') .. ' ++ "\\n"'

local STATUS_TPL = table.concat({
  'self.conflicted_files().map(|f| concat("conflict\\x1f\\x1f", f.path().display(), "\\n")).join("")',
  'self.diff().files().map(|f| concat(f.status(), "\\x1f", f.source().path().display(), "\\x1f", f.target().path().display(), "\\n")).join("")',
}, " ++ ")

local STATUS_CODE = {
  conflict = "UU",
  modified = " M",
  added = " A",
  removed = " D",
  renamed = " R",
  copied = " C",
}

function M.root(buf)
  if vim.fn.executable("jj") == 0 then return nil end
  buf = buf or 0
  local path = vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) or ""
  return vim.fs.root(path ~= "" and path or (vim.uv.cwd() or "."), ".jj")
end

local function fileset(relpath)
  return ("root-file:%q"):format(relpath)
end

local function notify_changed()
  vim.schedule(function()
    if vim.fn.getcmdwintype() == "" then vim.cmd.checktime() end
    vim.api.nvim_exec_autocmds("User", { pattern = "JjChanged", modeline = false })
  end)
end

-- Fire JjChanged only after the finder's jj process has finished snapshotting @
local function after_snapshot(finder)
  return function(cb)
    finder(cb)
    notify_changed()
  end
end

local function run_jj(args, cwd, on_ok)
  local cmd = vim.list_extend({ "jj", "--no-pager", "--color=never" }, args)
  vim.system(cmd, { cwd = cwd, text = true }, vim.schedule_wrap(function(res)
    if res.code ~= 0 then
      local err = vim.trim((res.stderr or "") ~= "" and res.stderr or (res.stdout or "jj failed"))
      Snacks.notify.error(err, { title = "jj" })
      return
    end
    notify_changed()
    if on_ok then on_ok(res) end
  end))
end

local function item_filesets(items)
  local paths, seen = {}, {}
  local function push(p)
    if p and p ~= "" and not seen[p] then
      seen[p] = true
      paths[#paths + 1] = fileset(p)
    end
  end
  for _, item in ipairs(items) do
    -- Include both sides of a rename so restore/squash moves the whole rename
    push(item.rename)
    push(item.file)
  end
  return paths
end

local function format_log(item, picker)
  local a = Snacks.picker.util.align
  local ret = {}

  local node_hl = item.node == "@" and "SnacksPickerGitBranchCurrent"
    or item.immutable and "SnacksPickerDimmed"
    or "SnacksPickerGitCommit"
  ret[#ret + 1] = { a(item.node, 2), node_hl }

  -- Highlight the shortest unique change-id prefix, matching `jj log` in a tty
  local prefix = item.prefix
  local rest = item.change_id:sub(1, #prefix) == prefix and item.change_id:sub(#prefix + 1) or ""
  local pad = math.max(0, 8 - vim.api.nvim_strwidth(prefix .. rest))
  ret[#ret + 1] = { prefix, "SnacksPickerGitCommit" }
  if rest ~= "" then
    ret[#ret + 1] = { rest, "SnacksPickerDimmed" }
  end
  ret[#ret + 1] = { (" "):rep(pad + 1) }

  ret[#ret + 1] = { a(item.date, 14, { truncate = true }), "SnacksPickerGitDate" }
  ret[#ret + 1] = { " " }

  if item.bookmarks ~= "" then
    ret[#ret + 1] = { "[" .. item.bookmarks .. "] ", "SnacksPickerGitBranch" }
  end
  if item.conflict then
    ret[#ret + 1] = { "conflict! ", "DiagnosticError" }
  end
  if item.divergent then
    ret[#ret + 1] = { "divergent ", "DiagnosticWarn" }
  end
  if item.empty then
    ret[#ret + 1] = { "(empty) ", "SnacksPickerDimmed" }
  end

  if item.msg ~= "" then
    Snacks.picker.highlight.extend(ret, Snacks.picker.format.commit_message(item, picker))
  else
    ret[#ret + 1] = { "(no description set)", "SnacksPickerComment" }
  end

  if item.author ~= "" then
    ret[#ret + 1] = { " <" .. item.author .. ">", "SnacksPickerGitAuthor" }
  end
  return ret
end

---@param opts? { current_file?: boolean, stack_only?: boolean }
function M.log(opts)
  opts = opts or {}
  local root = M.root(0)
  if not root then
    return opts.current_file and Snacks.picker.git_log_file() or Snacks.picker.git_log()
  end

  local file
  if opts.current_file then
    local bufname = vim.api.nvim_buf_get_name(0)
    local real_root = vim.uv.fs_realpath(root) or root
    local real_buf = bufname ~= "" and (vim.uv.fs_realpath(bufname) or bufname) or nil
    file = real_buf and vim.fs.relpath(real_root, real_buf) or nil
    if not file then
      Snacks.notify.warn("Current buffer is not a tracked path inside the jj repo", { title = "jj" })
      return
    end
  end

  Snacks.picker.pick({
    title = file and ("jj log (" .. file .. ")") or "jj log",
    cwd = root,
    jj_stack_only = opts.stack_only or false,
    finder = function(_, ctx)
      local args = { "--no-pager", "log", "--no-graph", "--color=never", "-T", LOG_TPL }
      if not ctx.picker.opts.jj_stack_only then
        vim.list_extend(args, { "-r", "all()", "-n", "500" })
      end
      if file then
        vim.list_extend(args, { "--", fileset(file) })
      end
      return after_snapshot(require("snacks.picker.source.proc").proc(ctx:opts({
        cmd = "jj",
        cwd = root,
        args = args,
        transform = function(item)
          local parts = vim.split(item.text, "\31", { plain = true })
          if #parts < 9 then return false end
          local flags = parts[5]
          item.cwd = root
          item.prefix = parts[1]
          item.change_id = parts[2]
          item.commit = parts[3]
          item.node = parts[4]
          item.immutable = item.node == "◆"
          item.empty = flags:find("E", 1, true) ~= nil
          item.conflict = flags:find("C", 1, true) ~= nil
          item.divergent = flags:find("D", 1, true) ~= nil
          item.bookmarks = parts[6]
          item.date = parts[7]
          item.author = parts[8]
          item.msg = parts[9]
          item.rev = item.divergent and item.commit or item.change_id
          item.file = file
          item.text = table.concat({ item.change_id, item.bookmarks, item.msg, item.author, item.commit }, " ")
        end,
      }), ctx))
    end,
    format = format_log,
    preview = function(ctx)
      local cmd = {
        "jj", "--no-pager", "log", "--ignore-working-copy", "--no-graph", "--color=never",
        "-r", ctx.item.commit, "-p", "--git", "-T", "builtin_log_detailed",
      }
      if ctx.item.file then
        vim.list_extend(cmd, { "--", fileset(ctx.item.file) })
      end
      Snacks.picker.preview.cmd(cmd, ctx, { ft = "git" })
    end,
    -- Non-destructive <CR>: inspect the revision's changed hunks and jump to files
    confirm = function(picker, item)
      if not item then return end
      if item.empty then
        Snacks.notify.info(("Change %s is empty"):format(item.change_id), { title = "jj" })
        return
      end
      picker:close()
      M.diff({
        cwd = root,
        rev = item.commit,
        file = item.file,
        title = ("jj diff %s"):format(item.change_id),
      })
    end,
    actions = {
      jj_toggle_revset = function(picker)
        picker.opts.jj_stack_only = not picker.opts.jj_stack_only
        picker.title = (file and ("jj log (" .. file .. ")") or "jj log")
          .. (picker.opts.jj_stack_only and " [stack]" or "")
        picker:update_titles()
        picker:find()
      end,
      jj_new = function(picker, item)
        if not item then return end
        picker:close()
        run_jj({ "new", item.commit }, root, function()
          Snacks.notify(("Created new change on %s"):format(item.change_id), { title = "jj" })
        end)
      end,
      jj_edit = function(picker, item)
        if not item then return end
        if item.immutable then
          Snacks.notify.warn(("Change %s is immutable; use <C-n> for jj new"):format(item.change_id), { title = "jj" })
          return
        end
        picker:close()
        run_jj({ "edit", item.rev }, root, function()
          Snacks.notify(("Editing %s"):format(item.change_id), { title = "jj" })
        end)
      end,
      jj_describe = function(picker, item)
        if not item then return end
        if item.immutable then
          Snacks.notify.warn(("Change %s is immutable"):format(item.change_id), { title = "jj" })
          return
        end
        Snacks.input({
          prompt = ("Describe %s"):format(item.change_id),
          default = item.msg,
        }, function(value)
          if value == nil then return end
          run_jj({ "describe", "-m", value, item.rev }, root, function()
            if not picker.closed then picker:find() end
          end)
        end)
      end,
      jj_describe_editor = function(picker, item)
        if not item then return end
        if item.immutable then
          Snacks.notify.warn(("Change %s is immutable"):format(item.change_id), { title = "jj" })
          return
        end
        Snacks.terminal.open({ "jj", "describe", item.rev }, {
          cwd = root,
          win = {
            position = "float",
            on_close = function()
              notify_changed()
              if not picker.closed then picker:find() end
            end,
          },
        })
      end,
      jj_yank = function(_, item)
        if not item then return end
        vim.fn.setreg("+", item.change_id)
        Snacks.notify(("Copied change ID %s"):format(item.change_id), { title = "jj" })
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-e>"] = { "jj_edit", mode = { "n", "i" }, desc = "jj edit change" },
          ["<c-n>"] = { "jj_new", mode = { "n", "i" }, desc = "jj new on change" },
          ["<c-d>"] = { "jj_describe", mode = { "n", "i" }, desc = "jj describe (inline)" },
          ["<a-d>"] = { "jj_describe_editor", mode = { "n", "i" }, desc = "jj describe ($EDITOR)" },
          ["<c-g>"] = { "jj_toggle_revset", mode = { "n", "i" }, desc = "Toggle stack / all()" },
          ["<c-y>"] = { "jj_yank", mode = { "n", "i" }, desc = "Yank change ID" },
        },
      },
      list = {
        keys = {
          ["y"] = { "jj_yank", desc = "Yank change ID" },
        },
      },
    },
  })
end

function M.status()
  local root = M.root(0)
  if not root then return Snacks.picker.git_status() end

  Snacks.picker.pick({
    title = "jj status (@)",
    cwd = root,
    finder = function(_, ctx)
      local seen = {}
      return after_snapshot(require("snacks.picker.source.proc").proc(ctx:opts({
        cmd = "jj",
        cwd = root,
        args = { "--no-pager", "log", "--no-graph", "--color=never", "-r", "@", "-T", STATUS_TPL },
        transform = function(item)
          local kind, source, target = item.text:match("^([^\31]*)\31([^\31]*)\31(.*)$")
          local status = kind and STATUS_CODE[kind]
          if not status or target == "" or seen[target] then return false end
          seen[target] = true
          item.cwd = root
          item.status = status
          item.file = target
          if (kind == "renamed" or kind == "copied") and source ~= "" and source ~= target then
            item.rename = source
          end
        end,
      }), ctx))
    end,
    format = "git_status",
    preview = function(ctx)
      if ctx.item.status == " A" then
        Snacks.picker.preview.file(ctx)
      else
        Snacks.picker.preview.cmd({
          "jj", "--no-pager", "diff", "--ignore-working-copy", "--git", "--color=never",
          "--", fileset(ctx.item.file),
        }, ctx, { ft = "diff" })
      end
    end,
    actions = {
      jj_restore = function(picker)
        local items = picker:selected({ fallback = true })
        if #items == 0 then return end
        local msg = #items == 1 and ("Restore `%s` in @?"):format(items[1].file)
          or ("Restore %d files in @?"):format(#items)
        Snacks.picker.util.confirm(msg, function()
          local args = vim.list_extend({ "restore", "--" }, item_filesets(items))
          run_jj(args, root, function()
            if not picker.closed then picker:find() end
          end)
        end)
      end,
      jj_squash = function(picker)
        local items = picker:selected({ fallback = true })
        if #items == 0 then return end
        local args = vim.list_extend({ "squash", "--" }, item_filesets(items))
        run_jj(args, root, function()
          Snacks.notify(("Squashed %d file(s) into @-"):format(#items), { title = "jj" })
          if not picker.closed then picker:find() end
        end)
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-r>"] = { "jj_restore", mode = { "n", "i" }, nowait = true, desc = "jj restore file(s)" },
          ["<c-s>"] = { "jj_squash", mode = { "n", "i" }, desc = "jj squash file(s) into @-" },
        },
      },
    },
  })
end

---@param opts? { cwd?: string, rev?: string, file?: string, title?: string }
function M.diff(opts)
  opts = opts or {}
  local root = opts.cwd or M.root(0)
  if not root then return Snacks.picker.git_diff() end

  local rev = opts.rev or "@"
  Snacks.picker.pick({
    title = opts.title or ("jj diff (" .. rev .. ")"),
    cwd = root,
    finder = function(_, ctx)
      local args = { "--no-pager", "diff", "--git", "--color=never", "-r", rev }
      if opts.rev then
        -- Historical revision: no working-copy snapshot needed
        table.insert(args, 3, "--ignore-working-copy")
      end
      if opts.file then
        vim.list_extend(args, { "--", fileset(opts.file) })
      end
      local finder = require("snacks.picker.source.diff").diff(ctx:opts({
        cmd = "jj",
        cwd = root,
        args = args,
        group = false,
      }), ctx)
      return opts.rev and finder or after_snapshot(finder)
    end,
    format = "git_status",
    preview = "diff",
    matcher = { sort_empty = true },
    sort = { fields = { "score:desc", "file", "idx" } },
  })
end

return M
