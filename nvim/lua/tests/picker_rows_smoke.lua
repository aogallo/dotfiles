-- Regression test for the static-row pickers (issue #125).
--
-- Run from the repository root with:
-- nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/lua/tests/picker_rows_smoke.lua
--
-- What it pins: `config.db_exec` and `pack-clean` both show a fixed list of
-- rows. Those rows must travel in `items`. Snacks reads a table handed to
-- `finder` as a list of *finders*, resolves none of them, finds zero items and
-- closes the picker with `No results` under the `Snacks Picker` title, so the
-- user sees a toast and no picker at all.
--
-- Uses the installed Snacks package; it installs and updates nothing. Exits
-- with code 1 via :cquit on any assertion failure.

local failures = 0
local function check(ok, name, got, want)
    io.stdout:write((ok and 'PASS ' or 'FAIL ') .. name .. '\n')
    if not ok and got ~= nil then
        io.stdout:write('  got:  ' .. vim.inspect(got) .. '\n')
        io.stdout:write('  want: ' .. vim.inspect(want) .. '\n')
    end
    failures = failures + (ok and 0 or 1)
end

vim.cmd.packadd 'snacks.nvim'
local snacks = require 'snacks'
snacks.setup { picker = { enabled = true } }
_G.Snacks = snacks

-- Capture what the editor would have shown: "No results" is a notification,
-- not an error, so without this the failure would be invisible to the test.
local notified = {}
vim.notify = function(msg, level, opts)
    notified[#notified + 1] = { msg = tostring(msg), level = level, title = opts and opts.title }
end

local function no_results_notified()
    for _, entry in ipairs(notified) do
        if entry.msg:find('No results', 1, true) then
            return true
        end
    end
    return false
end

--- the connection picker (config.db_exec) ------------------------------------

local db_exec = require 'config.db_exec'

-- Hermetic registry: the real connections.json must not decide the row count.
vim.g.db_ui_save_location = vim.fn.tempname() .. '/db_ui'
vim.g.dbs = { dev = 'sybase://dev' }

db_exec.setup()
db_exec.select(function() end)

local connection_picker = snacks.picker.get()[1]
check(connection_picker ~= nil, 'the connection picker opens', connection_picker, 'a snacks.Picker')

if connection_picker then
    vim.wait(500, function()
        return connection_picker.finder:count() >= 2
    end)
    check(
        connection_picker.finder:count() == 2,
        'the connection picker carries the registered connection and the add row',
        connection_picker.finder:count(),
        2
    )
    connection_picker:close()
end

check(not no_results_notified(), 'the connection picker never ends on "No results"')

--- the PackClean picker ------------------------------------------------------

local pack_clean = require 'pack-clean'

local candidates = {
    {
        name = 'alpha',
        candidate_type = 'orphan',
        path = '/plugin/alpha',
        installed = true,
        active = false,
        lockfile_present = false,
        reason = 'not loaded',
    },
    {
        name = 'beta',
        candidate_type = 'orphan',
        path = '/plugin/beta',
        installed = true,
        active = false,
        lockfile_present = false,
        reason = 'not locked',
    },
}

local opts = pack_clean._picker_opts(candidates, {})
check(opts ~= nil, 'PackClean exposes its picker configuration', opts, 'a table')

if opts then
    check(opts.title == 'PackClean', 'the PackClean picker keeps its title', opts.title, 'PackClean')
    check(
        type(opts.items) == 'table' and #opts.items == 2,
        'the PackClean rows travel as items',
        opts.items and #opts.items,
        2
    )
    check(opts.finder == nil, 'the PackClean rows are not handed to finder', opts.finder, nil)

    if type(opts.items) == 'table' and #opts.items == 2 then
        local pack_picker = snacks.picker.pick(opts)
        vim.wait(500, function()
            return pack_picker.finder:count() >= 2
        end)
        check(
            pack_picker.finder:count() == 2,
            'the PackClean picker lists every candidate',
            pack_picker.finder:count(),
            2
        )
        pack_picker:close()
    end
end

check(not no_results_notified(), 'the PackClean picker never ends on "No results"')

if failures > 0 then
    io.stdout:write(('%d check(s) failed\n'):format(failures))
    vim.cmd 'cquit'
end

io.stdout:write 'All picker row assertions passed\n'
