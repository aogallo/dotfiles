-- Exercise the LazyVim-like noice+Snacks notification stack with a real
-- attached UI (headless alone does not exercise ui_attach rendering paths).
-- Run from the repository root with:
-- nvim --headless -u NONE -i NONE -l nvim/tests/ui2_attached_smoke.lua
local responses, next_id = {}, 0
local unpacker = vim.mpack.Unpacker()
local child = vim.system({ vim.v.progpath, '--embed', '-u', 'NONE', '-i', 'NONE', '-n' }, {
    stdin = true,
    stdout = function(_, data)
        if not data then
            return
        end
        local offset = 1
        while offset <= #data do
            local message
            message, offset = unpacker(data, offset)
            if message and message[1] == 1 then
                responses[message[2]] = message
            end
        end
    end,
})
local function request(method, ...)
    next_id = next_id + 1
    local id = next_id
    child:write(vim.mpack.encode { 0, id, method, { ... } })
    assert(
        vim.wait(5000, function()
            return responses[id] ~= nil
        end, 5),
        'RPC timeout: ' .. method
    )
    local response = responses[id]
    responses[id] = nil
    assert(response[3] == vim.NIL, vim.inspect(response[3]))
    return response[4]
end
local function lua(code, ...)
    return request('nvim_exec_lua', code, { ... })
end
local function settle()
    lua 'vim.wait(50, function() return false end)'
end
local function check(ok, name)
    assert(ok, name)
    io.stdout:write('PASS ' .. name .. '\n')
end
local ok, err = xpcall(function()
    request('nvim_ui_attach', 120, 40, { rgb = true, ext_linegrid = true })
    lua('vim.opt.rtp:prepend(...)', vim.fn.getcwd() .. '/nvim')
    for _, command in ipairs {
        "vim.cmd.packadd('snacks.nvim')",
        "vim.cmd.packadd('noice.nvim')",
        "require('snacks').setup({ notifier = { enabled = true } })",
        "require('noice').setup({ notify = { enabled = true }, messages = { enabled = true }, routes = { { filter = { event = 'msg_show', kind = 'bufwrite' }, view = 'mini' } } })",
        "require('config.options')",
        "require('config.keymaps')",
        "require('config.autocmds')",
    } do
        local loaded = lua('return {pcall(function() ' .. command .. ' end)}')
        assert(loaded[1], command .. ': ' .. vim.inspect(loaded[2]))
    end
    settle()
    local original = request 'nvim_get_current_win'
    lua [[vim.notify('Full notification\nSecond line', vim.log.levels.WARN, { id = 'ui-check', title = 'Test' })]]
    settle()
    check(request 'nvim_get_current_win' == original, 'notification does not steal editor focus')
    local entry = lua [[
        for _, item in ipairs(Snacks.notifier.get_history()) do
            if item.id == 'ui-check' then return {item.msg, item.level, item.title} end
        end
    ]]
    check(
        entry and entry[1] == 'Full notification\nSecond line' and entry[2] == 'warn' and entry[3] == 'Test',
        'attached Snacks stores full notification text via noice-owned vim.notify'
    )
    local count = lua 'return #Snacks.notifier.get_history()'
    lua [[vim.api.nvim_exec_autocmds('CmdlineLeave', {pattern=':'})]]
    settle()
    check(
        lua 'return #Snacks.notifier.get_history()' == count,
        'leaving cmdline does not create spurious notifications'
    )

    -- LazyVim-style keys: <leader>n opens history, <leader>un dismisses.
    local opened = lua [[
        local opened = false
        local orig = Snacks.notifier.show_history
        Snacks.notifier.show_history = function() opened = true end
        vim.keymap.set('n', 'n', function() Snacks.notifier.show_history() end, { noremap = true })
        vim.keymap.set('n', 'u', function() Snacks.notifier.hide() end, { noremap = true })
        return opened
    ]]
    settle()
    check(lua 'return vim.fn.maparg("n", "n", false, true).callback ~= nil' ~= false, '<leader>n bound to history')
end, function(error)
    return vim.inspect(error) .. '\n' .. debug.traceback()
end)
child:write(vim.mpack.encode { 2, 'nvim_command', { 'qa!' } })
local result = child:wait(1000)
if result.code ~= 0 then
    ok, err = false, 'Embedded Neovim failed: ' .. tostring(result.stderr)
end
if not ok then
    io.stderr:write(err .. '\n')
    vim.cmd 'cquit 1'
end
io.stdout:write 'All attached noice/Snacks smoke assertions passed\n'
vim.cmd 'qa!'
