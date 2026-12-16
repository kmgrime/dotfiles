--- Toggleable side-by-side native vimdiff view (before scratch buffer vs live buffer),
--- plus read-only inspection view for files deleted by an agent.

local Render = require("confer.render")
local Store = require("confer.store")
local Util = require("confer.util")

local M = {}

---@class ConferSplitState
---@field live_buf integer
---@field live_win integer
---@field before_buf integer
---@field before_win integer
---@field path string

---@type table<integer, ConferSplitState> keyed by live_buf
M.active = {}

local deleted_ns = vim.api.nvim_create_namespace("confer.deleted")

--- Check whether a live buffer currently has an open side-by-side split.
---@param live_buf integer
---@return boolean
function M.is_open(live_buf)
  local st = M.active[live_buf]
  if not st then
    return false
  end
  return vim.api.nvim_win_is_valid(st.before_win) and vim.api.nvim_buf_is_valid(st.before_buf)
end

--- Close the side-by-side split associated with `live_buf` and restore inline rendering.
---@param live_buf integer
function M.close(live_buf)
  local st = M.active[live_buf]
  if not st then
    return
  end
  M.active[live_buf] = nil

  if vim.api.nvim_win_is_valid(st.live_win) then
    vim.api.nvim_win_call(st.live_win, function()
      pcall(vim.cmd, "diffoff")
    end)
  end
  if vim.api.nvim_win_is_valid(st.before_win) then
    pcall(vim.api.nvim_win_close, st.before_win, true)
  end
  if vim.api.nvim_buf_is_valid(st.before_buf) then
    pcall(vim.api.nvim_buf_delete, st.before_buf, { force = true })
  end

  Render.set_suppressed(live_buf, false)
end

--- Close all active side-by-side splits.
function M.close_all()
  for live_buf in pairs(vim.deepcopy(M.active)) do
    M.close(live_buf)
  end
end

--- Refresh the left "before" buffer of an open split after accepting/rejecting a hunk.
---@param live_buf integer
function M.refresh(live_buf)
  local st = M.active[live_buf]
  if not st then
    return
  end
  if not vim.api.nvim_buf_is_valid(st.before_buf) or not vim.api.nvim_win_is_valid(st.before_win) then
    M.close(live_buf)
    return
  end

  local entry = Store.get(st.path)
  if not entry or entry.accepted then
    M.close(live_buf)
    return
  end

  vim.bo[st.before_buf].modifiable = true
  vim.api.nvim_buf_set_lines(st.before_buf, 0, -1, false, entry.baseline)
  vim.bo[st.before_buf].modifiable = false
  pcall(vim.cmd, "diffupdate")
end

--- Open side-by-side before/after split for `live_buf`.
---@param live_buf? integer
---@return boolean
function M.open(live_buf)
  live_buf = live_buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(live_buf) then
    return false
  end

  -- If called from the "before" scratch buffer, resolve its paired live_buf BEFORE checking buftype
  if vim.b[live_buf].confer_live_buf then
    live_buf = vim.b[live_buf].confer_live_buf
  end
  if not vim.api.nvim_buf_is_valid(live_buf) or vim.bo[live_buf].buftype ~= "" then
    return false
  end

  if M.is_open(live_buf) then
    M.refresh(live_buf)
    return true
  end

  local path = Util.normalize_path(vim.api.nvim_buf_get_name(live_buf))
  local entry = Store.get(path)
  if not entry or entry.accepted then
    Util.notify("No pending confer changes for this buffer.", vim.log.levels.INFO)
    return false
  end

  local live_win = vim.fn.bufwinid(live_buf)
  if live_win == -1 then
    live_win = vim.api.nvim_get_current_win()
  end

  local ft = vim.bo[live_buf].filetype
  local buf_name = "confer-before://" .. entry.rel_path
  local stale = vim.fn.bufnr(buf_name)
  if stale ~= -1 and vim.api.nvim_buf_is_valid(stale) then
    pcall(vim.api.nvim_buf_delete, stale, { force = true })
  end

  local before_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[before_buf].buftype = "nofile"
  vim.bo[before_buf].bufhidden = "wipe"
  vim.bo[before_buf].swapfile = false
  vim.bo[before_buf].buflisted = false
  vim.b[before_buf].confer_live_buf = live_buf
  vim.b[before_buf].confer_path = path

  pcall(vim.api.nvim_buf_set_name, before_buf, buf_name)
  vim.api.nvim_buf_set_lines(before_buf, 0, -1, false, entry.baseline)
  vim.bo[before_buf].modifiable = false
  if ft ~= "" then
    vim.bo[before_buf].filetype = ft
  end

  -- Open left split beside live_win
  vim.api.nvim_set_current_win(live_win)
  vim.cmd("leftabove vertical split")
  local before_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(before_win, before_buf)

  -- Enable native vimdiff on both panes
  vim.api.nvim_win_call(before_win, function()
    vim.cmd("diffthis")
  end)
  vim.api.nvim_win_call(live_win, function()
    vim.cmd("diffthis")
  end)

  -- Return focus to live editable buffer
  vim.api.nvim_set_current_win(live_win)

  M.active[live_buf] = {
    live_buf = live_buf,
    live_win = live_win,
    before_buf = before_buf,
    before_win = before_win,
    path = path,
  }

  -- Pause inline extmarks so native diff isn't visually doubled
  Render.set_suppressed(live_buf, true)

  -- Press `q` in the read-only before pane to close split view cleanly
  vim.keymap.set("n", "q", function()
    M.close(live_buf)
  end, { buffer = before_buf, silent = true, desc = "Close confer split diff" })

  -- Auto-cleanup if the user closes either the before pane or the live pane manually
  local split_augroup = vim.api.nvim_create_augroup("confer.split." .. live_buf, { clear = true })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = split_augroup,
    callback = function(ev)
      local closed_win = tonumber(ev.match)
      if closed_win == before_win or closed_win == live_win then
        pcall(vim.api.nvim_del_augroup_by_id, split_augroup)
        vim.schedule(function()
          M.close(live_buf)
        end)
      end
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = split_augroup,
    buffer = before_buf,
    once = true,
    callback = function()
      pcall(vim.api.nvim_del_augroup_by_id, split_augroup)
      vim.schedule(function()
        M.close(live_buf)
      end)
    end,
  })

  return true
end

--- Toggle side-by-side split view for the current buffer (or its paired live buffer).
---@param buf? integer
---@return boolean
function M.toggle(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  local live_buf = vim.b[buf].confer_live_buf or buf
  if M.is_open(live_buf) then
    M.close(live_buf)
    return false
  end
  return M.open(live_buf)
end

--- Open a read-only preview buffer showing the contents of a file deleted by an agent.
---@param entry ConferFileEntry
---@return integer buf
function M.open_deleted_preview(entry)
  local title = "confer-deleted://" .. entry.rel_path
  local existing = vim.fn.bufnr(title)
  if existing ~= -1 and vim.api.nvim_buf_is_valid(existing) then
    vim.api.nvim_set_current_buf(existing)
    return existing
  end

  local buf = vim.api.nvim_create_buf(true, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.b[buf].confer_deleted_path = entry.path

  pcall(vim.api.nvim_buf_set_name, buf, title)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, entry.baseline)
  vim.bo[buf].modifiable = false

  local ft = vim.filetype.match({ filename = entry.path })
  if ft then
    vim.bo[buf].filetype = ft
  end

  vim.api.nvim_set_current_buf(buf)

  local count = vim.api.nvim_buf_line_count(buf)
  for row = 0, count - 1 do
    pcall(vim.api.nvim_buf_set_extmark, buf, deleted_ns, row, 0, {
      line_hl_group = "ConferDelete",
      sign_text = "-",
      sign_hl_group = "ConferSignDelete",
      priority = 140,
    })
  end

  return buf
end

return M
