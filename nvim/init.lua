-- Enable the experimental Lua module loader
vim.loader.enable()

-- Global variables
-- vim.g.projects_dir = vim.env.HOME
--

require 'config.options'
require 'config.keymaps'
require 'config.autocmds'
require 'lsp'

vim.lsp.config('*', {
    capabilities = {
        textDocument = {
            semanticTokens = {
                multilineTokenSupport = true,
            },
        },
    },
    root_markers = { '.git' },
})

require 'config.ui'

-- Plugin maintenance: :PackSync brings every managed plugin to the revision
-- nvim-pack-lock.json pins, and a pull that moves those pins says so at startup.
require('vim-pack').setup()
