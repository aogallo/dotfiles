-- Execution entry point for SQL files opened from a file explorer instead of
-- vim-dadbod-ui.
--
-- Why this module exists. vim-dadbod-ui installs <leader>S buffer-locally in its
-- ftplugin/sql.vim, but the mapping only points at <Plug>(DBUI_ExecuteQuery),
-- which is defined exclusively for buffers DBUI opens in setup_buffer(). In any
-- other SQL file the key resolves to an undefined <Plug> and silently does
-- nothing, and :w never executes because the BufWritePost hook is registered in
-- the same DBUI-only path. vim-dadbod itself has no connection to fall back to:
-- %DB fails with "DB: no URL" unless w:/t:/b:/g:db or $DATABASE_URL is set.
--
-- This module closes that gap without touching vim-dadbod-ui:
--   1. resolve the connection in Dadbod's own precedence order;
--   2. when there is none, pick one from the registry DBUI already shows
--      (g:dbs + connections.json + the trusted Lua file) and bind it to the
--      buffer with b:db, which is exactly what DBUI does for its own queries;
--   3. execute through %DB / :<start>,<end>DB, the same path DBUI's
--      execute_query() uses, so the .dbout window, async execution and result
--      recall keep working unchanged.
--
-- The binding is deliberately SESSION-ONLY and BUFFER-LOCAL. It survives :w and
-- :edit, and dies with the buffer (bdelete/bwipeout) or the editor, exactly like
-- a DBUI query buffer. Nothing is ever written to the SQL file: a shared script
-- must not carry environment-specific connection metadata. Reopening the file
-- after a restart asks for the connection again, by design.
--
-- DOCUMENTATION CONVENTION (see nvim/README.md, "Documenting a function"):
--   every function below carries a header with Purpose / Called by / SQL /
--   Args / Returns / Side effects. Required for new functions too.

local M = {}

local setup_done = false

-- as_connection(value): normalize one scope's `db` variable.
-- Called by: M._connection_of()
-- SQL: none
-- Args: value = whatever w:db / t:db / b:db / g:db holds
-- Returns: a non-empty string, a table (Dadbod accepts URL dicts and returns it
--   untouched), or nil when the slot is unset/empty
-- Side effects: none — a pure predicate
local function as_connection(value)
    if type(value) == 'string' then
        return value ~= '' and value or nil
    end
    if type(value) == 'table' then
        return value
    end
    return nil
end

-- M._connection_of(bufnr) -> string|table|nil
-- Purpose: resolve the connection Dadbod would use for a buffer, in the same
--   order db#resolve() applies (w: → t: → b: → g: → $DATABASE_URL).
-- Called by: M.execute(); exposed so the smoke test needs no editor state
-- SQL: none
-- Args: bufnr = buffer number; only its b: variables are read. An invalid or
--   missing number means the current buffer.
-- Returns: the first connection found, or nil when the buffer is unbound
-- Side effects: none — a pure read of w:/t:/b:/g: and the environment
function M._connection_of(bufnr)
    if type(bufnr) ~= 'number' or bufnr <= 0 or not vim.api.nvim_buf_is_valid(bufnr) then
        bufnr = vim.api.nvim_get_current_buf()
    end

    for _, scope in ipairs { vim.w, vim.t, vim.b[bufnr], vim.g } do
        local candidate = as_connection(scope.db)
        if candidate then
            return candidate
        end
    end

    return as_connection(vim.env.DATABASE_URL)
end

-- dbui_connections_path(): where vim-dadbod-ui keeps its saved connections.
-- Called by: load_dbui_connections()
-- SQL: none
-- Args: none
-- Returns: the connections.json path, whether or not the file exists
-- Side effects: none
local function dbui_connections_path()
    local location = vim.g.db_ui_save_location
    if type(location) == 'string' and location ~= '' then
        return vim.fs.normalize(location) .. '/connections.json'
    end
    return vim.fn.stdpath 'data' .. '/db_ui/connections.json'
end

-- load_dbui_connections(): read the connections vim-dadbod-ui saved to disk.
-- Called by: registry() (fallback path only)
-- SQL: none
-- Args: none
-- Returns: table<name, url> — only entries with a non-empty string name and
--   URL; an empty table when the file is absent, unreadable or malformed
-- Side effects: none
local function load_dbui_connections()
    local result = {}
    local path = dbui_connections_path()
    if vim.fn.filereadable(path) ~= 1 then
        return result
    end

    local read_ok, raw = pcall(vim.fn.readfile, path)
    if not read_ok or #raw == 0 then
        return result
    end

    local decode_ok, decoded = pcall(vim.fn.json_decode, table.concat(raw, ''))
    if not decode_ok or type(decoded) ~= 'table' then
        return result
    end

    for _, entry in ipairs(decoded) do
        if
            type(entry) == 'table'
            and type(entry.name) == 'string'
            and type(entry.url) == 'string'
            and entry.url ~= ''
        then
            result[entry.name] = entry.url
        end
    end
    return result
end

-- M._merge_sources(gdbs, dbui) -> table<name, url>
-- Purpose: apply the registry precedence without rereading any file:
--   g:dbs (already the trusted Lua file plus anything in memory) wins over the
--   DBUI connections.json entry of the same name.
-- Called by: registry() fallback; exposed for tests
-- SQL: none
-- Args: gdbs = table<name, url> or nil, dbui = table<name, url> or nil
-- Returns: a new table; an empty table when both inputs are empty
-- Side effects: none — the inputs are not modified
function M._merge_sources(gdbs, dbui)
    local merged = {}
    for name, url in pairs(dbui or {}) do
        merged[name] = url
    end
    for name, url in pairs(gdbs or {}) do
        merged[name] = url
    end
    return merged
end

-- registry_from_sybase(): the merged view owned by the nvim-sybase plugin.
-- Called by: registry()
-- SQL: none
-- Args: none
-- Returns: table<name, url>, or nil when the module is not installed/loadable
-- Side effects: re-reads the connection sources once per call (load() is the
--   plugin's own refresh seam, the same one it runs on DBUI entry), so a
--   connection added through :DBUIAddConnection moments ago is visible
local function registry_from_sybase()
    local loaded, connections = pcall(require, 'sybase.connections')
    if not loaded or type(connections.registry) ~= 'function' then
        return nil
    end

    pcall(connections.load)
    local called, merged = pcall(connections.registry)
    if called and type(merged) == 'table' then
        return merged
    end
    return nil
end

-- registry(): every connection the developer can choose from.
-- Called by: connection_items(), M._execute_named()
-- SQL: none
-- Args: none
-- Returns: table<name, url>; the nvim-sybase merged registry when it is
--   available, otherwise g:dbs overlaid on the DBUI connections.json file
-- Side effects: may reread the connection files; never writes them
local function registry()
    local merged = registry_from_sybase()
    if merged then
        return merged
    end
    return M._merge_sources(vim.g.dbs, load_dbui_connections())
end

-- resolve_url(value): turn one registry value into a usable URL string.
-- Called by: connection_items(), M._execute_named()
-- SQL: none
-- Args: value = a URL string, or a function returning one (the lazy-secret form
--   documented in nvim/db-connections.example.lua)
-- Returns: a non-empty string, or nil when the value is unusable or the
--   function raised / returned something else
-- Side effects: calls the value's function when it is one; that call is the
--   connection owner's own code and may read the environment
local function resolve_url(value)
    if type(value) == 'function' then
        local ok, resolved = pcall(value)
        return ok and type(resolved) == 'string' and resolved ~= '' and resolved or nil
    end
    if type(value) == 'string' and value ~= '' then
        return value
    end
    return nil
end

-- connection_items(): the picker's connection rows, sorted by name.
-- Called by: connection_names(), M.select()
-- SQL: none
-- Args: none
-- Returns: list of { kind = 'connection', name, url }; entries whose value
--   cannot be resolved to a non-empty string are skipped
-- Side effects: may call lazy URL functions through resolve_url()
local function connection_items()
    local items = {}
    for name, value in pairs(registry()) do
        local url = resolve_url(value)
        if type(name) == 'string' and url then
            items[#items + 1] = { kind = 'connection', name = name, url = url }
        end
    end
    table.sort(items, function(left, right)
        return left.name < right.name
    end)
    return items
end

-- connection_names(): the registered names, for command completion.
-- Called by: the :DBExec completion callback
-- SQL: none
-- Args: none
-- Returns: string[] sorted by name
-- Side effects: none
local function connection_names()
    local names = {}
    for _, item in ipairs(connection_items()) do
        names[#names + 1] = item.name
    end
    return names
end

-- scheme_of(url): the adapter scheme a URL declares.
-- Called by: the picker formatters
-- SQL: none
-- Args: url = a connection URL string
-- Returns: the scheme without '://', or nil when the URL has no scheme
-- Side effects: none
local function scheme_of(url)
    return url:match '^(%a[%w+.-]*)://'
end

-- display_url(url): a URL safe to show in the picker.
-- Called by: the Snacks picker formatter
-- SQL: none
-- Args: url = a connection URL string, possibly carrying credentials
-- Returns: the URL with the password removed when vim-dadbod is loaded; a
--   pattern-masked URL otherwise. Never returns a credential-bearing string.
-- Side effects: none
local function display_url(url)
    local safe, formatted = pcall(vim.fn['db#url#safe_format'], url)
    if safe and type(formatted) == 'string' and formatted ~= '' then
        return formatted
    end
    return (url:gsub('(://[^:/@]+:)[^@]*@', '%1***@'))
end

-- M._line_command(range) -> string
-- Purpose: build the Dadbod command that covers a whole buffer or a visual
--   selection. Dadbod takes the range as :<start>,<end>DB and derives the text
--   with getline(), so the selection does not need to be yanked first.
-- Called by: M._run(); exposed for tests
-- SQL: whatever the buffer holds; this function runs no SQL
-- Args: range = nil for the whole buffer, or { first_line, last_line }
-- Returns: '%DB' or e.g. '10,20DB'
-- Side effects: none
function M._line_command(range)
    if type(range) == 'table' and type(range[1]) == 'number' and type(range[2]) == 'number' then
        return ('%d,%dDB'):format(range[1], range[2])
    end
    return '%DB'
end

-- M._run(range)
-- Purpose: hand the text to Dadbod and surface a synchronous failure as one
--   notification instead of a stack trace. Asynchronous errors keep going to
--   the .dbout window, which is where DBUI shows them too.
-- Called by: M.execute(), bind_and_run()
-- SQL: the buffer's text
-- Args: range = nil for the whole buffer, or { first_line, last_line }
-- Returns: nothing
-- Side effects: opens or updates the result window through :DB; notifies at
--   ERROR level when the command itself throws (no URL, job already running)
function M._run(range)
    local ok, err = pcall(vim.cmd, M._line_command(range))
    if not ok then
        vim.notify('DB: ' .. tostring(err), vim.log.levels.ERROR)
    end
end

-- bind_and_run(bufnr, url, name, range)
-- Purpose: remember the developer's choice for the life of the buffer and run
--   the query with it.
-- Called by: M.execute() (after the picker), M._execute_named()
-- SQL: the buffer's text, through M._run()
-- Args: bufnr = buffer the choice belongs to, url = connection URL, name =
--   registry name for the notification, range = nil or { first, last }
-- Returns: nothing
-- Side effects: writes b:db on bufnr (session-only, never persisted), focuses
--   that buffer when it is no longer current, notifies at INFO level, and runs
--   the query
local function bind_and_run(bufnr, url, name, range)
    if not vim.api.nvim_buf_is_valid(bufnr) then
        return
    end

    vim.b[bufnr].db = url
    vim.notify('DB: ' .. name, vim.log.levels.INFO)

    if vim.api.nvim_get_current_buf() ~= bufnr then
        vim.api.nvim_set_current_buf(bufnr)
    end

    M._run(range)
end

-- M._choose(item, on_select)
-- Purpose: act on one picker row: add a connection and reopen the picker, or
--   hand the chosen connection to the caller.
-- Called by: M.select() (both the Snacks and the vim.ui.select callbacks)
-- SQL: none
-- Args: item = a row from connection_items() plus the 'add' entry; on_select =
--   function(url, name) invoked for a connection row
-- Returns: nothing (asynchronous)
-- Side effects: for the 'add' row, runs :DBUIAddConnection (synchronous input
--   prompts, writes connections.json) and reopens the picker; for a connection
--   row, calls on_select exactly once
function M._choose(item, on_select)
    if item.kind == 'add' then
        local ok, err = pcall(vim.cmd, 'DBUIAddConnection')
        if not ok then
            vim.notify('DB: could not add a connection: ' .. tostring(err), vim.log.levels.ERROR)
            return
        end
        M.select(on_select)
        return
    end

    on_select(item.url, item.name)
end

-- M._picker_opts(items, on_select) -> table
-- Purpose: build the Snacks configuration for the connection picker. The rows
--   are static, so they belong in `items`: Snacks reads a table handed to
--   `finder` as a list of *finders*, resolves none of them, finds zero items and
--   closes the picker with "No results" (issue #125).
-- Called by: M.select(); exposed so the regression test opens it directly
-- SQL: none
-- Args: items = rows from connection_items() plus the add entry; on_select =
--   function(url, name) invoked once for a connection choice
-- Returns: the snacks.picker.pick configuration table
-- Side effects: none — building it opens nothing
function M._picker_opts(items, on_select)
    return {
        title = 'DB: execute with connection',
        items = items,
        format = function(item)
            if item.kind == 'add' then
                return { { item.name, 'SnacksPickerDirectory' } }
            end
            return {
                { item.name, 'SnacksPickerFile' },
                { '  ' },
                { scheme_of(item.url) or '', 'SnacksPickerComment' },
                { '  ' },
                { display_url(item.url), 'SnacksPickerPathHidden' },
            }
        end,
        confirm = function(picker)
            local selected = picker:selected { fallback = true }
            local item = selected and selected[1]
            picker:close()
            if not item then
                return
            end
            vim.schedule(function()
                M._choose(item, on_select)
            end)
        end,
    }
end

-- M.select(on_select)
-- Purpose: show the registered connections (plus an add entry) and hand the
--   chosen one back without leaving the SQL buffer.
-- Called by: M.execute() when the buffer is unbound, M._choose() after adding
-- SQL: none
-- Args: on_select = function(url, name) invoked once for a connection choice
-- Returns: nothing (asynchronous); a cancel calls nothing
-- Side effects: opens a Snacks picker when available, otherwise vim.ui.select;
--   may run :DBUIAddConnection and reopen itself
function M.select(on_select)
    local items = connection_items()
    table.insert(items, { kind = 'add', name = 'Add connection (DBUI)' })

    if #items == 1 then
        vim.notify('DB: no connections registered; add one with :DBUIAddConnection', vim.log.levels.WARN)
    end

    local snacks = rawget(_G, 'Snacks')
    if snacks and snacks.picker and snacks.picker.pick then
        local opened = pcall(snacks.picker.pick, M._picker_opts(items, on_select))
        if opened then
            return
        end
    end

    vim.ui.select(items, {
        prompt = 'DB: execute with connection',
        format_item = function(item)
            if item.kind == 'add' then
                return item.name
            end
            return item.name .. '  [' .. (scheme_of(item.url) or '?') .. ']'
        end,
    }, function(item)
        if item then
            vim.schedule(function()
                M._choose(item, on_select)
            end)
        end
    end)
end

-- M.execute(opts)
-- Purpose: the <leader>S entry point. Run the buffer with its bound
--   connection, or ask for one when the buffer has none.
-- Called by: nvim/after/ftplugin/sql.lua (normal and visual maps), :DBExec
-- SQL: the buffer's text
-- Args: opts = {
--     visual = true to run the current selection instead of the whole buffer,
--     force = true to ask again even when the buffer is already bound,
--   }; both are optional
-- Returns: nothing
-- Side effects: leaves visual mode before prompting/executing; opens the picker
--   when needed; writes b:db on a choice; runs :DB
function M.execute(opts)
    opts = opts or {}

    local bufnr = vim.api.nvim_get_current_buf()
    local range

    if opts.visual then
        local first, last = vim.fn.line 'v', vim.fn.line '.'
        if first > last then
            first, last = last, first
        end
        -- Leave visual mode before the picker opens; the range is already known.
        pcall(vim.cmd, 'normal! \27')
        range = { first, last }
    end

    if M._connection_of(bufnr) and not opts.force then
        M._run(range)
        return
    end

    M.select(function(url, name)
        bind_and_run(bufnr, url, name, range)
    end)
end

-- M._execute_named(name)
-- Purpose: bind the current buffer to a registry entry and run the whole
--   buffer, for `:DBExec <name>`.
-- Called by: the :DBExec command callback
-- SQL: the current buffer's text
-- Args: name = connection name from the registry
-- Returns: nothing; an unknown/unusable name notifies at WARN and runs nothing
-- Side effects: writes b:db, notifies, and runs the query
function M._execute_named(name)
    local url = resolve_url(registry()[name])
    if not url then
        vim.notify(('DB: unknown connection "%s"'):format(name), vim.log.levels.WARN)
        return
    end
    bind_and_run(vim.api.nvim_get_current_buf(), url, name, nil)
end

-- Exposed for the smoke test: the lazy-secret form is resolved the same way the
-- picker resolves it.
M._resolve_url = resolve_url

-- M.setup()
-- Purpose: install the explicit command surface once. <leader>S needs no
--   setup; it is bound per SQL buffer by the after/ftplugin file.
-- Called by: nvim/plugin/database.lua at startup
-- SQL: none
-- Args: none
-- Returns: nothing (a second call is a no-op)
-- Side effects: creates the :DBExec user command (bang and one optional
--   connection name, with registry-name completion)
function M.setup()
    if setup_done then
        return
    end
    setup_done = true

    vim.api.nvim_create_user_command('DBExec', function(args)
        local name = vim.trim(args.args or '')
        if name ~= '' then
            M._execute_named(name)
        else
            M.execute { force = args.bang }
        end
    end, {
        nargs = '?',
        bang = true,
        desc = 'Execute the SQL buffer with its connection, prompting when unbound',
        complete = function()
            return connection_names()
        end,
    })
end

return M
