return {
  {
    dir = vim.fn.stdpath("config") .. "/lua/plugins/confer-nvim",
    name = "confer-nvim",
    event = "VeryLazy",
    opts = {},
    config = function(_, opts)
      require("confer").setup(opts)
    end,
  },

  -- Optional: register <leader>o group label in which-key
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>o", group = "confer", mode = { "n", "x" } },
      },
    },
  },

  -- Optional: show pending Confer review status in lualine
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      table.insert(opts.sections.lualine_x, 2, {
        function()
          return require("confer").statusline()
        end,
        cond = function()
          local ok, confer = pcall(require, "confer")
          return ok and confer.statusline() ~= ""
        end,
        color = function()
          local ok, confer = pcall(require, "confer")
          if ok and confer.status().busy then
            return { fg = Snacks and Snacks.util.color("DiagnosticWarn") or nil }
          end
          return { fg = Snacks and Snacks.util.color("Special") or nil }
        end,
      })
    end,
  },
}
