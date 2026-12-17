-- Install with: MasonInstall jdtls
--
-- jdtls supplies Java diagnostics, navigation, rename and code actions. It is
-- picked up by the vim.lsp.enable loader in nvim/lua/lsp.lua, the same mechanism
-- as every other server in this directory.
--
-- Running tests and debugging from the editor additionally need java-test and
-- java-debug-adapter wired through nvim-jdtls; those are not part of this config.

---@type vim.lsp.Config
return {
    cmd = { 'jdtls' },
    filetypes = { 'java' },
    root_markers = {
        'pom.xml',
        'build.gradle',
        'build.gradle.kts',
        'settings.gradle',
        'settings.gradle.kts',
        'build.xml',
        '.git',
    },
    settings = {
        java = {
            configuration = {
                updateBuildConfiguration = 'automatic',
            },
        },
    },
}
