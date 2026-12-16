-- Enable the experimental Lua module loader
vim.loader.enable()

-- Machine-specific overrides live outside version control: the repository is
-- shared between machines whose Sybase client path, and other local values,
-- differ. This must run before the plugin/ files so a vim.g override is visible
-- to a plugin's setup() call. The file is untracked; see nvim/README.md.
local local_config = vim.fn.stdpath 'config' .. '/local.lua'
if vim.fn.filereadable(local_config) == 1 then
    local loaded, err = pcall(dofile, local_config)
    if not loaded then
        vim.notify('local.lua: ' .. tostring(err), vim.log.levels.ERROR)
    end
end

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

-- Native UI2 is intentionally left disabled: noice.nvim owns the cmdline,
-- messages, popupmenu and input() UI. UI2 cannot coexist with other
-- ext_cmdline/ext_messages implementations (neovim/neovim#38916), so enabling
-- both renders two competing cmdlines and menus. Keep config/ui.lua intact for
-- the day UI2 supports detaching cleanly.
-- require 'config.ui'

-- Plugin maintenance: :PackSync brings every managed plugin to the revision
-- nvim-pack-lock.json pins, and a pull that moves those pins says so at startup.
require('vim-pack').setup()
