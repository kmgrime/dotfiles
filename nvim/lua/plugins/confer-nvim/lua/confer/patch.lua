--- Unified diff patch parser for reconstructing "before" baseline lines
--- from OpenCode's `/api/session/{id}/diff` (both full-file and hunk-only patches).

local M = {}

---@class ConferParsedHunk
---@field old_start integer
---@field old_count integer
---@field new_start integer
---@field new_count integer
---@field lines string[] -- raw lines prefixed with ' ', '-', '+'

---@class ConferParsedPatch
---@field hunks ConferParsedHunk[]
---@field is_binary boolean
---@field is_added boolean
---@field is_deleted boolean

--- Parse a unified diff string into structured hunks.
---@param patch string
---@return ConferParsedPatch
function M.parse(patch)
  local result = {
    hunks = {},
    is_binary = false,
    is_added = false,
    is_deleted = false,
  }
  if not patch or patch == "" then
    return result
  end

  local raw_lines = vim.split(patch:gsub("\r\n", "\n"), "\n", { plain = true })
  -- Drop a single trailing empty element produced by trailing newline
  if #raw_lines > 0 and raw_lines[#raw_lines] == "" then
    table.remove(raw_lines)
  end

  ---@type ConferParsedHunk?
  local current = nil
  local old_seen = 0
  local new_seen = 0

  for _, line in ipairs(raw_lines) do
    local in_hunk = current ~= nil and (old_seen < current.old_count or new_seen < current.new_count)
    if not in_hunk and (line:match("^Binary files ") or line == "GIT binary patch") then
      result.is_binary = true
      break
    elseif not in_hunk and line:match("^%-%-%- /dev/null") then
      result.is_added = true
    elseif not in_hunk and line:match("^%+%+%+ /dev/null") then
      result.is_deleted = true
    elseif not in_hunk then
      local os, oc, ns, nc = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
      if os then
        current = {
          old_start = tonumber(os) or 0,
          old_count = (oc == "" and 1 or tonumber(oc)) or 0,
          new_start = tonumber(ns) or 0,
          new_count = (nc == "" and 1 or tonumber(nc)) or 0,
          lines = {},
        }
        old_seen = 0
        new_seen = 0
        table.insert(result.hunks, current)
      end
    elseif current then
      local prefix = line:sub(1, 1)
      if prefix == "\\" then
        -- "\ No newline at end of file" — metadata only
      elseif prefix == " " then
        if old_seen < current.old_count or new_seen < current.new_count then
          table.insert(current.lines, line)
          old_seen = old_seen + 1
          new_seen = new_seen + 1
        end
      elseif prefix == "-" then
        if old_seen < current.old_count then
          table.insert(current.lines, line)
          old_seen = old_seen + 1
        end
      elseif prefix == "+" then
        if new_seen < current.new_count then
          table.insert(current.lines, line)
          new_seen = new_seen + 1
        end
      elseif line == "" and (old_seen < current.old_count and new_seen < current.new_count) then
        -- Some diff generators emit a bare empty line for an empty context line
        table.insert(current.lines, " ")
        old_seen = old_seen + 1
        new_seen = new_seen + 1
      end
    end
  end

  return result
end

--- Reconstruct the exact "before" lines from a unified patch and optional `after_lines`.
--- Handles:
--- 1. Added files (`status == "added"` or `--- /dev/null`) -> `{}`
--- 2. Deleted files (`status == "deleted"` or `+++ /dev/null`) -> all `-` / ` ` lines from patch
--- 3. Full-file patches (single hunk covering the whole file) -> direct extraction without needing `after_lines`
--- 4. Context-limited patches -> reverse-applies each hunk against `after_lines`
---@param patch string
---@param after_lines? string[]
---@param status? "added"|"deleted"|"modified"
---@return string[]?, boolean is_binary
function M.reconstruct_before(patch, after_lines, status)
  local parsed = M.parse(patch)
  if parsed.is_binary then
    return nil, true
  end
  if status == "added" or parsed.is_added then
    return {}, false
  end
  if #parsed.hunks == 0 then
    if status == "deleted" or parsed.is_deleted then
      return {}, false
    end
    return after_lines and vim.deepcopy(after_lines) or nil, false
  end

  -- Case A: Deleted file or full-file single-hunk patch (starts at line 1 and covers all of after_lines)
  if status == "deleted" or parsed.is_deleted then
    local before = {}
    for _, hunk in ipairs(parsed.hunks) do
      for _, line in ipairs(hunk.lines) do
        local p = line:sub(1, 1)
        if p == " " or p == "-" then
          table.insert(before, line:sub(2))
        end
      end
    end
    return before, false
  end

  local h1 = parsed.hunks[1]
  local is_full_file = #parsed.hunks == 1
    and (h1.new_start <= 1)
    and (not after_lines or h1.new_count == #after_lines)

  if is_full_file then
    local before = {}
    for _, line in ipairs(h1.lines) do
      local p = line:sub(1, 1)
      if p == " " or p == "-" then
        table.insert(before, line:sub(2))
      end
    end
    return before, false
  end

  -- Case B: Partial/context unified diff — reverse-apply hunks onto `after_lines`
  if not after_lines then
    return nil, false
  end

  local before = {}
  local after_idx = 1

  for _, hunk in ipairs(parsed.hunks) do
    -- `new_start` is 1-based; when `new_count == 0`, `new_start` is the line BEFORE the deletion
    -- (0 means deletion at top of file).
    local hunk_start = hunk.new_count == 0 and (hunk.new_start + 1) or hunk.new_start

    -- Copy unchanged lines before this hunk
    while after_idx < hunk_start and after_idx <= #after_lines do
      table.insert(before, after_lines[after_idx])
      after_idx = after_idx + 1
    end

    -- Reverse-apply the hunk: emit ' ' and '-' lines, advance `after_idx` over ' ' and '+' lines
    for _, line in ipairs(hunk.lines) do
      local p = line:sub(1, 1)
      if p == " " then
        table.insert(before, line:sub(2))
        after_idx = after_idx + 1
      elseif p == "-" then
        table.insert(before, line:sub(2))
      elseif p == "+" then
        after_idx = after_idx + 1
      end
    end
  end

  -- Copy any trailing unchanged lines after the last hunk
  while after_idx <= #after_lines do
    table.insert(before, after_lines[after_idx])
    after_idx = after_idx + 1
  end

  return before, false
end

return M
