-- Load a project's .nvim.lua / .nvimrc / .exrc, but only after you :trust it
vim.o.exrc = true

require("config.keymaps")
require("config.set")
require("config.utils")
require("config.files")
require("config.autocmds")

local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazypath) then
  vim.fn.system({
    "git",
    "clone",
    "--filter=blob:none",
    "https://github.com/folke/lazy.nvim.git",
    "--branch=stable",
    lazypath,
  })
end
vim.opt.rtp:prepend(vim.env.LAZY or lazypath)

require("lazy").setup({
  { import = "plugins" },
}, {
  dev = { path = "~/dev/nvim-plugins/" },
  rocks = { enabled = false }, -- no plugin here needs luarocks
  change_detection = { notify = false },
})
