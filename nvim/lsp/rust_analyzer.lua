-- Install with: MasonInstall rust-analyzer
--
-- rust-analyzer supplies Rust diagnostics, navigation, rename and LSP
-- formatting. conform.nvim already declares `lsp_format = 'prefer'` for Rust
-- (nvim/plugin/conform.lua), so this server is the formatter it prefers.
--
-- clippy runs on save through the server settings below. The wider
-- rustaceanvim stack (crates.nvim, tests and debugging) is not part of this
-- config.

---@type vim.lsp.Config
return {
    cmd = { 'rust-analyzer' },
    filetypes = { 'rust' },
    root_markers = { 'Cargo.toml', 'rust-project.json', '.git' },
    settings = {
        ['rust-analyzer'] = {
            cargo = {
                allFeatures = true,
            },
            check = {
                command = 'clippy',
            },
            checkOnSave = true,
        },
    },
}
