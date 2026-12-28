-- Octo keymap smoke test. Asserts the GitHub actions are registered as single
-- <leader>g slots, backed by functions, and that the pre-existing git slots
-- are neither rebound nor lengthened.
--
-- nvim --headless -u NONE -i NONE -l nvim/lua/tests/github_smoke.lua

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

vim.g.mapleader = ' '

local captured
package.loaded['vim-pack'] = {
    add = function(specs)
        captured = specs
    end,
}

assert(loadfile 'nvim/plugin/github.lua')()

fail(type(captured) == 'table' and captured[1] ~= nil, 'registers the Octo spec', captured, '<spec list>')
local spec = captured and captured[1] or {}
fail(spec.src == 'pwntester/octo.nvim', 'uses the Octo source', spec.src, 'pwntester/octo.nvim')
fail(
    spec.opts ~= nil and spec.opts.picker == 'snacks',
    'Octo uses the Snacks picker',
    spec.opts and spec.opts.picker,
    'snacks'
)

local registered = {}
for _, map in ipairs(vim.api.nvim_get_keymap 'n') do
    registered[map.lhs] = map
end

local expected = {
    { '<leader>go', 'Create pull request' },
    { '<leader>gi', 'Create issue' },
    { '<leader>gl', 'List pull requests' },
    { '<leader>gL', 'Search issues and pull requests' },
    { '<leader>gc', 'Checkout pull request' },
    { '<leader>gm', 'Squash and merge pull request' },
    { '<leader>gv', 'Review current pull request' },
}

for _, entry in ipairs(expected) do
    local lhs = entry[1]:gsub('<leader>', vim.g.mapleader)
    local map = registered[lhs]
    fail(
        map ~= nil and type(map.callback) == 'function',
        'provider function for ' .. entry[1],
        map and type(map.callback),
        'function'
    )
    fail(map ~= nil and map.desc == entry[2], 'description for ' .. entry[1], map and map.desc, entry[2])
end

-- Pre-existing git slots stay owned by their original plugins.
for _, key in ipairs { 'gg', 'gb', 'gp', 'gr', 'gs', 'gR', 'gy', 'gO', 'gh', 'gd' } do
    fail(
        registered[' ' .. key] == nil,
        'pre-existing slot g' .. key:sub(2) .. ' is untouched',
        registered[' ' .. key],
        nil
    )
end

-- No four-key <leader>g mapping was introduced.
local long_git_maps = {}
for lhs in pairs(registered) do
    if lhs:sub(1, 2) == ' g' and #lhs > 3 then
        table.insert(long_git_maps, lhs)
    end
end
fail(#long_git_maps == 0, 'no four-key git mapping was introduced', long_git_maps, {})

vim.print 'All GitHub keymap smoke assertions passed'
