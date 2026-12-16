--- `:checkhealth confer` diagnostic module.

local Config = require("confer.config")
local Opencode = require("confer.providers.opencode")
local Providers = require("confer.providers")
local Store = require("confer.store")

local M = {}

function M.check()
  local health = vim.health
  health.start("confer-nvim")

  -- 1. Neovim version
  if vim.fn.has("nvim-0.11") == 1 then
    health.ok("Neovim >= 0.11 detected (" .. tostring(vim.version()) .. ")")
  else
    health.warn("Neovim 0.11+ is recommended for full extmark and vim.system support")
  end

  -- 2. Providers
  local cfg = Config.get()
  health.info("Provider mode: " .. tostring(cfg.provider))
  if Opencode.is_available() then
    local res = vim.system({ cfg.providers.opencode.bin or "opencode", "api", "get", "/api/info" }, { text = true })
      :wait(2000)
    if res and res.code == 0 then
      health.ok("OpenCode CLI & local service reachable")
    else
      health.warn("OpenCode CLI found, but local service did not respond to `/api/info` (will auto-reconnect when running)")
    end
  else
    health.info("OpenCode CLI not found on PATH (using generic fs/git watcher for Pi/Claude/Codex/external agents)")
  end

  if Providers.active.opencode then
    local sid = Store.session.session_id
    health.ok("OpenCode provider active" .. (sid and (" (session: " .. sid .. ")") or " (awaiting session)"))
  end
  if Providers.active.fs then
    health.ok("Generic filesystem/buffer watcher provider active")
  end
  if not Providers.active.opencode and not Providers.active.fs then
    health.warn("No providers currently active — has `require('confer').setup()` been called?")
  end

  -- 3. Feedback bridge backends
  health.info("Feedback bridge backend: " .. tostring(cfg.bridge.backend))
  local has_sidekick = pcall(require, "sidekick.cli")
  if has_sidekick then
    health.ok("sidekick.nvim available (will send to active Sidekick agent sessions)")
  else
    health.info("sidekick.nvim not installed (will use open :terminal buffers or OpenCode HTTP API)")
  end

  -- 4. Optional UI integrations
  local ok_snacks, snacks = pcall(require, "snacks")
  if ok_snacks and snacks and snacks.picker then
    health.ok("snacks.nvim picker detected (rich diff preview enabled)")
  else
    health.info("snacks.nvim not installed (using built-in vim.ui.select fallback)")
  end

  if cfg.diff.treesitter_virt_lines then
    health.ok("Treesitter virtual-line syntax highlighting enabled (cached per baseline)")
  end
end

return M
