-- Run from the repository root with:
-- nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/tests/ui2_snacks_smoke.lua
-- Uses the installed Snacks and noice packages; no plugin updates.
local failures = 0
local function check(ok, name)
    io.stdout:write((ok and 'PASS ' or 'FAIL ') .. name .. '\n')
    failures = failures + (ok and 0 or 1)
end

-- editor.lua depends on these plugins being on rtp (vim.pack.add in real startup).
vim.cmd.packadd 'snacks.nvim'
vim.cmd.packadd 'noice.nvim'
vim.cmd.packadd 'nui.nvim'
vim.cmd.packadd 'nvim-notify'
vim.cmd.packadd 'plenary.nvim'
-- which-key is optional for this smoke; stub it so editor.lua can be sourced.
package.preload['which-key'] = function()
    return { add = function() end }
end

local snacks = require 'snacks'
local spec
package.loaded['vim-pack'] = {
    add = function(specs)
        -- Configure in order, like the real vim-pack, so ownership is exercised.
        for _, plugin in ipairs(specs) do
            if plugin.src == 'folke/snacks.nvim' then
                spec = plugin
            end
            if plugin.setup ~= false then
                local module_name = plugin.module_name or (plugin.src:match('.+/(.+)'):gsub('%.nvim$', ''))
                local ok, mod = pcall(require, module_name)
                if ok and type(mod.setup) == 'function' then
                    local opts = type(plugin.opts) == 'function' and plugin.opts() or plugin.opts
                    mod.setup(opts or {})
                end
            end
            if plugin.on_setup then
                plugin.on_setup()
            end
        end
    end,
    add_on_event = function() end,
}
local cmd = vim.cmd
vim.cmd = setmetatable({}, {
    __index = cmd,
    __call = function(_, command)
        if command ~= 'colorscheme tokyonight' then
            return cmd(command)
        end
    end,
})
dofile 'nvim/plugin/editor.lua'
vim.cmd = cmd

-- noice.setup schedules work on VimEnter/schedule; simulate startup.
vim.api.nvim_exec_autocmds('VimEnter', {})
vim.wait(300, function()
    return false
end)

local noice_notify = require 'noice.source.notify'
local notifications = require 'notifications'

check(vim.notify == noice_notify.notify, 'noice owns vim.notify (LazyVim-like)')
check(spec and spec.opts.notifier.enabled == true, 'Snacks notifier stays enabled as render/history backend')
check(spec and spec.opts.notifier.level == vim.log.levels.INFO, 'debug and trace are not displayed by default')

local full = string.rep('Long notification ', 12) .. '\nSecond line: complete details'
notifications.notify(full, 'warning', { id = 'full-message', source = 'Test' })
vim.wait(50, function()
    return false
end)

local function find(id)
    for _, entry in ipairs(snacks.notifier.get_history()) do
        if entry.id == id then
            return entry
        end
    end
end

local entry = find 'full-message'
check(entry and entry.msg == full, 'Snacks notifier stores full multiline notifications')
check(entry and entry.level == 'warn' and entry.title == 'Test', 'severity and source survive the adapter')

notifications.notify('working', 'progress', { id = 'progress-test', icon = 'P' })
vim.wait(200, function()
    return false
end)
notifications.notify('finished', 'progress', { id = 'progress-test', icon = 'P' })
vim.wait(200, function()
    return false
end)
entry = find 'progress-test'
check(entry and entry.msg == 'finished' and entry.icon == 'P', 'progress updates keep their id and icon')

notifications.notify('Quiet debug details', 'debug', { id = 'debug-test' })
vim.wait(200, function()
    return false
end)
check(find 'debug-test' ~= nil, 'filtered debug notifications remain in Snacks history')

local action = notifications.wrap_action('Test action', function(value)
    return value, 'second'
end)
local first, second = action 'first'
check(first == 'first' and second == 'second', 'wrapped successful actions preserve arguments and results')

local before = #snacks.notifier.get_history()
notifications.wrap_action('Test failure', function()
    error 'failure details'
end)()
vim.wait(200, function()
    return false
end)
local errors = vim.tbl_filter(function(item)
    return item.title == 'Test failure'
        and item.level == 'error'
        and item.msg:find('failure details', 1, true)
        and item.msg:find('stack traceback', 1, true)
end, snacks.notifier.get_history())
check(#errors == 1 and #snacks.notifier.get_history() == before + 1, 'wrapped failures report one full traceback')

local history_opened = false
local show_history = snacks.notifier.show_history
snacks.notifier.show_history = function()
    history_opened = true
end
local leader = vim.g.mapleader or '\\'
local history_map = vim.fn.maparg(leader .. 'un', 'n', false, true)
if history_map.callback then
    history_map.callback()
end
snacks.notifier.show_history = show_history
check(history_opened, 'notification history key opens Snacks history directly')

local routes = require('noice.config').options.routes or {}
local saw_bufwrite = false
for _, route in ipairs(routes) do
    local filter = route.filter or {}
    if filter.event == 'msg_show' and filter.kind == 'bufwrite' then
        saw_bufwrite = route.view == 'mini'
    end
end
check(saw_bufwrite, 'bufwrite msg_show is routed explicitly (visible save message)')

check(require('noice.config').options.notify.enabled == true, 'noice notify integration stays enabled')
check(
    (require('noice.config').options.messages.view or '') == 'notify',
    'noice messages default to notify view (Snacks backend)'
)

if failures > 0 then
    io.stderr:write(('%d noice/Snacks assertions failed\n'):format(failures))
    vim.cmd 'cquit 1'
end
io.stdout:write 'All noice/Snacks smoke assertions passed\n'
vim.cmd 'qa!'
