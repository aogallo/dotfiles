-- nvim-treesitter first-startup parser installation smoke test. No network.
--
-- nvim --headless -u NONE -i NONE -l nvim/tests/treesitter_first_run_smoke.lua

local state_dir = vim.fn.tempname() .. '-state'
assert(vim.fn.mkdir(state_dir, 'p') == 1)
local marker = state_dir .. '/nvim-treesitter-parsers-initialized'

local real_stdpath = vim.fn.stdpath
local real_list_uis = vim.api.nvim_list_uis
local real_schedule = vim.schedule
local real_notify = vim.notify

vim.fn.stdpath = function(name)
    if name == 'state' then
        return state_dir
    end
    return real_stdpath(name)
end
vim.schedule = function(fn)
    fn()
end

local captured
package.loaded['vim-pack'] = {
    add = function(specs)
        captured = specs
    end,
    on_plugin_update = function() end,
}

local function marker_exists()
    local ok, lines = pcall(vim.fn.readfile, marker)
    return ok and lines[1] ~= nil
end

local function load_treesitter(opts)
    local state = opts or {}
    local installed_calls = {}
    local notifications = {}
    os.remove(marker)
    vim.api.nvim_list_uis = function()
        return state.uis or { {} }
    end
    vim.notify = function(message, level)
        notifications[#notifications + 1] = { message = message, level = level }
    end
    package.loaded['nvim-treesitter'] = {
        get_installed = function()
            return state.installed or {}
        end,
        install = function(missing)
            installed_calls[#installed_calls + 1] = missing
            return {
                await = function(_, callback)
                    callback(state.install_error)
                end,
            }
        end,
        update = function()
            error 'first-startup install must not update all parsers'
        end,
    }

    captured = nil
    assert(loadfile 'nvim/plugin/treesitter.lua')()
    local spec
    for _, candidate in ipairs(captured or {}) do
        if candidate.src == 'nvim-treesitter/nvim-treesitter' then
            spec = candidate
        end
    end
    assert(spec and type(spec.on_setup) == 'function', 'nvim-treesitter spec must provide on_setup')
    return spec, installed_calls, notifications
end

local spec, calls, notes = load_treesitter { installed = { 'go' } }
spec.on_setup()
assert(#calls == 1, 'first interactive startup must install parsers: ' .. #calls)
assert(not vim.tbl_contains(calls[1], 'go'), 'already installed parsers must be skipped')
assert(
    vim.tbl_contains(calls[1], 'lua') and vim.tbl_contains(calls[1], 'markdown'),
    'missing parsers must be installed'
)
assert(
    #notes == 2 and notes[2].level == vim.log.levels.INFO,
    'start/finish must be notified once: ' .. vim.inspect(notes)
)
assert(marker_exists(), 'marker must be written after success')

spec.on_setup()
assert(#calls == 1, 'marker must prevent reinstalling on later startups: ' .. #calls)

spec, calls, notes = load_treesitter { installed = {}, uis = {} }
spec.on_setup()
assert(#calls == 0, 'headless startup must not install parsers: ' .. #calls)
assert(not marker_exists(), 'headless startup must not write the marker')

spec, calls, notes = load_treesitter { installed = {}, install_error = 'download failed' }
spec.on_setup()
assert(#calls == 1, 'install must be attempted: ' .. #calls)
assert(notes[#notes].level == vim.log.levels.ERROR, 'failure must notify an error: ' .. vim.inspect(notes))
assert(not marker_exists(), 'marker must not be written after failure')

vim.fn.stdpath = real_stdpath
vim.api.nvim_list_uis = real_list_uis
vim.schedule = real_schedule
vim.notify = real_notify
vim.fn.delete(state_dir, 'rf')
print 'PASS nvim-treesitter first-startup parser bootstrap'
