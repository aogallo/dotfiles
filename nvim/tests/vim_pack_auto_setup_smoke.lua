-- vim-pack PluginSpec contract smoke test: auto_setup, opts and on_setup.
-- No network or plugins needed.
--
-- nvim --headless -u NONE -i NONE -l nvim/tests/vim_pack_auto_setup_smoke.lua

local events = {}
package.loaded['vim-pack'] = nil

package.loaded['spec-auto'] = {
    setup = function(opts)
        events[#events + 1] = 'setup:' .. tostring(opts.flag)
    end,
}
package.loaded['spec-manual'] = {
    setup = function()
        error 'auto_setup = false must not require/setup the module'
    end,
}

vim.pack.add = function(sources)
    events[#events + 1] = 'add:' .. table.concat(sources, ',')
end

local pack = require 'vim-pack'
local opts_called = false
pack.add {
    {
        src = 'owner/spec-auto',
        opts = function()
            opts_called = true
            return { flag = 'from-fn' }
        end,
        on_setup = function()
            events[#events + 1] = 'on_setup:auto'
        end,
    },
    {
        src = 'owner/spec-manual',
        auto_setup = false,
        on_setup = function()
            events[#events + 1] = 'on_setup:manual'
        end,
    },
}

assert(opts_called, 'opts = function() must be evaluated')
assert(
    vim.deep_equal(events, {
        'add:https://github.com/owner/spec-auto,https://github.com/owner/spec-manual',
        'setup:from-fn',
        'on_setup:auto',
        'on_setup:manual',
    }),
    'unexpected order: ' .. vim.inspect(events)
)
print 'PASS vim-pack auto_setup, opts callback and on_setup'
