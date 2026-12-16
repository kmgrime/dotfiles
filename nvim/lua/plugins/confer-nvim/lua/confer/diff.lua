--- Live diff calculation using Neovim's built-in `vim.diff()`, intra-line word diffing,
--- and exact per-hunk accept/reject line splicing.

local Config = require("confer.config")
local Util = require("confer.util")

local M = {}

---@class ConferWordSpan
---@field col_start integer 0-based inclusive byte column
---@field col_end integer 0-based exclusive byte column

---@class ConferHunk
---@field index integer 1-based hunk index in file
---@field start_a integer 1-based start line in baseline (or line before insert when count_a == 0)
---@field count_a integer number of lines removed from baseline
---@field start_b integer 1-based start line in current buffer (or line before delete when count_b == 0)
---@field count_b integer number of lines added in current buffer
---@field kind "add"|"delete"|"change"
---@field removed string[] lines from baseline
---@field added string[] lines from current buffer
---@field word_diffs? { removed: table<integer, ConferWordSpan[]>, added: table<integer, ConferWordSpan[]> }

--- Tokenize a line into words, whitespace runs, and punctuation characters so
--- intra-line `vim.diff` produces crisp, readable word-level highlights.
---@param line string
---@return string[] tokens
---@return integer[] starts 0-based byte offsets for each token
local function tokenize(line)
  local tokens = {}
  local starts = {}
  local i = 1
  local len = #line
  while i <= len do
    local s, e = line:find("^[%w_]+", i)
    if not s then
      s, e = line:find("^%s+", i)
    end
    if not s then
      -- Single UTF-8 character (or byte)
      local b = line:byte(i)
      local char_len = 1
      if b >= 0xF0 then
        char_len = 4
      elseif b >= 0xE0 then
        char_len = 3
      elseif b >= 0xC0 then
        char_len = 2
      end
      s = i
      e = math.min(len, i + char_len - 1)
    end
    table.insert(tokens, line:sub(s, e))
    table.insert(starts, s - 1)
    i = e + 1
  end
  return tokens, starts
end

--- Compute intra-line byte spans differing between a paired `old_line` and `new_line`.
---@param old_line string
---@param new_line string
---@return ConferWordSpan[] old_spans
---@return ConferWordSpan[] new_spans
function M.compute_word_diff(old_line, new_line)
  if old_line == new_line then
    return {}, {}
  end
  -- Guard against very long minified lines
  if #old_line > 2000 or #new_line > 2000 then
    return {}, {}
  end

  local old_toks, old_starts = tokenize(old_line)
  local new_toks, new_starts = tokenize(new_line)
  if #old_toks == 0 or #new_toks == 0 then
    return {}, {}
  end

  local old_str = table.concat(old_toks, "\n") .. "\n"
  local new_str = table.concat(new_toks, "\n") .. "\n"
  local ok, indices = pcall(vim.diff, old_str, new_str, {
    result_type = "indices",
    algorithm = "histogram",
  })
  if not ok or type(indices) ~= "table" then
    return {}, {}
  end

  local old_spans = {}
  local new_spans = {}
  for _, h in ipairs(indices) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    if ca > 0 then
      local last = sa + ca - 1
      local cs = old_starts[sa]
      local ce = old_starts[last] + #old_toks[last]
      table.insert(old_spans, { col_start = cs, col_end = ce })
    end
    if cb > 0 then
      local last = sb + cb - 1
      local cs = new_starts[sb]
      local ce = new_starts[last] + #new_toks[last]
      table.insert(new_spans, { col_start = cs, col_end = ce })
    end
  end
  return old_spans, new_spans
end

--- Compute structured hunks between `baseline_lines` and `current_lines`.
---@param baseline_lines string[]
---@param current_lines string[]
---@param opts? { word_diff?: boolean, algorithm?: string }
---@return ConferHunk[]
function M.compute_hunks(baseline_lines, current_lines, opts)
  opts = opts or {}
  local cfg = Config.get().diff
  if #baseline_lines > cfg.max_file_lines or #current_lines > cfg.max_file_lines then
    return {}
  end
  if Util.lines_equal(baseline_lines, current_lines) then
    return {}
  end

  local a = Util.lines_to_str(baseline_lines)
  local b = Util.lines_to_str(current_lines)
  local ok, raw = pcall(vim.diff, a, b, {
    result_type = "indices",
    algorithm = opts.algorithm or cfg.algorithm or "histogram",
  })
  if not ok or type(raw) ~= "table" then
    return {}
  end

  local want_word_diff = opts.word_diff
  if want_word_diff == nil then
    want_word_diff = cfg.inline_word_diff
  end

  ---@type ConferHunk[]
  local hunks = {}
  for idx, h in ipairs(raw) do
    local sa, ca, sb, cb = h[1], h[2], h[3], h[4]
    local removed = {}
    for i = 0, ca - 1 do
      table.insert(removed, baseline_lines[sa + i])
    end
    local added = {}
    for i = 0, cb - 1 do
      table.insert(added, current_lines[sb + i])
    end

    local kind = "change"
    if ca == 0 then
      kind = "add"
    elseif cb == 0 then
      kind = "delete"
    end

    ---@type ConferHunk
    local hunk = {
      index = idx,
      start_a = sa,
      count_a = ca,
      start_b = sb,
      count_b = cb,
      kind = kind,
      removed = removed,
      added = added,
    }

    if want_word_diff and ca > 0 and cb > 0 then
      local pair_count = math.min(ca, cb)
      -- Only pair lines cleanly when counts match or up to common prefix
      if pair_count <= 200 then
        local rem_map = {}
        local add_map = {}
        for i = 1, pair_count do
          local os, ns = M.compute_word_diff(removed[i], added[i])
          if #os > 0 then
            rem_map[i] = os
          end
          if #ns > 0 then
            add_map[i] = ns
          end
        end
        hunk.word_diffs = { removed = rem_map, added = add_map }
      end
    end

    table.insert(hunks, hunk)
  end

  return hunks
end

--- Count total added and deleted lines across hunks.
---@param hunks ConferHunk[]
---@return integer additions, integer deletions
function M.stats(hunks)
  local adds, dels = 0, 0
  for _, h in ipairs(hunks) do
    adds = adds + h.count_b
    dels = dels + h.count_a
  end
  return adds, dels
end

--- Return the 1-based cursor anchor line in `current_lines` for jumping to a hunk.
---@param hunk ConferHunk
---@param total_lines integer
---@return integer
function M.hunk_anchor_line(hunk, total_lines)
  if total_lines <= 0 then
    return 1
  end
  if hunk.count_b > 0 then
    return math.max(1, math.min(total_lines, hunk.start_b))
  end
  -- Pure deletion: anchor at the line right after the deletion point (or last line)
  return math.max(1, math.min(total_lines, hunk.start_b + 1))
end

--- Find the hunk containing (or immediately adjacent to) 1-based buffer `lnum`.
---@param hunks ConferHunk[]
---@param lnum integer
---@return ConferHunk?
function M.find_hunk_at_line(hunks, lnum)
  for _, h in ipairs(hunks) do
    if h.count_b > 0 then
      if lnum >= h.start_b and lnum <= (h.start_b + h.count_b - 1) then
        return h
      end
    else
      -- Pure deletion anchored between start_b and start_b + 1
      if lnum == h.start_b or lnum == (h.start_b + 1) then
        return h
      end
    end
  end
  return nil
end

--- Find the hunk containing (or immediately adjacent to) 1-based baseline `lnum`
--- (used when cursor is inside the read-only `confer-before://` split pane).
---@param hunks ConferHunk[]
---@param lnum integer
---@return ConferHunk?
function M.find_hunk_at_baseline_line(hunks, lnum)
  for _, h in ipairs(hunks) do
    if h.count_a > 0 then
      if lnum >= h.start_a and lnum <= (h.start_a + h.count_a - 1) then
        return h
      end
    else
      if lnum == h.start_a or lnum == (h.start_a + 1) then
        return h
      end
    end
  end
  return nil
end

--- Splice a single accepted hunk's new lines into `baseline_lines`, returning a new
--- baseline where that hunk is now identical to `current_lines` while all other hunks remain.
---@param baseline_lines string[]
---@param current_lines string[]
---@param hunk ConferHunk
---@return string[]
function M.accept_hunk_lines(baseline_lines, current_lines, hunk)
  local out = {}
  local prefix_end = hunk.count_a > 0 and (hunk.start_a - 1) or hunk.start_a
  local suffix_start = hunk.count_a > 0 and (hunk.start_a + hunk.count_a) or (hunk.start_a + 1)

  for i = 1, math.min(prefix_end, #baseline_lines) do
    table.insert(out, baseline_lines[i])
  end
  if hunk.count_b > 0 then
    for i = hunk.start_b, math.min(hunk.start_b + hunk.count_b - 1, #current_lines) do
      table.insert(out, current_lines[i])
    end
  end
  for i = math.max(1, suffix_start), #baseline_lines do
    table.insert(out, baseline_lines[i])
  end
  return out
end

--- Compute the 0-based `[start_row, end_row)` slice and replacement lines needed to revert
--- a single hunk in a live buffer via `nvim_buf_set_lines`.
---@param hunk ConferHunk
---@return integer start_row 0-based inclusive
---@return integer end_row 0-based exclusive
---@return string[] replacement
function M.reject_hunk_edit(hunk)
  local start_row
  local end_row
  if hunk.count_b > 0 then
    start_row = hunk.start_b - 1
    end_row = start_row + hunk.count_b
  else
    start_row = hunk.start_b
    end_row = hunk.start_b
  end
  return start_row, end_row, vim.deepcopy(hunk.removed)
end

--- Generate a unified diff string between `baseline_lines` and `current_lines` for previews.
---@param baseline_lines string[]
---@param current_lines string[]
---@param rel_path? string
---@return string
function M.format_unified(baseline_lines, current_lines, rel_path)
  local a = Util.lines_to_str(baseline_lines)
  local b = Util.lines_to_str(current_lines)
  local ok, udiff = pcall(vim.diff, a, b, {
    result_type = "unified",
    algorithm = Config.get().diff.algorithm or "histogram",
    ctxlen = 3,
  })
  if not ok or type(udiff) ~= "string" then
    return ""
  end
  if udiff == "" then
    return ""
  end
  if rel_path then
    return string.format("--- a/%s\n+++ b/%s\n%s", rel_path, rel_path, udiff)
  end
  return udiff
end

return M
