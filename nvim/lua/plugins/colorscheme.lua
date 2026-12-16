-- Rose Pine Moon (transparent); gruvbox and eink kept installed for rollback
return {
  {
    "ellisonleao/gruvbox.nvim",
    lazy = true,
    opts = {
      contrast = "soft",
    },
  },
  {
    dir = "~/git/eink/nvim",
    name = "eink",
    enabled = vim.fn.isdirectory(vim.fn.expand("~/git/eink/nvim")) == 1,
    lazy = true,
  },
  {
    "rose-pine/neovim",
    name = "rose-pine",
    priority = 1000,
    opts = {
      variant = "moon",
      dark_variant = "moon",
      styles = {
        transparency = true,
      },
      highlight_groups = {
        CursorLine = { bg = "#353148", inherit = false },
        Visual = { bg = "#524f67", inherit = false },
      },
    },
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "rose-pine-moon",
    },
  },
  {
    "nvim-lualine/lualine.nvim",
    opts = {
      options = {
        theme = "auto",
      },
    },
  },
}
