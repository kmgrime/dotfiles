--- Per-file review state machine for confer-nvim.
--- Tracks unaccepted baselines across turns so partial accepts, manual tweaks,
--- and multi-turn agent iterations stay mathematically consistent.

local Diff = require("confer.diff")
local Util = require("confer.util")

local M = {}

---@class ConferFileEntry
---@field path string normalized absolute path
---@field rel_path string path relative to workspace root
---@field status "modified"|"added"|"deleted"
---@field baseline string[] lines before unaccepted changes
---@field baseline_rev integer monotonic revision bumped whenever `baseline` changes
---@field accepted boolean
---@field reverted boolean true when hunks hit 0 via revert/manual match (so Neovim `u` can restore diff)
---@field binary boolean
---@field source string e.g. "opencode", "fs", "git", "buffer"
---@field updated_at integer epoch ms
---@field hunks ConferHunk[]
---@field additions integer
---@field deletions integer

---@type table<string, ConferFileEntry>
M.files = {}

--- Ordered list of file paths (insertion order) for deterministic navigation.
---@type string[]
M.order = {}

--- Cache of last-known clean file snapshots for buffers/files before external edits.
---@type table<string, string[]>
M.snapshots = {}

--- Active session metadata (when connected to a structured provider like OpenCode).
---@type { provider: string?, session_id: string?, title: string?, directory: string?, busy: boolean }
M.session = {
  provider = nil,
  session_id = nil,
  title = nil,
  directory = nil,
  busy = false,
}

---@type boolean
M.inline_enabled = true

---@type fun(event: string, payload?: table)[]
local listeners = {}

--- Subscribe to store change events ("update", "session", "toggle").
---@param fn fun(event: string, payload?: table)
function M.on_change(fn)
  table.insert(listeners, fn)
end

---@param event string
---@param payload? table
local function emit(event, payload)
  for _, fn in ipairs(listeners) do
    pcall(fn, event, payload)
  end
end

--- Clear all review state (useful for tests or switching workspaces).
function M.reset()
  M.files = {}
  M.order = {}
  M.snapshots = {}
  emit("update", { all = true })
end

--- Cache a clean pre-edit snapshot for a file path.
---@param abs_path string
---@param lines string[]
function M.cache_snapshot(abs_path, lines)
  local norm = Util.normalize_path(abs_path)
  if norm ~= "" then
    M.snapshots[norm] = vim.deepcopy(lines)
  end
end

--- Retrieve cached pre-edit snapshot for a file path, if any.
---@param abs_path string
---@return string[]?
function M.get_snapshot(abs_path)
  return M.snapshots[Util.normalize_path(abs_path)]
end

--- Evict cached snapshot for a wiped buffer if it is not pending review (keeps memory bounded).
---@param abs_path string
function M.evict_snapshot(abs_path)
  local norm = Util.normalize_path(abs_path)
  local entry = M.files[norm]
  if not entry or entry.accepted then
    M.snapshots[norm] = nil
  end
end

--- Read the latest "after" lines for a tracked file (preferring loaded Neovim buffer over disk).
---@param abs_path string
---@param status? "modified"|"added"|"deleted"
---@return string[]
function M.get_current_lines(abs_path, status)
  if status == "deleted" then
    local disk = Util.read_file_lines(abs_path)
    if not disk then
      return {}
    end
  end
  local buf = Util.find_buf_by_path(abs_path)
  if buf then
    return Util.buf_get_lines(buf)
  end
  local disk = Util.read_file_lines(abs_path)
  return disk or {}
end

--- Recompute hunks & stats for a single tracked entry against current buffer/disk content.
---@param abs_path string
---@param current_lines? string[]
---@return ConferFileEntry?
function M.recompute(abs_path, current_lines)
  local norm = Util.normalize_path(abs_path)
  local entry = M.files[norm]
  if not entry then
    return nil
  end
  if entry.binary then
    return entry
  end

  local lines = current_lines or M.get_current_lines(norm, entry.status)
  local disk_exists = (vim.uv or vim.loop).fs_stat(norm) ~= nil
  if not disk_exists and not Util.find_buf_by_path(norm) then
    entry.status = "deleted"
    lines = {}
  elseif entry.status == "deleted" and disk_exists then
    entry.status = #entry.baseline == 0 and "added" or "modified"
  end

  entry.hunks = Diff.compute_hunks(entry.baseline, lines)
  entry.additions, entry.deletions = Diff.stats(entry.hunks)

  if #entry.hunks == 0 and not entry.accepted then
    -- Current content matches baseline again (e.g. rejected hunk/file or manual undo)
    entry.accepted = true
    entry.reverted = true
  elseif #entry.hunks > 0 and entry.reverted then
    -- User pressed `u` after rejecting -> resurrect pending review immediately!
    entry.accepted = false
    entry.reverted = false
  end

  return entry
end

--- Register or update a file change in the review store.
--- CRITICAL multi-turn invariant:
--- If `abs_path` already has an unaccepted entry, its `baseline` is PRESERVED so the user
--- sees the full cumulative unreviewed diff across agent turns until they accept it.
---@param opts { path: string, baseline?: string[], current?: string[], status?: "modified"|"added"|"deleted", source?: string, binary?: boolean }
---@return ConferFileEntry?, boolean is_new_pending
function M.upsert_change(opts)
  local norm = Util.normalize_path(opts.path)
  if norm == "" then
    return nil, false
  end

  local existing = M.files[norm]
  local now = math.floor((vim.uv or vim.loop).hrtime() / 1e6)
  local status = opts.status or "modified"
  local current = opts.current or M.get_current_lines(norm, status)

  local is_new_pending = false

  if existing and not existing.accepted then
    -- Preserve original unaccepted baseline! Only update status/binary/timestamp and recompute hunks.
    if opts.binary ~= nil then
      existing.binary = opts.binary
    end
    if status == "deleted" then
      existing.status = "deleted"
    elseif existing.status == "deleted" and status ~= "deleted" then
      existing.status = #existing.baseline == 0 and "added" or "modified"
    end
    existing.updated_at = now
    if opts.source then
      existing.source = opts.source
    end
    M.recompute(norm, current)
    emit("update", { path = norm, entry = existing })
    return existing, false
  end

  -- New change (or re-editing a previously accepted file -> fresh baseline!)
  local baseline = opts.baseline
  if not baseline then
    if status == "added" then
      baseline = {}
    else
      baseline = M.snapshots[norm]
    end
  end
  if not baseline then
    return nil, false
  end

  local hunks = opts.binary and {} or Diff.compute_hunks(baseline, current)
  if not opts.binary and #hunks == 0 and status ~= "deleted" and status ~= "added" then
    return nil, false
  end

  local adds, dels = Diff.stats(hunks)
  local rel = Util.rel_path(norm, M.session.directory or Util.workspace_root())

  local next_rev = (existing and existing.baseline_rev or 0) + 1

  ---@type ConferFileEntry
  local entry = {
    path = norm,
    rel_path = rel,
    status = status,
    baseline = vim.deepcopy(baseline),
    baseline_rev = next_rev,
    accepted = false,
    reverted = false,
    binary = opts.binary == true,
    source = opts.source or "unknown",
    updated_at = now,
    hunks = hunks,
    additions = adds,
    deletions = dels,
  }

  if not existing then
    table.insert(M.order, norm)
  end
  M.files[norm] = entry
  is_new_pending = true

  emit("update", { path = norm, entry = entry })
  return entry, is_new_pending
end

--- Accept a single hunk in `abs_path` by splicing its new lines into `baseline`.
---@param abs_path string
---@param hunk_index integer
---@param current_lines? string[]
---@return boolean ok, boolean file_completed
function M.accept_hunk(abs_path, hunk_index, current_lines)
  local norm = Util.normalize_path(abs_path)
  local entry = M.files[norm]
  if not entry or entry.accepted then
    return false, false
  end
  local current = current_lines or M.get_current_lines(norm, entry.status)
  M.recompute(norm, current)
  local hunk = entry.hunks[hunk_index]
  if not hunk then
    return false, false
  end

  entry.baseline = Diff.accept_hunk_lines(entry.baseline, current, hunk)
  entry.baseline_rev = (entry.baseline_rev or 0) + 1
  M.recompute(norm, current)

  local completed = false
  if #entry.hunks == 0 then
    entry.accepted = true
    entry.reverted = false
    M.cache_snapshot(norm, current)
    completed = true
  end
  emit("update", { path = norm, entry = entry })
  return true, completed
end

--- Accept the entire file: advance baseline to current content and mark reviewed.
---@param abs_path string
---@param current_lines? string[]
---@return boolean
function M.accept_file(abs_path, current_lines)
  local norm = Util.normalize_path(abs_path)
  local entry = M.files[norm]
  if not entry or entry.accepted then
    return false
  end
  local current = current_lines or M.get_current_lines(norm, entry.status)
  entry.baseline = vim.deepcopy(current)
  entry.baseline_rev = (entry.baseline_rev or 0) + 1
  entry.hunks = {}
  entry.additions = 0
  entry.deletions = 0
  entry.accepted = true
  entry.reverted = false
  M.cache_snapshot(norm, current)
  emit("update", { path = norm, entry = entry })
  return true
end

--- Accept all pending files.
---@return integer count number of files accepted
function M.accept_all()
  local count = 0
  for _, path in ipairs(M.order) do
    local entry = M.files[path]
    if entry and not entry.accepted then
      local current = M.get_current_lines(path, entry.status)
      entry.baseline = vim.deepcopy(current)
      entry.baseline_rev = (entry.baseline_rev or 0) + 1
      entry.hunks = {}
      entry.additions = 0
      entry.deletions = 0
      entry.accepted = true
      entry.reverted = false
      M.cache_snapshot(path, current)
      count = count + 1
    end
  end
  emit("update", { all = true })
  return count
end

--- Get a tracked file entry by path.
---@param abs_path string
---@return ConferFileEntry?
function M.get(abs_path)
  return M.files[Util.normalize_path(abs_path)]
end

--- List entries in deterministic order.
---@param opts? { pending_only?: boolean }
---@return ConferFileEntry[]
function M.list(opts)
  opts = opts or {}
  local res = {}
  for _, path in ipairs(M.order) do
    local e = M.files[path]
    if e and (not opts.pending_only or not e.accepted) then
      table.insert(res, e)
    end
  end
  return res
end

--- Return summary counts for statuslines and HUDs.
---@return { pending_files: integer, total_files: integer, accepted_files: integer, pending_hunks: integer, additions: integer, deletions: integer, busy: boolean, session_id?: string, provider?: string }
function M.summary()
  local pending_files = 0
  local total_files = 0
  local accepted_files = 0
  local pending_hunks = 0
  local additions = 0
  local deletions = 0

  for _, path in ipairs(M.order) do
    local e = M.files[path]
    if e then
      total_files = total_files + 1
      if e.accepted then
        accepted_files = accepted_files + 1
      else
        pending_files = pending_files + 1
        pending_hunks = pending_hunks + #e.hunks
        additions = additions + e.additions
        deletions = deletions + e.deletions
      end
    end
  end

  return {
    pending_files = pending_files,
    total_files = total_files,
    accepted_files = accepted_files,
    pending_hunks = pending_hunks,
    additions = additions,
    deletions = deletions,
    busy = M.session.busy,
    session_id = M.session.session_id,
    provider = M.session.provider,
  }
end

--- Update active session metadata and notify listeners.
---@param patch table
function M.set_session(patch)
  for k, v in pairs(patch) do
    M.session[k] = v
  end
  emit("session", M.session)
end

--- Toggle inline diff rendering globally.
---@param enabled? boolean
---@return boolean
function M.toggle_inline(enabled)
  if enabled == nil then
    M.inline_enabled = not M.inline_enabled
  else
    M.inline_enabled = enabled
  end
  emit("toggle", { inline_enabled = M.inline_enabled })
  return M.inline_enabled
end

return M
