local add_on_event = require('vim-pack').add_on_event
local add = require('vim-pack').add

local notification_icons = require('config.icons').notifications

-- LazyVim-style mock: plugins that still require nvim-web-devicons get
-- mini.icons instead. Deferred so the module is only loaded when asked for.
package.preload['nvim-web-devicons'] = function()
    require('mini.icons').mock_nvim_web_devicons()
    return package.loaded['nvim-web-devicons']
end

-- Buffer-visibility guard (specs/011-query-buffer-tab-visibility, issue #96).
-- Restores the tab of a buffer the developer opened and then closed, so it is
-- not left with a tab-less buffer in front of them. Additive only: it re-lists,
-- it never unlists. Called from here, at plugin source time, because the guard
-- is editor-level — it knows nothing about databases and must be live with no
-- database loaded. The database query draft registry registers itself with it
-- from nvim/plugin/database.lua; nothing below changes bufferline's options.
require('config.buffers').setup()

-- Database context in the status line, from nvim-sybase: the database the SQL
-- buffer's connection declares, and a warning beside it when the text would
-- switch to another one. The plugin answers '' and false for any buffer that is
-- not a sybase:// connection, so the component costs nothing elsewhere, and it
-- resolves through pcall because the plugin may not be on the runtimepath yet
-- when this file is sourced (it lands there from database.lua, later).
local function database_context()
    local ok, label = pcall(function()
        local sybase = require 'sybase'
        return sybase.context_label(vim.api.nvim_get_current_buf())
    end)
    if not ok or type(label) ~= 'string' or label == '' then
        return ''
    end
    local ok_conflict, conflicted = pcall(function()
        return require('sybase').context_conflict(vim.api.nvim_get_current_buf())
    end)
    return label, ok_conflict and conflicted and 'DiagnosticWarn' or 'Directory'
end

add {
    {
        src = 'nvim-mini/mini.icons',
        opts = {
            style = 'glyph',
            file = {
                ['.keep'] = { glyph = '󰊢', hl = 'MiniIconsGrey' },
                ['devcontainer.json'] = { glyph = '', hl = 'MiniIconsAzure' },
            },
            filetype = {
                dotenv = { glyph = '', hl = 'MiniIconsYellow' },
            },
            -- Keep the query-file icon visible after replacing nvim-web-devicons.
            extension = {
                scm = { glyph = '󰘧', hl = 'MiniIconsScm' },
            },
        },
    },
    { src = 'nvim-lua/plenary.nvim' },
    -- if you lazy-load any plugin below, make sure to add proper `module="..."` entries
    { src = 'MunifTanjim/nui.nvim', auto_setup = false },
    -- OPTIONAL:
    --   `nvim-notify` is only needed, if you want to use the notification view.
    --   If not available, we use `mini` as the fallback
    { src = 'rcarriga/nvim-notify', auto_setup = false },
    -- LazyVim-like notifications: Snacks renders/keeps toast history, noice owns
    -- vim.notify and routes msg_show. Snacks is configured before noice so noice
    -- is the final vim.notify owner (no order-dependent accidental override).
    -- Native UI2 stays disabled in init.lua; the two cannot coexist
    -- (neovim/neovim#38916).
    {
        src = 'folke/snacks.nvim',
        opts = {
            dashboard = {
                enabled = true,
                sections = {
                    { section = 'header' },
                    { icon = ' ', title = 'Keymaps', section = 'keys', gap = 1, padding = 1, indent = 2 },
                    { icon = '󰈙 ', title = 'Recent Files', section = 'recent_files', indent = 2, padding = 2 },
                },
            },
            -- noice renders vim.ui.input(); a second floating input would stack.
            input = { enabled = false },
            explorer = {
                enabled = true,
                include = { '.env', '.env.*' },
                replace_netrw = true,
                trash = true,
            },
            lazygit = { enabled = true },
            picker = { enabled = true },
            notifier = {
                enabled = true,
                timeout = 3000,
                width = { min = 40, max = 0.4 },
                height = { min = 1, max = 0.6 },
                margin = { top = 0, right = 1, bottom = 0 },
                padding = true,
                level = vim.log.levels.INFO,
                icons = {
                    error = notification_icons.error .. ' ',
                    warn = notification_icons.warn .. ' ',
                    info = notification_icons.info .. ' ',
                    debug = notification_icons.debug .. ' ',
                    trace = notification_icons.trace .. ' ',
                },
                keep = function()
                    return vim.fn.getcmdpos() > 0
                end,
                style = 'compact',
                top_down = true,
                date_format = '%R',
            },
        },
        on_setup = function()
            vim.keymap.set('n', '<leader>un', function()
                Snacks.notifier.show_history()
            end, { desc = 'Notification history', silent = true })

            vim.keymap.set('n', '<leader>fe', Snacks.explorer.open, { desc = 'Explorer', silent = true })
            vim.keymap.set('n', '<leader>bo', Snacks.bufdelete.other, { desc = 'Delete other buffers', silent = true })
            vim.keymap.set('n', '<leader>gg', Snacks.lazygit.open, { desc = 'Lazygit', silent = true })
        end,
    },
    {
        src = 'folke/noice.nvim',
        opts = {
            presets = {
                bottom_search = true, -- use a classic bottom cmdline for search
                command_palette = true, -- position the cmdline and popupmenu together
                long_message_to_split = true, -- long messages will be sent to a split
                inc_rename = false, -- enables an input dialog for inc-rename.nvim
                lsp_doc_border = false, -- add a border to hover docs and signature help
            },
            routes = {
                {
                    -- :w emits msg_show kind "bufwrite"; noice captures it but the
                    -- default routes do not display it, so route it explicitly.
                    filter = { event = 'msg_show', kind = 'bufwrite' },
                    view = 'mini',
                },
            },
        },
        on_setup = function()
            -- LazyVim-like ownership: noice routes vim.notify, Snacks renders.
            -- Snacks notifier may (re)claim vim.notify during async init, so
            -- re-assert after startup settles.
            local function own_notify()
                local ok, notify = pcall(require, 'noice.source.notify')
                if ok and require('noice.config').is_running() then
                    notify.enable()
                end
            end
            own_notify()
            vim.api.nvim_create_autocmd('VimEnter', {
                once = true,
                callback = function()
                    vim.schedule(own_notify)
                    vim.defer_fn(own_notify, 200)
                end,
            })
        end,
    },
    {
        src = 'nvim-mini/mini.surround',
        opts = {
            mappings = {
                add = 'gsa',
                delete = 'gsd',
                find = 'gsf',
                find_left = 'gsF',
                highlight = 'gsh',
                replace = 'gsr',
            },
        },
        on_setup = function()
            -- mini.surround does not create a mapping for update_n_lines itself.
            vim.keymap.set('n', 'gsn', '<Cmd>lua MiniSurround.update_n_lines()<CR>', {
                desc = 'Update surrounding search range',
                silent = true,
            })
        end,
    },
    {
        src = 'folke/tokyonight.nvim',
        opts = {
            style = 'moon',
            on_highlights = function(hl, c)
                -- Keep low-priority text readable without flattening Tokyonight moon.
                local readable_comment = '#9aa7cf'
                local hidden_path = '#a9b8e8'
                local explorer_row = '#2d3f76'

                hl.MiniIconsScm = { fg = '#A9ABAC' }
                hl.Comment = { fg = readable_comment, italic = true }
                hl['@comment'] = { fg = readable_comment, italic = true }
                hl.SnacksPickerComment = { fg = readable_comment, italic = true }

                hl.SnacksPickerPathHidden = { fg = hidden_path }
                hl.SnacksPickerPathIgnored = { fg = c.fg_gutter }
                hl.SnacksPickerFile = { fg = c.fg }
                hl.SnacksPickerDirectory = { fg = c.blue, bold = true }
                hl.SnacksPickerDir = { fg = c.fg_gutter }

                hl.SnacksPickerListCursorLine = { bg = explorer_row }
                hl.SnacksPickerSelected = { fg = c.orange, bold = true }
                hl.SnacksPickerGitStatusUntracked = { fg = c.green }
                hl.SnacksPickerGitStatusIgnored = { fg = c.dark5 }
            end,
        },
    },
    {
        src = 'folke/which-key.nvim',
        on_setup = function()
            local wk = require 'which-key'
            wk.add {
                { 'gs', group = 'surround' },
                { '<leader>b', group = 'buffers' },
                { '<leader>c', group = 'code' },
                { '<leader>f', group = 'files' },
                { '<leader>g', group = 'git' },
                { '<leader>n', group = 'notes' },
                { '<leader>p', group = 'packages' },
                { '<leader>q', group = 'database' },
                { '<leader>s', group = 'search' },
                { '<leader>u', group = 'ui' },
                { '<leader>w', group = 'windows' },
                { '<S-h>', desc = 'Next buffer', hidden = true },
                { '<S-l>', desc = 'Previous buffer', hidden = true },
            }
        end,
    },

    -- Status line (spec 008, US3): one neutral section for mode, branch, file,
    -- diagnostics, encoding, filetype, location; the editor's own sections stay
    -- empty so a plugin adding one is visible rather than doubled.
    {
        src = 'nvim-lualine/lualine.nvim',
        opts = {
            options = {
                globalstatus = true,
                theme = 'auto',
                component_separators = { left = '', right = '' },
                section_separators = { left = '', right = '' },
                disabled_filetypes = { statusline = { 'dashboard' } },
            },
            sections = {
                lualine_a = { 'mode' },
                lualine_b = { 'branch' },
                lualine_c = { { 'filename', file_status = true, path = 1 } },
                lualine_x = {
                    { 'diagnostics', sources = { 'nvim_diagnostic' } },
                    'encoding',
                    'filetype',
                },
                lualine_y = { database_context },
                lualine_z = { 'location' },
            },
            inactive_sections = {
                lualine_a = {},
                lualine_b = {},
                lualine_c = { { 'filename', file_status = true, path = 1 } },
                lualine_x = { 'location' },
                lualine_y = {},
                lualine_z = {},
            },
        },
    },
    {
        src = 'akinsho/bufferline.nvim',
        opts = {
            options = {
                mode = 'buffers',
                diagnostics = 'nvim_lsp',
                diagnostics_update_on_event = true,
                show_buffer_close_icons = true,
                show_close_icon = true,
                modified_icon = '●',
                auto_toggle_bufferline = true,
                separator_style = 'slant',
            },
        },
    },
    {
        src = 'christoomey/vim-tmux-navigator',
        auto_setup = false,
    },
    {
        -- Highlights TODO/FIXME/HACK in code and markdown. The empty opts are
        -- intentional: the defaults are what the editor wants, and every setting
        -- here would be a knob nobody has asked for.
        src = 'folke/todo-comments.nvim',
        opts = {},
    },
}

-- Whitespace and indentation guides.
add_on_event('UIEnter', {
    {
        src = 'lukas-reineke/indent-blankline.nvim',
        module_name = 'ibl',
        opts = {
            indent = {
                char = '│',
            },
            scope = {
                show_start = false,
                show_end = false,
            },
        },
    },
})

vim.cmd [[colorscheme tokyonight]]
