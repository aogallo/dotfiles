local M = {}

---@class PluginSpec
---@field src string The GitHub repository of the plugin
---@field module_name? string Optional module name for configuration (defaults to the repo name)
---@field opts? table|fun():table Optional configuration options for the plugin, evaluated before mod.setup(opts)
---@field on_setup? fun():nil Plugin customization hook; runs after auto_setup (when enabled), or instead of it when auto_setup = false
---@field auto_setup? boolean Set to false to skip require(module_name).setup(opts) entirely (vimscript-only or data-only plugins); defaults to true

---@param plugins PluginSpec[]
local function configure(plugins)
    local sources = vim.iter(plugins)
        :map(function(plugin)
            -- Ensure we use GitHub urls.
            return string.format('https://github.com/%s', plugin.src)
        end)
        :totable()

    vim.pack.add(sources)

    -- Configure each plugin after loading.
    for _, plugin in ipairs(plugins) do
        if plugin.auto_setup ~= false then
            local module_name = plugin.module_name or (plugin.src:match('.+/(.+)'):gsub('%.nvim$', ''))
            local mod = require(module_name)
            if type(mod.setup) == 'function' then
                local opts = type(plugin.opts) == 'function' and plugin.opts() or plugin.opts
                mod.setup(opts or {})
            end
        end

        -- Runs for every spec. With auto_setup = false this is the plugin's
        -- configuration hook (keymaps, vim.g, vimscript calls); otherwise it
        -- runs after mod.setup(opts).
        if plugin.on_setup then
            plugin.on_setup()
        end
    end
end

---@param event vim.api.keyset.events|vim.api.keyset.events[]
---@param pattern? string|string[]
---@param plugins PluginSpec[]
local add_on_event = function(event, pattern, plugins)
    vim.api.nvim_create_autocmd(event, {
        pattern = pattern,
        once = true,
        callback = function()
            configure(plugins)
        end,
    })
end

--- Helper function for adding and configuring plugins eagerly, with no lazy-loading.
---
---@param plugins PluginSpec[]
function M.add(plugins)
    configure(plugins)
end

--- Helper function for adding and configuring plugins to the current session on a specific event.
---
---@param event vim.api.keyset.events|vim.api.keyset.events[]
---@param plugins PluginSpec[]
function M.add_on_event(event, plugins)
    add_on_event(event, nil, plugins)
end

--- Helper function for adding and configuring plugins to the current session when a file of a specific type is first opened.
---
---@param patterns string|string[]
---@param plugins PluginSpec[]
function M.add_on_file_type(patterns, plugins)
    add_on_event('FileType', patterns, plugins)
end
--- Runs the given command inside the plugin's directory when the plugin is updated.
---
---@param plugin_name string Plugin name
---@param cmd string|fun():nil Command to run
function M.on_plugin_update(plugin_name, cmd)
    vim.api.nvim_create_autocmd('PackChanged', {
        callback = function(args)
            if args.data.spec.name == plugin_name and (args.data.kind == 'install' or args.data.kind == 'update') then
                if type(cmd) == 'string' then
                    vim.system({ cmd }, { cwd = args.data.path })
                else
                    cmd()
                end
            end
        end,
    })
end

--------------------------------------------------------------------------------
-- Keeping the installed plugins at the revisions the lockfile pins.
--
-- `add {}` installs what is missing and leaves what is already there alone, so
-- pulling the dotfiles brings a new nvim-pack-lock.json that nothing applies.
-- Neovim can do it: `vim.pack.update(nil, { target = 'lockfile' })` means
-- "every managed plugin at the revision the lockfile records".
--------------------------------------------------------------------------------

local lockfile_path = vim.fs.joinpath(vim.fn.stdpath 'config', 'nvim-pack-lock.json')
local applied_marker = vim.fs.joinpath(vim.fn.stdpath 'state', 'nvim-pack-lock.sha')

-- lockfile_hash(): fingerprint of the current lockfile, or nil when unreadable.
local function lockfile_hash()
    local ok, lines = pcall(vim.fn.readfile, lockfile_path, 'b')
    if not ok or #lines == 0 then
        return nil
    end
    return vim.fn.sha256(table.concat(lines, '\n'))
end

-- applied_hash(): fingerprint recorded the last time the pins were applied.
local function applied_hash()
    local ok, lines = pcall(vim.fn.readfile, applied_marker)
    return ok and lines[1] or nil
end

-- stamp_applied(): record that the installed plugins match the lockfile now.
local function stamp_applied()
    local hash = lockfile_hash()
    if hash then
        pcall(vim.fn.writefile, { hash }, applied_marker)
    end
end

local restart_notified = false

-- notify_restart(): say once, after plugins changed on disk, that the new code
-- needs a fresh session. Neovim loads runtime plugins at startup, so a command a
-- new revision adds stays invisible until a restart, which is the one thing the
-- outcome of a sync does not show by itself.
local function notify_restart()
    if restart_notified then
        return
    end
    restart_notified = true
    vim.notify('Plugins updated: :restart to use the new code.', vim.log.levels.WARN)
end

-- M.lockfile_changed(): whether the pins moved since they were last applied.
-- Called by: the startup check in M.setup()
-- Returns: bool
function M.lockfile_changed()
    local hash = lockfile_hash()
    return hash ~= nil and hash ~= applied_hash()
end

--- M.sync(opts): bring every managed plugin to the revision the lockfile pins.
--- Called by: the :PackSync command
--- Side effects: with `force`, updates right away; without it, Neovim opens its
---   own confirmation buffer, where the pending changes are read and applied with
---   :write. Moving a plugin back down is what `target = 'lockfile'` is for.
function M.sync(opts)
    local force = type(opts) == 'table' and opts.force == true
    vim.pack.update(nil, { target = 'lockfile', force = force })
    if force then
        -- A forced run finishes before returning, so the pins are applied even
        -- when there was nothing to download; a confirmed run records itself
        -- through PackChanged below, which is also what says "restart".
        stamp_applied()
    end
end

-- M.setup(): register :PackSync and the startup check (idempotent).
-- Called by: nvim/init.lua
function M.setup()
    if M._setup_done then
        return
    end
    M._setup_done = true

    vim.api.nvim_create_user_command('PackSync', function(args)
        M.sync { force = args.bang }
    end, { bang = true, desc = 'Sync plugins to the revisions nvim-pack-lock.json pins' })

    -- A pull that changes the pins is the one moment the installed plugins can
    -- drift from what the configuration expects; say so once, and stay quiet
    -- once they have been applied.
    vim.api.nvim_create_autocmd('VimEnter', {
        once = true,
        callback = function()
            if M.lockfile_changed() then
                vim.notify(
                    'nvim-pack-lock.json changed: run :PackSync to match the installed plugins to it.',
                    vim.log.levels.WARN
                )
            end
        end,
    })

    -- Any install or update means the pins were applied: the confirmed path
    -- reaches here, and the forced one also stamps on return.
    vim.api.nvim_create_autocmd('PackChanged', {
        callback = function(args)
            if args.data.kind == 'install' or args.data.kind == 'update' then
                stamp_applied()
                -- Scheduled so a batch of changes reports once, not per plugin.
                vim.schedule(notify_restart)
            end
        end,
    })
end

return M
