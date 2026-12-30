local add = require('vim-pack').add
local sql_ft = { 'sql', 'mysql', 'plsql' }

-- Database exploration and SQL query execution.
-- The Sybase ASE adapter, the connection registry, the object browser, the
-- result recall and the completion gate ship as the plugin:
-- https://github.com/aogallo/nvim-sybase
-- This file only installs that plugin next to the dadbod stack; the first
-- version of the client no longer lives in this repository.
add {
    { src = 'tpope/vim-dadbod', auto_setup = false },
    {
        src = 'kristijanhusak/vim-dadbod-ui',
        auto_setup = false,
        on_setup = function()
            vim.g.db_ui_use_nerd_fonts = 1
            vim.g.db_ui_save_location = vim.fn.stdpath 'data' .. '/db_ui'
            -- Route dadbod-ui notices through the native Neovim notification
            -- system (vim.notify, displayed by Snacks) instead of the editor
            -- overlay (specs/archive/2026-09-23-006-dbui-query-results, US2).
            vim.g.db_ui_use_nvim_notify = true
            -- Sybase ASE has no LIMIT; dadbod-ui's default helper uses "limit 200".
            -- Merge + re-assign the whole table: nested vim.g writes do not persist.
            local helpers = vim.deepcopy(vim.g.db_ui_table_helpers or {})
            helpers.sybase = { List = 'select top 200 * from {table}' }
            vim.g.db_ui_table_helpers = helpers
        end,
    },
    { src = 'kristijanhusak/vim-dadbod-completion', auto_setup = false },
    {
        src = 'aogallo/nvim-sybase',
        -- The plugin's module name is not the repository name, so it must be
        -- declared: vim-pack derives the module from the repo otherwise.
        module_name = 'sybase',
        opts = {
            -- `client` is deliberately not set here. The plugin falls back to
            -- g:db_sybase_client and then to 'isql', so a machine-specific
            -- executable path (for example C:/isql/bin/isql.exe) belongs in the
            -- untracked local.lua override instead of this shared file.
            timeout_ms = 30000,
            -- Optional hook the plugin calls once when supplied: the
            -- editor-level visibility guard in nvim/lua/config/buffers.lua is
            -- told when it has re-listed a buffer, so a reopened query buffer
            -- can restore its own state.
            integrations = {
                register_reopen_handler = function(fn)
                    require('config.buffers').register_reopen_handler(fn)
                end,
            },
        },
    },
}

-- SQL files opened from a file explorer never pass through vim-dadbod-ui, so
-- their <leader>S is bound in nvim/after/ftplugin/sql.lua. This installs the
-- explicit counterpart, :DBExec [name] / :DBExec! (ask again, then execute).
require('config.db_exec').setup()
