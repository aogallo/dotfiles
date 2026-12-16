-- Organize imports on save for TypeScript/JavaScript buffers.
-- Enabled globally here; scope is limited to JS/TS filetypes.
-- Runs before Conform's format on save (default event order: BufWritePre
-- autocmds run in order of creation; this file loads early via the same
-- lazy pattern as others, but to be safe we also check). If your project
-- uses a different preference, disable by setting vim.g.disable_organize_imports_on_save = true.

local group = vim.api.nvim_create_augroup('OrganizeImportsOnSaveTS', { clear = true })

vim.api.nvim_create_autocmd('BufWritePre', {
    group = group,
    pattern = { '*.ts', '*.tsx', '*.js', '*.jsx' },
    desc = 'Organize imports before save (vtsls/TS LS code action)',
    callback = function(args)
        if vim.g.disable_organize_imports_on_save then
            return
        end
        local bufnr = args.buf
        if vim.bo[bufnr].buftype ~= '' then
            return
        end

        -- Ask attached LSP clients to run source.organizeImports if supported.
        local clients = vim.lsp.get_clients({ bufnr = bufnr })
        local has_organize = false
        for _, client in ipairs(clients) do
            local caps = client.server_capabilities or {}
            -- Most TS servers advertise codeActionProvider; we optimistically try.
            if caps.codeActionProvider then
                has_organize = true
                break
            end
        end
        if not has_organize then
            return
        end

        -- Synchronous attempt: request code actions for source.organizeImports.
        local params = vim.lsp.util.make_range_params()
        params.context = { only = { 'source.organizeImports' }, diagnostics = {} }
        local results = vim.lsp.buf_request_sync(bufnr, 'textDocument/codeAction', params, 1500)
        if not results then
            return
        end
        for client_id, res in pairs(results) do
            if res.result then
                for _, action in ipairs(res.result) do
                    if action.edit then
                        vim.lsp.util.apply_workspace_edit(action.edit, (vim.lsp.get_client_by_id(client_id) or {}).offset_encoding or 'utf-16')
                    elseif action.command then
                        local client = vim.lsp.get_client_by_id(client_id)
                        if client then
                            client:exec_cmd(action.command)
                        end
                    end
                end
            end
        end
    end,
})
