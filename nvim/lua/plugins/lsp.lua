return {
  {
    "neovim/nvim-lspconfig",
    ---@class PluginLspOpts
    opts = {
      inlay_hints = { enabled = false },
      ---@type lspconfig.options
      servers = {
        pyright = false, -- Disable Pyright
        ty = {},
        gopls = {},
        bicep = {},
        ruff = {},
        qmlls = {},
      },
    },
  },
}
