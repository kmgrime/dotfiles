# confer-nvim

Interactive inline code review and conversational feedback for AI coding agents inside Neovim (**OpenCode**, **Pi**, **Claude Code**, **Codex**, **Aider**, or any external terminal agent).

Zero hard dependencies. Works in plain Neovim (0.11+) as well as LazyVim, kickstart.nvim, AstroNvim, and NvChad.

## Features

- **Inline Before/After Diffs**: Edit the real buffer with green line highlights, word-level diffs, gutter signs, and deleted "before" lines rendered inline with Treesitter syntax highlighting.
- **Side-by-Side Split Toggle (`<leader>od`)**: Switch any buffer between inline mode and native two-pane `vimdiff` (`confer-before://` vs live buffer).
- **Multi-Turn Baseline Tracking**: Unaccepted hunks keep their original "before" baseline across multiple agent turns until you accept them. Accepting a hunk or file advances its baseline without disturbing other pending files.
- **Undo-Safe Reject**: Reverting a hunk (`<leader>or`) or buffer (`<leader>oR`) applies a normal buffer edit—press `u` to undo a reject and bring the diff back immediately.
- **Conversational Feedback (`<leader>oc` / `<leader>og`)**: Open a compact popup anchored to the current hunk or visual selection (`@path/to/file:L42-L58`), type your feedback, and press **`<CR>`** to submit directly to your agent (`<C-e>` pastes without submitting, `<C-j>` inserts a newline).
- **Multi-File Navigation**: Step through hunks across all changed files with `]o` / `[o`, jump files with `]O` / `[O`, or open the review file picker (`<leader>ol`, using `snacks.picker` when installed or native `vim.ui.select`).
- **Agent-Agnostic**:
  - **OpenCode v2** (rich mode): Streams live SSE events via `opencode api` and pulls full-file session diffs (`/api/session/{id}/diff`), capturing exact baselines even for unopened files.
  - **Pi / Claude / Codex / Any CLI**: Automatic filesystem + buffer watcher with optional git fallback for unopened files.
  - **Feedback Bridge**: Auto-detects `sidekick.nvim`, any open Neovim `:terminal` (`:term`, `snacks.terminal`, `toggleterm`, etc.), OpenCode HTTP API, or a custom Lua callback.

## Installation

### `lazy.nvim`

```lua
{
  "your-user/confer-nvim",
  event = "VeryLazy",
  opts = {},
}
```

### Statusline integration (optional)

```lua
-- Returns "" when idle with no pending files, e.g. "Confer 2/4 · 5 hunks"
require("confer").statusline()

-- Or structured counts:
-- { pending_files, total_files, accepted_files, pending_hunks, additions, deletions, busy }
require("confer").status()
```

## Default Keymaps

| Key | Mode | Action |
|---|---|---|
| `]o` / `[o` | `n` | Next / Previous hunk (flows across pending files) |
| `]O` / `[O` | `n` | Next / Previous pending file |
| `<leader>oa` | `n` | Accept hunk under cursor |
| `<leader>oA` | `n` | Accept entire buffer |
| `<leader>ox` | `n` | Accept all pending files |
| `<leader>or` | `n` | Reject (revert) hunk under cursor |
| `<leader>oR` | `n` | Reject (revert) entire buffer |
| `<leader>oc` | `n`, `x` | Comment on current hunk / selection → send to agent |
| `<leader>og` | `n` | Approve buffer & send note ("looks good…") → agent |
| `<leader>od` | `n` | Toggle side-by-side before/after diff split |
| `<leader>ol` | `n` | List changed files (Snacks picker or `vim.ui.select`) |
| `<leader>os` | `n` | Select OpenCode session to track |
| `<leader>ot` | `n` | Toggle inline diff visibility |

All actions are also available through `:Confer <subcommand>` with tab completion.

## Configuration

```lua
require("confer").setup({
  provider = "auto", -- "auto" | "opencode" | "fs"
  auto_reload = true,
  diff = {
    algorithm = "histogram",
    inline_word_diff = true,
    treesitter_virt_lines = true,
    signs = { add = "┃", change = "┃", delete = "▁" },
    max_file_lines = 10000,
  },
  ui = {
    hud = "float", -- "float" | false
    hud_position = "auto", -- "auto" (dodges cursor at top) | "top-right" | "bottom-right"
    notify_on_change = true,
    show_accepted_in_picker = true,
  },
  nav = {
    auto_next_on_accept = false, -- jump to next hunk/file automatically after accepting
  },
  bridge = {
    backend = "auto", -- "auto" | "sidekick" | "terminal" | "opencode_api" | "custom"
    agent = "auto", -- "auto" | "opencode" | "pi" | "claude" | "codex"
    terminal_patterns = { "opencode", "pi", "claude", "codex", "aider" },
    submit_on_cr = true,
    focus_on_paste = true,
    include_hunk_context = false,
    approve_prompt = "Changes in %s look good. ",
    format = nil,
    custom_send = nil,
  },
})
```
