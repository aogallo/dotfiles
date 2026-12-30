-- Smoke test for config.db_exec: running SQL buffers that were opened outside
-- vim-dadbod-ui.
--
-- No database, no picker and no UI: it exercises the pure seams (connection
-- precedence, registry merge, range command, command installation) and the
-- buffer mapping the after/ftplugin installs. Exits with code 1 via :cquit on
-- any assertion failure.
--
--   nvim --headless -u NORC -c 'lua dofile("nvim/tests/db_exec_smoke.lua")' -c 'qa!'

local source = debug.getinfo(1, 'S').source:sub(2)
local root = vim.fn.fnamemodify(source, ':h:h')
package.path = root .. '/lua/?.lua;' .. root .. '/lua/?/init.lua;' .. package.path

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

local db_exec = require 'config.db_exec'

--- connection precedence (w: → t: → b: → g: → $DATABASE_URL) ----------------

local bufnr = vim.api.nvim_get_current_buf()
vim.env.DATABASE_URL = 'env'
vim.g.db = 'g'
vim.b.db = 'b'
vim.t.db = 't'
vim.w.db = 'w'

fail(db_exec._connection_of(bufnr) == 'w', 'w:db wins over every other scope', db_exec._connection_of(bufnr), 'w')
vim.w.db = nil
fail(db_exec._connection_of(bufnr) == 't', 't:db wins once w:db is gone', db_exec._connection_of(bufnr), 't')
vim.t.db = nil
fail(db_exec._connection_of(bufnr) == 'b', 'b:db wins once t:db is gone', db_exec._connection_of(bufnr), 'b')
vim.b.db = nil
fail(db_exec._connection_of(bufnr) == 'g', 'g:db wins once b:db is gone', db_exec._connection_of(bufnr), 'g')
vim.g.db = nil
fail(db_exec._connection_of(bufnr) == 'env', '$DATABASE_URL is the last fallback', db_exec._connection_of(bufnr), 'env')
vim.env.DATABASE_URL = nil
fail(db_exec._connection_of(bufnr) == nil, 'an unbound buffer resolves to nil', db_exec._connection_of(bufnr), nil)

vim.b.db = { url = 'dict-connection' }
fail(
    type(db_exec._connection_of(bufnr)) == 'table',
    'a URL dict is returned untouched for Dadbod',
    type(db_exec._connection_of(bufnr)),
    'table'
)
vim.b.db = nil

--- registry precedence -------------------------------------------------------

local merged = db_exec._merge_sources(
    { shared = 'from-gdbs', gdbs_only = 'g' },
    { shared = 'from-dbui', dbui_only = 'd' }
)
fail(merged.shared == 'from-gdbs', 'g:dbs wins over connections.json on a name clash', merged.shared, 'from-gdbs')
fail(merged.gdbs_only == 'g', 'g:dbs-only entries survive the merge', merged.gdbs_only, 'g')
fail(merged.dbui_only == 'd', 'connections.json-only entries survive the merge', merged.dbui_only, 'd')

--- lazy registry values -----------------------------------------------------

local plain_url = db_exec._resolve_url 'sybase://plain'
fail(plain_url == 'sybase://plain', 'a string URL resolves', plain_url, 'sybase://plain')

local lazy_url = db_exec._resolve_url(function()
    return 'sybase://lazy'
end)
fail(lazy_url == 'sybase://lazy', 'a lazy URL function resolves', lazy_url, 'sybase://lazy')

local raising_url = db_exec._resolve_url(function()
    error 'boom'
end)
fail(raising_url == nil, 'a raising lazy URL function resolves to nil', raising_url, nil)

--- execution command --------------------------------------------------------

fail(db_exec._line_command() == '%DB', 'no range means the whole buffer', db_exec._line_command(), '%DB')
fail(
    db_exec._line_command { 10, 20 } == '10,20DB',
    'a visual range becomes :<start>,<end>DB',
    db_exec._line_command { 10, 20 },
    '10,20DB'
)

--- command surface ----------------------------------------------------------

db_exec.setup()
fail(vim.fn.exists ':DBExec' == 2, ':DBExec is installed', vim.fn.exists ':DBExec', 2)

--- buffer mapping -----------------------------------------------------------

-- The ftplugin is sourced directly instead of through `set filetype=sql`: that
-- keeps the check on our guard and avoids unrelated DBUI autocommands. The
-- mapping is buffer-local, so each buffer starts from a clean slate.
local function source_sql_ftplugin()
    local ok, err = pcall(vim.cmd.source, root .. '/after/ftplugin/sql.lua')
    return ok, err
end

vim.g.mapleader = ' '
local lhs = vim.g.mapleader .. 'S'

vim.cmd 'enew'
vim.b.dbui_db_key_name = nil
local sourced, source_err = source_sql_ftplugin()
fail(sourced, 'plain SQL ftplugin sources cleanly', source_err, nil)
local plain = vim.fn.maparg(lhs, 'n', false, true)
fail(
    type(plain) == 'table' and type(plain.callback) == 'function',
    '<leader>S runs our executor in a plain SQL buffer',
    plain,
    '<map>'
)

vim.cmd 'enew'
vim.b.dbui_db_key_name = 'a-dbui-connection'
local dbui_sourced, dbui_err = source_sql_ftplugin()
fail(dbui_sourced, 'DBUI SQL ftplugin sources cleanly', dbui_err, nil)
local dbui = vim.fn.maparg(lhs, 'n', false, true)
fail(next(dbui) == nil, 'a DBUI-owned buffer keeps its native mapping', dbui, {})

vim.print 'All db_exec smoke assertions passed'
