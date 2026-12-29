-- blink.cmp native matcher bootstrap smoke test. No Rust toolchain or network.
--
-- nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/tests/blink_native_smoke.lua

vim.opt.runtimepath:prepend(vim.fn.getcwd() .. '/nvim')

local captured
package.loaded['vim-pack'] = {
    add = function(specs)
        captured = specs
    end,
    on_plugin_update = function() end,
}
package.loaded['config.icons'] = { kinds = {} }

local real_executable = vim.fn.executable
local real_notify = vim.notify

local function load_blink(opts)
    local state = opts or {}
    local build_calls = 0
    local notifications = {}
    vim.fn.executable = function(name)
        return state.cargo and name == 'cargo' and 1 or 0
    end
    vim.notify = function(message, level)
        notifications[#notifications + 1] = { message = message, level = level }
    end

    package.loaded['blink.cmp'] = {
        library_available = function()
            return state.library_available == true
        end,
        build = function()
            build_calls = build_calls + 1
            return {
                pwait = function()
                    if state.build_ok == false then
                        return false, 'cargo build failed'
                    end
                    return true
                end,
            }
        end,
        setup = function()
            error 'opts callback must not call cmp.setup()'
        end,
    }

    captured = nil
    package.loaded['blink'] = nil
    assert(loadfile 'nvim/plugin/blink.lua')()

    local spec
    for _, candidate in ipairs(captured or {}) do
        if candidate.src == 'saghen/blink.cmp' then
            spec = candidate
        end
    end
    assert(spec and type(spec.opts) == 'function', 'blink.cmp spec must provide opts = function()')

    local config = spec.opts()
    assert(type(config) == 'table' and config.completion ~= nil, 'opts must return the blink.cmp config')
    spec.opts() -- idempotent on repeated configure()

    vim.fn.executable = real_executable
    vim.notify = real_notify
    return build_calls, notifications
end

local calls, notes = load_blink { cargo = true }
assert(calls == 1, 'native matcher must build once when cargo is present: ' .. tostring(calls))
assert(#notes == 0, 'successful build must not notify errors: ' .. vim.inspect(notes))

calls, notes = load_blink { cargo = true, library_available = true }
assert(calls == 0, 'existing native matcher must not rebuild: ' .. tostring(calls))

calls, notes = load_blink { cargo = false }
assert(calls == 0, 'missing cargo must not attempt a build: ' .. tostring(calls))
assert(#notes == 1 and notes[1].level == vim.log.levels.WARN, 'missing cargo must warn: ' .. vim.inspect(notes))

calls, notes = load_blink { cargo = true, build_ok = false }
assert(calls == 1, 'failed build must be attempted once: ' .. tostring(calls))
assert(
    #notes == 1 and notes[1].level == vim.log.levels.ERROR and notes[1].message:find('cargo build failed', 1, true),
    'failed build must notify the underlying error: ' .. vim.inspect(notes)
)

print 'PASS blink.cmp native matcher bootstrap'
