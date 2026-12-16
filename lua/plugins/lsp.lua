return {
  {
    "neovim/nvim-lspconfig",
    dependencies = {
      {
        "folke/lazydev.nvim",
        ft = "lua",
        opts = {
          library = {
            -- Load luvit types when the `vim.uv` word is found
            { path = "luvit-meta/library", words = { "vim%.uv" } },
          },
        },
      },
      { "Bilal2453/luvit-meta", lazy = true },
      "saghen/blink.cmp",
      "mason-org/mason.nvim",
      "mason-org/mason-lspconfig.nvim",
      "WhoIsSethDaniel/mason-tool-installer.nvim",
      "j-hui/fidget.nvim",
      "b0o/SchemaStore.nvim",
      { -- to deal with how incredibly slow typescript is
        "pmizio/typescript-tools.nvim",
        dependencies = { "nvim-lua/plenary.nvim", "neovim/nvim-lspconfig" },
      },
    },
    config = function()
      local capabilities = require("blink.cmp").get_lsp_capabilities()

      -- schema_store url https://www.schemastore.org/api/json/catalog.json

      local servers = {
        astro = {},
        bashls = {},
        dockerls = {},
        lua_ls = { server_capabilities = { semanticTokensProvider = vim.NIL } },
        -- nvim-lspconfig's biome config only attaches where a biome.json(c) exists
        biome = {},
        jsonls = {
          server_capabilities = { documentFormattingProvider = false },
          settings = {
            json = {
              schemas = require("schemastore").json.schemas(),
              validate = { enable = true },
            },
          },
        },
        yamlls = {
          settings = {
            redhat = { telemetry = { enabled = false } },
            yaml = {
              schemaStore = { enable = false, url = "" },
              schemas = {
                ["http://json.schemastore.org/github-workflow"] = ".github/workflows/*",
                ["https://raw.githubusercontent.com/compose-spec/compose-spec/master/schema/compose-spec.json"] = "*docker-compose*.{yml,yaml}",
                ["https://gitlab.com/gitlab-org/gitlab/-/raw/master/app/assets/javascripts/editor/schema/ci.json"] = "*gitlab-ci*.{yml,yaml}",
                ["https://json.schemastore.org/pre-commit-config.json"] = ".pre-commit-config.{yml,yaml}",
                ["https://raw.githubusercontent.com/F1bonacc1/process-compose/refs/heads/main/schemas/process-compose-schema.json"] = "process-compose.{yml,yaml}",
                ["https://raw.githubusercontent.com/chainguard-dev/apko/main/pkg/build/types/schema.json"] = "*apko.{yml,yaml}",
                ["https://raw.githubusercontent.com/chainguard-dev/melange/main/pkg/config/schema.json"] = "*melange.{yml,yaml}",
              },
              customTags = {
                "!reference sequence",
              },
            },
          },
        },
        tailwindcss = {
          filetypes = { "javascriptreact", "typescriptreact", "astro", "svelte" },
        },
        terraformls = {},
        gopls = {},
        pyright = {},
        ruff = { manual_install = true },
        svelte = {},
        regols = {},
        oxlint = {},
        oxfmt = {
          cmd = { "oxfmt", "--lsp" },
          filetypes = {
            "javascript",
            "javascriptreact",
            "typescript",
            "typescriptreact",
            "json",
            "jsonc",
            "yaml",
            "toml",
            "markdown",
          },
          root_markers = {
            ".oxfmtrc.json",
            ".oxfmtrc.jsonc",
            "package.json",
            ".git",
          },
          handlers = {
            -- oxfmt returns no edits until it has fetched its settings, so
            -- formatting.lua waits for this before formatting on save.
            ["workspace/configuration"] = function(err, params, ctx)
              local client = vim.lsp.get_client_by_id(ctx.client_id) --[[@as FormatClient?]]
              if client then
                client.oxfmt_ready = true
              end
              return vim.lsp.handlers["workspace/configuration"](err, params, ctx)
            end,
          },
        },
        -- taplo is unmaintained and deprecated in nvim-lspconfig; tombi replaces it.
        -- Schemas come from the SchemaStore catalog (which covers mise.toml),
        -- and per-project settings go in tombi.toml.
        -- https://tombi-toml.github.io/tombi/
        tombi = {
          handlers = {
            -- tombi answers the first diagnostic pull before its schemas load,
            -- then asks for a refresh. Neovim 0.12 only re-pulls workspace
            -- diagnostics for servers that support them, which don't reach
            -- open buffers, so the first TOML file showed nothing until edited.
            ["workspace/diagnostic/refresh"] = function(err, result, ctx)
              local ret = vim.lsp.diagnostic.on_refresh(err, result, ctx)
              local client = vim.lsp.get_client_by_id(ctx.client_id)
              for bufnr in pairs(client and client.attached_buffers or {}) do
                vim.lsp.diagnostic._refresh(bufnr, ctx.client_id)
              end
              return ret
            end,
          },
        },
      }

      local servers_to_install = vim.tbl_filter(function(key)
        local t = servers[key]
        if type(t) == "table" then
          return not t.manual_install
        else
          return t
        end
      end, vim.tbl_keys(servers))

      require("mason").setup()
      local tooling = {
        "stylua",
        "prettier",
        "shfmt",
        "oxfmt",
        "ts_ls", -- need to have this with no config and just install due to typescript-tools
      }

      vim.list_extend(tooling, servers_to_install)
      require("mason-tool-installer").setup({ ensure_installed = tooling })

      vim.lsp.config("*", {
        capabilities = capabilities,
      })

      for name, config in pairs(servers) do
        if config == true then
          config = {}
        end
        -- Only call vim.lsp.config if there are server-specific settings
        if next(config) ~= nil then
          -- Remove manual_install flag as it's not an LSP config field
          local lsp_config = vim.tbl_deep_extend("force", {}, config)
          lsp_config.manual_install = nil
          vim.lsp.config(name, lsp_config)
        end

        vim.lsp.enable(name)
      end

      local disable_semantic_tokens = { lua = true }

      vim.api.nvim_create_autocmd("LspAttach", {
        callback = function(args)
          local bufnr = args.buf
          local client = assert(vim.lsp.get_client_by_id(args.data.client_id), "must have valid client")

          local settings = servers[client.name]
          if type(settings) ~= "table" then
            settings = {}
          end

          local fzf = require("fzf-lua")

          -- LspAttach can fire for a buffer that isn't the current one, so map
          -- on args.buf rather than buffer 0.
          local function map(lhs, rhs)
            vim.keymap.set("n", lhs, rhs, { buffer = bufnr })
          end

          vim.bo[bufnr].omnifunc = "v:lua.vim.lsp.omnifunc"
          map("gd", fzf.lsp_definitions)
          map("<leader>rr", fzf.lsp_references)
          map("gD", vim.lsp.buf.declaration)
          map("gT", vim.lsp.buf.type_definition)
          map("K", vim.lsp.buf.hover)
          map("<leader>vd", vim.diagnostic.open_float)

          map("<leader>rn", vim.lsp.buf.rename)
          map("<leader>ca", vim.lsp.buf.code_action)

          local filetype = vim.bo[bufnr].filetype
          if disable_semantic_tokens[filetype] then
            client.server_capabilities.semanticTokensProvider = nil
          end

          if settings.server_capabilities then
            for k, v in pairs(settings.server_capabilities) do
              if v == vim.NIL then
                ---@diagnostic disable-next-line: cast-local-type
                v = nil
              end

              client.server_capabilities[k] = v
            end
          end

          -- Disable lsp if a matching comment is found
          local first_line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ""
          if first_line:find("lsp:disable") and first_line:find(client.name) then
            ---@diagnostic disable-next-line: missing-parameter
            client.stop()
            return
          end
        end,
      })

      require("typescript-tools").setup({
        settings = {
          -- tsserver_path = "~/.bun/bin/tsgo",
          -- Performance: separate diagnostic server for large projects
          separate_diagnostic_server = true,
          publish_diagnostic_on = "insert_leave",
          -- JSX auto-closing tags
          jsx_close_tag = {
            enable = true,
            filetypes = { "javascriptreact", "typescriptreact" },
          },
          tsserver_file_preferences = {
            includeInlayParameterNameHints = "all",
            includeInlayParameterNameHintsWhenArgumentMatchesName = true,
            includeInlayVariableTypeHints = true,
            includeInlayVariableTypeHintsWhenTypeMatchesName = true,
            includeInlayPropertyDeclarationTypeHints = true,
            includeInlayFunctionParameterTypeHints = true,
            includeInlayEnumMemberValueHints = true,
            includeInlayFunctionLikeReturnTypeHints = true,
            -- Enable auto imports
            includeCompletionsForModuleExports = true,
            includeCompletionsForImportStatements = true,
          },
          complete_function_calls = true,
          include_completions_with_insert_text = true,
          code_lens = "off",
          disable_member_code_lens = true,
          tsserver_max_memory = 12288,
        },
      })

      -- virtual_lines is built into Neovim 0.11+, so lsp_lines.nvim is no longer needed
      vim.diagnostic.config({ virtual_text = true, virtual_lines = false })

      vim.keymap.set("", "<leader>ll", function()
        local config = vim.diagnostic.config() or {}
        if config.virtual_text then
          vim.diagnostic.config({ virtual_text = false, virtual_lines = true })
        else
          vim.diagnostic.config({ virtual_text = true, virtual_lines = false })
        end
      end)

      require("fidget").setup({ notification = { window = { winblend = 0 } } })
    end,
  },
}
