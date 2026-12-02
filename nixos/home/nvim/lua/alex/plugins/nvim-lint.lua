local M = {}

M.setup_ = function()
  local lint = require('lint')

  lint.linters_by_ft = {
    sh = { 'shellcheck' },
    zsh = { 'shellcheck' },
    bash = { 'shellcheck' },
    yaml = { 'yamllint' },
    ghaction = { 'yamllint', 'actionlint' }
  }

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWritePost" }, {
    desc = 'Lint on save',
    group = vim.api.nvim_create_augroup(
      'nvim-lint',
      { clear = true }
    ),
    callback = function()
      lint.try_lint()
    end,
  })
end

M.setup = function()
  if vim.fn.has('mac') == 0 then
    M.setup_()
  end
end


return M
