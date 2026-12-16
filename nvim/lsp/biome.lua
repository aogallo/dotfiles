-- Install with: pnpm add -g @biomejs/biome
-- or: MasonInstall biome
--
-- Biome's LSP supplies lint diagnostics and code actions for TypeScript and
-- JavaScript. Formatting is owned by conform.nvim (nvim/plugin/conform.lua):
-- conform runs the Biome CLI for those filetypes with `lsp_format = 'fallback'`,
-- so the server's own formatter is not used on save.

---@type vim.lsp.Config
return {
    cmd = { 'biome', 'lsp-proxy' },
    filetypes = { 'javascript', 'javascriptreact', 'typescript', 'typescriptreact' },
    root_markers = { 'biome.json', 'biome.jsonc', '.git' },
}
