local add = require('vim-pack').add

-- Provider boundary. Every keymap below calls one of these functions, so the
-- day GitLab replaces GitHub only this table changes; the key sequence stays.
local github = {}

function github.create_pr()
    vim.cmd 'Octo pr create'
end

function github.create_issue()
    vim.cmd 'Octo issue create'
end

function github.list_prs()
    vim.cmd 'Octo pr list'
end

function github.search()
    require('octo.utils').create_base_search_command { include_current_repo = true }
end

function github.checkout_pr()
    vim.cmd 'Octo pr checkout'
end

function github.merge_pr()
    vim.cmd 'Octo pr merge squash delete'
end

function github.review_pr()
    vim.cmd 'Octo review'
end

add {
    {
        src = 'pwntester/octo.nvim',
        opts = {
            picker = 'snacks',
            default_merge_method = 'squash',
            -- mini.icons mocks nvim-web-devicons; no need for the panel icons.
            file_panel = { icons = false },
        },
    },
}

-- Single <leader>g slots: no four-key combinations. The occupied slots
-- (gg/gb/gp/gr/gs/gR/gy/gO/gh/gd and the gx conflict prefix) are left alone.
local maps = {
    { 'go', github.create_pr, 'Create pull request' },
    { 'gi', github.create_issue, 'Create issue' },
    { 'gl', github.list_prs, 'List pull requests' },
    { 'gL', github.search, 'Search issues and pull requests' },
    { 'gc', github.checkout_pr, 'Checkout pull request' },
    { 'gm', github.merge_pr, 'Squash and merge pull request' },
    { 'gv', github.review_pr, 'Review current pull request' },
}

for _, map in ipairs(maps) do
    vim.keymap.set('n', '<leader>' .. map[1], map[2], { desc = map[3], silent = true })
end
