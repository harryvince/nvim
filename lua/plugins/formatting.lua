-- Filetypes formatted only by a language server, so no formatter process
-- starts on save (see lsp.lua).
local lsp_formatters = {
  javascript = "oxfmt",
  javascriptreact = "oxfmt",
  typescript = "oxfmt",
  typescriptreact = "oxfmt",
  json = "oxfmt",
  jsonc = "oxfmt",
  yaml = "oxfmt",
  toml = "oxfmt",
  markdown = "oxfmt",
  python = "ruff",
}

-- Fields this config sets on the oxfmt client (see also lsp.lua).
---@class FormatClient: vim.lsp.Client
---@field oxfmt_ready? boolean
---@field attached_at? integer

local function notify_failure(msg)
  vim.schedule(function()
    vim.notify("Format failed: " .. vim.trim(msg), vim.log.levels.ERROR)
  end)
end

-- A language server takes a moment to start after a buffer opens, and oxfmt
-- also returns no edits until it has fetched its settings (see the handler in
-- lsp.lua). Wait briefly so a quick save isn't skipped, but only once per
-- buffer, so a server that never starts can't slow every save. Some oxfmt
-- versions may never ask for settings, so a second after attaching it counts
-- as ready anyway.
local function wait_for_server(bufnr, name)
  local function ready()
    local client = vim.lsp.get_clients({ bufnr = bufnr, name = name })[1] --[[@as FormatClient?]]
    if not client then
      return false
    end
    if name ~= "oxfmt" or client.oxfmt_ready then
      return true
    end
    return client.attached_at ~= nil and vim.uv.hrtime() - client.attached_at > 1e9
  end
  if ready() then
    return true
  end
  local cmd = (vim.lsp.config[name] or {}).cmd
  local installed = type(cmd) ~= "table" or vim.fn.executable(cmd[1]) == 1
  if vim.b[bufnr].format_waited or not installed then
    return false
  end
  vim.b[bufnr].format_waited = true
  if vim.wait(2000, ready, 10) then
    return true
  end
  vim.notify(name .. " is not ready; saved without formatting", vim.log.levels.WARN)
  return false
end

-- ruff formats through the language server, but sorting imports is a code
-- action rather than part of formatting.
local function ruff_organize_imports(bufnr)
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = "ruff" })[1]
  if not client then
    return
  end
  local params = {
    textDocument = { uri = vim.uri_from_bufnr(bufnr) },
    range = {
      start = { line = 0, character = 0 },
      ["end"] = { line = vim.api.nvim_buf_line_count(bufnr), character = 0 },
    },
    context = { only = { "source.organizeImports.ruff" }, diagnostics = {} },
  }
  local res = client:request_sync("textDocument/codeAction", params, 1000, bufnr)
  for _, action in ipairs(res and res.result or {}) do
    if not action.edit then
      local resolved = client:request_sync("codeAction/resolve", action, 1000, bufnr)
      action = resolved and resolved.result or action
    end
    if action.edit then
      vim.lsp.util.apply_workspace_edit(action.edit, client.offset_encoding)
    end
  end
end

local function has_syntax_error(bufnr)
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or not parser then
    return false -- no parser to tell us; don't start a process on every save
  end
  local tree = parser:parse()[1]
  return tree ~= nil and tree:root():has_error()
end

-- The oxfmt language server returns no edits and no error when it can't parse
-- a file. If treesitter also finds a syntax error, run the CLI in the
-- background to get the full message.
local function explain_oxfmt_failure(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or not has_syntax_error(bufnr) then
    return
  end
  local client = vim.lsp.get_clients({ bufnr = bufnr, name = "oxfmt" })[1]
  if not client or type(client.config.cmd) ~= "table" then
    return
  end
  local path = vim.api.nvim_buf_get_name(bufnr)
  local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n") .. "\n"
  local cmd = vim.list_extend({}, client.config.cmd --[[@as string[] ]])
  cmd[#cmd] = "--stdin-filepath=" .. path -- replace "--lsp"
  vim.system(cmd, { stdin = text, cwd = vim.fs.dirname(path) }, function(res)
    if res.code ~= 0 then
      notify_failure("Formatter 'oxfmt' error:\n" .. vim.trim(res.stderr ~= "" and res.stderr or res.stdout or ""))
    end
  end)
end

return {
  "stevearc/conform.nvim",
  event = { "BufReadPre", "BufNewFile" },
  config = function()
    require("conform").setup({
      formatters_by_ft = {
        lua = { "stylua" },
        sh = { "shfmt" },
        go = { "gofmt" },
      },
      format_on_save = function(bufnr)
        if vim.g.formatOnSave == false or vim.g.formatOnSave == 0 then
          return
        end

        local server = lsp_formatters[vim.bo[bufnr].filetype]
        if server and not wait_for_server(bufnr, server) then
          return
        end
        if server == "ruff" then
          ruff_organize_imports(bufnr)
        end

        -- conform accepts a callback as a second return value.
        return {
          lsp_format = "fallback",
          -- Errors are reported in full by the callback below instead.
          quiet = true,
          timeout_ms = 1000,
          filter = function(client)
            if server then
              return client.name == server
            end
            return true
          end,
          ---@diagnostic disable-next-line: redundant-return-value
        }, function(err, did_edit)
          if err then
            notify_failure(err)
          elseif server == "oxfmt" and not did_edit then
            explain_oxfmt_failure(bufnr)
          end
        end
      end,
    })

    vim.api.nvim_create_autocmd("LspAttach", {
      callback = function(args)
        local client = vim.lsp.get_client_by_id(args.data.client_id) --[[@as FormatClient?]]
        if client and client.name == "oxfmt" then
          client.attached_at = client.attached_at or vim.uv.hrtime()
        end
      end,
    })

    vim.keymap.set("n", "<leader>ff", function()
      vim.g.formatOnSave = not vim.g.formatOnSave
      print("Format on save => " .. tostring(vim.g.formatOnSave))
    end)
  end,
}
