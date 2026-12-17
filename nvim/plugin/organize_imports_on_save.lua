-- Organize imports on save for TypeScript/JavaScript buffers.
-- Tries LSP code action "source.organizeImports" from attached clients.
--
-- Disable with: vim.g.disable_organize_imports_on_save = true

local group = vim.api.nvim_create_augroup('OrganizeImportsOnSaveTS', { clear = true })

vim.api.nvim_create_autocmd('BufWritePre', {
    group = group,
    pattern = { '*.ts', '*.tsx', '*.js', '*.jsx' },
    desc = 'Organize imports before save (source.organizeImports)',
    callback = function(args)
        if vim.g.disable_organize_imports_on_save then
            return
        end
        local bufnr = args.buf
        if vim.bo[bufnr].buftype ~= '' then
            return
        end

        local clients = vim.lsp.get_clients { bufnr = bufnr }
        if not clients or #clients == 0 then
            return
        end

        for _, client in ipairs(clients) do
            local caps = client.server_capabilities or {}
            if caps.codeActionProvider then
                local encoding = client.offset_encoding or 'utf-16'
                local params_ok, params = pcall(vim.lsp.util.make_range_params, 0, encoding)
                if not params_ok then
                    params = vim.lsp.util.make_range_params()
                end
                params.context = { only = { 'source.organizeImports' }, diagnostics = {} }

                local results = client:request_sync('textDocument/codeAction', params, 1500, bufnr)
                if results and not results.err and results.result then
                    for _, action in ipairs(results.result) do
                        if action.edit then
                            pcall(vim.lsp.util.apply_workspace_edit, action.edit, encoding)
                        elseif action.command then
                            pcall(client.exec_cmd, client, action.command, { bufnr = bufnr })
                        end
                    end
                end
            end
        end
    end,
})
