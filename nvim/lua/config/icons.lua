-- LazyVim's icon defaults, kept local so this config does not depend on LazyVim
-- being installed. File icons come from mini.icons; these tables cover the
-- categories that plugins consume directly (diagnostics, LSP kinds, etc.).
local M = {}

M.misc = {
    dots = '󰇘',
}

M.ft = {
    octo = ' ',
    gh = ' ',
    ['markdown.gh'] = ' ',
}

M.dap = {
    Stopped = { '󰁕 ', 'DiagnosticWarn', 'DapStoppedLine' },
    Breakpoint = ' ',
    BreakpointCondition = ' ',
    BreakpointRejected = { ' ', 'DiagnosticError' },
    LogPoint = '.>',
}

M.diagnostics = {
    Error = ' ',
    Warn = ' ',
    Hint = ' ',
    Info = ' ',
}

M.git = {
    added = ' ',
    modified = ' ',
    removed = ' ',
}

M.kinds = {
    Array = ' ',
    Boolean = '󰨙 ',
    Class = ' ',
    Codeium = '󰘦 ',
    Color = ' ',
    Control = ' ',
    Collapsed = ' ',
    Constant = '󰏿 ',
    Constructor = ' ',
    Copilot = ' ',
    Enum = ' ',
    EnumMember = ' ',
    Event = ' ',
    Field = ' ',
    File = ' ',
    Folder = ' ',
    Function = '󰊕 ',
    Interface = ' ',
    Key = ' ',
    Keyword = ' ',
    Method = '󰊕 ',
    Module = ' ',
    Namespace = '󰦮 ',
    Null = ' ',
    Number = '󰎠 ',
    Object = ' ',
    Operator = ' ',
    Package = ' ',
    Property = ' ',
    Reference = ' ',
    Snippet = '󱄽 ',
    String = ' ',
    Struct = '󰆼 ',
    Supermaven = ' ',
    TabNine = '󰏚 ',
    Text = ' ',
    TypeParameter = ' ',
    Unit = ' ',
    Value = ' ',
    Variable = '󰀫 ',
}

M.kind_filter = {
    default = {
        'Class',
        'Constructor',
        'Enum',
        'Field',
        'Function',
        'Interface',
        'Method',
        'Module',
        'Namespace',
        'Package',
        'Property',
        'Struct',
        'Trait',
    },
    markdown = false,
    help = false,
    lua = {
        'Class',
        'Constructor',
        'Enum',
        'Field',
        'Function',
        'Interface',
        'Method',
        'Module',
        'Namespace',
        'Property',
        'Struct',
        'Trait',
    },
}

-- LazyVim does not define icons for these notification states. Keep the local
-- glyphs so the notifier stays unchanged; trim the trailing space from the
-- diagnostics table because the call sites add one of their own.
M.notifications = {
    error = vim.trim(M.diagnostics.Error),
    warn = vim.trim(M.diagnostics.Warn),
    info = vim.trim(M.diagnostics.Info),
    debug = '',
    trace = '…',
    progress = '…',
    success = '',
}

return M
