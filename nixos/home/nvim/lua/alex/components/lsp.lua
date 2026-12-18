local metals = require('metals')

local M = {}

local capabilities = require('alex/components/completion').capabilities

local default_on_attach = function(client, _)
  client.server_capabilities.semanticTokensProvider = nil
end

local setup_metals = function()
  local config = metals.bare_config()
  config.cmd = {
    "lspmux",
    "client",
    "--server-path",
    vim.fn.exepath("metals"),
  }

  config.init_options = {
    statusBarProvider = "off",
    debuggingProvider = true
  }

  config.settings = {
    -- serverVersion              = "2.0.0-M7",
    -- serverProperties           = { "-Xmx4g" },
    useGlobalExecutable        = true, -- for nix
    automaticImportBuild       = "all",
    defaultBspToBuildTool      = true,
    enableSemanticHighlighting = false,
    inlayHints                 = {
      byNameParameters = { enable = true },
      hintsInPatternMatch = { enable = true },
      implicitArguments = { enable = true },
      implicitConversions = { enable = false },
      inferredTypes = { enable = true },
      typeParameters = { enable = true },
    },
    startMcpServer             = true,
    scalafixLintEnabled        = true
    -- testUserInterface          = "Test Explorer"
  }

  config.capabilities = capabilities

  config.on_attach = function(client, bufnr)
    metals.setup_dap()
    default_on_attach(client, bufnr)
  end

  -- config.handlers = -- default_handlers

  vim.api.nvim_create_autocmd('FileType', {
    pattern = { "java", "scala", "sbt" },
    desc = 'Initialize or attach metals',
    group = vim.api.nvim_create_augroup(
      'metals',
      { clear = true }
    ),
    callback = function()
      metals.initialize_or_attach(config)
    end,
  })
end

M.setup = function()
  -- disable semantic highlights
  vim.api.nvim_create_autocmd("ColorScheme", {
    -- pattern = { "java", "scala", "sbt" },
    desc = "Disable all LSP semantic token highlights",
    group = vim.api.nvim_create_augroup(
      'DisableLspSemanticHighlights',
      { clear = true }
    ),
    callback = function()
      for _, group in ipairs(vim.fn.getcompletion("@lsp", "highlight")) do
        vim.api.nvim_set_hl(0, group, {})
      end
    end,
  })

  -- anything with standard empty configuration
  local standard_servers = {
    'cssls',
    'docker_compose_language_service',
    'dockerls',
    'eslint',
    'html',
    'jsonls',
    'nixd',
    'postgres_lsp',
    'rust_analyzer',
    'smithy_ls',
    'terraformls',
    'ts_ls',
    'zizmor'
  }

  for _, server in ipairs(standard_servers) do
    vim.lsp.enable(server)
  end

  vim.lsp.config("ltex_plus", {
    settings = {
      ltex = {
        language = "en-GB",
        motherTongue = "en-GB"
      },
    },
  })
  vim.lsp.enable("ltex_plus")

  vim.lsp.config("lua_ls", {
    on_init = function(client)
      if client.workspace_folders then
        local path = client.workspace_folders[1].name
        if
            path ~= vim.fn.stdpath('config')
            and (vim.uv.fs_stat(path .. '/.luarc.json') or vim.uv.fs_stat(path .. '/.luarc.jsonc'))
        then
          return
        end
      end

      client.config.settings.Lua = vim.tbl_deep_extend('force', client.config.settings.Lua, {
        runtime = {
          -- Tell the language server which version of Lua you're using (most
          -- likely LuaJIT in the case of Neovim)
          version = 'LuaJIT',
          -- Tell the language server how to find Lua modules same way as Neovim
          -- (see `:h lua-module-load`)
          path = {
            'lua/?.lua',
            'lua/?/init.lua',
          },
        },
        -- Make the server aware of Neovim runtime files
        workspace = {
          checkThirdParty = false,
          library = {
            vim.env.VIMRUNTIME
            -- Depending on the usage, you might want to add additional paths
            -- here.
            -- '${3rd}/luv/library'
            -- '${3rd}/busted/library'
          }
          -- Or pull in all of 'runtimepath'.
          -- NOTE: this is a lot slower and will cause issues when working on
          -- your own configuration.
          -- See https://github.com/neovim/nvim-lspconfig/issues/3189
          -- library = {
          --   vim.api.nvim_get_runtime_file('', true),
          -- }
        }
      })
    end,
    settings = {
      Lua = {}
    }
  })
  vim.lsp.enable("lua_ls")

  vim.lsp.config("yamlls", {
    yaml = {
      schemas = {
        ["https://json.schemastore.org/github-workflow.json"] = "/.github/workflows/*"
      }
    }
  })
  vim.lsp.enable("yamlls")

  -- if mac assume we're on the work machine
  local is_mac = vim.fn.has("macunix") == 1

  if is_mac then
    if vim.env.NVIM_SNYK_LSP then
      vim.lsp.config("snyk_ls", {
        init_options = {
          endpoint = 'https://api.eu.snyk.io',
          activateSnykOpenSource = 'false',
          activateSnykCode = 'false',
          activateSnykIac = 'false',
          token = os.getenv('SNYK_TOKEN') or '',
          authenticationMethod = 'token',
          organization = 'content-supply-and-distribution',
          trustedFolders = {
            "/Users/alexcard/code",
            "/Users/alexcard/itv",
          }
        }
      })
      vim.lsp.enable("snyk_ls")
    end
  end

  vim.lsp.config("jtdls", {})
  vim.lsp.enable("jtdls")

  vim.lsp.config("kotlin_language_server", {})
  vim.lsp.enable("kotlin_language_server")

  setup_metals()
end

return M
