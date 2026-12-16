--- Interactive feedback bridge for confer-nvim.
--- Opens a lightweight comment popup (`<CR>` submits immediately, `<C-e>` pastes without submitting,
--- `<C-j>` inserts a newline, `<Esc>` cancels) and sends formatted context to whichever agent
--- backend is available: sidekick.nvim, any Neovim :terminal (OpenCode/Pi/Claude/Codex),
--- OpenCode HTTP API, or a user-supplied custom callback.

local Config = require("confer.config")
local Diff = require("confer.diff")
local Opencode = require("confer.providers.opencode")
local Store = require("confer.store")
local Util = require("confer.util")

local M = {}

---@class ConferCommentContext
---@field path string
---@field rel_path string
---@field line_start integer
---@field line_end integer
---@field hunk? ConferHunk
---@field is_visual boolean
---@field entry? ConferFileEntry

--- Build a `sidekick.Text[]` array from a plain string so curly braces in code aren't expanded.
---@param msg string
---@return table[]
local function to_sidekick_text(msg)
  local lines = vim.split(msg, "\n", { plain = true })
  local out = {}
  for _, line in ipairs(lines) do
    table.insert(out, { { line } })
  end
  return out
end

--- Capture context (file, line range, optional hunk) from current cursor or visual selection.
---@param opts? { visual?: boolean, whole_file?: boolean }
---@return ConferCommentContext?
function M.capture_context(opts)
  opts = opts or {}
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.b[buf].confer_deleted_path
  if not path and vim.b[buf].confer_live_buf then
    local lb = vim.b[buf].confer_live_buf
    if vim.api.nvim_buf_is_valid(lb) then
      buf = lb
    end
  end
  if not path then
    if vim.bo[buf].buftype ~= "" then
      return nil
    end
    path = vim.api.nvim_buf_get_name(buf)
  end
  if not path or path == "" then
    return nil
  end

  local norm = Util.normalize_path(path)
  local entry = Store.get(norm)
  local rel = (entry and entry.rel_path) or Util.rel_path(norm, Store.session.directory or Util.workspace_root())

  local line_start = vim.api.nvim_win_get_cursor(0)[1]
  local line_end = line_start
  local is_visual = false
  local hunk = nil

  if opts.whole_file then
    line_start = 1
    line_end = vim.api.nvim_buf_line_count(buf)
  elseif opts.visual then
    local mode = vim.fn.mode()
    local vstart, vend
    if mode == "v" or mode == "V" or mode == "\22" then
      vstart = vim.fn.line("v")
      vend = vim.fn.line(".")
    else
      vstart = vim.fn.line("'<")
      vend = vim.fn.line("'>")
    end
    if vstart > 0 and vend > 0 then
      line_start = math.min(vstart, vend)
      line_end = math.max(vstart, vend)
      is_visual = true
    end
  elseif entry and not entry.accepted then
    hunk = Diff.find_hunk_at_line(entry.hunks, line_start)
    if hunk then
      if hunk.count_b > 0 then
        line_start = hunk.start_b
        line_end = hunk.start_b + hunk.count_b - 1
      else
        line_start = math.max(1, hunk.start_b)
        line_end = line_start
      end
    end
  end

  return {
    path = norm,
    rel_path = rel,
    line_start = line_start,
    line_end = line_end,
    hunk = hunk,
    is_visual = is_visual,
    entry = entry,
  }
end

--- Format reference string (`@rel/path:Lstart-Lend` or `@rel/path`).
---@param ctx ConferCommentContext
---@param whole_file? boolean
---@return string
function M.format_ref(ctx, whole_file)
  if whole_file then
    return "@" .. ctx.rel_path
  end
  if ctx.line_start == ctx.line_end then
    return string.format("@%s:L%d", ctx.rel_path, ctx.line_start)
  end
  return string.format("@%s:L%d-L%d", ctx.rel_path, ctx.line_start, ctx.line_end)
end

--- Build the final message to send to the agent.
---@param ctx ConferCommentContext
---@param message string
---@param opts? { whole_file?: boolean }
---@return string
function M.format_message(ctx, message, opts)
  opts = opts or {}
  local cfg = Config.get().bridge
  if type(cfg.format) == "function" then
    local ok, custom = pcall(cfg.format, ctx, message)
    if ok and type(custom) == "string" and custom ~= "" then
      return custom
    end
  end

  local ref = M.format_ref(ctx, opts.whole_file)
  local parts = {}

  if opts.whole_file and message:find(ref, 1, true) then
    table.insert(parts, message)
  else
    table.insert(parts, string.format("%s\n%s", ref, message))
  end

  if cfg.include_hunk_context and ctx.hunk then
    local diff_lines = {}
    for _, l in ipairs(ctx.hunk.removed) do
      table.insert(diff_lines, "- " .. l)
    end
    for _, l in ipairs(ctx.hunk.added) do
      table.insert(diff_lines, "+ " .. l)
    end
    if #diff_lines > 0 then
      table.insert(parts, "```diff\n" .. table.concat(diff_lines, "\n") .. "\n```")
    end
  end

  return table.concat(parts, "\n")
end

--- Try sending through `sidekick.nvim` when an attached/running Sidekick session exists.
---@param message string
---@param opts { submit: boolean, focus: boolean }
---@return boolean sent
local function send_via_sidekick(message, opts)
  local ok_state, SidekickState = pcall(require, "sidekick.cli.state")
  local ok_cli, SidekickCli = pcall(require, "sidekick.cli")
  if not ok_state or not ok_cli then
    return false
  end

  local cfg = Config.get().bridge
  local base_name = (cfg.agent and cfg.agent ~= "" and cfg.agent ~= "auto") and cfg.agent or nil

  -- Prefer sessions in the current workspace cwd before falling back to other attached sessions
  local states = SidekickState.get({ attached = true, cwd = true, name = base_name })
  if #states == 0 then
    states = SidekickState.get({ started = true, cwd = true, name = base_name })
  end
  if #states == 0 then
    states = SidekickState.get({ attached = true, name = base_name })
  end
  if #states == 0 then
    return false
  end

  -- Prefer an open terminal session matching our agent or current cwd
  local chosen = states[1]
  for _, st in ipairs(states) do
    if st.terminal and st.terminal:is_open() then
      chosen = st
      break
    end
  end

  local send_opts = {
    text = to_sidekick_text(message),
    submit = opts.submit,
    focus = opts.focus,
    filter = {},
  }
  if chosen.session and chosen.session.id then
    send_opts.filter.session = chosen.session.id
  elseif chosen.tool and chosen.tool.name then
    send_opts.name = chosen.tool.name
  end

  local ok = pcall(SidekickCli.send, send_opts)
  return ok
end

--- Find an open Neovim `:terminal` buffer matching configured agent patterns (OpenCode, Pi, Claude, Codex, ...).
---@return integer? buf, integer? win, integer? job_id
local function find_agent_terminal()
  local cfg = Config.get().bridge
  local patterns = {}
  if cfg.agent and cfg.agent ~= "" and cfg.agent ~= "auto" then
    table.insert(patterns, cfg.agent:lower())
  else
    for _, p in ipairs(cfg.terminal_patterns or {}) do
      table.insert(patterns, p:lower())
    end
  end

  local best = nil
  local cur_tab = vim.api.nvim_get_current_tabpage()

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "terminal" then
      local job_id = vim.b[buf].terminal_job_id
      if job_id and job_id > 0 and vim.fn.jobwait({ job_id }, 0)[1] == -1 then
        local name = (vim.api.nvim_buf_get_name(buf) or ""):lower()
        local title = tostring(vim.b[buf].term_title or ""):lower()
        local haystack = name .. " " .. title
        local matched = false
        for _, pat in ipairs(patterns) do
          if haystack:find(pat, 1, true) then
            matched = true
            break
          end
        end
        if matched then
          local win = vim.fn.bufwinid(buf)
          local visible_here = win ~= -1 and vim.api.nvim_win_get_tabpage(win) == cur_tab
          local score = visible_here and 2 or 1
          if not best or score > best.score then
            best = { buf = buf, win = win, job_id = job_id, score = score }
          end
        end
      end
    end
  end

  if best then
    return best.buf, best.win, best.job_id
  end
  return nil, nil, nil
end

--- Try sending through a generic Neovim `:terminal` buffer (works with `:term`, snacks.terminal, toggleterm, Pi, etc.).
---@param message string
---@param opts { submit: boolean, focus: boolean }
---@return boolean sent
local function send_via_terminal(message, opts)
  local _, win, job_id = find_agent_terminal()
  if not job_id then
    return false
  end

  -- Bracketed paste handles multi-line messages cleanly in TUIs like OpenCode and Pi
  local payload = "\27[200~" .. message .. "\27[201~"
  local ok = pcall(vim.api.nvim_chan_send, job_id, payload)
  if not ok then
    return false
  end

  if opts.submit then
    vim.defer_fn(function()
      pcall(vim.api.nvim_chan_send, job_id, "\r")
    end, 60)
  end

  if opts.focus and win and win ~= -1 and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_set_current_win(win)
    vim.cmd("startinsert")
  end
  return true
end

--- Try sending via OpenCode v2 HTTP API (`POST /api/session/{id}/prompt`).
---@param message string
---@param opts { submit: boolean }
---@return boolean dispatched
local function send_via_opencode_api(message, opts)
  if not Opencode.is_available() then
    return false
  end
  Opencode.send_prompt(message, {
    submit = opts.submit,
    cb = function(ok, err)
      if not ok then
        Util.notify("Failed to send prompt to OpenCode API: " .. tostring(err), vim.log.levels.ERROR)
      end
    end,
  })
  return true
end

--- Dispatch a message through the configured (or auto-detected) bridge backend.
---@param message string
---@param opts? { submit?: boolean, focus?: boolean, ctx?: ConferCommentContext }
---@return boolean sent, string? backend_used
function M.send(message, opts)
  opts = opts or {}
  local submit = opts.submit ~= false
  local focus = opts.focus == true
  local cfg = Config.get().bridge
  local backend = cfg.backend or "auto"

  if backend == "custom" then
    if type(cfg.custom_send) == "function" then
      local ok = cfg.custom_send(message, { submit = submit, focus = focus, ctx = opts.ctx })
      return ok == true, "custom"
    end
    Util.notify("confer.bridge.custom_send is not configured.", vim.log.levels.ERROR)
    return false, nil
  end

  if backend == "sidekick" then
    return send_via_sidekick(message, { submit = submit, focus = focus }), "sidekick"
  elseif backend == "terminal" then
    return send_via_terminal(message, { submit = submit, focus = focus }), "terminal"
  elseif backend == "opencode_api" then
    return send_via_opencode_api(message, { submit = submit }), "opencode_api"
  end

  -- Auto-detection order: sidekick -> generic Neovim :terminal -> OpenCode HTTP API -> custom
  if send_via_sidekick(message, { submit = submit, focus = focus }) then
    return true, "sidekick"
  end
  if send_via_terminal(message, { submit = submit, focus = focus }) then
    return true, "terminal"
  end
  if send_via_opencode_api(message, { submit = submit }) then
    return true, "opencode_api"
  end
  if type(cfg.custom_send) == "function" then
    if cfg.custom_send(message, { submit = submit, focus = focus, ctx = opts.ctx }) then
      return true, "custom"
    end
  end

  Util.notify(
    "No active agent window found (Sidekick, :terminal, or OpenCode session). Open your agent first.",
    vim.log.levels.WARN
  )
  return false, nil
end

--- Open the compact floating comment popup anchored to `ctx`.
--- `<CR>` submits immediately, `<C-e>` pastes without submitting, `<C-j>` inserts newline, `<Esc>` cancels.
---@param opts? { visual?: boolean, whole_file?: boolean, prefill?: string, on_sent?: fun() }
function M.open_comment_popup(opts)
  opts = opts or {}
  local ctx = M.capture_context({ visual = opts.visual, whole_file = opts.whole_file })
  if not ctx then
    Util.notify("Open a file buffer to comment on changes.", vim.log.levels.WARN)
    return
  end

  -- Exit visual mode cleanly before opening float
  if opts.visual then
    local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
    vim.api.nvim_feedkeys(esc, "nx", false)
  end

  local cfg = Config.get().bridge
  local ref = M.format_ref(ctx, opts.whole_file)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "markdown"

  local initial = opts.prefill or ""
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { initial })

  local max_w = math.max(20, vim.o.columns - 4)
  local width = math.min(max_w, math.min(84, math.max(40, math.floor(vim.o.columns * 0.6))))
  local height = math.min(3, math.max(1, vim.o.lines - 4))
  local row = math.max(1, math.floor((vim.o.lines - height) / 2) - 2)
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Confer · " .. ref .. " ",
    title_pos = "left",
    footer = " <CR> send · <C-e> paste · <C-j> nl · <C-c>/q cancel ",
    footer_pos = "right",
  })

  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].winhighlight = "Normal:ConferHud,FloatBorder:ConferHudBorder,FloatTitle:ConferHudAccent,FloatFooter:ConferHudBorder,EndOfBuffer:ConferHud"
  vim.wo[win].winblend = 0

  local closed = false
  local function close()
    if closed then
      return
    end
    closed = true
    vim.cmd("stopinsert")
    if vim.api.nvim_win_is_valid(win) then
      pcall(vim.api.nvim_win_close, win, true)
    end
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end

  local function finish(submit, focus)
    if closed then
      return
    end
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local text = vim.trim(table.concat(lines, "\n"))
    close()
    if text == "" then
      return
    end
    local formatted = M.format_message(ctx, text, { whole_file = opts.whole_file })
    local sent, used = M.send(formatted, { submit = submit, focus = focus, ctx = ctx })
    if sent then
      if opts.on_sent then
        pcall(opts.on_sent)
      end
      if submit then
        Util.notify(string.format("Sent to %s (%s)", used or "agent", ref), vim.log.levels.INFO)
      end
    end
  end

  local map_opts = { buffer = buf, silent = true, nowait = true }

  -- <CR> submits immediately (default) or pastes depending on `submit_on_cr`
  local cr_submit = cfg.submit_on_cr ~= false
  vim.keymap.set({ "i", "n" }, "<CR>", function()
    finish(cr_submit, not cr_submit and cfg.focus_on_paste)
  end, map_opts)

  -- <C-e> pastes into agent input without submitting (and focuses it)
  vim.keymap.set({ "i", "n" }, "<C-e>", function()
    finish(false, cfg.focus_on_paste ~= false)
  end, map_opts)

  -- <C-s> always forces submit
  vim.keymap.set({ "i", "n" }, "<C-s>", function()
    finish(true, false)
  end, map_opts)

  -- <C-j> / <S-CR> inserts a newline for multi-line instructions
  vim.keymap.set("i", "<C-j>", "<CR>", map_opts)
  vim.keymap.set("i", "<S-CR>", "<CR>", map_opts)

  -- Cancel keys: in Insert mode <Esc> exits to Normal mode for Vim edits;
  -- <Esc> or `q` in Normal mode (or <C-c> in either mode) closes immediately.
  vim.keymap.set("n", "<Esc>", close, map_opts)
  vim.keymap.set({ "i", "n" }, "<C-c>", close, map_opts)
  vim.keymap.set("n", "q", close, map_opts)

  vim.api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    once = true,
    callback = close,
  })

  -- Place cursor at end of prefilled text and enter insert mode
  vim.api.nvim_win_set_cursor(win, { 1, #initial })
  vim.cmd("startinsert!")
end

return M
