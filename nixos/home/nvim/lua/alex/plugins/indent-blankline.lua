local M = {}

M.setup = function()
  require('ibl').setup({
    indent = {
      char = '│',
    },
    scope = { enabled = false }
  })
end

return M
