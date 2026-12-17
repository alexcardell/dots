local M = {}

local colours = {
  black = '#000000',
  base01 = '#101112',
  base02 = '#373b41',
  base03 = '#969896',
  base04 = '#b4b7b4',
  base05 = '#c5c8c6',
  base06 = '#e0e0e0',
  base07 = '#ffffff',
  red = '#cc6666',
  orange = '#de935f',
  yellow = '#f0c674',
  lime = '#b5bd68',
  cyan = '#8abeb7',
  blue = '#81a2be',
  violet = '#b294bb',
  brown = '#a3685a'
}

local dark_mode = {
  base00 = colours.black,
  base01 = colours.base01,
  base02 = colours.base02,
  base03 = colours.base03,
  base04 = colours.base04,
  base05 = colours.base05,
  base06 = colours.base06,
  base07 = colours.base07,
  base08 = colours.red,
  base09 = colours.orange,
  base0A = colours.yellow,
  base0B = colours.lime,
  base0C = colours.cyan,
  base0D = colours.blue,
  base0E = colours.violet,
  base0F = colours.brown
}

local base16_config = {
  telescope = false,
  indentblankline = false,
  notify = false,
  ts_rainbow = false,
  cmp = false,
  illuminate = false,
  dapui = false,
}

M.apply_dark_palette = function()
  require('base16-colorscheme').setup(dark_mode, base16_config)
end

local function set_theme(background, scheme)
  if vim.o.background == background and vim.g.colors_name == scheme then
    return
  end

  -- Setting background can reload the previous scheme.
  vim.g.colors_name = nil
  vim.o.background = background
  vim.cmd.colorscheme(scheme)
end

local function follow_appearance()
  if vim.uv.getuid() == 0 and not vim.env.SUDO_USER then
    return
  end

  require('auto-dark-mode').setup({
    update_interval = 2000,
    fallback = "dark",
    set_dark_mode = function()
      set_theme("dark", "base16-tomorrow-black")
    end,
    set_light_mode = function()
      set_theme("light", "base16-tomorrow")
    end,
  })
end

M.setup = function()
  require('base16-colorscheme').with_config(base16_config)
  set_theme("dark", "base16-tomorrow-black")

  if #vim.api.nvim_list_uis() > 0 then
    follow_appearance()
  else
    vim.api.nvim_create_autocmd('UIEnter', { once = true, callback = follow_appearance })
  end
end

return M
