--- Agent-agnostic filesystem & buffer watcher provider for confer-nvim.
--- Enables full inline diff review for Pi, Claude Code, Codex, Aider, external terminals,
--- and non-git directories without requiring any agent-specific server API.

local Config = require("confer.config")
local Store = require("confer.store")
local Util = require("confer.util")

local M = {}

local uv = vim.uv or vim.loop

---@type boolean
local running = false
---@type integer?
local augroup = nil
---@type table<string, uv.uv_fs_event_t>
local watches = {}

--- Timestamps (ms) of Neovim's own buffer writes so saving manually never triggers a false external diff.
---@type table<string, integer>
local self_writes = {}

--- Pre-reload buffer contents captured in `FileChangedShellPre` before Neovim reloads from disk.
---@type table<string, string[]>
local pre_reload_lines = {}

--- Pre-existing dirty files in git when Confer started (avoid flooding old uncommitted changes).
---@type table<string, boolean>
local initial_git_dirty = {}

---@type fun()?
local on_reload_cb = nil

local SELF_WRITE_GRACE_MS = 600

local function now_ms()
  return math.floor(uv.hrtime() / 1e6)
end

---@param abs_path string
---@return boolean
local function is_recent_self_write(abs_path)
  local ts = self_writes[abs_path]
  if not ts then
    return false
  end
  if (now_ms() - ts) < SELF_WRITE_GRACE_MS then
    return true
  end
  -- Opportunistically prune expired self-write timestamp
  self_writes[abs_path] = nil
  return false
end

---@param dir string
---@return boolean
local function is_ignored_dir(dir)
  local base = vim.fs.basename(dir)
  for _, name in ipairs(Config.get().providers.fs.ignore_dirs or {}) do
    if base == name then
      return true
    end
  end
  return false
end

--- Fetch baseline lines for `abs_path` from `git show HEAD:<rel>` asynchronously.
---@param abs_path string
---@param cb fun(lines?: string[], status?: "modified"|"added")
local function fetch_git_head_lines(abs_path, cb)
  if not Config.get().providers.fs.git_fallback then
    cb(nil, nil)
    return
  end
  local git_root = vim.fs.root(abs_path, ".git")
  if not git_root then
    cb(nil, nil)
    return
  end
  local rel = Util.rel_path(abs_path, git_root)
  vim.system({ "git", "-C", git_root, "show", "HEAD:" .. rel }, { text = true }, function(res)
    vim.schedule(function()
      if res.code == 0 then
        cb(Util.str_to_lines(res.stdout or ""), "modified")
      else
        -- Untracked / newly added file
        cb({}, "added")
      end
    end)
  end)
end

--- Process a detected external modification to `abs_path`.
---@param abs_path string
local function handle_external_change(abs_path)
  if not running or abs_path == "" or is_recent_self_write(abs_path) then
    return
  end

  local buf = Util.find_buf_by_path(abs_path)
  local stat = uv.fs_stat(abs_path)

  -- Ignore directories or temporary swap/lock files
  local base = vim.fs.basename(abs_path)
  if base:match("%.sw[a-z]$") or base:match("~$") or base:match("^%.#") or base == "4913" then
    return
  end
  if stat and stat.type ~= "file" then
    return
  end

  -- Reload loaded unmodified buffers before computing diff
  if buf and Config.get().auto_reload then
    if not vim.bo[buf].modified and stat then
      -- Only capture pre-reload lines if we have no clean snapshot yet
      if not Store.get_snapshot(abs_path) and not pre_reload_lines[abs_path] then
        pre_reload_lines[abs_path] = Util.buf_get_lines(buf)
      end
      pcall(vim.cmd, "silent! checktime " .. buf)
    end
  end

  local existing = Store.get(abs_path)
  local current = stat and Store.get_current_lines(abs_path) or {}
  local status = stat and "modified" or "deleted"

  -- Already pending in Store -> recompute against original unaccepted baseline
  if existing and not existing.accepted then
    Store.upsert_change({
      path = abs_path,
      current = current,
      status = status,
      source = existing.source or "fs",
    })
    pre_reload_lines[abs_path] = nil
    if on_reload_cb then
      pcall(on_reload_cb)
    end
    return
  end

  -- Resolve baseline: cached clean snapshot first (immune to Sidekick reloading before us),
  -- then pre-reload capture, then git HEAD fallback for unopened files.
  local baseline = Store.get_snapshot(abs_path) or pre_reload_lines[abs_path]
  pre_reload_lines[abs_path] = nil

  if baseline then
    if not Util.lines_equal(baseline, current) or status == "deleted" then
      Store.upsert_change({
        path = abs_path,
        baseline = baseline,
        current = current,
        status = status,
        source = "fs",
      })
      if on_reload_cb then
        pcall(on_reload_cb)
      end
    end
    return
  end

  -- For files not open in Neovim yet (e.g. Pi edited a sibling file), use git HEAD if available
  if stat and not initial_git_dirty[abs_path] then
    fetch_git_head_lines(abs_path, function(head_lines, git_status)
      if not running or not head_lines then
        return
      end
      local fresh_current = Store.get_current_lines(abs_path, git_status)
      if not Util.lines_equal(head_lines, fresh_current) then
        Store.upsert_change({
          path = abs_path,
          baseline = head_lines,
          current = fresh_current,
          status = git_status or "modified",
          source = "fs",
        })
        if on_reload_cb then
          pcall(on_reload_cb)
        end
      end
    end)
  end
end

--- Pending paths queued by libuv fs_event callbacks, flushed on debounce.
---@type table<string, boolean>
local pending_paths = {}

local flush_pending = Util.debounce(function()
  local batch = pending_paths
  pending_paths = {}
  for raw_path in pairs(batch) do
    local norm = Util.normalize_path(raw_path)
    if norm ~= "" then
      handle_external_change(norm)
    end
  end
end, 120)

--- Start watching a directory for external file changes.
---@param dir string
local function watch_dir(dir)
  local norm = Util.normalize_path(dir)
  if norm == "" or watches[norm] or is_ignored_dir(norm) then
    return
  end
  local stat = uv.fs_stat(norm)
  if not stat or stat.type ~= "directory" then
    return
  end
  local handle = uv.new_fs_event()
  if not handle then
    return
  end
  -- Libuv callback runs in fast-event context: keep strictly pure Lua/uv (zero vim.fn calls)
  local ok = handle:start(norm, {}, function(err, filename)
    if err or not filename then
      return
    end
    pending_paths[norm .. "/" .. filename] = true
    flush_pending()
  end)
  if ok then
    watches[norm] = handle
  else
    pcall(handle.close, handle)
  end
end

--- Update directory watches to cover workspace root + all loaded normal buffer directories.
local function update_watches()
  if not running then
    return
  end
  local desired = {}
  local root = Util.workspace_root()
  if root ~= "" then
    desired[root] = true
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" then
        local dir = vim.fs.dirname(Util.normalize_path(name))
        if dir and dir ~= "" then
          desired[dir] = true
        end
      end
    end
  end

  for dir in pairs(desired) do
    watch_dir(dir)
  end
  for dir, handle in pairs(watches) do
    if not desired[dir] then
      watches[dir] = nil
      pcall(handle.stop, handle)
      pcall(handle.close, handle)
    end
  end
end

--- Record pre-existing git dirty files at startup so old uncommitted changes aren't mistaken for new agent edits.
local function snapshot_initial_git_dirty()
  initial_git_dirty = {}
  local root = Util.workspace_root()
  if not vim.fs.root(root, ".git") then
    return
  end
  vim.system({ "git", "-C", root, "status", "--porcelain", "-uall" }, { text = true }, function(res)
    if res.code ~= 0 then
      return
    end
    vim.schedule(function()
      for _, line in ipairs(vim.split(res.stdout or "", "\n", { trimempty = true })) do
        local rel = line:sub(4)
        -- Handle rename syntax `old -> new`
        local arrow = rel:find(" -> ", 1, true)
        if arrow then
          rel = rel:sub(arrow + 4)
        end
        if rel ~= "" then
          initial_git_dirty[Util.normalize_path(rel, root)] = true
        end
      end
    end)
  end)
end

--- Scan current git working tree against HEAD and add any newly changed files (useful for `:Confer refresh` with Pi/Claude/Codex).
---@param opts? { include_initial?: boolean, cb?: fun(count: integer) }
function M.scan_git_working_tree(opts)
  opts = opts or {}
  local root = Util.workspace_root()
  if not vim.fs.root(root, ".git") then
    if opts.cb then
      opts.cb(0)
    end
    return
  end

  vim.system({ "git", "-C", root, "status", "--porcelain", "-uall" }, { text = true }, function(res)
    vim.schedule(function()
      if res.code ~= 0 then
        if opts.cb then
          opts.cb(0)
        end
        return
      end
      local lines = vim.split(res.stdout or "", "\n", { trimempty = true })
      local remaining = 0
      local added = 0
      local function done_one()
        remaining = remaining - 1
        if remaining <= 0 then
          if on_reload_cb then
            pcall(on_reload_cb)
          end
          if opts.cb then
            opts.cb(added)
          end
        end
      end

      local targets = {}
      for _, line in ipairs(lines) do
        local code = line:sub(1, 2)
        local rel = line:sub(4)
        local arrow = rel:find(" -> ", 1, true)
        if arrow then
          rel = rel:sub(arrow + 4)
        end
        local abs_path = Util.normalize_path(rel, root)
        if abs_path ~= "" and (opts.include_initial or not initial_git_dirty[abs_path]) then
          table.insert(targets, { path = abs_path, code = code })
        end
      end

      if #targets == 0 then
        if opts.cb then
          opts.cb(0)
        end
        return
      end

      remaining = #targets
      for _, item in ipairs(targets) do
        if item.code:find("D") then
          fetch_git_head_lines(item.path, function(head_lines)
            if head_lines and #head_lines > 0 then
              local _, is_new = Store.upsert_change({
                path = item.path,
                baseline = head_lines,
                current = {},
                status = "deleted",
                source = "git",
              })
              if is_new then
                added = added + 1
              end
            end
            done_one()
          end)
        else
          fetch_git_head_lines(item.path, function(head_lines, git_status)
            if head_lines then
              local current = Store.get_current_lines(item.path, git_status)
              if not Util.lines_equal(head_lines, current) then
                local _, is_new = Store.upsert_change({
                  path = item.path,
                  baseline = head_lines,
                  current = current,
                  status = git_status or "modified",
                  source = "git",
                })
                if is_new then
                  added = added + 1
                end
              end
            end
            done_one()
          end)
        end
      end
    end)
  end)
end

--- Snapshot currently loaded normal buffers as clean initial baselines.
local function snapshot_open_buffers()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" and not Store.get_snapshot(name) then
        Store.cache_snapshot(name, Util.buf_get_lines(buf))
      end
    end
  end
end

--- Start the generic filesystem/buffer watcher provider.
---@param opts? { on_reload?: fun() }
---@return boolean
function M.start(opts)
  if running then
    return true
  end
  on_reload_cb = opts and opts.on_reload or nil

  snapshot_open_buffers()
  snapshot_initial_git_dirty()

  augroup = vim.api.nvim_create_augroup("confer.fs_provider", { clear = true })

  -- Cache clean buffer snapshots when files are opened
  vim.api.nvim_create_autocmd("BufReadPost", {
    group = augroup,
    callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" then
        local norm = Util.normalize_path(name)
        if not Store.get_snapshot(norm) then
          Store.cache_snapshot(norm, Util.buf_get_lines(ev.buf))
        end
        update_watches()
      end
    end,
  })

  -- Mark user's own saves so they don't trigger external-change diffs
  vim.api.nvim_create_autocmd("BufWritePre", {
    group = augroup,
    callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" then
        self_writes[Util.normalize_path(name)] = now_ms()
      end
    end,
  })

  vim.api.nvim_create_autocmd("BufWritePost", {
    group = augroup,
    callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" then
        local norm = Util.normalize_path(name)
        self_writes[norm] = now_ms()
        -- Update cached clean snapshot ONLY if file isn't pending review
        local existing = Store.get(norm)
        if not existing or existing.accepted then
          Store.cache_snapshot(norm, Util.buf_get_lines(ev.buf))
        end
      end
    end,
  })

  vim.api.nvim_create_autocmd("FileChangedShellPost", {
    group = augroup,
    callback = function(ev)
      if vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" then
        local norm = Util.normalize_path(name)
        vim.schedule(function()
          handle_external_change(norm)
        end)
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout", "DirChanged" }, {
    group = augroup,
    callback = function(ev)
      if ev.event == "DirChanged" then
        snapshot_initial_git_dirty()
      end
      update_watches()
    end,
  })

  -- On FocusGained / TermLeave (e.g. switching back from Pi / OpenCode terminal split), check buffers
  vim.api.nvim_create_autocmd({ "FocusGained", "TermLeave" }, {
    group = augroup,
    callback = function()
      if Config.get().auto_reload then
        pcall(vim.cmd, "silent! checktime")
      end
    end,
  })

  running = true
  update_watches()
  return true
end

--- Stop watching and release all libuv handles.
function M.stop()
  running = false
  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
    augroup = nil
  end
  for dir, handle in pairs(watches) do
    watches[dir] = nil
    pcall(handle.stop, handle)
    pcall(handle.close, handle)
  end
  pre_reload_lines = {}
  pending_paths = {}
end

return M
