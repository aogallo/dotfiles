-- Markdown width smoke test. Verifies that the single formatter definition
-- carries both Prettier flags, that the shared prettier definition stays
-- untouched, and that both branches of the Markdown chain route through the
-- width-pinned alias.
--
-- nvim --headless -u NONE -i NONE -l nvim/lua/tests/conform_markdown_width_smoke.lua

local function fail(ok, name, got, want)
    if ok then
        vim.print('PASS ' .. name)
        return
    end
    vim.print('FAIL ' .. name)
    vim.print('  got:  ' .. vim.inspect(got))
    vim.print('  want: ' .. vim.inspect(want))
    vim.cmd 'cquit'
end

vim.opt.runtimepath:append 'nvim'

local captured
package.loaded['vim-pack'] = {
    add = function(specs)
        captured = specs
    end,
}

assert(loadfile 'nvim/plugin/conform.lua')()
-- The plugin defers add() until its first buffer/VimEnter event.
vim.cmd 'doautocmd VimEnter'

fail(type(captured) == 'table' and captured[1] ~= nil, 'registers the conform spec', captured, '<spec list>')
local opts = captured and captured[1] and captured[1].opts or {}
local formatters = opts.formatters or {}

local markdown = formatters.markdown_prettier or {}
fail(
    vim.deep_equal(markdown.prepend_args, { '--print-width', '80', '--prose-wrap', 'always' }),
    'markdown formatter pins width 80 and always wraps prose',
    markdown.prepend_args,
    { '--print-width', '80', '--prose-wrap', 'always' }
)
fail(markdown.inherit == 'prettier', 'markdown formatter inherits prettier', markdown.inherit, 'prettier')
fail(
    formatters.prettier and formatters.prettier.prepend_args == nil,
    'shared prettier definition carries no markdown flags',
    formatters.prettier and formatters.prettier.prepend_args,
    nil
)

local chain_for = opts.formatters_by_ft and opts.formatters_by_ft.markdown
fail(type(chain_for) == 'function', 'markdown chain is the chain module function', type(chain_for), 'function')

local tmp = vim.fn.tempname()
local function buffer_in(marker)
    local dir = tmp .. '/' .. (marker or 'bare'):gsub('[^%w]', '_')
    vim.fn.mkdir(dir, 'p')
    if marker then
        vim.fn.writefile({ '{}' }, dir .. '/' .. marker)
    end
    local buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, dir .. '/notes.md')
    return buf
end

for _, case in ipairs {
    { 'buffer without project config', nil },
    { 'buffer with .prettierrc', '.prettierrc' },
} do
    local chain = chain_for(buffer_in(case[2]))
    fail(
        chain[1] == 'markdown_prettier',
        case[1] .. ' routes through the width-pinned alias',
        chain[1],
        'markdown_prettier'
    )
end

vim.print 'All markdown width smoke assertions passed'
