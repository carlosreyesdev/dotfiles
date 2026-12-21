return {
  {
    "Shatur/neovim-ayu",
    lazy = false,
    priority = 1000,
    config = function()
      require("ayu").setup({
        mirage = false,
        terminal = true,
        overrides = {
          -- Align Shatur/neovim-ayu (#0B0E14) with modern Ayu Dark v6.2.1 (#10141c)
          Normal = { fg = "#bfbdb6", bg = "#10141c" },
          NormalFloat = { fg = "#bfbdb6", bg = "#161a24" },
          FloatBorder = { fg = "#5a6673", bg = "#161a24" },
          SignColumn = { bg = "#10141c" },
          LineNr = { fg = "#5a6378", bg = "#10141c" },
          CursorLine = { bg = "#161a24" },
          CursorLineNr = { fg = "#e6b450", bg = "#161a24" },
          ColorColumn = { bg = "#161a24" },
          Visual = { bg = "#193155" },
          Pmenu = { fg = "#bfbdb6", bg = "#161a24" },
          PmenuSel = { fg = "#bfbdb6", bg = "#193155" },
          StatusLine = { fg = "#bfbdb6", bg = "#0d1017" },
          StatusLineNC = { fg = "#5a6378", bg = "#0d1017" },
          WinSeparator = { fg = "#1b1f29", bg = "#10141c" },
          VertSplit = { fg = "#1b1f29", bg = "#10141c" },
          Comment = { fg = "#5a6673", italic = true },
        },
      })
    end,
  },
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "ayu-dark",
    },
  },
}
