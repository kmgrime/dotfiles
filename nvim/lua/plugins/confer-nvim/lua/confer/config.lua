---@class ConferConfig
---@field provider "auto"|"opencode"|"fs"
---@field auto_reload boolean
---@field diff ConferDiffConfig
---@field ui ConferUiConfig
---@field nav ConferNavConfig
---@field bridge ConferBridgeConfig
---@field keymaps ConferKeymapConfig
---@field providers ConferProvidersConfig

---@class ConferDiffConfig
---@field algorithm "myers"|"minimal"|"patience"|"histogram"
---@field inline_word_diff boolean
---@field treesitter_virt_lines boolean
---@field signs { add: string, change: string, delete: string }
---@field max_file_lines integer

---@class ConferUiConfig
---@field hud "float"|false
---@field hud_position "auto"|"top-right"|"bottom-right"
---@field notify_on_change boolean
---@field show_accepted_in_picker boolean

---@class ConferNavConfig
---@field auto_next_on_accept boolean

---@class ConferBridgeConfig
---@field backend "auto"|"sidekick"|"terminal"|"opencode_api"|"custom"
---@field agent string
---@field terminal_patterns string[]
---@field submit_on_cr boolean
---@field focus_on_paste boolean
---@field include_hunk_context boolean
---@field approve_prompt string
---@field format? fun(ctx: table, message: string): string
---@field custom_send? fun(message: string, opts: { submit: boolean, focus: boolean, ctx?: table }): boolean

---@class ConferKeymapConfig
---@field enabled boolean
---@field next_hunk string|false
---@field prev_hunk string|false
---@field next_file string|false
---@field prev_file string|false
---@field accept_hunk string|false
---@field accept_file string|false
---@field accept_all string|false
---@field reject_hunk string|false
---@field reject_file string|false
---@field comment string|false
---@field approve string|false
---@field toggle_split string|false
---@field list_files string|false
---@field select_session string|false
---@field toggle_inline string|false

---@class ConferProvidersConfig
---@field opencode { enabled: boolean, bin: string, server?: string, reconnect_ms: integer }
---@field fs { enabled: boolean, debounce_ms: integer, ignore_dirs: string[], git_fallback: boolean }

local M = {}

---@type ConferConfig
M.defaults = {
  provider = "auto",
  auto_reload = true,
  diff = {
    algorithm = "histogram",
    inline_word_diff = true,
    treesitter_virt_lines = true,
    signs = {
      add = "┃",
      change = "┃",
      delete = "▁",
    },
    max_file_lines = 10000,
  },
  ui = {
    hud = "float",
    hud_position = "auto",
    notify_on_change = true,
    show_accepted_in_picker = true,
  },
  nav = {
    auto_next_on_accept = false,
  },
  bridge = {
    backend = "auto",
    agent = "auto",
    terminal_patterns = { "opencode", "pi", "claude", "codex", "aider" },
    submit_on_cr = true,
    focus_on_paste = true,
    include_hunk_context = false,
    approve_prompt = "Changes in %s look good. ",
    format = nil,
    custom_send = nil,
  },
  keymaps = {
    enabled = true,
    next_hunk = "]o",
    prev_hunk = "[o",
    next_file = "]O",
    prev_file = "[O",
    accept_hunk = "<leader>oa",
    accept_file = "<leader>oA",
    accept_all = "<leader>ox",
    reject_hunk = "<leader>or",
    reject_file = "<leader>oR",
    comment = "<leader>oc",
    approve = "<leader>og",
    toggle_split = "<leader>od",
    list_files = "<leader>ol",
    select_session = "<leader>os",
    toggle_inline = "<leader>ot",
  },
  providers = {
    opencode = {
      enabled = true,
      bin = "opencode",
      server = nil,
      reconnect_ms = 3000,
    },
    fs = {
      enabled = true,
      debounce_ms = 120,
      ignore_dirs = { ".git", "node_modules", ".venv", "__pycache__", "target", "dist", "build" },
      git_fallback = true,
    },
  },
}

---@type ConferConfig
M.options = vim.deepcopy(M.defaults)

---@param opts? table
---@return ConferConfig
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.options
end

---@return ConferConfig
function M.get()
  return M.options
end

return M
