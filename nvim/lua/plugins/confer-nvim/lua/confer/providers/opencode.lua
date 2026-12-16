--- OpenCode v2 provider for confer-nvim.
--- Connects to the local OpenCode background service via `opencode api` (automatic discovery & auth),
--- streams live SSE events, and fetches full-file session diffs for exact before/after baselines.

local Config = require("confer.config")
local Patch = require("confer.patch")
local Store = require("confer.store")
local Util = require("confer.util")

local M = {}

local uv = vim.uv or vim.loop

---@type vim.SystemObj?
local sse_proc = nil
---@type uv.uv_timer_t?
local reconnect_timer = nil
---@type boolean
local running = false
---@type boolean
local session_pinned = false
---@type integer?
local augroup = nil
---@type integer
local reconnect_attempts = 0
---@type boolean
local had_sse_disconnect = false

local MAX_RECONNECT_MS = 30000
local MAX_SSE_LINE_BUF = 2 * 1024 * 1024

--- Single-flight coalescing state for `/api/session/{id}/diff` requests.
---@type boolean
local sync_in_flight = false
---@type { notify: boolean, cbs: (fun(count: integer))[] }?
local queued_sync = nil

--- Track files touched during an active tool call (critical fallback for non-git workspaces
--- where `/api/session/{id}/diff` may not have shadow git snapshots).
---@type table<string, { before?: string[], status: "modified"|"added"|"deleted" }>
local pending_tool_files = {}

---@type fun()?
local on_reload_cb = nil

--- Build base CLI arguments for `opencode api`.
---@param method string
---@param path string
---@param extra? string[]
---@return string[]
local function build_args(method, path, extra)
  local cfg = Config.get().providers.opencode
  local args = { cfg.bin or "opencode" }
  if cfg.server and cfg.server ~= "" then
    table.insert(args, "--server")
    table.insert(args, cfg.server)
  end
  table.insert(args, "api")
  table.insert(args, method)
  table.insert(args, path)
  for _, a in ipairs(extra or {}) do
    table.insert(args, a)
  end
  return args
end

--- Run an async `opencode api` request and decode JSON response.
---@param method string
---@param path string
---@param opts? { data?: table, cb: fun(ok: boolean, body?: any, err?: string) }
function M.api_request(method, path, opts)
  opts = opts or { cb = function() end }
  local extra = {}
  if opts.data then
    table.insert(extra, "--data")
    table.insert(extra, vim.json.encode(opts.data))
  end

  local argv = build_args(method, path, extra)
  vim.system(argv, { text = true }, function(res)
    vim.schedule(function()
      if res.code ~= 0 then
        opts.cb(false, nil, (res.stderr and res.stderr ~= "") and res.stderr or ("exit " .. tostring(res.code)))
        return
      end
      if not res.stdout or res.stdout == "" then
        opts.cb(true, {}, nil)
        return
      end
      local ok, decoded = pcall(vim.json.decode, res.stdout)
      if not ok then
        opts.cb(false, nil, "invalid JSON from opencode api")
        return
      end
      opts.cb(true, decoded, nil)
    end)
  end)
end

--- Check if OpenCode CLI is available on PATH.
---@return boolean
function M.is_available()
  local bin = Config.get().providers.opencode.bin or "opencode"
  return vim.fn.executable(bin) == 1
end

--- Check whether a directory belongs to the current Neovim workspace.
---@param dir? string
---@return boolean
local function matches_workspace(dir)
  if not dir or dir == "" then
    return false
  end
  local root = Util.workspace_root()
  return Util.is_subpath(dir, root) or Util.is_subpath(root, dir)
end

--- Safely reload a loaded buffer from disk if unmodified (or warn if modified).
---@param abs_path string
local function safe_reload_file(abs_path)
  if not Config.get().auto_reload then
    return
  end
  local buf = Util.find_buf_by_path(abs_path)
  if not buf then
    return
  end
  if vim.bo[buf].modified then
    Util.notify(
      string.format("OpenCode modified %s, which has unsaved changes. Save or run :e! to reconcile.", Util.rel_path(abs_path)),
      vim.log.levels.WARN
    )
    return
  end
  if uv.fs_stat(abs_path) then
    pcall(vim.cmd, "silent! checktime " .. buf)
  end
end

--- List recent OpenCode sessions (optionally filtered to current workspace).
---@param opts? { all?: boolean, limit?: integer }
---@param cb fun(sessions: table[], err?: string)
function M.list_sessions(opts, cb)
  opts = opts or {}
  local limit = opts.limit or 30
  M.api_request("get", string.format("/api/session?limit=%d&order=desc", limit), {
    cb = function(ok, body, err)
      if not ok or type(body) ~= "table" then
        cb({}, err)
        return
      end
      local list = body.data or {}
      if opts.all then
        cb(list, nil)
        return
      end
      local matched = {}
      for _, s in ipairs(list) do
        local dir = s.location and s.location.directory
        if matches_workspace(dir) then
          table.insert(matched, s)
        end
      end
      cb(matched, nil)
    end,
  })
end

--- Bind to a specific OpenCode session (optionally pinning it against auto-switching).
---@param session table
---@param pinned? boolean
function M.bind_session(session, pinned)
  if not session or not session.id then
    return
  end
  if pinned ~= nil then
    session_pinned = pinned
  end
  local dir = (session.location and session.location.directory) or Util.workspace_root()
  Store.set_session({
    provider = "opencode",
    session_id = session.id,
    title = session.title,
    directory = Util.normalize_path(dir),
  })
end

--- Discover and bind the best matching session for the current workspace.
---@param cb? fun(session?: table)
function M.discover_session(cb)
  M.list_sessions({ limit = 30 }, function(sessions)
    if #sessions == 0 then
      if cb then
        cb(nil)
      end
      return
    end
    -- Prefer exact workspace-root match, then most recently updated (list is desc)
    local root = Util.workspace_root()
    local best = sessions[1]
    for _, s in ipairs(sessions) do
      local dir = s.location and s.location.directory
      if dir and Util.normalize_path(dir) == root then
        best = s
        break
      end
    end
    M.bind_session(best, false)
    if cb then
      cb(best)
    end
  end)
end

--- Reconcile any files captured during `session.tool.called` (handles non-git dirs gracefully).
---@return string[] new_paths
local function reconcile_tool_files()
  local added_paths = {}
  for path, info in pairs(pending_tool_files) do
    safe_reload_file(path)
    local exists = uv.fs_stat(path) ~= nil
    local status = info.status
    if not exists then
      status = "deleted"
    elseif info.before == nil or #info.before == 0 then
      status = info.status == "added" and "added" or "modified"
    end
    local current = exists and Store.get_current_lines(path, status) or {}
    local baseline = info.before or {}
    if not Util.lines_equal(baseline, current) or status == "deleted" then
      local _, is_new = Store.upsert_change({
        path = path,
        baseline = baseline,
        current = current,
        status = status,
        source = "opencode",
      })
      if is_new then
        table.insert(added_paths, path)
      end
    end
  end
  pending_tool_files = {}
  return added_paths
end

--- Fetch `/api/session/{id}/diff` from OpenCode and sync into Store (single-flight coalesced).
---@param opts? { notify?: boolean, cb?: fun(count: integer) }
function M.sync_diff(opts)
  opts = opts or {}
  local sid = Store.session.session_id
  if not sid then
    M.discover_session(function(found)
      if found then
        M.sync_diff(opts)
      elseif opts.cb then
        opts.cb(0)
      end
    end)
    return
  end

  if sync_in_flight then
    queued_sync = queued_sync or { notify = false, cbs = {} }
    queued_sync.notify = queued_sync.notify or (opts.notify == true)
    if opts.cb then
      table.insert(queued_sync.cbs, opts.cb)
    end
    return
  end

  sync_in_flight = true
  local base_dir = Store.session.directory or Util.workspace_root()

  M.api_request("get", "/api/session/" .. sid .. "/diff", {
    cb = function(ok, body)
      local new_paths = {}
      local seen_from_diff = {}

      if ok and type(body) == "table" and type(body.data) == "table" then
        for _, item in ipairs(body.data) do
          if type(item.file) == "string" and item.file ~= "" then
            local abs_path = Util.normalize_path(item.file, base_dir)
            seen_from_diff[abs_path] = true
            safe_reload_file(abs_path)

            local status = item.status or "modified"
            local current = Store.get_current_lines(abs_path, status)
            local before, is_binary = Patch.reconstruct_before(item.patch or "", current, status)

            local _, is_new = Store.upsert_change({
              path = abs_path,
              baseline = before,
              current = current,
              status = status,
              binary = is_binary,
              source = "opencode",
            })
            if is_new then
              table.insert(new_paths, abs_path)
            end
          end
        end
      end

      -- Remove any tool-tracked files already handled by `/diff`, then reconcile remaining
      for p in pairs(seen_from_diff) do
        pending_tool_files[p] = nil
      end
      local tool_new = reconcile_tool_files()
      for _, p in ipairs(tool_new) do
        table.insert(new_paths, p)
      end

      if on_reload_cb then
        pcall(on_reload_cb)
      end

      if opts.notify and #new_paths > 0 and Config.get().ui.notify_on_change then
        local cur = Util.normalize_path(vim.api.nvim_buf_get_name(0))
        local other = 0
        for _, p in ipairs(new_paths) do
          if p ~= cur then
            other = other + 1
          end
        end
        if other > 0 or #new_paths > 1 then
          local summary = Store.summary()
          Util.notify(
            string.format(
              "OpenCode updated %d %s (%d pending total). Use ]o / <leader>ol to review.",
              #new_paths,
              #new_paths == 1 and "file" or "files",
              summary.pending_files
            ),
            vim.log.levels.INFO
          )
        end
      end

      sync_in_flight = false
      if opts.cb then
        opts.cb(#new_paths)
      end

      -- Drain any coalesced sync request that arrived while this call was in flight
      if queued_sync then
        local next_req = queued_sync
        queued_sync = nil
        M.sync_diff({
          notify = next_req.notify,
          cb = function(cnt)
            for _, cb in ipairs(next_req.cbs) do
              pcall(cb, cnt)
            end
          end,
        })
      end
    end,
  })
end

local debounced_sync = Util.debounce(function(notify)
  M.sync_diff({ notify = notify })
end, 180)

--- Extract one or more file paths from an OpenCode `session.tool.called` event payload
--- (supports edit/write single-path tools and multi-file `apply_patch` payloads).
---@param input? table
---@param dir string
---@return string[]
local function extract_tool_paths(input, dir)
  if type(input) ~= "table" then
    return {}
  end
  local paths = {}
  local raw = input.filePath or input.file_path or input.path or input.file
  if type(raw) == "string" and raw ~= "" then
    table.insert(paths, Util.normalize_path(raw, dir))
  end
  local patch_text = input.patchText or input.patch_text
  if type(patch_text) == "string" and patch_text ~= "" then
    for _, line in ipairs(vim.split(patch_text, "\n", { plain = true })) do
      local target = line:match("^%*%*%* Update File: (.+)$")
        or line:match("^%*%*%* Add File: (.+)$")
        or line:match("^%*%*%* Delete File: (.+)$")
      if target then
        table.insert(paths, Util.normalize_path(vim.trim(target), dir))
      end
    end
  end
  return paths
end

--- Handle a decoded OpenCode V2 SSE event.
---@param evt table
local function handle_event(evt)
  if type(evt) ~= "table" or type(evt.type) ~= "string" then
    return
  end
  local etype = evt.type
  if etype == "server.connected" then
    reconnect_attempts = 0
    if had_sse_disconnect or not Store.session.session_id then
      had_sse_disconnect = false
      M.discover_session(function(found)
        if found then
          M.sync_diff({ notify = false })
        end
      end)
    end
    return
  end

  local loc_dir = evt.location and evt.location.directory
  local data = evt.data or {}
  local sid = data.sessionID

  -- Filter strictly to our workspace (or pinned session)
  if session_pinned and Store.session.session_id then
    if sid and sid ~= Store.session.session_id then
      return
    end
  end
  if loc_dir and not matches_workspace(loc_dir) then
    if not (sid and sid == Store.session.session_id) then
      return
    end
  end

  -- Auto-follow the active session in our workspace when not pinned
  if sid and not session_pinned and loc_dir and matches_workspace(loc_dir) then
    if Store.session.session_id ~= sid then
      Store.set_session({
        provider = "opencode",
        session_id = sid,
        directory = Util.normalize_path(loc_dir),
      })
    end
  end

  if etype == "session.execution.started" then
    Store.set_session({ busy = true })
  elseif etype == "session.tool.called" then
    local dir = loc_dir or Store.session.directory or Util.workspace_root()
    for _, target in ipairs(extract_tool_paths(data.input, dir)) do
      if not pending_tool_files[target] then
        local existing = Store.get(target)
        if not existing or existing.accepted then
          local buf = Util.find_buf_by_path(target)
          if buf then
            pending_tool_files[target] = {
              before = Util.buf_get_lines(buf),
              status = "modified",
            }
          else
            local disk = Util.read_file_lines(target)
            if disk then
              pending_tool_files[target] = { before = disk, status = "modified" }
            else
              pending_tool_files[target] = { before = {}, status = "added" }
            end
          end
        end
      end
    end
  elseif etype == "session.tool.success" then
    debounced_sync(false)
  elseif
    etype == "session.execution.succeeded"
    or etype == "session.execution.failed"
    or etype == "session.execution.interrupted"
    or etype == "session.idle"
  then
    Store.set_session({ busy = false })
    debounced_sync(true)
  elseif etype == "filesystem.changed" then
    local file = data.file
    if type(file) == "string" and file ~= "" then
      local dir = loc_dir or Store.session.directory or Util.workspace_root()
      local abs_path = Util.normalize_path(file, dir)
      if Store.get(abs_path) then
        safe_reload_file(abs_path)
        Store.recompute(abs_path)
        if on_reload_cb then
          pcall(on_reload_cb)
        end
      end
    end
  end
end

--- Schedule an SSE reconnect attempt with exponential backoff (capped at 30s).
local function schedule_reconnect()
  if not running then
    return
  end
  had_sse_disconnect = true
  if reconnect_timer then
    pcall(reconnect_timer.stop, reconnect_timer)
    pcall(reconnect_timer.close, reconnect_timer)
    reconnect_timer = nil
  end
  local base_delay = Config.get().providers.opencode.reconnect_ms or 3000
  local delay = math.min(MAX_RECONNECT_MS, base_delay * (2 ^ math.min(reconnect_attempts, 4)))
  reconnect_attempts = reconnect_attempts + 1
  reconnect_timer = uv.new_timer()
  if not reconnect_timer then
    return
  end
  reconnect_timer:start(delay, 0, function()
    if reconnect_timer then
      pcall(reconnect_timer.stop, reconnect_timer)
      pcall(reconnect_timer.close, reconnect_timer)
      reconnect_timer = nil
    end
    vim.schedule(function()
      if running then
        M.start_sse()
      end
    end)
  end)
end

--- Start streaming live SSE events from OpenCode.
function M.start_sse()
  if sse_proc then
    return
  end
  local query = table.concat({
    "types=session.execution.started",
    "types=session.execution.succeeded",
    "types=session.execution.failed",
    "types=session.execution.interrupted",
    "types=session.idle",
    "types=session.tool.called",
    "types=session.tool.success",
    "types=filesystem.changed",
  }, "&")

  local argv = build_args("get", "/api/event?" .. query)
  local line_buf = ""

  local ok, proc = pcall(vim.system, argv, {
    text = true,
    stdout = function(err, chunk)
      if err or not chunk then
        return
      end
      line_buf = line_buf .. chunk
      if #line_buf > MAX_SSE_LINE_BUF then
        line_buf = ""
        return
      end
      while true do
        local nl = line_buf:find("\n", 1, true)
        if not nl then
          break
        end
        local line = line_buf:sub(1, nl - 1):gsub("\r$", "")
        line_buf = line_buf:sub(nl + 1)
        if vim.startswith(line, "data:") then
          local payload = vim.trim(line:sub(6))
          if payload ~= "" then
            local decoded_ok, evt = pcall(vim.json.decode, payload)
            if decoded_ok and type(evt) == "table" then
              vim.schedule(function()
                handle_event(evt)
              end)
            end
          end
        end
      end
    end,
  }, function()
    vim.schedule(function()
      sse_proc = nil
      schedule_reconnect()
    end)
  end)

  if ok then
    sse_proc = proc
  else
    schedule_reconnect()
  end
end

--- Send a prompt message directly to the bound OpenCode session via HTTP API.
---@param text string
---@param opts? { submit?: boolean, cb?: fun(ok: boolean, err?: string) }
function M.send_prompt(text, opts)
  opts = opts or {}
  local sid = Store.session.session_id
  local function post_to(target_sid)
    local payload = { text = text }
    if opts.submit == false then
      payload.resume = false
    end
    M.api_request("post", "/api/session/" .. target_sid .. "/prompt", {
      data = payload,
      cb = function(ok, _, err)
        if opts.cb then
          opts.cb(ok, err)
        end
      end,
    })
  end

  if sid then
    post_to(sid)
  else
    M.discover_session(function(found)
      if found and found.id then
        post_to(found.id)
      elseif opts.cb then
        opts.cb(false, "No active OpenCode session found for this workspace")
      end
    end)
  end
end

--- Start the OpenCode provider.
---@param opts? { on_reload?: fun() }
---@return boolean started
function M.start(opts)
  if running then
    return true
  end
  if not M.is_available() then
    return false
  end
  running = true
  on_reload_cb = opts and opts.on_reload or nil
  augroup = vim.api.nvim_create_augroup("confer.opencode_provider", { clear = true })
  vim.api.nvim_create_autocmd("DirChanged", {
    group = augroup,
    callback = function()
      if running and not session_pinned then
        M.discover_session(function(found)
          if found then
            M.sync_diff({ notify = false })
          end
        end)
      end
    end,
  })
  M.discover_session(function(found)
    if found then
      M.sync_diff({ notify = false })
    end
  end)
  M.start_sse()
  return true
end

--- Stop the OpenCode provider and tear down the SSE process.
function M.stop()
  running = false
  sync_in_flight = false
  queued_sync = nil
  reconnect_attempts = 0
  had_sse_disconnect = false
  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
    augroup = nil
  end
  if reconnect_timer then
    pcall(reconnect_timer.stop, reconnect_timer)
    pcall(reconnect_timer.close, reconnect_timer)
    reconnect_timer = nil
  end
  if sse_proc then
    pcall(sse_proc.kill, sse_proc, 15)
    sse_proc = nil
  end
  pending_tool_files = {}
end

return M
