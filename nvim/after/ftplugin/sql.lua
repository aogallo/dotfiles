-- SQL buffers opened outside vim-dadbod-ui.
--
-- vim-dadbod-ui's ftplugin/sql.vim maps <leader>S buffer-locally to
-- <Plug>(DBUI_ExecuteQuery), but that <Plug> is defined only for buffers DBUI
-- creates in setup_buffer(). In any other SQL file the key silently does
-- nothing. Bind the execution entry point here instead: after/ftplugin is the
-- only directory guaranteed to be sourced after the plugin's own ftplugin.
--
-- DBUI-owned buffers keep their native mapping: setup_buffer() sets
-- b:dbui_db_key_name before it sets 'filetype', so this guard is reliable.

if vim.b.dbui_db_key_name ~= nil then
    return
end

local ok, db_exec = pcall(require, 'config.db_exec')
if not ok then
    return
end

vim.keymap.set('n', '<leader>S', function()
    db_exec.execute()
end, { buffer = true, silent = true, desc = 'Execute SQL' })

vim.keymap.set('x', '<leader>S', function()
    db_exec.execute { visual = true }
end, { buffer = true, silent = true, desc = 'Execute SQL selection' })
