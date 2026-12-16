-- Install with: pnpm add -g @vtsls/language-server
-- or: MasonInstall vtsls
--
-- vtsls replaces the tsgo preview as the TypeScript/JavaScript language
-- server. It wraps tsserver, so type diagnostics are live in the editor and
-- the explicit `tsc --noEmit` check remains available for whole projects.

---@type vim.lsp.Config
return {
    cmd = { 'vtsls', '--stdio' },
    filetypes = { 'javascript', 'javascriptreact', 'typescript', 'typescriptreact' },
    root_markers = {
        'package.json',
        'package-lock.json',
        'yarn.lock',
        'pnpm-lock.yaml',
        'tsconfig.json',
        'jsconfig.json',
        '.git',
    },
    settings = {
        vtsls = {
            autoUseWorkspaceTsdk = true,
            enableMoveToFileCodeAction = true,
        },
        typescript = {
            updateImportsOnFileMove = { enabled = 'always' },
            suggest = { completeFunctionCalls = true },
        },
    },
}
