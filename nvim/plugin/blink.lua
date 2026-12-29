local add = require('vim-pack').add
local on_plugin_update = require('vim-pack').on_plugin_update

-- Schema completion gate, owned by nvim-sybase. The plugin decides, buffer by
-- buffer, whether the dadbod provider may run: it closes a Sybase connection
-- that is not known usable, so a dead server cannot freeze the editor while
-- typing, and leaves every other scheme alone. Resolved lazily and once,
-- because plugin files load alphabetically (this one before `database.lua`,
-- which installs the plugin); the predicate only runs on a completion request,
-- by which time the plugin is on the runtimepath. If the plugin is missing,
-- the provider keeps its previous, ungated behaviour.
local schema_completion_gate
local function database_completion_enabled()
    if schema_completion_gate == nil then
        local ok, sybase = pcall(require, 'sybase')
        schema_completion_gate = ok and type(sybase.completion_provider) == 'function' and sybase.completion_provider()
            or false
    end
    if not schema_completion_gate then
        return true
    end
    return schema_completion_gate.enabled ~= nil and schema_completion_gate.enabled() == true
end

-- blink.cmp V2 needs its Rust fuzzy matcher built before setup(): setup() warns
-- and falls back to Lua when the native library is missing. PackChanged only
-- fires on install/update, so the spec's opts callback below also calls this
-- on a fresh session where the plugin was already on disk.
local native_build_attempted = false

local function ensure_blink_native()
    if native_build_attempted then
        return
    end

    local ok, cmp = pcall(require, 'blink.cmp')
    if not ok or type(cmp.library_available) ~= 'function' then
        return
    end
    native_build_attempted = true

    if cmp.library_available() then
        return
    end

    if vim.fn.executable 'cargo' == 0 then
        vim.notify(
            'blink.cmp native matcher requires Rust (cargo); install it with `brew install rust` and restart Neovim.',
            vim.log.levels.WARN
        )
        return
    end

    local built, err = pcall(function()
        local ok, build_err = cmp.build():pwait(300000)
        if not ok then
            error(build_err, 0)
        end
    end)
    if not built then
        vim.notify(
            'blink.cmp native matcher build failed: '
                .. tostring(err)
                .. '; install Rust with `brew install rust` and restart Neovim.',
            vim.log.levels.ERROR
        )
    end
end

on_plugin_update('blink.cmp', ensure_blink_native)

-- Auto-completion and snippets.
add {
    { src = 'kmarius/jsregexp', auto_setup = false },
    { src = 'rafamadriz/friendly-snippets', auto_setup = false },
    { src = 'saghen/blink.lib', auto_setup = false },
    {
        src = 'L3MON4D3/LuaSnip',
        module_name = 'luasnip',
        opts = function()
            local types = require 'luasnip.util.types'
            return {
                -- Check if the current snippet was deleted.
                delete_check_events = 'TextChanged',
                -- Display a cursor-like placeholder in unvisited nodes
                -- of the snippet.
                ext_opts = {
                    [types.insertNode] = {
                        unvisited = {
                            virt_text = { { '|', 'Conceal' } },
                            virt_text_pos = 'inline',
                        },
                    },
                    [types.exitNode] = {
                        unvisited = {
                            virt_text = { { '|', 'Conceal' } },
                            virt_text_pos = 'inline',
                        },
                    },
                    [types.choiceNode] = {
                        active = {
                            virt_text = { { '(snippet) choice node', 'LspInlayHint' } },
                        },
                    },
                },
            }
        end,
        on_setup = function()
            -- Load my custom snippets:
            require('luasnip.loaders.from_vscode').lazy_load {
                paths = vim.fn.stdpath 'config' .. '/snippets',
            }

            require('luasnip.loaders.from_vscode').lazy_load()

            vim.keymap.set('i', '<C-r>s', function()
                require('luasnip.extras.otf').on_the_fly 's'
            end, { desc = 'Insert on-the-fly snippet' })

            -- Use <C-c> to select a choice in a snippet.
            vim.keymap.set({ 'i', 's' }, '<C-c>', function()
                ---@diagnostic disable-next-line: undefined-field
                if require('luasnip').choice_active() then
                    require 'luasnip.extras.select_choice'()
                end
            end, { desc = 'Select choice' })
        end,
    },
    {
        src = 'saghen/blink.cmp',
        opts = function()
            ensure_blink_native()
            return {
                keymap = {
                    ['<CR>'] = { 'accept', 'fallback' },
                    ['<C-\\>'] = { 'hide', 'fallback' },
                    ['<C-n>'] = { 'select_next', 'show' },
                    ['<Tab>'] = { 'snippet_forward', 'fallback' },
                    ['<C-p>'] = { 'select_prev' },
                    ['<C-b>'] = { 'scroll_documentation_up', 'fallback' },
                    ['<C-f>'] = { 'scroll_documentation_down', 'fallback' },
                },
                completion = {
                    list = {
                        -- Insert items while navigating the completion list.
                        selection = { preselect = false, auto_insert = true },
                        max_items = 10,
                    },
                    documentation = { auto_show = true },
                    menu = {
                        scrollbar = false,
                        draw = {
                            gap = 2,
                            columns = {
                                { 'kind_icon', 'kind', gap = 1 },
                                { 'label', 'label_description', gap = 1 },
                            },
                        },
                    },
                },
                snippets = { preset = 'luasnip' },
                -- Disable command line completion:
                cmdline = { enabled = false },
                sources = {
                    -- Disable some sources in comments and strings.
                    default = function()
                        local sources = { 'lsp', 'path', 'snippets', 'buffer' }
                        return sources
                    end,
                    per_filetype = {
                        -- Dadbod table completion only for SQL buffers. Other sources
                        -- keep working when no database connection is active.
                        sql = { 'vim_dadbod_completion', 'lsp', 'path', 'snippets', 'buffer' },
                    },
                    providers = {
                        vim_dadbod_completion = {
                            module = 'vim_dadbod_completion.blink',
                            name = 'vim_dadbod_completion',
                            -- Schema completion must never connect while the
                            -- developer types: the gate is consulted on every
                            -- request, so a connection that is not usable keeps the
                            -- provider closed and toggling takes effect at once.
                            enabled = database_completion_enabled,
                            -- NOTE (specs/archive/2026-10-06-001-db-completion-gate, research.md
                            -- R-0040): this option is inert. The upstream module's
                            -- M.new() takes no parameters and discards opts, so the
                            -- effective trigger characters are the plugin's own
                            -- { '"', '`', '[', ']', '.'' }. Left as-is deliberately:
                            -- correcting it would change suggestion behavior, which
                            -- SC-010 forbids in this feature.
                            opts = { trigger_characters = { '.', '_' } },
                        },
                        snippets = {
                            opts = {
                                friendly_snippets = true,
                                extended_filetypes = {
                                    markdown = { 'jekyll' },
                                },
                            },
                        },
                    },
                },
                appearance = {
                    kind_icons = require('config.icons').kinds,
                },
            }
        end,
    },
}
