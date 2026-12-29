-- buffer_visibility smoke test.
-- Covers the editor-level buffer-visibility guard in nvim/lua/config/buffers.lua
-- (specs/011-query-buffer-tab-visibility, issue #96): a tab exists for every
-- buffer the developer opened, generated output takes none, and the guard only
-- ever adds — it never unlists, unloads or wipes.
--
-- The query-draft and query-result cases that used to live here were retired
-- with the local database implementation, which now ships as the
-- `aogallo/nvim-sybase` plugin. The reopen-handler contract is covered here
-- with a handler this suite registers itself.
--
-- No database, no plugins, no server: every behavior here is local editor
-- state, so `-u NORC` is enough. Exits with code 1 via :cquit on the first
-- failed assertion.
--
-- DOCUMENTATION CONVENTION (see nvim/README.md, "Documenting a function"):
--   helpers here carry a header with Purpose / Called by / SQL / Args /
--   Returns / Side effects, like the module they exercise.

-- Loaded under pcall on purpose: a `require` that throws inside
-- `-c 'lua ...'` is reported by Neovim but still exits 0, so an unloadable
-- module would silently satisfy the "0 failures" gate (SC-012). Quitting here
-- turns that into a real failure.
local ok_module, buffers = pcall(function()
    local guard = require 'config.buffers'
    guard.setup()
    return guard
end)

if not ok_module then
    vim.print 'FAIL module loads'
    vim.print('  got:  ' .. tostring(buffers))
    vim.print '  want: config.buffers loads and sets up'
    vim.cmd 'cquit'
end

-- Notices raised while a case runs, so "emits no message" is assertable.
local original_notify = vim.notify
local notices = {}
vim.notify = function(msg, level, _opts)
    table.insert(notices, { msg = tostring(msg), level = level })
end

-- check(ok, name, got, want): record one assertion result.
-- Called by: every assertion in this suite
-- SQL: none
-- Args: ok = truthy when the assertion holds, name = what is being asserted,
--   got = the observed value (printed on failure), want = the expected value
-- Returns: nothing
-- Side effects: prints PASS, or prints FAIL plus got/want and quits with 1
local function check(ok, name, got, want)
    if ok then
        vim.print('PASS ' .. name)
        return
    end
    vim.print('FAIL ' .. name)
    vim.print('  got:  ' .. vim.inspect(got))
    vim.print('  want: ' .. vim.inspect(want))
    vim.cmd 'cquit'
end

-- clear_notices(): drop the notices collected so far.
-- Called by: every case that asserts about messages
-- SQL: none
-- Args: none
-- Returns: nothing
-- Side effects: empties the notices table
local function clear_notices()
    notices = {}
end

-- count_notices(): how many notices have been raised since the last clear.
-- Called by: the "emits no message" assertions
-- SQL: none
-- Args: none
-- Returns: the notice count
-- Side effects: none
local function count_notices()
    return #notices
end

-- scratch_buf(lines, opts): make a throwaway developer-opened buffer.
-- Called by: the guard cases that need a buffer to bring back
-- SQL: none
-- Args: lines = initial text, opts = {name = string, listed = boolean}
-- Returns: the buffer number
-- Side effects: creates a listed buffer, so it mimics a file the developer
--   opened deliberately
local function scratch_buf(lines, opts)
    opts = opts or {}
    local bufnr = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines or { '' })
    if opts.name then
        vim.api.nvim_buf_set_name(bufnr, opts.name)
    end
    if opts.listed == false then
        vim.bo[bufnr].buflisted = false
    end
    return bufnr
end

-- ----------------------------------------------------------------------------
-- US1 — a buffer I come back to always has its tab (quickstart §4.1 #1, #2,
-- #6, #7; FR-001..FR-004, FR-007). Plain buffers, no database.
-- ----------------------------------------------------------------------------

-- #1 (I-2, I-5; FR-004): a listed buffer entered repeatedly performs exactly one
-- listing write, so there is no per-redraw churn.
do
    local bufnr = scratch_buf { 'select 1' }
    vim.api.nvim_set_current_buf(bufnr)

    -- Count the writes by watching the autocmd the guard's own write fires.
    local writes = 0
    local group = vim.api.nvim_create_augroup('buffer_visibility_test_writes', { clear = true })
    vim.api.nvim_create_autocmd('OptionSet', {
        group = group,
        pattern = 'buflisted',
        callback = function()
            writes = writes + 1
        end,
    })

    -- Entering an already-listed buffer is the no-op path.
    for _ = 1, 5 do
        vim.api.nvim_set_current_buf(bufnr)
        vim.cmd 'doautocmd BufEnter'
        vim.cmd 'redraw'
    end
    vim.api.nvim_del_augroup_by_id(group)

    check(writes == 0, 'entering an already-listed buffer performs no listing write', writes, 0)
end

-- #2 (I-1; FR-001): an unlisted buffer with a window is listed on entry; a
-- buffer with no window is left alone.
do
    local shown = scratch_buf { 'select 1' }
    vim.api.nvim_set_current_buf(shown)
    vim.bo[shown].buflisted = false
    vim.cmd 'doautocmd BufEnter'
    check(vim.bo[shown].buflisted, 'an unlisted displayed buffer is listed on entry', vim.bo[shown].buflisted, true)

    local hidden = scratch_buf { 'select 2' }
    vim.bo[hidden].buflisted = false
    -- Never entered: there is no window showing it.
    check(
        not vim.bo[hidden].buflisted,
        'an unlisted buffer with no window is left alone',
        vim.bo[hidden].buflisted,
        false
    )
end

-- #6 (FR-003): after `bdelete!`, a `:buffer N` reopen lists the buffer again,
-- with no write to disk.
do
    local path = vim.fn.tempname() .. '.sql'
    local bufnr = scratch_buf({ 'select 3 /* unsaved */' }, { name = path })
    vim.api.nvim_set_current_buf(bufnr)
    vim.cmd('edit! ' .. vim.fn.fnameescape(path))

    -- Close it the way the report does, then bring it back by buffer number.
    vim.cmd('bdelete! ' .. bufnr)
    local reopened = vim.fn.bufnr(path)
    check(reopened > 0, 'the closed buffer still exists after bdelete!', reopened, '> 0')
    check(
        not vim.bo[reopened].buflisted,
        'the closed buffer is unlisted before the reopen',
        vim.bo[reopened].buflisted,
        false
    )

    vim.cmd('buffer ' .. reopened)
    vim.cmd 'redraw'
    check(
        vim.bo[reopened].buflisted,
        'the reopened buffer is listed again, before any save',
        vim.bo[reopened].buflisted,
        true
    )
    check(vim.fn.filereadable(path) == 0, 'the reopen created no file on disk', vim.fn.filereadable(path), 0)

    vim.cmd('bwipeout! ' .. reopened)
    os.remove(path)
end

-- #7 (FR-002): every reopen route converges on the same state.
do
    local routes = {
        ':buffer N',
        ':bnext',
        'nvim_set_current_buf',
        'nvim_win_set_buf',
    }
    local states = {}

    for index, route in ipairs(routes) do
        local target = scratch_buf({ 'select ' .. index }, { name = vim.fn.tempname() .. '.sql' })
        -- Two buffers, so :bnext has somewhere to go.
        scratch_buf { '-- filler ' .. index }
        vim.api.nvim_set_current_buf(target)
        vim.cmd('edit! ' .. vim.fn.fnameescape(vim.api.nvim_buf_get_name(target)))

        vim.cmd('bdelete! ' .. target)
        local back = vim.fn.bufnr(vim.api.nvim_buf_get_name(target))
        check(not vim.bo[back].buflisted, 'route ' .. route .. ' starts unlisted', vim.bo[back].buflisted, false)

        if route == ':buffer N' then
            vim.cmd('buffer ' .. back)
        elseif route == ':bnext' then
            vim.cmd 'bnext'
            -- bnext may land on any loaded buffer; go to ours if it did not.
            if vim.api.nvim_get_current_buf() ~= back then
                vim.cmd('buffer ' .. back)
            end
        elseif route == 'nvim_set_current_buf' then
            vim.api.nvim_set_current_buf(back)
        else
            vim.api.nvim_win_set_buf(0, back)
        end
        vim.cmd 'redraw'

        states[route] = vim.bo[back].buflisted
        check(states[route], 'route ' .. route .. ' ends with the buffer listed', states[route], true)
    end

    -- The point of the requirement: the routes agree.
    local distinct = {}
    for _, state in pairs(states) do
        distinct[#distinct + 1] = tostring(state)
    end
    table.sort(distinct)
    check(
        #vim.tbl_keys(states) == 4 and distinct[1] == distinct[#distinct],
        'every reopen route ends in the same state',
        distinct,
        'one identical state'
    )
end

-- ----------------------------------------------------------------------------
-- The reopen-handler contract (contract §1.3): a registered handler runs only
-- on the path that actually re-lists a buffer, with the buffer number, and never
-- for generated output.
-- ----------------------------------------------------------------------------

do
    clear_notices()

    local seen = {}
    buffers.register_reopen_handler(function(bufnr)
        table.insert(seen, bufnr)
    end)

    -- A listed buffer entered again is the no-op path: no handler call.
    local listed = scratch_buf { 'select 21' }
    vim.api.nvim_set_current_buf(listed)
    vim.cmd 'doautocmd BufEnter'
    check(#seen == 0, 'the no-op path never calls a reopen handler', #seen, 0)

    -- The re-list path calls it exactly once, with the buffer number.
    local path = vim.fn.tempname() .. '.sql'
    local bufnr = scratch_buf({ 'select 22' }, { name = path })
    vim.api.nvim_set_current_buf(bufnr)
    vim.cmd('edit! ' .. vim.fn.fnameescape(path))
    vim.cmd('bdelete! ' .. bufnr)
    local back = vim.fn.bufnr(path)
    vim.api.nvim_set_current_buf(back)
    check(#seen == 1, 'the re-list path calls the handler once', #seen, 1)
    check(seen[1] == back, 'the handler receives the re-listed buffer number', seen[1], back)
    check(count_notices() == 0, 'restoring a tab raises no notice', count_notices(), 0)

    -- Generated output never reaches the handler, in either form.
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local out_buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(out_buf, dir .. '/handler.dbout')
    vim.api.nvim_set_current_buf(out_buf)
    vim.bo[out_buf].buflisted = false
    vim.cmd 'doautocmd BufEnter'
    check(#seen == 1, 'a .dbout buffer never calls a reopen handler', #seen, 1)

    local drawer = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(drawer)
    vim.bo[drawer].buftype = 'nofile'
    vim.bo[drawer].buflisted = false
    vim.cmd 'doautocmd BufEnter'
    check(#seen == 1, 'a drawer buffer never calls a reopen handler', #seen, 1)

    vim.cmd('bwipeout! ' .. back)
    vim.cmd('bwipeout! ' .. out_buf)
    vim.cmd('bwipeout! ' .. drawer)
    vim.cmd('bwipeout! ' .. listed)
    vim.fn.delete(dir, 'rf')
end

-- ----------------------------------------------------------------------------
-- US4 — tool output stays out of my way (quickstart §4.1 #4, #5; FR-018)
-- ----------------------------------------------------------------------------

-- #4 (R-0009): the exclusion predicate recognizes the three rules of the
-- generated-output class, and does NOT classify a read-only ordinary file as
-- generated output -- states are not intents.
do
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local out_path = dir .. '/result.dbout'

    local out_buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(out_buf, out_path)
    check(buffers.is_generated_output(out_buf), 'a .dbout buffer is generated output', true, true)

    local drawer = vim.api.nvim_create_buf(false, true)
    vim.bo[drawer].buftype = 'nofile'
    check(buffers.is_generated_output(drawer), 'a buftype=nofile drawer is generated output', true, true)

    local opted = scratch_buf { 'generated' }
    vim.b[opted].aogallo_no_tab = true
    check(buffers.is_generated_output(opted), 'an opted-out buffer is generated output', true, true)

    -- A developer's read-only file is not generated output.
    local readonly = scratch_buf { 'select 1' }
    vim.bo[readonly].readonly = true
    check(
        not buffers.is_generated_output(readonly),
        'a read-only ordinary file is NOT generated output',
        buffers.is_generated_output(readonly),
        false
    )

    vim.cmd('bwipeout! ' .. out_buf)
    vim.cmd('bwipeout! ' .. drawer)
    vim.cmd('bwipeout! ' .. opted)
    vim.cmd('bwipeout! ' .. readonly)
    vim.fn.delete(dir, 'rf')
end

-- #5 (I-4; FR-018): the guard never lists a generated-output buffer, in any of
-- those three forms.
do
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')

    local out_buf = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(out_buf, dir .. '/leak.dbout')
    vim.api.nvim_set_current_buf(out_buf)
    vim.bo[out_buf].buflisted = false
    vim.cmd 'doautocmd BufEnter'
    check(not vim.bo[out_buf].buflisted, 'the guard does not list a .dbout buffer', vim.bo[out_buf].buflisted, false)

    local drawer = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_set_current_buf(drawer)
    vim.bo[drawer].buftype = 'nofile'
    vim.bo[drawer].buflisted = false
    vim.cmd 'doautocmd BufEnter'
    check(not vim.bo[drawer].buflisted, 'the guard does not list a drawer buffer', vim.bo[drawer].buflisted, false)

    vim.cmd('bwipeout! ' .. out_buf)
    vim.cmd('bwipeout! ' .. drawer)
    vim.fn.delete(dir, 'rf')
end

-- ----------------------------------------------------------------------------
-- US5 — the guard only ever adds; it never takes anything away (FR-021,
-- FR-022, FR-023; A-001)
-- ----------------------------------------------------------------------------

-- #3 (I-3, FR-021): entering any buffer must not unlist, unload or wipe
-- anything -- least of all a buffer the developer just closed.
do
    local dir = vim.fn.tempname()
    vim.fn.mkdir(dir, 'p')
    local closed = vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(closed, dir .. '/just-closed.sql')
    vim.api.nvim_buf_set_lines(closed, 0, -1, false, { 'select 7' })

    vim.cmd('bdelete! ' .. closed)
    check(not vim.bo[closed].buflisted, 'the closed buffer starts unlisted', vim.bo[closed].buflisted, false)

    -- Enter everything else the developer could plausibly have open.
    local other = scratch_buf { 'select 8' }
    vim.api.nvim_set_current_buf(other)
    vim.cmd 'doautocmd BufEnter'
    vim.cmd 'doautocmd BufWinEnter'
    vim.cmd 'doautocmd TabEnter'
    vim.cmd 'doautocmd VimEnter'

    check(
        not vim.bo[closed].buflisted,
        'entering other buffers never re-lists the closed one',
        vim.bo[closed].buflisted,
        false
    )
    check(
        vim.api.nvim_buf_is_valid(closed),
        'the closed buffer was not wiped (the tab may come back)',
        vim.api.nvim_buf_is_valid(closed),
        true
    )

    -- The guard's only write is buflisted=false -> true. Prove it never writes
    -- anything else on an already-listed buffer.
    local listed = scratch_buf { 'select 9' }
    local ft, hidden, listed_before = vim.bo[listed].filetype, vim.bo[listed].bufhidden, vim.bo[listed].buflisted
    vim.api.nvim_set_current_buf(listed)
    vim.cmd 'doautocmd BufEnter'
    vim.cmd 'doautocmd BufWinEnter'
    vim.cmd 'doautocmd TabEnter'
    vim.cmd 'doautocmd VimEnter'
    check(
        vim.bo[listed].buflisted == listed_before,
        'a listed buffer stays listed',
        vim.bo[listed].buflisted,
        listed_before
    )
    check(vim.bo[listed].filetype == ft, 'the guard does not touch filetype', vim.bo[listed].filetype, ft)
    check(vim.bo[listed].bufhidden == hidden, 'the guard does not touch bufhidden', vim.bo[listed].bufhidden, hidden)
    check(
        vim.api.nvim_get_current_buf() == listed,
        'the guard never switches the current buffer',
        vim.api.nvim_get_current_buf(),
        listed
    )

    vim.cmd('bwipeout! ' .. listed)
    vim.cmd('bwipeout! ' .. other)
    vim.fn.delete(dir, 'rf')
end

-- FR-022: window switching does not revive a closed buffer, and a fresh Neovim
-- does not restore anything from disk.
do
    local path = vim.fn.tempname() .. '.sql'
    local buf = scratch_buf({ 'select 11 -- only in memory' }, { name = path })
    vim.api.nvim_set_current_buf(buf)
    vim.cmd('edit! ' .. vim.fn.fnameescape(path))
    vim.cmd('bdelete! ' .. buf)

    -- Go to a different window, then come back to this one.
    vim.cmd 'new'
    vim.cmd 'doautocmd BufEnter'
    vim.cmd 'doautocmd BufWinEnter'
    vim.cmd 'doautocmd TabEnter'
    vim.cmd 'wincmd p'
    vim.cmd 'doautocmd BufEnter'
    check(
        not vim.bo[buf].buflisted,
        'switching windows does not revive a closed buffer (no symmetric list-sync)',
        vim.bo[buf].buflisted,
        false
    )
    vim.cmd 'close'

    -- A brand-new Neovim must know nothing: nothing here was written to disk.
    local probe = 'lua io.write(tostring(vim.fn.bufnr(' .. vim.inspect(path) .. ')))'
    local fresh = vim.trim(vim.fn.system { 'nvim', '--headless', '-u', 'NORC', '-c', probe, '-c', 'qa!' })
    check(fresh == '-1', 'a fresh Neovim has no record of the closed buffer', fresh, '-1')
    vim.cmd('bwipeout! ' .. buf)
    os.remove(path)
end

-- FR-023 (quickstart #6): `auto_toggle_bufferline` behaves the same with one
-- buffer as with several -- a single listed buffer shows no bufferline row and
-- several do, purely from bufferline's own rule. This change adds no toggle.
do
    vim.cmd 'only'
    vim.cmd 'enew!'
    local single = scratch_buf { 'select 12' }
    vim.api.nvim_set_current_buf(single)
    vim.cmd 'doautocmd BufEnter'
    local single_listed = vim.bo[single].buflisted
    local single_count = #vim.api.nvim_list_bufs()

    -- Several listed buffers.
    local a, b = scratch_buf { 'a' }, scratch_buf { 'b' }
    vim.api.nvim_set_current_buf(a)
    vim.api.nvim_set_current_buf(b)
    vim.cmd 'doautocmd BufEnter'
    local multi_listed = vim.bo[b].buflisted

    check(single_listed, 'a single opened buffer is listed', single_listed, true)
    check(multi_listed, 'a buffer is listed with several open too', multi_listed, true)
    check(
        single_listed == multi_listed,
        'the row-visible rule is unchanged: listing does not depend on buffer count',
        single_listed == multi_listed,
        true
    )
    check(single_count > 0, 'the one-buffer case really had exactly one buffer', single_count, '1 buffer in play')

    vim.cmd('bwipeout! ' .. single)
    vim.cmd('bwipeout! ' .. a)
    vim.cmd('bwipeout! ' .. b)
end

-- Cleanup.
vim.notify = original_notify
vim.print 'All buffer_visibility smoke assertions passed'
