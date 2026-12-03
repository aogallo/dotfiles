-- Template for the user-owned database connection registry.
--
-- The nvim-sybase plugin loads `<stdpath 'config'>/db-connections.lua` (normally
-- `~/.config/nvim/db-connections.lua`). Point NVIM_DB_CONNECTIONS at another file
-- to override that path:
--
--   export NVIM_DB_CONNECTIONS="$HOME/.config/nvim/db-connections.lua"
--
-- The real registry is gitignored; never commit credentials. Prefer $ENV_VAR
-- placeholders so secrets never land in the file at all.
--
-- Format: a name -> URL map. The supported scheme is sybase://.
-- Values may be strings or functions returning a URL string (lazily resolved secrets).

return {
    -- sybase_prod = 'sybase://app_user:$SYBASE_PROD_PASS@prod_server/app_db?charset=iso_1',
    -- sybase_dev = function()
    --     return 'sybase://' .. vim.env.SYBASE_DEV_USER .. ':' .. vim.env.SYBASE_DEV_PASS .. '@dev_server/app_db'
    -- end,
}
