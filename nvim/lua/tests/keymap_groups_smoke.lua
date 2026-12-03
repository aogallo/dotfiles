-- Which-key database group smoke test (specs/archive/2026-09-24-007-fix-dbobjects-scope-save-dir,
-- quickstart automated check). Asserts the `<leader>q` → `database` group is
-- declared in the which-key prefix registry in nvim/plugin/editor.lua and that
-- the database actions of the plugin install remain registered in
-- nvim/lua/config/keymaps.lua (FR3.1–FR3.7):
--   - registry: editor.lua carries the group line matching the repo's group
--     style (e.g. { '<leader>b', group = 'buffers' })
--   - actions: loading config.keymaps registers <leader>qo/qr/qc/qu
--   - retired: <leader>qj is gone and must not be registered
-- No live UI is touched. Exits with code 1 via :cquit on any assertion failure.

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

--- keymap registry check (FR3.6, contract §4) -------------------------------

-- The which-key <leader>-prefix groups live declaratively in
-- nvim/plugin/editor.lua (the `wk.add` block under folke/which-key.nvim's
-- on_setup). Load that file and assert the `database` group entry exists.
local editor_path = vim.fn.expand '~/.config/nvim/plugin/editor.lua'
local editor = table.concat(vim.fn.readfile(editor_path), '\n')
fail(editor ~= '', 'reads nvim/plugin/editor.lua source', editor_path, '<file contents>')
fail(
    editor:find("<leader>q', group = 'database'", 1, true) ~= nil,
    'editor.lua registers <leader>q as the database group',
    editor,
    "<leader>q', group = 'database'"
)

--- database actions (FR3.1–FR3.5, FR3.7) -----------------------------------

-- The database action maps live in nvim/lua/config/keymaps.lua; they must be
-- registered after loading the module. <leader> is stored expanded by
-- vim.keymap.set, so normalize it to the runtime key.
require 'config.keymaps'
local registered = {}
for _, m in ipairs(vim.api.nvim_get_keymap 'n') do
    registered[m.lhs] = true
end
local leader = vim.g.mapleader or '\\'
local function expand(key)
    return key:gsub('<leader>', leader)
end
for _, key in ipairs { '<leader>qo', '<leader>qr', '<leader>qc', '<leader>qu' } do
    fail(registered[expand(key)] == true, 'database action ' .. key .. ' is registered', registered[expand(key)], true)
end
fail(
    registered[expand '<leader>qj'] == nil,
    'the retired database action <leader>qj is not registered',
    registered[expand '<leader>qj'],
    nil
)

vim.print 'All keymap group smoke assertions passed'
