-- Java and Rust language coverage smoke test. No plugins are installed and no
-- network or UI is touched. Run with:
--   nvim --headless -u NONE -i NONE -l nvim/lua/tests/language_coverage_smoke.lua
--
-- Covers the gap identified in docs/nvim-lazyvim-analysis.md §2.1 and §2.2:
--   - jdtls owns Java and rust-analyzer owns Rust
--   - both declare portable root markers (Maven/Gradle/Ant, Cargo)
--   - Mason installs both servers
--   - both appear in the dependency inventory with portable hints
--   - none of the new configs reference LazyVim-specific state

vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/nvim')

local function read(path)
    return table.concat(vim.fn.readfile(path), '\n')
end

local function assert_config(path, expected)
    local config = assert(loadfile(path)(), path .. ' must return a config')
    assert(vim.deep_equal(config.cmd, expected.cmd), path .. ' cmd mismatch')
    assert(vim.deep_equal(config.filetypes, expected.filetypes), path .. ' filetypes mismatch')
    for _, marker in ipairs(expected.root_markers) do
        assert(vim.tbl_contains(config.root_markers, marker), path .. ' missing root marker ' .. marker)
    end
    return config
end

local project_markers = { '.git' }
local java = assert_config('nvim/lsp/jdtls.lua', {
    cmd = { 'jdtls' },
    filetypes = { 'java' },
    root_markers = vim.tbl_extend(
        'force',
        { 'pom.xml', 'build.gradle', 'settings.gradle', 'build.xml' },
        project_markers
    ),
})
local rust = assert_config('nvim/lsp/rust_analyzer.lua', {
    cmd = { 'rust-analyzer' },
    filetypes = { 'rust' },
    root_markers = vim.tbl_extend('force', { 'Cargo.toml', 'rust-project.json' }, project_markers),
})
assert(
    java.settings.java.configuration.updateBuildConfiguration == 'automatic',
    'jdtls must refresh builds automatically'
)
assert(rust.settings['rust-analyzer'].check.command == 'clippy', 'rust-analyzer must run clippy')
assert(rust.settings['rust-analyzer'].checkOnSave == true, 'rust-analyzer must check on save')
print 'PASS Java and Rust configs are portable vim.lsp.Config tables'

local specs = {}
package.loaded['vim-pack'] = {
    add = function(plugins)
        for _, plugin in ipairs(plugins) do
            specs[plugin.src] = plugin
        end
    end,
}
dofile 'nvim/plugin/mason.lua'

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
assert(specs['mason-org/mason.nvim'], 'Mason must be declared through vim.pack')
specs['mason-org/mason.nvim'].on_setup()
vim.api.nvim_list_uis = original_uis

table.sort(requested)
assert(vim.tbl_contains(requested, 'jdtls'), 'Mason must install jdtls')
assert(vim.tbl_contains(requested, 'rust-analyzer'), 'Mason must install rust-analyzer')
print 'PASS Mason installs the Java and Rust language servers'

local inventory = read 'nvim/dependencies.tsv'
for _, row in ipairs {
    'Java language server|jdtls|no|mason|MasonInstall jdtls|nvim/lsp/jdtls.lua',
    'Rust language server|rust-analyzer|no|mason|MasonInstall rust-analyzer|nvim/lsp/rust_analyzer.lua',
} do
    assert(inventory:find(row, 1, true), 'missing inventory row: ' .. row)
end
print 'PASS dependency inventory covers Java and Rust'

for _, path in ipairs {
    'nvim/lsp/jdtls.lua',
    'nvim/lsp/rust_analyzer.lua',
    'nvim/lsp/vtsls.lua',
} do
    assert(not read(path):find('lazyvim', 1, true), path .. ' must not reference LazyVim state')
end
print 'PASS new LSP configs are portable (no LazyVim-specific state)'

print 'PASS Java and Rust language coverage'
