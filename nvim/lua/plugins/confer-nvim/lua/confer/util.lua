local M = {}

local uv = vim.uv or vim.loop

--- Normalize a filesystem path to an absolute, canonical form when possible.
--- Pure Lua/libuv implementation (fast-event safe, zero vim.fn calls).
---@param path string
---@param base? string
---@return string
function M.normalize_path(path, base)
  if not path or path == "" then
    return ""
  end
  local p = path
  if vim.startswith(p, "~") then
    local home = uv.os_homedir()
    if home and (p == "~" or vim.startswith(p, "~/")) then
      p = home .. p:sub(2)
    end
  end
  if not vim.startswith(p, "/") and not p:match("^%a:[/\\]") then
    local root = base or uv.cwd() or ""
    if root ~= "" then
      p = root .. "/" .. p
    end
  end
  p = vim.fs.normalize(p)
  -- Strip trailing slash except root
  if #p > 1 and p:sub(-1) == "/" then
    p = p:sub(1, -2)
  end
  local real = uv.fs_realpath(p)
  if real then
    return vim.fs.normalize(real)
  end
  -- If file does not exist yet (e.g. deleted), resolve its parent directory
  local parent = vim.fs.dirname(p)
  local name = vim.fs.basename(p)
  local real_parent = parent and uv.fs_realpath(parent) or nil
  if real_parent and name then
    return vim.fs.normalize(real_parent .. "/" .. name)
  end
  return p
end

--- Find workspace root (git root if inside a repo, otherwise normalized cwd).
---@param path? string
---@return string
function M.workspace_root(path)
  local start = path or vim.fn.getcwd()
  local git = vim.fs.root(start, ".git")
  return M.normalize_path(git or start)
end

--- Compute relative path from workspace root (or fallback to :~:. modifier).
---@param abs_path string
---@param root? string
---@return string
function M.rel_path(abs_path, root)
  local norm = M.normalize_path(abs_path)
  local base = M.normalize_path(root or M.workspace_root())
  if norm == base then
    return "."
  end
  local prefix = base .. "/"
  if vim.startswith(norm, prefix) then
    return norm:sub(#prefix + 1)
  end
  return vim.fn.fnamemodify(norm, ":~:.")
end

--- Return true if `child` is equal to or inside `parent`.
---@param child string
---@param parent string
---@return boolean
function M.is_subpath(child, parent)
  local c = M.normalize_path(child)
  local p = M.normalize_path(parent)
  if c == "" or p == "" then
    return false
  end
  return c == p or vim.startswith(c, p .. "/")
end

local MAX_READ_BYTES = 2 * 1024 * 1024 -- 2 MiB guard against large binaries / blobs

--- Read a text file from disk into a list of lines (CRLF normalized to LF).
--- Returns `nil, is_binary` if missing, larger than 2 MiB, or containing NUL bytes.
---@param path string
---@return string[]?, boolean? is_binary
function M.read_file_lines(path)
  local fd = uv.fs_open(path, "r", 438)
  if not fd then
    return nil, false
  end
  local stat = uv.fs_fstat(fd)
  if not stat or stat.type ~= "file" then
    uv.fs_close(fd)
    return nil, false
  end
  if stat.size > MAX_READ_BYTES then
    uv.fs_close(fd)
    return nil, true
  end
  local data = uv.fs_read(fd, stat.size, 0)
  uv.fs_close(fd)
  if not data then
    return nil, false
  end
  -- Fast binary check on first 8 KiB
  local sample = #data > 8192 and data:sub(1, 8192) or data
  if sample:find("\0", 1, true) then
    return nil, true
  end
  return M.str_to_lines(data), false
end

--- Write a list of lines to disk (creating parent directories if needed).
---@param path string
---@param lines string[]
---@return boolean, string?
function M.write_file_lines(path, lines)
  local parent = vim.fs.dirname(path)
  if parent and parent ~= "" then
    vim.fn.mkdir(parent, "p")
  end
  local fd, err = uv.fs_open(path, "w", 420)
  if not fd then
    return false, err
  end
  local content = #lines > 0 and (table.concat(lines, "\n") .. "\n") or ""
  local ok, werr = uv.fs_write(fd, content, 0)
  uv.fs_close(fd)
  if not ok then
    return false, werr
  end
  return true, nil
end

--- Convert raw file text to an array of lines (matching Neovim buffer line semantics).
--- An empty string returns `{}` (0 lines).
---@param text string
---@return string[]
function M.str_to_lines(text)
  if not text or text == "" then
    return {}
  end
  -- Normalize CRLF to LF
  local normalized = text:gsub("\r\n", "\n")
  -- Drop a single trailing newline so `"a\nb\n"` becomes `{"a", "b"}`
  if normalized:sub(-1) == "\n" then
    normalized = normalized:sub(1, -2)
  end
  if normalized == "" then
    return { "" }
  end
  return vim.split(normalized, "\n", { plain = true })
end

--- Convert an array of lines into newline-terminated string for `vim.diff`.
---@param lines string[]
---@return string
function M.lines_to_str(lines)
  if not lines or #lines == 0 then
    return ""
  end
  return table.concat(lines, "\n") .. "\n"
end

--- Read buffer lines, normalizing an untouched empty buffer (`{ "" }`) only when
--- the file on disk is actually 0 bytes or doesn't exist.
---@param buf integer
---@return string[]
function M.buf_get_lines(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if #lines == 1 and lines[1] == "" then
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" then
      local stat = uv.fs_stat(name)
      if stat and stat.size == 0 then
        return {}
      end
    end
  end
  return lines
end

--- Find an already-loaded normal buffer for `abs_path`.
---@param abs_path string
---@return integer?
function M.find_buf_by_path(abs_path)
  local target = M.normalize_path(abs_path)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" and M.normalize_path(name) == target then
        return buf
      end
    end
  end
  return nil
end

--- Check whether two line arrays are identical.
---@param a string[]
---@param b string[]
---@return boolean
function M.lines_equal(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

--- Create a debounced wrapper reusing a single libuv timer (zero timer churn per call).
---@param fn function
---@param ms integer
---@return function
function M.debounce(fn, ms)
  local timer = uv.new_timer()
  local pending_args = nil
  return function(...)
    pending_args = { ... }
    if not timer or timer:is_closing() then
      timer = uv.new_timer()
    end
    if not timer then
      local args = pending_args
      pending_args = nil
      vim.schedule(function()
        fn(unpack(args))
      end)
      return
    end
    timer:stop()
    timer:start(ms, 0, function()
      timer:stop()
      local args = pending_args
      pending_args = nil
      vim.schedule(function()
        if args then
          fn(unpack(args))
        end
      end)
    end)
  end
end

--- Notify user consistently under the `confer` title.
---@param msg string
---@param level? integer
function M.notify(msg, level)
  vim.schedule(function()
    vim.notify(msg, level or vim.log.levels.INFO, { title = "confer" })
  end)
end

return M
