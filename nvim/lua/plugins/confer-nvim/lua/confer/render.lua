--- Optimized inline diff renderer for confer-nvim.
--- Features:
---   - Cached per-baseline Treesitter parsing (queries only removed line ranges, up to 4000 lines)
---   - Per-buffer render memoization (skips redundant diffs & extmark churn on unchanged ticks/widths)
---   - Exact tab-stop expansion in deleted virtual lines (clean Go/Makefile alignment, no ^I glitches)
---   - Visible-window-only rendering on resize

local Config = require("confer.config")
local Store = require("confer.store")
local Util = require("confer.util")

local M = {}

M.ns = vim.api.nvim_create_namespace("confer.inline")

local MAX_TS_LINES = 4000

--- Set of buffers currently in side-by-side split mode (where inline overlays pause).
---@type table<integer, boolean>
M.suppressed_bufs = {}

--- Cached Treesitter parse + per-line captures keyed by normalized file path.
---@type table<string, { rev: integer, ft: string, lang: string, src: string, root: TSNode, query: vim.treesitter.Query, lines: table<integer, table[]>, queried_ranges: table<string, boolean> }>
local ts_cache = {}

--- Last rendered signature per buffer to skip redundant extmark redraws.
---@type table<integer, { path: string, tick: integer, rev: integer, pad: integer, tabstop: integer, inline: boolean, accepted: boolean }>
local render_cache = {}

--- Diagnostic counter (also useful in tests) counting Treesitter full parses performed.
M._ts_parse_count = 0

--- Expand `\t` tabs into spaces relative to current visual column `vcol`.
---@param text string
---@param vcol integer
---@param tabstop integer
---@return string expanded, integer next_vcol
local function expand_tabs(text, vcol, tabstop)
  if not text:find("\t", 1, true) then
    return text, vcol + vim.fn.strdisplaywidth(text)
  end
  local out = {}
  local i = 1
  local len = #text
  while i <= len do
    local tab = text:find("\t", i, true)
    if not tab then
      local tail = text:sub(i)
      table.insert(out, tail)
      vcol = vcol + vim.fn.strdisplaywidth(tail)
      break
    end
    if tab > i then
      local seg = text:sub(i, tab - 1)
      table.insert(out, seg)
      vcol = vcol + vim.fn.strdisplaywidth(seg)
    end
    local spaces = tabstop - (vcol % tabstop)
    table.insert(out, string.rep(" ", spaces))
    vcol = vcol + spaces
    i = tab + 1
  end
  return table.concat(out), vcol
end

--- Retrieve (or lazily build) cached Treesitter captures for specific 1-based line ranges of `entry.baseline`.
---@param entry ConferFileEntry
---@param ft string
---@param ranges { [1]: integer, [2]: integer }[] -- list of { start_lnum, end_lnum } (1-based inclusive)
---@return table<integer, { col_start: integer, col_end: integer, hl: string }[]>
local function get_cached_ts_highlights(entry, ft, ranges)
  if not ft or ft == "" or #entry.baseline == 0 or #entry.baseline > MAX_TS_LINES or #ranges == 0 then
    return {}
  end

  local cached = ts_cache[entry.path]
  if not cached or cached.rev ~= entry.baseline_rev or cached.ft ~= ft then
    local ok_lang, lang = pcall(vim.treesitter.language.get_lang, ft)
    if not ok_lang or not lang then
      lang = ft
    end
    local src = table.concat(entry.baseline, "\n")
    local ok_parser, parser = pcall(vim.treesitter.get_string_parser, src, lang)
    if not ok_parser or not parser then
      return {}
    end
    local ok_trees, trees = pcall(function()
      return parser:parse()
    end)
    if not ok_trees or not trees or not trees[1] then
      return {}
    end
    local ok_query, query = pcall(vim.treesitter.query.get, lang, "highlights")
    if not ok_query or not query then
      return {}
    end

    M._ts_parse_count = M._ts_parse_count + 1
    cached = {
      rev = entry.baseline_rev,
      ft = ft,
      lang = lang,
      src = src,
      root = trees[1]:root(),
      query = query,
      lines = {},
      queried_ranges = {},
    }
    ts_cache[entry.path] = cached
  end

  -- Query captures ONLY for requested deleted line intervals not yet extracted
  for _, r in ipairs(ranges) do
    local sr0 = math.max(0, r[1] - 1)
    local er0 = math.min(#entry.baseline, r[2])
    local key = sr0 .. ":" .. er0
    if not cached.queried_ranges[key] and er0 > sr0 then
      cached.queried_ranges[key] = true
      for id, node in cached.query:iter_captures(cached.root, cached.src, sr0, er0) do
        local name = cached.query.captures[id]
        if name and not vim.startswith(name, "_") then
          local nsr, nsc, ner, nec = node:range()
          local hl = "@" .. name .. "." .. cached.lang
          if vim.fn.hlexists(hl) == 0 then
            hl = "@" .. name
          end
          if nsr == ner then
            local lnum = nsr + 1
            if lnum >= r[1] and lnum <= r[2] then
              cached.lines[lnum] = cached.lines[lnum] or {}
              table.insert(cached.lines[lnum], { col_start = nsc, col_end = nec, hl = hl })
            end
          else
            local from_row = math.max(nsr, sr0)
            local to_row = math.min(ner, er0 - 1)
            for row = from_row, to_row do
              local lnum = row + 1
              local line_len = #(entry.baseline[lnum] or "")
              local cs = row == nsr and nsc or 0
              local ce = row == ner and nec or line_len
              if ce > cs then
                cached.lines[lnum] = cached.lines[lnum] or {}
                table.insert(cached.lines[lnum], { col_start = cs, col_end = ce, hl = hl })
              end
            end
          end
        end
      end
    end
  end

  return cached.lines
end

--- Check if byte offset `col` falls inside any span in `spans`.
---@param col integer
---@param spans? ConferWordSpan[]
---@return boolean
local function in_word_spans(col, spans)
  if not spans then
    return false
  end
  for _, sp in ipairs(spans) do
    if col >= sp.col_start and col < sp.col_end then
      return true
    end
  end
  return false
end

--- Build extmark `virt_lines` chunks for a single removed line, blending:
--- base delete background + Treesitter foreground + inline word-diff highlight + tab expansion.
---@param line string
---@param ts_spans? { col_start: integer, col_end: integer, hl: string }[]
---@param word_spans? ConferWordSpan[]
---@param pad_width integer
---@param tabstop integer
---@return table[]
function M.build_virt_line(line, ts_spans, word_spans, pad_width, tabstop)
  local chunks = {}
  local len = #line
  local ts = math.max(1, tabstop or 4)

  if len == 0 then
    local pad = pad_width > 0 and string.rep(" ", pad_width) or " "
    table.insert(chunks, { pad, "ConferDelete" })
    return chunks
  end

  local vcol = 0
  if (not ts_spans or #ts_spans == 0) and (not word_spans or #word_spans == 0) then
    local expanded
    expanded, vcol = expand_tabs(line, 0, ts)
    table.insert(chunks, { expanded, "ConferDelete" })
  else
    local cuts = { [0] = true, [len] = true }
    for _, sp in ipairs(ts_spans or {}) do
      cuts[math.max(0, math.min(len, sp.col_start))] = true
      cuts[math.max(0, math.min(len, sp.col_end))] = true
    end
    for _, sp in ipairs(word_spans or {}) do
      cuts[math.max(0, math.min(len, sp.col_start))] = true
      cuts[math.max(0, math.min(len, sp.col_end))] = true
    end
    local sorted = {}
    for pos in pairs(cuts) do
      table.insert(sorted, pos)
    end
    table.sort(sorted)

    for i = 1, #sorted - 1 do
      local cs = sorted[i]
      local ce = sorted[i + 1]
      if ce > cs then
        local raw = line:sub(cs + 1, ce)
        local text
        text, vcol = expand_tabs(raw, vcol, ts)

        local is_word = in_word_spans(cs, word_spans)
        local bg = is_word and "ConferDeleteInline" or "ConferDelete"

        local best_hl = nil
        local best_size = math.huge
        for _, sp in ipairs(ts_spans or {}) do
          if cs >= sp.col_start and cs < sp.col_end then
            local size = sp.col_end - sp.col_start
            if size <= best_size then
              best_size = size
              best_hl = sp.hl
            end
          end
        end

        if best_hl then
          table.insert(chunks, { text, { bg, best_hl } })
        else
          table.insert(chunks, { text, bg })
        end
      end
    end
  end

  if pad_width > 0 and vcol < pad_width then
    table.insert(chunks, { string.rep(" ", pad_width - vcol), "ConferDelete" })
  end

  return chunks
end

--- Compute safe padding width for virtual deleted lines in `buf` (0 if wrap is enabled).
---@param buf integer
---@return integer
local function calc_pad_width(buf)
  local win = vim.fn.bufwinid(buf)
  if win == -1 or not vim.api.nvim_win_is_valid(win) then
    return 0
  end
  if vim.wo[win].wrap then
    return 0
  end
  local info = vim.fn.getwininfo(win)[1]
  if not info then
    return 0
  end
  return math.max(0, info.width - info.textoff)
end

--- Invalidate caches (for example after colorscheme change or reset).
---@param path? string
function M.invalidate(path)
  if path then
    local norm = Util.normalize_path(path)
    ts_cache[norm] = nil
    for buf, sig in pairs(render_cache) do
      if sig.path == norm then
        render_cache[buf] = nil
      end
    end
  else
    ts_cache = {}
    render_cache = {}
  end
end

--- Clear inline diff extmarks for `buf`.
---@param buf integer
function M.clear_buf(buf)
  render_cache[buf] = nil
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  end
end

--- Suppress or restore inline extmarks for a buffer (used when side-by-side split is open).
---@param buf integer
---@param suppressed boolean
function M.set_suppressed(buf, suppressed)
  M.suppressed_bufs[buf] = suppressed or nil
  render_cache[buf] = nil
  if suppressed then
    M.clear_buf(buf)
  else
    M.render_buf(buf, { force = true })
  end
end

--- Render inline diff extmarks for a loaded buffer if it has unaccepted changes.
---@param buf integer
---@param opts? { force?: boolean }
function M.render_buf(buf, opts)
  opts = opts or {}
  if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
    render_cache[buf] = nil
    return
  end
  if vim.bo[buf].buftype ~= "" then
    return
  end

  if not Store.inline_enabled or M.suppressed_bufs[buf] then
    M.clear_buf(buf)
    return
  end

  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" then
    M.clear_buf(buf)
    return
  end

  local entry = Store.get(name)
  if not entry or entry.accepted or entry.binary then
    M.clear_buf(buf)
    return
  end

  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local pad_width = calc_pad_width(buf)
  local tabstop = vim.bo[buf].tabstop or 4
  local prev = render_cache[buf]
  if
    not opts.force
    and prev
    and prev.path == entry.path
    and prev.tick == tick
    and prev.rev == entry.baseline_rev
    and prev.pad == pad_width
    and prev.tabstop == tabstop
    and prev.inline == Store.inline_enabled
    and prev.accepted == entry.accepted
  then
    return
  end

  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)

  local current_lines = Util.buf_get_lines(buf)
  Store.recompute(name, current_lines)
  if entry.accepted or #entry.hunks == 0 then
    render_cache[buf] = nil
    return
  end

  local cfg = Config.get().diff
  local ft = vim.bo[buf].filetype
  local line_count = vim.api.nvim_buf_line_count(buf)

  -- Collect only removed line ranges for lazy cached Treesitter highlighting
  local baseline_ts = {}
  if cfg.treesitter_virt_lines and ft ~= "" and #entry.baseline > 0 then
    local ranges = {}
    for _, h in ipairs(entry.hunks) do
      if h.count_a > 0 then
        table.insert(ranges, { h.start_a, h.start_a + h.count_a - 1 })
      end
    end
    if #ranges > 0 then
      baseline_ts = get_cached_ts_highlights(entry, ft, ranges)
    end
  end

  for _, hunk in ipairs(entry.hunks) do
    -- 1. Render removed ("before") lines as virtual lines above (or below EOF)
    if hunk.count_a > 0 then
      local virt_lines = {}
      local word_rem = hunk.word_diffs and hunk.word_diffs.removed or nil
      for i = 1, hunk.count_a do
        local base_lnum = hunk.start_a + i - 1
        local line = hunk.removed[i] or ""
        local ts_spans = baseline_ts[base_lnum]
        local w_spans = word_rem and word_rem[i] or nil
        table.insert(virt_lines, M.build_virt_line(line, ts_spans, w_spans, pad_width, tabstop))
      end

      local anchor_row
      local above = true
      if hunk.count_b > 0 then
        anchor_row = math.max(0, math.min(line_count - 1, hunk.start_b - 1))
        above = true
      else
        if hunk.start_b <= 0 then
          anchor_row = 0
          above = true
        elseif hunk.start_b < line_count then
          anchor_row = hunk.start_b
          above = true
        else
          anchor_row = math.max(0, line_count - 1)
          above = false
        end
      end

      local mark_opts = {
        virt_lines = virt_lines,
        virt_lines_above = above,
        priority = 150,
      }
      if hunk.count_b == 0 and cfg.signs.delete and cfg.signs.delete ~= "" then
        mark_opts.sign_text = cfg.signs.delete
        mark_opts.sign_hl_group = "ConferSignDelete"
      end
      pcall(vim.api.nvim_buf_set_extmark, buf, M.ns, anchor_row, 0, mark_opts)
    end

    -- 2. Render added / changed lines in the real editable buffer
    if hunk.count_b > 0 then
      local sign_text = hunk.kind == "add" and cfg.signs.add or cfg.signs.change
      local sign_hl = hunk.kind == "add" and "ConferSignAdd" or "ConferSignChange"
      local word_add = hunk.word_diffs and hunk.word_diffs.added or nil

      for i = 1, hunk.count_b do
        local row = hunk.start_b + i - 2 -- 0-based
        if row >= 0 and row < line_count then
          local mark_opts = {
            line_hl_group = "ConferAdd",
            priority = 140,
          }
          if sign_text and sign_text ~= "" then
            mark_opts.sign_text = sign_text
            mark_opts.sign_hl_group = sign_hl
          end
          pcall(vim.api.nvim_buf_set_extmark, buf, M.ns, row, 0, mark_opts)

          local spans = word_add and word_add[i] or nil
          if spans then
            local line_len = #(current_lines[row + 1] or "")
            for _, sp in ipairs(spans) do
              local cs = math.max(0, math.min(line_len, sp.col_start))
              local ce = math.max(cs, math.min(line_len, sp.col_end))
              if ce > cs then
                pcall(vim.api.nvim_buf_set_extmark, buf, M.ns, row, cs, {
                  end_row = row,
                  end_col = ce,
                  hl_group = "ConferAddInline",
                  priority = 160,
                })
              end
            end
          end
        end
      end
    end
  end

  render_cache[buf] = {
    path = entry.path,
    tick = tick,
    rev = entry.baseline_rev,
    pad = pad_width,
    tabstop = tabstop,
    inline = Store.inline_enabled,
    accepted = entry.accepted,
  }
end

--- Render only buffers currently displayed in visible windows (fast path for resize/theme updates).
---@param opts? { force?: boolean }
function M.render_visible(opts)
  local seen = {}
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      local buf = vim.api.nvim_win_get_buf(win)
      if not seen[buf] then
        seen[buf] = true
        M.render_buf(buf, opts)
      end
    end
  end
end

--- Re-render all currently loaded normal buffers.
---@param opts? { force?: boolean }
function M.render_all(opts)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      M.render_buf(buf, opts)
    end
  end
end

--- Clear inline extmarks across all buffers and drop caches.
function M.clear_all()
  render_cache = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    M.clear_buf(buf)
  end
end

return M
