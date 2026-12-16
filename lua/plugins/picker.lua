return {
  "ibhagwan/fzf-lua",
  config = function()
    local fzf = require("fzf-lua")
    fzf.setup({
      winopts = {
        height = 0.95,
        preview = { layout = "vertical" },
      },
      file_ignore_patterns = {
        "node_modules/",
        "%.git/",
        "%.venv/",
        "%.terraform/",
      },
      files = { hidden = true, previewer = false },
      git = { files = { previewer = false } },
      blines = { previewer = false },
      grep = {
        hidden = true,
        file_icons = false,
      },
    })
    -- Use fzf-lua for vim.ui.select (code actions etc.).
    fzf.register_ui_select()

    vim.keymap.set("n", "<leader>pf", fzf.files, { desc = "Find files" })
    vim.keymap.set("n", "<leader>pF", function()
      fzf.files({ cwd = vim.fn.expand("%:p:h") })
    end, { desc = "Find files (cwd)" })
    vim.keymap.set("n", "<C-p>", fzf.git_files, { desc = "Git files" })
    vim.keymap.set("n", "<leader>ps", fzf.live_grep, { desc = "Live grep" })
    vim.keymap.set("n", "<leader>pS", function()
      fzf.live_grep({ cwd = vim.fn.expand("%:p:h") })
    end, { desc = "Live grep (cwd)" })
    vim.keymap.set("n", "<leader>/", fzf.blines, { desc = "Current buffer fuzzy find" })
    vim.keymap.set("n", "<leader>bf", fzf.buffers, { desc = "Buffers" })
    vim.keymap.set("n", "<leader>sp", function()
      fzf.spell_suggest({ winopts = { relative = "cursor", row = 1, col = 0, height = 0.3, width = 0.3 } })
    end, { desc = "Spelling suggestions" })
    vim.keymap.set("n", "<leader>:", fzf.command_history, { desc = "Previous commands" })
  end,
}
