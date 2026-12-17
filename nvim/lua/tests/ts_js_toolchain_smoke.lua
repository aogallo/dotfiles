-- Public configuration smoke test; no plugins, installs, or disk writes.
-- Run: nvim --headless -u NONE -i NONE -l nvim/lua/tests/ts_js_toolchain_smoke.lua
vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/nvim')

local specs = {}
package.loaded['vim-pack'] = {
    add = function(plugins)
        for _, plugin in ipairs(plugins) do
            specs[plugin.src] = plugin
        end
    end,
}

dofile 'nvim/plugin/conform.lua'
vim.api.nvim_exec_autocmds('VimEnter', {})
dofile 'nvim/plugin/mason.lua'

local opts = assert(specs['stevearc/conform.nvim']).opts
local tsjs = { 'javascript', 'javascriptreact', 'typescript', 'typescriptreact' }

for _, ft in ipairs(tsjs) do
    assert(
        vim.deep_equal(opts.formatters_by_ft[ft], { 'biome', timeout_ms = 500, lsp_format = 'fallback' }),
        ft .. ' must format with the Biome CLI and no LSP preference'
    )
end
assert(
    vim.deep_equal(opts.formatters.biome, { command = 'biome', require_cwd = false }),
    'Biome must resolve from Neovim PATH so Mason installs work'
)

local non_tsjs = {
    json = { 'prettier', 'dprint', timeout_ms = 500, lsp_format = 'fallback', stop_after_first = true },
    jsonc = { 'prettier', 'dprint', timeout_ms = 500, lsp_format = 'fallback', stop_after_first = true },
    go = { 'goimports', 'golines', timeout_ms = 500, lsp_format = 'fallback' },
    yaml = { 'prettier' },
    less = { 'prettier' },
    scss = { 'prettier' },
}
for ft, chain in pairs(non_tsjs) do
    assert(vim.deep_equal(opts.formatters_by_ft[ft], chain), ft .. ' chain must stay unchanged')
end
assert(
    opts.formatters_by_ft.markdown == require('config.formatter_chains').markdown,
    'Markdown must keep its project-aware chain'
)

local vtsls = dofile 'nvim/lsp/vtsls.lua'
assert(vim.deep_equal(vtsls.cmd, { 'vtsls', '--stdio' }), 'vtsls must run in stdio mode')
assert(vim.deep_equal(vtsls.filetypes, tsjs), 'vtsls must own exactly the four TS/JS filetypes')
assert(vtsls.settings.vtsls.autoUseWorkspaceTsdk == true, 'vtsls must use the workspace TypeScript SDK')
assert(vim.fn.filereadable 'nvim/lsp/tsgo.lua' == 0, 'the tsgo preview server must be removed after the migration')

local biome_lsp = dofile 'nvim/lsp/biome.lua'
assert(vim.deep_equal(biome_lsp.cmd, { 'biome', 'lsp-proxy' }), 'Biome LSP must use lsp-proxy')
assert(vim.deep_equal(biome_lsp.filetypes, tsjs), 'Biome LSP must own exactly the four TS/JS filetypes')

local expected_mason = {
    'bash-language-server',
    'biome',
    'css-lsp',
    'dockerfile-language-server',
    'dprint',
    'eslint-lsp',
    'goimports',
    'golines',
    'gopls',
    'html-lsp',
    'jdtls',
    'json-lsp',
    'lua-language-server',
    'marksman',
    'prettier',
    'ruff',
    'rust-analyzer',
    'sqls',
    'stylelint-lsp',
    'terraform-ls',
    'vtsls',
    'yaml-language-server',
}
local requested = {}
package.loaded['mason-registry'] = {
    refresh = function(callback)
        callback()
    end,
    get_package = function(name)
        requested[#requested + 1] = name
        return {
            is_installed = function()
                return false
            end,
            install = function() end,
        }
    end,
}
local original_uis = vim.api.nvim_list_uis
vim.api.nvim_list_uis = function()
    return { {} }
end
assert(specs['mason-org/mason.nvim'])
specs['mason-org/mason.nvim'].on_setup()
vim.api.nvim_list_uis = original_uis
table.sort(requested)
assert(vim.deep_equal(requested, expected_mason), 'Mason must keep non-TS/JS packages and add biome/vtsls')

local inventory = table.concat(vim.fn.readfile 'nvim/dependencies.tsv', '\n')
for _, row in ipairs {
    'VTSLS language server|vtsls|yes|mason/npm|Mason vtsls or pnpm add -g @vtsls/language-server|nvim/lsp/vtsls.lua',
    'TypeScript type checker|tsc|no|pnpm|pnpm add -g typescript|docs/ts-js-toolchain-analysis.md',
    'Biome formatter and linter|biome|yes|mason/npm|Mason biome or pnpm add -g @biomejs/biome|nvim/lsp/biome.lua,nvim/plugin/conform.lua',
} do
    assert(inventory:find(row, 1, true), 'missing inventory row: ' .. row)
end
assert(not inventory:find('|tsgo|', 1, true), 'the tsgo inventory row must be gone')
for line in vim.gsplit(inventory, '\n') do
    if line:find('|vtsls|', 1, true) or line:find('|biome|', 1, true) then
        assert(not line:find('brew', 1, true), 'new tool hints must not be macOS-only: ' .. line)
    end
end

assert(vim.fn.filereadable 'docs/ts-js-toolchain-analysis.md' == 1, 'the comparison document must exist')

print 'PASS TS/JS toolchain: Biome format and lint, vtsls LSP, tsc type check, non-TS/JS chains intact'
