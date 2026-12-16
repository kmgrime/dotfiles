--- Cross-hunk & cross-file navigation plus Snacks picker (with native vim.ui.select fallback)
--- for changed files and OpenCode session selection.

local Config = require("confer.config")
local Diff = require("confer.diff")
local Opencode = require("confer.providers.opencode")
local Render = require("confer.render")
local Split = require("confer.split")
local Store = require("confer.store")
local Ui = require("confer.ui")
local Util = require("confer.util")

local M = {}

--- Open a tracked file entry in the current window and optionally jump to a hunk.
---@param entry ConferFileEntry
---@param opts? { hunk?: "first"|"last"|integer }
function M.open_entry(entry, opts)
  opts = opts or {}
  if not entry then
    return
  end

  if entry.status == "deleted" then
    Split.open_deleted_preview(entry)
    Ui.update_hud()
    return
  end

  local cur_path = Util.normalize_path(vim.api.nvim_buf_get_name(0))
  if cur_path ~= entry.path then
    vim.cmd("edit " .. vim.fn.fnameescape(entry.path))
  end

  local buf = vim.api.nvim_get_current_buf()
  Store.recompute(entry.path, Util.buf_get_lines(buf))
  Render.render_buf(buf)

  if #entry.hunks > 0 then
    local target_idx = 1
    if opts.hunk == "last" then
      target_idx = #entry.hunks
    elseif type(opts.hunk) == "number" then
      target_idx = math.max(1, math.min(#entry.hunks, opts.hunk))
    end
    local hunk = entry.hunks[target_idx]
    local line = Diff.hunk_anchor_line(hunk, vim.api.nvim_buf_line_count(buf))
    vim.api.nvim_win_set_cursor(0, { line, 0 })
    pcall(vim.cmd, "normal! zz")
  end

  Ui.update_hud()
end

--- Resolve current buffer's tracked path (supporting split/deleted preview buffers).
---@return string
local function current_path()
  local buf = vim.api.nvim_get_current_buf()
  if vim.b[buf].confer_deleted_path then
    return Util.normalize_path(vim.b[buf].confer_deleted_path)
  end
  if vim.b[buf].confer_live_buf and vim.api.nvim_buf_is_valid(vim.b[buf].confer_live_buf) then
    return Util.normalize_path(vim.api.nvim_buf_get_name(vim.b[buf].confer_live_buf))
  end
  return Util.normalize_path(vim.api.nvim_buf_get_name(buf))
end

--- Step to the next (`dir = 1`) or previous (`dir = -1`) pending file.
---@param dir 1|-1
---@param hunk_pos? "first"|"last"
---@return boolean moved
function M.step_file(dir, hunk_pos)
  local pending = Store.list({ pending_only = true })
  if #pending == 0 then
    Util.notify("No pending confer changes.", vim.log.levels.INFO)
    return false
  end

  local cur = current_path()
  local cur_idx = nil
  for i, e in ipairs(pending) do
    if e.path == cur then
      cur_idx = i
      break
    end
  end

  local target_idx
  if not cur_idx then
    target_idx = dir > 0 and 1 or #pending
  else
    target_idx = ((cur_idx - 1 + dir) % #pending) + 1
  end

  M.open_entry(pending[target_idx], { hunk = hunk_pos or "first" })
  return true
end

--- Jump to the next (`dir = 1`) or previous (`dir = -1`) hunk, seamlessly flowing across pending files.
---@param dir 1|-1
---@return boolean moved
function M.step_hunk(dir)
  local pending = Store.list({ pending_only = true })
  if #pending == 0 then
    Util.notify("No pending confer changes.", vim.log.levels.INFO)
    return false
  end

  local cur = current_path()
  local entry = Store.get(cur)

  if entry and not entry.accepted and entry.status ~= "deleted" and #entry.hunks > 0 then
    local buf = vim.api.nvim_get_current_buf()
    local is_before_pane = vim.b[buf].confer_live_buf ~= nil
    local total = vim.api.nvim_buf_line_count(buf)
    local lnum = vim.api.nvim_win_get_cursor(0)[1]

    local function anchor_of(h)
      if is_before_pane then
        if total <= 0 then
          return 1
        end
        if h.count_a > 0 then
          return math.max(1, math.min(total, h.start_a))
        end
        return math.max(1, math.min(total, h.start_a + 1))
      end
      return Diff.hunk_anchor_line(h, total)
    end

    local active = is_before_pane and Diff.find_hunk_at_baseline_line(entry.hunks, lnum)
      or Diff.find_hunk_at_line(entry.hunks, lnum)

    local target_hunk = nil
    if active then
      -- If cursor is already inside a multi-line hunk, jump directly to adjacent hunk
      target_hunk = entry.hunks[active.index + dir]
    elseif dir > 0 then
      for _, h in ipairs(entry.hunks) do
        if anchor_of(h) > lnum then
          target_hunk = h
          break
        end
      end
    else
      for i = #entry.hunks, 1, -1 do
        local h = entry.hunks[i]
        if anchor_of(h) < lnum then
          target_hunk = h
          break
        end
      end
    end

    if target_hunk then
      vim.api.nvim_win_set_cursor(0, { anchor_of(target_hunk), 0 })
      pcall(vim.cmd, "normal! zz")
      Ui.update_hud()
      return true
    end

    -- Wrap inside the single pending file if there is only one pending file
    if #pending == 1 then
      local h = dir > 0 and entry.hunks[1] or entry.hunks[#entry.hunks]
      vim.api.nvim_win_set_cursor(0, { anchor_of(h), 0 })
      pcall(vim.cmd, "normal! zz")
      Ui.update_hud()
      return true
    end
  end

  return M.step_file(dir, dir > 0 and "first" or "last")
end

--- Build unified diff text for a picker preview.
---@param entry ConferFileEntry
---@return string
local function entry_preview_diff(entry)
  if entry.binary then
    return string.format("Binary file %s (%s)", entry.rel_path, entry.status)
  end
  if entry.accepted then
    return string.format("✓ Accepted: %s (no pending changes)", entry.rel_path)
  end
  local current = Store.get_current_lines(entry.path, entry.status)
  local udiff = Diff.format_unified(entry.baseline, current, entry.rel_path)
  if udiff == "" then
    return string.format("No textual diff for %s", entry.rel_path)
  end
  return udiff
end

--- Open a picker of changed files (`snacks.picker` if available, else native `vim.ui.select`).
---@param opts? { on_accept?: fun(path: string), on_accept_all?: fun() }
function M.list_files(opts)
  opts = opts or {}
  local cfg = Config.get().ui
  local all = Store.list({ pending_only = not cfg.show_accepted_in_picker })

  if #all == 0 then
    Util.notify("No tracked confer changes yet.", vim.log.levels.INFO)
    return
  end

  -- Sort pending files first, preserving relative order within each group
  local sorted = {}
  for _, e in ipairs(all) do
    if not e.accepted then
      table.insert(sorted, e)
    end
  end
  if cfg.show_accepted_in_picker then
    for _, e in ipairs(all) do
      if e.accepted then
        table.insert(sorted, e)
      end
    end
  end

  -- Preferred: Snacks picker with live unified diff preview and quick actions
  local ok_snacks, snacks = pcall(require, "snacks")
  if ok_snacks and snacks and snacks.picker and type(snacks.picker.pick) == "function" then
    local items = {}
    for idx, e in ipairs(sorted) do
      local status_char = e.status == "added" and "A" or (e.status == "deleted" and "D" or "M")
      table.insert(items, {
        idx = idx,
        text = string.format("%s %s", status_char, e.rel_path),
        file = e.path,
        entry = e,
        preview = {
          text = entry_preview_diff(e),
          ft = "diff",
        },
      })
    end

    snacks.picker.pick({
      title = "Confer Review Files  (<CR> open · <C-a> accept · <C-x> accept all)",
      items = items,
      preview = "preview",
      format = function(item)
        local e = item.entry
        local badge = e.accepted and { "✓ ", "DiagnosticOk" } or { "● ", "DiagnosticWarn" }
        local st_hl = e.status == "added" and "DiagnosticOk"
          or (e.status == "deleted" and "DiagnosticError" or "DiagnosticInfo")
        local st_ch = e.status == "added" and "A " or (e.status == "deleted" and "D " or "M ")
        local ret = {
          badge,
          { st_ch, st_hl },
          { e.rel_path, e.accepted and "Comment" or "Normal" },
        }
        if not e.accepted then
          table.insert(ret, { string.format("  +%d", e.additions), "DiagnosticOk" })
          table.insert(ret, { string.format(" -%d", e.deletions), "DiagnosticError" })
          if #e.hunks > 0 then
            table.insert(ret, { string.format(" (%d)", #e.hunks), "Comment" })
          end
        else
          table.insert(ret, { "  accepted", "Comment" })
        end
        return ret
      end,
      confirm = function(picker, item)
        picker:close()
        if item and item.entry then
          M.open_entry(item.entry, { hunk = "first" })
        end
      end,
      actions = {
        confer_accept = function(picker, item)
          if item and item.entry and not item.entry.accepted then
            if opts.on_accept then
              opts.on_accept(item.entry.path)
            else
              Store.accept_file(item.entry.path)
            end
            picker:close()
            vim.schedule(function()
              if #Store.list({ pending_only = true }) > 0 then
                M.list_files(opts)
              end
            end)
          end
        end,
        confer_accept_all = function(picker)
          picker:close()
          if opts.on_accept_all then
            opts.on_accept_all()
          else
            Store.accept_all()
          end
        end,
      },
      win = {
        input = {
          keys = {
            ["<C-a>"] = { "confer_accept", mode = { "n", "i" } },
            ["<C-x>"] = { "confer_accept_all", mode = { "n", "i" } },
          },
        },
      },
    })
    return
  end

  -- Zero-dependency fallback: native vim.ui.select
  vim.ui.select(sorted, {
    prompt = "Confer Review Files:",
    format_item = function(e)
      local badge = e.accepted and "[ok]" or "[pending]"
      local stats = e.accepted and "" or string.format(" (+%d -%d, %d hunks)", e.additions, e.deletions, #e.hunks)
      return string.format("%s %s%s", badge, e.rel_path, stats)
    end,
  }, function(choice)
    if choice then
      M.open_entry(choice, { hunk = "first" })
    end
  end)
end

--- Pick and bind an OpenCode session (works with Snacks or native vim.ui.select).
---@param opts? { all?: boolean, on_bound?: fun(session: table) }
function M.select_session(opts)
  opts = opts or {}
  if not Opencode.is_available() then
    Util.notify("OpenCode CLI not found on PATH.", vim.log.levels.WARN)
    return
  end

  Opencode.list_sessions({ all = opts.all, limit = 30 }, function(sessions, err)
    if err then
      Util.notify("Failed to list OpenCode sessions: " .. tostring(err), vim.log.levels.ERROR)
      return
    end
    if #sessions == 0 and not opts.all then
      -- Retry across all workspaces if none matched current cwd
      M.select_session({ all = true, on_bound = opts.on_bound })
      return
    end
    if #sessions == 0 then
      Util.notify("No OpenCode sessions found.", vim.log.levels.INFO)
      return
    end

    vim.ui.select(sessions, {
      prompt = "Select OpenCode session to track:",
      format_item = function(s)
        local active = (s.id == Store.session.session_id) and "● " or "  "
        local title = (s.title and s.title ~= "") and s.title or s.id
        local dir = s.location and s.location.directory or ""
        return string.format("%s%s  [%s]", active, title, vim.fn.fnamemodify(dir, ":~"))
      end,
    }, function(choice)
      if not choice then
        return
      end
      Opencode.bind_session(choice, true)
      Opencode.sync_diff({
        notify = false,
        cb = function()
          Util.notify("Tracking OpenCode session: " .. (choice.title or choice.id), vim.log.levels.INFO)
          if opts.on_bound then
            opts.on_bound(choice)
          end
        end,
      })
    end)
  end)
end

return M
