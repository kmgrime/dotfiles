--- Provider coordinator: orchestrates OpenCode v2 and generic FS/git providers.

local Config = require("confer.config")
local Fs = require("confer.providers.fs")
local Opencode = require("confer.providers.opencode")

local M = {}

---@type { opencode: boolean, fs: boolean }
M.active = {
  opencode = false,
  fs = false,
}

--- Start configured providers.
---@param opts? { on_reload?: fun() }
function M.start(opts)
  local cfg = Config.get()
  local mode = cfg.provider or "auto"

  if (mode == "auto" or mode == "opencode") and cfg.providers.opencode.enabled then
    M.active.opencode = Opencode.start(opts)
  end

  if (mode == "auto" or mode == "fs") and cfg.providers.fs.enabled then
    M.active.fs = Fs.start(opts)
  end
end

--- Stop all active providers.
function M.stop()
  if M.active.opencode then
    Opencode.stop()
    M.active.opencode = false
  end
  if M.active.fs then
    Fs.stop()
    M.active.fs = false
  end
end

--- Manually trigger a refresh from active providers.
---@param opts? { include_git?: boolean, cb?: fun() }
function M.refresh(opts)
  opts = opts or {}
  if M.active.opencode then
    Opencode.sync_diff({
      notify = false,
      cb = function()
        if opts.include_git and M.active.fs then
          Fs.scan_git_working_tree({ include_initial = true, cb = opts.cb })
        elseif opts.cb then
          opts.cb()
        end
      end,
    })
  elseif M.active.fs then
    Fs.scan_git_working_tree({ include_initial = opts.include_git == true, cb = opts.cb })
  elseif opts.cb then
    opts.cb()
  end
end

return M
