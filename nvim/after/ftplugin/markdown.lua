vim.opt_local.wrap = false

local format_group =
    vim.api.nvim_create_augroup('MarkdownTableFormat_' .. vim.api.nvim_get_current_buf(), { clear = true })

local function update_markdown_formatoptions()
    local line = vim.api.nvim_get_current_line()
    local in_table = line:match '^%s*|' ~= nil

    if in_table then
        vim.opt_local.formatoptions:remove 't'
    else
        vim.opt_local.formatoptions:remove 'l'
        vim.opt_local.formatoptions:append 't'
    end
end

vim.api.nvim_create_autocmd({ 'InsertEnter', 'CursorMovedI', 'TextChangedI' }, {
    group = format_group,
    buffer = 0,
    callback = update_markdown_formatoptions,
    desc = 'Disable hard line break inside markdown tables',
})

update_markdown_formatoptions()
