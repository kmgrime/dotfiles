--- Theme-adaptive highlights, statusline helpers, and compact floating review HUD.
--- Works cleanly across transparent, opaque, dark, light, and minimal colorschemes.

local Config = require("confer.config")
local Diff = require("confer.diff")
local Store = require("confer.store")

local M = {}

local hud_ns = vim.api.nvim_create_namespace("confer.hud")

---@type { win?: integer, buf?: integer, sig?: string }
local hud = {}

--- Fetch a resolved highlight table safely (resolving links).
---@param name string
---@return table
local function get_hl(name)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  return (ok and type(hl) == "table") and hl or {}
end

--- Convert 24-bit integer RGB to (r, g, b).
---@param color integer
---@return integer, integer, integer
local function int_to_rgb(color)
  local r = math.floor(color / 0x10000) % 0x100
  local g = math.floor(color / 0x100) % 0x100
  local b = color % 0x100
  return r, g, b
end

--- Convert (r, g, b) components to 24-bit integer RGB.
---@param r number
---@param g number
---@param b number
---@return integer
local function rgb_to_int(r, g, b)
  local cr = math.max(0, math.min(255, math.floor(r + 0.5)))
  local cg = math.max(0, math.min(255, math.floor(g + 0.5)))
  local cb = math.max(0, math.min(255, math.floor(b + 0.5)))
  return cr * 0x10000 + cg * 0x100 + cb
end

--- Blend color `a` toward color `b` by `alpha` in `[0, 1]`.
---@param a integer
---@param b integer
---@param alpha number
---@return integer
local function blend(a, b, alpha)
  local ar, ag, ab = int_to_rgb(a)
  local br, bg, bb = int_to_rgb(b)
  return rgb_to_int(ar + (br - ar) * alpha, ag + (bg - ag) * alpha, ab + (bb - ab) * alpha)
end

--- Define theme-adaptive `Confer*` highlight groups (all with `default = true`).
--- Automatically adapts to dark/light and transparent/opaque colorschemes.
---@param opts? { clear_managed?: boolean }
function M.setup_highlights(opts)
  opts = opts or {}
  if opts.clear_managed then
    for _, group in ipairs({
      "ConferAdd",
      "ConferAddInline",
      "ConferDelete",
      "ConferDeleteInline",
      "ConferSignAdd",
      "ConferSignChange",
      "ConferSignDelete",
      "ConferHud",
      "ConferHudBorder",
      "ConferHudAccent",
      "ConferHudAdd",
      "ConferHudDel",
      "ConferHudWarn",
    }) do
      pcall(vim.api.nvim_set_hl, 0, group, {})
    end
  end

  local is_light = vim.o.background == "light"
  local normal = get_hl("Normal")
  local normal_float = get_hl("NormalFloat")
  local float_border = get_hl("FloatBorder")
  local diff_add = get_hl("DiffAdd")
  local diff_del = get_hl("DiffDelete")
  local diag_ok = get_hl("DiagnosticOk")
  local diag_warn = get_hl("DiagnosticWarn")
  local diag_err = get_hl("DiagnosticError")
  local special = get_hl("Special")

  local base_bg = normal.bg or (is_light and 0xf5f5f5 or 0x1c1c24)
  local ok_fg = diag_ok.fg or (is_light and 0x2a7a42 or 0x6fd08c)
  local warn_fg = diag_warn.fg or (is_light and 0xa66a00 or 0xf0c674)
  local err_fg = diag_err.fg or (is_light and 0xb83242 or 0xe86c7a)

  -- Added / deleted line backgrounds: follow colorscheme's DiffAdd / DiffDelete first,
  -- otherwise derive a tasteful subtle tint relative to background polarity.
  local add_bg = diff_add.bg or blend(base_bg, ok_fg, is_light and 0.16 or 0.22)
  local del_bg = diff_del.bg or blend(base_bg, diff_del.fg or err_fg, is_light and 0.16 or 0.24)

  -- Word-level inline highlights: intensify the line tint toward ok/err accent so they
  -- always stay legible on dark, light, high-contrast, and monochrome themes alike.
  local add_inline_bg = blend(add_bg, ok_fg, is_light and 0.28 or 0.32)
  local del_inline_bg = blend(del_bg, err_fg, is_light and 0.28 or 0.34)

  vim.api.nvim_set_hl(0, "ConferAdd", { default = true, bg = add_bg })
  vim.api.nvim_set_hl(0, "ConferAddInline", { default = true, bg = add_inline_bg, bold = true })
  vim.api.nvim_set_hl(0, "ConferDelete", { default = true, bg = del_bg })
  vim.api.nvim_set_hl(0, "ConferDeleteInline", { default = true, bg = del_inline_bg, bold = true })

  vim.api.nvim_set_hl(0, "ConferSignAdd", { default = true, link = "DiagnosticOk" })
  vim.api.nvim_set_hl(0, "ConferSignChange", { default = true, link = "DiagnosticWarn" })
  vim.api.nvim_set_hl(0, "ConferSignDelete", { default = true, link = "DiagnosticError" })

  -- Floating UI highlights: strictly unify `bg` across float interior, border, and badges
  -- so both transparent (bg = nil) and opaque themes render seamlessly without seams.
  local float_bg = normal_float.bg
  local float_fg = normal_float.fg or normal.fg
  local border_fg = float_border.fg or float_fg

  vim.api.nvim_set_hl(0, "ConferHud", { default = true, fg = float_fg, bg = float_bg })
  vim.api.nvim_set_hl(0, "ConferHudBorder", { default = true, fg = border_fg, bg = float_bg })
  vim.api.nvim_set_hl(0, "ConferHudAccent", { default = true, fg = special.fg or float_fg, bg = float_bg, bold = true })
  vim.api.nvim_set_hl(0, "ConferHudAdd", { default = true, fg = ok_fg, bg = float_bg })
  vim.api.nvim_set_hl(0, "ConferHudDel", { default = true, fg = err_fg, bg = float_bg })
  vim.api.nvim_set_hl(0, "ConferHudWarn", { default = true, fg = warn_fg, bg = float_bg })
end

--- Structured status payload for any statusline plugin (lualine, mini.statusline, heirline, etc.).
---@return table
function M.status()
  return Store.summary()
end

--- Formatted statusline string (returns "" when idle with no pending files).
---@return string
function M.statusline()
  local s = Store.summary()
  if s.pending_files == 0 then
    if s.busy then
      return "Confer …"
    end
    return ""
  end

  local parts = {
    string.format("Confer %d/%d", s.pending_files, s.total_files),
  }
  if s.pending_hunks > 0 then
    table.insert(parts, string.format("%d %s", s.pending_hunks, s.pending_hunks == 1 and "hunk" or "hunks"))
  end
  if s.busy then
    table.insert(parts, "…")
  end
  return table.concat(parts, " · ")
end

--- Close the floating review HUD if open.
function M.close_hud()
  if hud.win and vim.api.nvim_win_is_valid(hud.win) then
    pcall(vim.api.nvim_win_close, hud.win, true)
  end
  if hud.buf and vim.api.nvim_buf_is_valid(hud.buf) then
    pcall(vim.api.nvim_buf_delete, hud.buf, { force = true })
  end
  hud = {}
end

--- Resolve the active confer entry for the current buffer (normal or deleted-preview or before-split).
---@param buf integer
---@return ConferFileEntry?, integer? live_buf
local function current_entry_for_buf(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return nil, nil
  end
  if vim.b[buf].confer_deleted_path then
    return Store.get(vim.b[buf].confer_deleted_path), buf
  end
  if vim.b[buf].confer_live_buf then
    local lb = vim.b[buf].confer_live_buf
    if vim.api.nvim_buf_is_valid(lb) then
      return Store.get(vim.api.nvim_buf_get_name(lb)), lb
    end
  end
  if vim.bo[buf].buftype ~= "" then
    return nil, nil
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    return nil, nil
  end
  return Store.get(name), buf
end

--- Refresh the compact non-focusable top-right review HUD inside the current window.
function M.update_hud()
  local cfg = Config.get().ui
  if cfg.hud ~= "float" then
    M.close_hud()
    return
  end

  local win = vim.api.nvim_get_current_win()
  if not vim.api.nvim_win_is_valid(win) then
    M.close_hud()
    return
  end
  -- Skip floating windows (like pickers, comment popups, LSP hover)
  local wcfg = vim.api.nvim_win_get_config(win)
  if wcfg.relative and wcfg.relative ~= "" then
    return
  end

  local buf = vim.api.nvim_win_get_buf(win)
  local entry = current_entry_for_buf(buf)
  if not entry or entry.accepted then
    M.close_hud()
    return
  end

  local pending = Store.list({ pending_only = true })
  local file_idx = 1
  for i, e in ipairs(pending) do
    if e.path == entry.path then
      file_idx = i
      break
    end
  end

  local lnum = vim.api.nvim_win_get_cursor(win)[1]
  local active_hunk = Diff.find_hunk_at_line(entry.hunks, lnum)
  local hunk_label
  if entry.status == "deleted" then
    hunk_label = "deleted"
  elseif entry.binary then
    hunk_label = "binary"
  elseif active_hunk then
    hunk_label = string.format("hunk %d/%d", active_hunk.index, #entry.hunks)
  else
    hunk_label = string.format("%d %s", #entry.hunks, #entry.hunks == 1 and "hunk" or "hunks")
  end

  local status_bits = {
    { string.format("Confer %d/%d", file_idx, math.max(1, #pending)), "ConferHudAccent" },
    { hunk_label, "ConferHud" },
    { string.format("+%d", entry.additions), "ConferHudAdd" },
    { string.format("-%d", entry.deletions), "ConferHudDel" },
  }
  if Store.session.busy then
    table.insert(status_bits, { "working…", "ConferHudWarn" })
  end

  -- Build plain line text + highlight spans with unified bg across all segments
  local parts = {}
  local hl_spans = {}
  local col = 1 -- leading space
  for i, bit in ipairs(status_bits) do
    local seg = bit[1]
    local hl = bit[2]
    local sep = ""
    if i == 4 then
      sep = " " -- keep "+N -M" grouped cleanly
    elseif i > 1 then
      sep = " │ "
    end
    if sep ~= "" then
      table.insert(parts, sep)
      if sep == " │ " then
        table.insert(hl_spans, { col, col + #sep, "ConferHudBorder" })
      end
      col = col + #sep
    end
    table.insert(parts, seg)
    table.insert(hl_spans, { col, col + #seg, hl })
    col = col + #seg
  end
  local text = " " .. table.concat(parts) .. " "

  local win_w = vim.api.nvim_win_get_width(win)
  local win_h = vim.api.nvim_win_get_height(win)
  local width = vim.fn.strdisplaywidth(text)
  if width + 4 > win_w then
    text = string.format(" Confer %d/%d ", file_idx, math.max(1, #pending))
    hl_spans = { { 1, #text - 1, "ConferHudAccent" } }
    width = vim.fn.strdisplaywidth(text)
  end
  if width + 2 >= win_w or win_h < 4 then
    M.close_hud()
    return
  end

  -- Smart auto-dodge: keep HUD at top-right unless cursor enters top 3 visible rows,
  -- in which case shift cleanly to bottom-right so code under the cursor is never covered.
  local pos_mode = cfg.hud_position or "auto"
  local use_bottom = pos_mode == "bottom-right"
  if pos_mode == "auto" then
    local screen_row = vim.api.nvim_win_call(win, function()
      return vim.fn.winline()
    end)
    use_bottom = screen_row <= 3
  end

  local anchor = use_bottom and "SE" or "NE"
  local row = use_bottom and (win_h - 1) or 0
  local sig = string.format("%d:%d:%d:%d:%s:%s", win, buf, win_w, row, anchor, text)

  -- O(1) short-circuit on CursorMoved when HUD content and placement haven't changed
  if hud.sig == sig and hud.win and vim.api.nvim_win_is_valid(hud.win) then
    return
  end

  if not hud.buf or not vim.api.nvim_buf_is_valid(hud.buf) then
    hud.buf = vim.api.nvim_create_buf(false, true)
    vim.bo[hud.buf].buftype = "nofile"
    vim.bo[hud.buf].bufhidden = "wipe"
    vim.bo[hud.buf].modifiable = false
  end

  vim.bo[hud.buf].modifiable = true
  vim.api.nvim_buf_set_lines(hud.buf, 0, -1, false, { text })
  vim.api.nvim_buf_clear_namespace(hud.buf, hud_ns, 0, -1)
  for _, sp in ipairs(hl_spans) do
    pcall(vim.api.nvim_buf_set_extmark, hud.buf, hud_ns, 0, sp[1], {
      end_row = 0,
      end_col = sp[2],
      hl_group = sp[3],
    })
  end
  vim.bo[hud.buf].modifiable = false

  local float_opts = {
    relative = "win",
    win = win,
    anchor = anchor,
    row = row,
    col = win_w - 1,
    width = width,
    height = 1,
    style = "minimal",
    border = "rounded",
    focusable = false,
    noautocmd = true,
    zindex = 40,
  }

  local winhl = "Normal:ConferHud,FloatBorder:ConferHudBorder,EndOfBuffer:ConferHud"

  if hud.win and vim.api.nvim_win_is_valid(hud.win) then
    pcall(vim.api.nvim_win_set_config, hud.win, float_opts)
    vim.wo[hud.win].winhighlight = winhl
    vim.wo[hud.win].winblend = 0
  else
    local ok, fwin = pcall(vim.api.nvim_open_win, hud.buf, false, float_opts)
    if ok then
      hud.win = fwin
      vim.wo[fwin].winhighlight = winhl
      vim.wo[fwin].winblend = 0
    end
  end
  hud.sig = sig
end

return M
