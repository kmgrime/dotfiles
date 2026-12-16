--- confer-nvim: Interactive inline code review & conversational feedback for OpenCode, Pi,
--- and any AI coding agent inside Neovim. Zero hard dependencies.

local Bridge = require("confer.bridge")
local Config = require("confer.config")
local Diff = require("confer.diff")
local Nav = require("confer.nav")
local Providers = require("confer.providers")
local Render = require("confer.render")
local Split = require("confer.split")
local Store = require("confer.store")
local Ui = require("confer.ui")
local Util = require("confer.util")

local M = {}

---@type boolean
local initialized = false
---@type integer?
local augroup = nil

--- Re-render current views (inline extmarks, open split diffs, floating HUD).
local function refresh_views(path)
  if path then
    local buf = Util.find_buf_by_path(path)
    if buf then
      Render.render_buf(buf)
      Split.refresh(buf)
    end
  else
    Render.render_all()
    for live_buf in pairs(Split.active) do
      Split.refresh(live_buf)
    end
  end
  Ui.update_hud()
end

--- Resolve target path, live buffer, and whether cursor is currently inside a read-only `confer-before://` split pane.
---@param buf? integer
---@return string?, integer?, boolean is_before_pane
local function resolve_buf_target(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then
    return nil, nil, false
  end
  if vim.b[buf].confer_deleted_path then
    return Util.normalize_path(vim.b[buf].confer_deleted_path), buf, false
  end
  local is_before_pane = false
  if vim.b[buf].confer_live_buf and vim.api.nvim_buf_is_valid(vim.b[buf].confer_live_buf) then
    buf = vim.b[buf].confer_live_buf
    is_before_pane = true
  end
  if vim.bo[buf].buftype ~= "" then
    return nil, nil, false
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return nil, nil, false
  end
  return Util.normalize_path(name), buf, is_before_pane
end

--- Accept the hunk currently under the cursor.
---@return boolean
function M.accept_hunk()
  local path, buf, is_before_pane = resolve_buf_target()
  if not path or not buf then
    return false
  end
  local entry = Store.get(path)
  if not entry or entry.accepted then
    Util.notify("No pending confer changes in this buffer.", vim.log.levels.INFO)
    return false
  end
  if entry.status == "deleted" then
    return M.accept_file()
  end

  local current = Util.buf_get_lines(buf)
  Store.recompute(path, current)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local hunk = is_before_pane and Diff.find_hunk_at_baseline_line(entry.hunks, lnum)
    or Diff.find_hunk_at_line(entry.hunks, lnum)
  if not hunk then
    Util.notify("Cursor is not on a confer hunk. Use ]o / [o to jump to one.", vim.log.levels.INFO)
    return false
  end

  local ok, completed = Store.accept_hunk(path, hunk.index, current)
  if ok then
    if completed then
      local rem = Store.summary().pending_files
      if rem > 0 then
        Util.notify(
          string.format("Accepted all changes in %s (%d %s remaining — ]o for next)", entry.rel_path, rem, rem == 1 and "file" or "files"),
          vim.log.levels.INFO
        )
      else
        Util.notify("Accepted all changes in " .. entry.rel_path, vim.log.levels.INFO)
      end
    end
    if Config.get().nav.auto_next_on_accept and Store.summary().pending_files > 0 then
      Nav.step_hunk(1)
    end
  end
  return ok
end

--- Accept all changes in the current buffer (or `path`).
---@param path? string
---@return boolean
function M.accept_file(path)
  local buf
  if path then
    path = Util.normalize_path(path)
    buf = Util.find_buf_by_path(path)
  else
    path, buf = resolve_buf_target()
  end
  if not path then
    return false
  end

  local entry = Store.get(path)
  if not entry or entry.accepted then
    Util.notify("No pending confer changes in this buffer.", vim.log.levels.INFO)
    return false
  end

  local is_deleted_preview = buf and vim.b[buf].confer_deleted_path == path
  local current = (buf and vim.bo[buf].buftype == "") and Util.buf_get_lines(buf) or nil
  local ok = Store.accept_file(path, current)
  if ok then
    if is_deleted_preview and buf and vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    local rem = Store.summary().pending_files
    if rem > 0 then
      Util.notify(
        string.format("Accepted %s (%d %s remaining — ]o for next)", entry.rel_path, rem, rem == 1 and "file" or "files"),
        vim.log.levels.INFO
      )
      if Config.get().nav.auto_next_on_accept then
        Nav.step_file(1, "first")
      end
    else
      Util.notify("Accepted " .. entry.rel_path, vim.log.levels.INFO)
    end
  end
  return ok
end

--- Accept all pending changes across all files.
---@return integer
function M.accept_all()
  Split.close_all()
  local count = Store.accept_all()
  if count > 0 then
    Util.notify(string.format("Accepted all %d pending %s.", count, count == 1 and "file" or "files"), vim.log.levels.INFO)
  else
    Util.notify("No pending confer changes.", vim.log.levels.INFO)
  end
  return count
end

--- Reject (revert) the hunk currently under the cursor. Undoable via normal Neovim `u`.
---@return boolean
function M.reject_hunk()
  local path, buf, is_before_pane = resolve_buf_target()
  if not path or not buf then
    return false
  end
  local entry = Store.get(path)
  if not entry or entry.accepted then
    Util.notify("No pending confer changes in this buffer.", vim.log.levels.INFO)
    return false
  end
  if entry.status == "deleted" then
    return M.reject_file()
  end

  local current = Util.buf_get_lines(buf)
  Store.recompute(path, current)
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local hunk = is_before_pane and Diff.find_hunk_at_baseline_line(entry.hunks, lnum)
    or Diff.find_hunk_at_line(entry.hunks, lnum)
  if not hunk then
    Util.notify("Cursor is not on a confer hunk. Use ]o / [o to jump to one.", vim.log.levels.INFO)
    return false
  end

  local start_row, end_row, replacement = Diff.reject_hunk_edit(hunk)
  -- Create an explicit undo break so each hunk reject is individually undoable via `u`
  vim.api.nvim_buf_call(buf, function()
    vim.bo[buf].undolevels = vim.bo[buf].undolevels
  end)
  vim.api.nvim_buf_set_lines(buf, start_row, end_row, false, replacement)

  local updated = Util.buf_get_lines(buf)
  Store.recompute(path, updated)
  refresh_views(path)
  return true
end

--- Reject (revert) all changes in the current buffer (undoable via `u` for modified buffers).
---@return boolean
function M.reject_file()
  local path, buf = resolve_buf_target()
  if not path or not buf then
    return false
  end
  local entry = Store.get(path)
  if not entry or entry.accepted then
    Util.notify("No pending confer changes in this buffer.", vim.log.levels.INFO)
    return false
  end

  -- Restoring a deleted file writes baseline back to disk and opens it
  if entry.status == "deleted" then
    local ok, err = Util.write_file_lines(path, entry.baseline)
    if not ok then
      Util.notify("Failed to restore " .. entry.rel_path .. ": " .. tostring(err), vim.log.levels.ERROR)
      return false
    end
    local preview_buf = vim.b[buf].confer_deleted_path and buf or nil
    Store.accept_file(path, entry.baseline)
    vim.cmd("edit " .. vim.fn.fnameescape(path))
    if preview_buf and vim.api.nvim_buf_is_valid(preview_buf) then
      pcall(vim.api.nvim_buf_delete, preview_buf, { force = true })
    end
    Util.notify("Restored " .. entry.rel_path, vim.log.levels.INFO)
    return true
  end

  -- Rejecting a newly added file prompts before deleting from disk
  if entry.status == "added" and #entry.baseline == 0 then
    local choice = vim.fn.confirm("Delete newly created file " .. entry.rel_path .. "?", "&Yes\n&No", 2)
    if choice ~= 1 then
      return false
    end
    Split.close(buf)
    os.remove(path)
    Store.accept_file(path, {})
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
    Util.notify("Deleted " .. entry.rel_path, vim.log.levels.INFO)
    return true
  end

  -- Modified file: replace entire buffer content with baseline (undoable with `u`)
  vim.api.nvim_buf_call(buf, function()
    vim.bo[buf].undolevels = vim.bo[buf].undolevels
  end)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, entry.baseline)
  Store.recompute(path, Util.buf_get_lines(buf))
  refresh_views(path)
  Util.notify("Reverted " .. entry.rel_path .. " (press u to undo)", vim.log.levels.INFO)
  return true
end

--- Open the floating comment box anchored to the current hunk or visual selection.
---@param opts? { visual?: boolean }
function M.comment(opts)
  Bridge.open_comment_popup(opts)
end

--- Accept the current buffer and open a quick prefilled approval prompt to send to the agent.
function M.approve()
  local path = resolve_buf_target()
  if not path then
    Util.notify("Open a file buffer to approve.", vim.log.levels.WARN)
    return
  end
  local entry = Store.get(path)
  local rel = (entry and entry.rel_path) or Util.rel_path(path, Store.session.directory or Util.workspace_root())
  local ref = "@" .. rel
  local tmpl = Config.get().bridge.approve_prompt or "Changes in %s look good. "
  local prefill = string.format(tmpl, ref)

  Bridge.open_comment_popup({
    whole_file = true,
    prefill = prefill,
    on_sent = function()
      if entry and not entry.accepted then
        M.accept_file(path)
      end
    end,
  })
end

--- Navigation & UI wrappers.
function M.next_hunk()
  return Nav.step_hunk(1)
end

function M.prev_hunk()
  return Nav.step_hunk(-1)
end

function M.next_file()
  return Nav.step_file(1, "first")
end

function M.prev_file()
  return Nav.step_file(-1, "first")
end

function M.toggle_split()
  local ok = Split.toggle()
  Ui.update_hud()
  return ok
end

function M.toggle_inline()
  local enabled = Store.toggle_inline()
  Util.notify("Inline diffs " .. (enabled and "enabled" or "hidden"), vim.log.levels.INFO)
  return enabled
end

function M.list_files()
  Nav.list_files({
    on_accept = function(path)
      M.accept_file(path)
    end,
    on_accept_all = function()
      M.accept_all()
    end,
  })
end

function M.select_session()
  Nav.select_session({
    on_bound = function()
      refresh_views()
    end,
  })
end

--- Manually refresh diffs from active providers (pass `{ include_git = true }` to scan all git changes).
---@param opts? { include_git?: boolean }
function M.refresh(opts)
  Providers.refresh({
    include_git = opts and opts.include_git,
    cb = function()
      refresh_views()
    end,
  })
end

--- Public statusline API (works with lualine, mini.statusline, heirline, or native statusline).
function M.status()
  return Ui.status()
end

function M.statusline()
  return Ui.statusline()
end

--- Print concise status summary.
function M.print_status()
  local s = Store.summary()
  local parts = {
    string.format("Pending: %d/%d files (%d hunks, +%d -%d)", s.pending_files, s.total_files, s.pending_hunks, s.additions, s.deletions),
    string.format("Providers: opencode=%s, fs=%s", tostring(Providers.active.opencode), tostring(Providers.active.fs)),
  }
  if s.session_id then
    table.insert(parts, "Session: " .. (Store.session.title or s.session_id))
  end
  Util.notify(table.concat(parts, "\n"), vim.log.levels.INFO)
end

--- Stop providers and clean up overlays.
function M.stop()
  Providers.stop()
  Split.close_all()
  Ui.close_hud()
  Render.clear_all()
end

--- Register configurable keymaps.
local function setup_keymaps()
  local km = Config.get().keymaps
  if not km.enabled then
    return
  end

  local function map(mode, lhs, rhs, desc)
    if lhs and lhs ~= false and lhs ~= "" then
      vim.keymap.set(mode, lhs, rhs, { silent = true, desc = desc })
    end
  end

  map("n", km.next_hunk, M.next_hunk, "Confer: Next hunk")
  map("n", km.prev_hunk, M.prev_hunk, "Confer: Prev hunk")
  map("n", km.next_file, M.next_file, "Confer: Next changed file")
  map("n", km.prev_file, M.prev_file, "Confer: Prev changed file")
  map("n", km.accept_hunk, M.accept_hunk, "Confer: Accept hunk")
  map("n", km.accept_file, function()
    M.accept_file()
  end, "Confer: Accept buffer")
  map("n", km.accept_all, M.accept_all, "Confer: Accept all files")
  map("n", km.reject_hunk, M.reject_hunk, "Confer: Reject hunk")
  map("n", km.reject_file, M.reject_file, "Confer: Reject buffer")
  map("n", km.comment, function()
    M.comment({ visual = false })
  end, "Confer: Comment on hunk")
  map("x", km.comment, function()
    M.comment({ visual = true })
  end, "Confer: Comment on selection")
  map("n", km.approve, M.approve, "Confer: Approve buffer & tell agent")
  map("n", km.toggle_split, M.toggle_split, "Confer: Toggle side-by-side split")
  map("n", km.list_files, M.list_files, "Confer: List changed files")
  map("n", km.select_session, M.select_session, "Confer: Select OpenCode session")
  map("n", km.toggle_inline, M.toggle_inline, "Confer: Toggle inline diff")
end

--- Register `:Confer <subcommand>` with tab completion.
local function setup_commands()
  local subcommands = {
    accept = function()
      M.accept_hunk()
    end,
    ["accept-file"] = function()
      M.accept_file()
    end,
    ["accept-all"] = function()
      M.accept_all()
    end,
    reject = function()
      M.reject_hunk()
    end,
    ["reject-file"] = function()
      M.reject_file()
    end,
    comment = function()
      M.comment({ visual = false })
    end,
    approve = function()
      M.approve()
    end,
    split = function()
      M.toggle_split()
    end,
    list = function()
      M.list_files()
    end,
    session = function()
      M.select_session()
    end,
    toggle = function()
      M.toggle_inline()
    end,
    refresh = function()
      M.refresh({ include_git = false })
    end,
    ["refresh-git"] = function()
      M.refresh({ include_git = true })
    end,
    next = function()
      M.next_hunk()
    end,
    prev = function()
      M.prev_hunk()
    end,
    status = function()
      M.print_status()
    end,
  }

  local names = vim.tbl_keys(subcommands)
  table.sort(names)

  vim.api.nvim_create_user_command("Confer", function(cmd)
    local sub = (cmd.fargs[1] or "list"):lower()
    local fn = subcommands[sub]
    if fn then
      fn()
    else
      Util.notify("Unknown :Confer subcommand: " .. sub, vim.log.levels.ERROR)
    end
  end, {
    nargs = "?",
    complete = function(arg_lead)
      return vim.tbl_filter(function(item)
        return vim.startswith(item, arg_lead)
      end, names)
    end,
    desc = "Confer interactive agent code review",
  })
end

--- Register Neovim autocmds for live diff updates, HUD, colorschemes, and teardown.
local function setup_autocmds()
  augroup = vim.api.nvim_create_augroup("confer.core", { clear = true })

  local pending_text_bufs = {}
  local flush_text_changes = Util.debounce(function()
    local batch = pending_text_bufs
    pending_text_bufs = {}
    for buf in pairs(batch) do
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" then
        local name = vim.api.nvim_buf_get_name(buf)
        if name ~= "" then
          local norm = Util.normalize_path(name)
          if Store.get(norm) then
            Store.recompute(norm, Util.buf_get_lines(buf))
            Render.render_buf(buf)
            Split.refresh(buf)
          end
        end
      end
    end
    Ui.update_hud()
  end, 60)

  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = augroup,
    callback = function(ev)
      pending_text_bufs[ev.buf] = true
      flush_text_changes()
    end,
  })

  vim.api.nvim_create_autocmd("BufWipeout", {
    group = augroup,
    callback = function(ev)
      Render.clear_buf(ev.buf)
      Render.suppressed_bufs[ev.buf] = nil
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" then
        Store.evict_snapshot(name)
      end
    end,
  })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "BufReadPost" }, {
    group = augroup,
    callback = function(ev)
      Render.render_buf(ev.buf)
      Ui.update_hud()
    end,
  })

  vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "WinEnter", "WinResized" }, {
    group = augroup,
    callback = function(ev)
      if ev.event == "WinResized" then
        Render.render_visible()
      end
      Ui.update_hud()
    end,
  })

  vim.api.nvim_create_autocmd("ColorScheme", {
    group = augroup,
    callback = function()
      Ui.setup_highlights({ clear_managed = true })
      Render.invalidate()
      Render.render_visible({ force = true })
      Ui.update_hud()
    end,
  })

  vim.api.nvim_create_autocmd("OptionSet", {
    group = augroup,
    pattern = "background",
    callback = function()
      Ui.setup_highlights({ clear_managed = true })
      Render.invalidate()
      Render.render_visible({ force = true })
      Ui.update_hud()
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = augroup,
    callback = function()
      M.stop()
    end,
  })
end

--- Initialize `confer-nvim`.
---@param opts? table
function M.setup(opts)
  Config.setup(opts)
  Ui.setup_highlights()

  if not initialized then
    initialized = true

    Store.on_change(function(event, payload)
      vim.schedule(function()
        if event == "update" and payload and payload.path then
          refresh_views(payload.path)
        elseif event == "update" or event == "toggle" then
          refresh_views()
        elseif event == "session" then
          Ui.update_hud()
        end
      end)
    end)

    setup_autocmds()
    setup_commands()
  end

  setup_keymaps()

  -- Start providers (restarting cleanly if setup() is called again)
  Providers.stop()
  Providers.start({
    on_reload = function()
      refresh_views()
    end,
  })
end

return M
