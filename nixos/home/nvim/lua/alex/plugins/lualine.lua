local M = {}

local function theme()
  local colors = {
    blue   = '#80a0ff',
    cyan   = '#79dac8',
    black  = '#080808',
    white  = '#c6c6c6',
    red    = '#ff5189',
    violet = '#d183e8',
    grey   = '#303030',
    grey2  = '#969896',
  }

  local light = vim.g.colors_name == 'base16-tomorrow'
  if light then
    local palette = require('base16-colorscheme').colors
    colors = {
      blue = palette.base0D,
      cyan = palette.base0C,
      black = palette.base00,
      white = palette.base05,
      red = palette.base08,
      violet = palette.base0E,
      grey = palette.base01,
      grey2 = palette.base05,
    }
  end

  return {
    normal = {
      a = { fg = colors.grey, bg = colors.white },
      b = { fg = colors.white, bg = colors.grey },
      c = { fg = colors.grey2, bg = colors.black },
      x = { fg = colors.grey2, bg = colors.black },
    },

    insert = { a = { fg = colors.black, bg = colors.blue } },
    visual = { a = { fg = colors.black, bg = colors.cyan } },
    replace = { a = { fg = colors.black, bg = colors.red } },
    command = { a = { fg = colors.black, bg = colors.violet } },

    inactive = {
      a = { fg = light and colors.white or colors.black, bg = colors.grey },
      b = { fg = light and colors.white or colors.black, bg = colors.grey },
      c = { fg = colors.grey2, bg = colors.grey },
    },
  }
end

M.setup = function()
  local gitsigns_diff_source = function()
    local gitsigns = vim.b.gitsigns_status_dict
    if gitsigns then
      return {
        added = gitsigns.added,
        modified = gitsigns.changed,
        removed = gitsigns.removed
      }
    end
  end

  require('lsp-progress').setup()

  local lsp_status = function()
    return require('lsp-progress').progress() or ""
  end

  -- local breadcrumb = function()
  --   -- outline breadcrumb only updates when Outline is open
  --   return require('outline').get_breadcrumb() or ""
  -- end

  require('lualine').setup({
    options = {
      theme = theme,
      component_separators = '|',
      section_separators = { left = '', right = '' },
      disabled_filetypes = {
        winbar = { 'Outline', 'NvimTree', 'qf', 'Avante', 'AvanteInput' },
        statusline = {},
      },
      globalstatus = true
    },
    sections = {
      lualine_a = {
        { 'mode', right_padding = 2 },
      },
      lualine_b = {
        'branch',
        { 'diff', source = gitsigns_diff_source }
      },
      lualine_c = { 'filename' },
      lualine_x = { lsp_status },
      lualine_y = {
        'searchcount',
        'filetype',
        'progress',
        'location',
        'diagnostics'
      },
      lualine_z = {
      },
    },
    inactive_sections = {
      lualine_a = { 'filename' },
      lualine_b = {},
      lualine_c = {},
      lualine_x = {},
      lualine_y = {},
      lualine_z = { 'location' },
    },
    -- winbar = {
    --   lualine_c = {
    --     {
    --       breadcrumb,
    --       draw_empty = true
    --     }
    --   }
    -- }
  })
end

return M
