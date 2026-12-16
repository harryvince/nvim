-- Filetypes formatted only by the oxfmt language server (see lsp.lua).
local oxfmt_filetypes = {
  javascript = true,
  javascriptreact = true,
  typescript = true,
  typescriptreact = true,
  json = true,
  jsonc = true,
  yaml = true,
  toml = true,
  markdown = true,
}

local function notify_failure(msg)
  vim.schedule(function()
    vim.notify("Format failed: " .. vim.trim(msg), vim.log.levels.ERROR)
  end)
end

-- oxfmt takes ~100ms after a buffer opens to attach and fetch its settings
-- (see the handler in lsp.lua). It returns no edits before then, so a quick
-- save would be skipped. Wait briefly for it.
local function wait_for_oxfmt(bufnr)
  local function ready()
    local client = vim.lsp.get_clients({ bufnr = bufnr, name = "oxfmt" })[1]
    return client ~= nil and client.oxfmt_ready == true
  end
  if ready() or vim.wait(2000, ready, 10) then
    return true
  end
  vim.notify("oxfmt is not ready; saved without formatting", vim.log.levels.WARN)
  return false
end

local function has_syntax_error(bufnr)
  local ok, parser = pcall(vim.treesitter.get_parser, bufnr)
  if not ok or not parser then
    return true -- no parser to tell us, so let oxfmt check it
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
  if not client then
    return
  end
  local path = vim.api.nvim_buf_get_name(bufnr)
  local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n") .. "\n"
  local cmd = vim.list_extend({}, client.config.cmd)
  cmd[#cmd] = "--stdin-filepath=" .. path -- replace "--lsp"
  vim.system(cmd, { stdin = text, cwd = vim.fs.dirname(path) }, function(res)
    if res.code ~= 0 then
      notify_failure("Formatter 'oxfmt' error:\n" .. vim.trim(res.stderr ~= "" and res.stderr or res.stdout))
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
        python = { "ruff_organize_imports", "ruff_format" },
        go = { "gofmt" },
      },
      format_on_save = function(bufnr)
        if vim.g.formatOnSave == false or vim.g.formatOnSave == 0 then
          return
        end

        local uses_oxfmt = oxfmt_filetypes[vim.bo[bufnr].filetype]
        if uses_oxfmt and not wait_for_oxfmt(bufnr) then
          return
        end

        return {
          lsp_format = "fallback",
          -- Errors are reported in full by the callback below instead.
          quiet = true,
          timeout_ms = 1000,
          filter = function(client)
            if uses_oxfmt then
              return client.name == "oxfmt"
            end
            return true
          end,
        }, function(err, did_edit)
          if err then
            notify_failure(err)
          elseif uses_oxfmt and not did_edit then
            explain_oxfmt_failure(bufnr)
          end
        end
      end,
    })

    vim.keymap.set("n", "<leader>ff", function()
      vim.g.formatOnSave = not vim.g.formatOnSave
      print("Format on save => " .. tostring(vim.g.formatOnSave))
    end)
  end,
}
