# Neovim Configuration

This directory contains the shared Neovim configuration for the dotfiles repository. It is
portable by default: machine-specific paths and work-specific settings must come from the
environment or ignored local overrides, not from committed Lua files.

## Quick Path

1. Validate the config starts:

   ```sh
   nvim --headless -u nvim/init.lua '+quitall'
   ```

2. Validate formatting and health checks:

   ```sh
   stylua --check nvim
   nvim --headless -u nvim/init.lua '+checkhealth vim.lsp' '+checkhealth nvim-treesitter' '+checkhealth mason' '+quitall'
   ```

3. Validate external dependencies without installing anything:

   ```sh
   setup/validate-nvim-deps.sh
   ```

4. Preview dependency installation without changing the machine:

   ```sh
   setup/bootstrap-nvim-deps.sh --dry-run
   ```

5. Preview linking this repo's Neovim config into `~/.config/nvim`:

   ```sh
   setup/link-nvim-config.sh --dry-run
   ```

## Go Formatting

Saving Go files runs Conform's `goimports` → `golines` chain in order, with
`golines --max-len 80`. `goimports` handles imports and includes `gofmt` formatting,
so a separate `gofmt` stage is unnecessary. The LSP is only a fallback, not preferred
over the CLI chain. Existing autoformat and one-save skip controls still apply.

Mason automatically installs missing `goimports` and `golines` during interactive
startup, alongside the existing `gopls` entry; headless startup does not install them.
Restart Neovim and use `:Mason` to check installation and `:ConformInfo` to check
formatter availability. The 80-column setting is a wrapping target, not a guarantee
that every line (for example, an indivisible string literal) can be shortened.

Validate the configuration offline without installing plugins or tools:

```sh
nvim --headless -u NONE -i NONE -l nvim/tests/go_formatting_smoke.lua
```

## Running Go Tests

[Neotest](https://github.com/nvim-neotest/neotest) with
[neotest-golang](https://github.com/fredrikaverpil/neotest-golang) provides test status
signs beside the code, a navigable summary, individual output, and failure diagnostics.
It runs Go through [gotestsum](https://github.com/gotestyourself/gotestsum), with
`-v -count=1`, collecting JSON results from a file instead of potentially truncated
stdout. Vitest, a terminal plugin, and a debugger are not required.

1. Restart Neovim so `vim.pack` installs the pinned Neotest, nvim-nio, and Go adapter.
2. Check `:echo executable('go')` and `:echo executable('gotestsum')` both return `1`.
   Install gotestsum explicitly with `go install gotest.tools/gotestsum@latest`, and
   make sure your Go binary directory (`go env GOBIN`, or `$(go env GOPATH)/bin` when
   GOBIN is empty) is on Neovim's PATH. This configuration does not install it globally.
   The Go Treesitter parser must also be installed; use the existing
   `:TSInstallConfigured` command if it is missing.
3. Open and save a `*_test.go` file. Put the cursor inside a test and press `<leader>tn`.
4. Press `<leader>tt` to see individual results in the summary.

| Mapping | Action |
| --- | --- |
| `<leader>tn` | Run the test nearest the cursor |
| `<leader>tf` | Run tests declared in the current file |
| `<leader>ts` | Run tests in the current buffer's Go module, including child packages |
| `<leader>tl` | Repeat the last test run, including from application code |
| `<leader>tt` | Toggle the test summary |
| `<leader>to` | Open the nearest test's output |
| `<leader>tO` | Toggle the combined output panel |
| `<leader>tx` | Select and stop a running test |

A discovered test is **not** a passed test. Signs distinguish unexecuted tests from
running, passed, failed, and skipped results. In the summary, use `<CR>` to expand a
node, `r` to run it, `o` for output, `i` to jump to its source, and `u` to stop it.
The former `<leader>tv` / `:TestVisit` mapping is removed; use the summary to navigate.
The old `:TestNearest`, `:TestFile`, `:TestSuite`, and `:TestLast` commands are replaced
by the mappings above.

Save changes before running: discovery and execution use files on disk. File runs
filter test names while compiling the whole package; suite runs select the nearest
`go.mod` above the current buffer rather than just its current package. Without a
`go.mod`, the suite mapping warns instead of executing an unrelated directory.

Plenary and Treesitter are reused from the existing configuration. Setup waits until
`VimEnter` so Treesitter's runtime paths are ready. FixCursorHold is an upstream
recommendation rather than a required dependency; no extra timing plugin is added.
After restarting, you may use `:PackClean` to review the old vim-test installation;
this migration does not delete installed plugin directories automatically.

Validate configuration and mappings without installing plugins:

```sh
nvim --headless -u NONE -i NONE -l nvim/tests/go_testing_smoke.lua
nvim --headless -u NONE -i NONE -l nvim/tests/go_runtime_paths_smoke.lua
```

The optional integration test uses real plugins and Go tests. Set `NEOTEST_RUNTIME`
to an absolute isolated writable directory (POSIX, Windows drive paths such as
`C:/runtime` or `C:\runtime`, and UNC paths are accepted) containing checkouts named `neotest/`, `nvim-nio/`,
`neotest-golang/`, `plenary.nvim/`, and `nvim-treesitter/`, plus a compatible compiled
Go parser at `parser/go.so` (use the parser revision tracked by the pinned Treesitter).
Install gotestsum into that runtime's `bin/` and prepend it to PATH for the test.
Keep `HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, `XDG_CACHE_HOME`,
`TMPDIR`, `GOCACHE`, and `GOPATH` inside that runtime to avoid personal editor state.

```sh
NEOTEST_RUNTIME=/absolute/path/to/isolated-runtime \
  nvim -u NONE -i NONE -c 'lua dofile("nvim/tests/go_testing_integration.lua")'
```

This test requires a normal attached Neovim UI. Do not use `--headless` or `-l`:
Neotest's terminal consumers explicitly redraw, and forcing screen dimensions without
an attached UI crashed this Neovim build. It can also run in a pseudo-terminal.

It creates a fresh `fixture-*` module and checks discovery, running/passed/failed/skipped
signs, file/module scopes, repeat, summary, and per-test output. An intentionally failing
Go test is expected; the smoke process exits successfully only if its failure is reported
correctly. Fixture directories are retained for inspection, not written into real projects.

## Plugin Cleanup

Use `:PackClean` to review stale Neovim plugin state before deleting anything. The command opens
the Snacks picker when Snacks is loaded; use `<Tab>` to select individual candidates, `<C-a>` to
select all candidates, and `<CR>` to continue to the confirmation prompt. No plugin directory or
lockfile entry is removed until the prompt is confirmed with `yes`.

The review surface shows each candidate's name, path, active state, lockfile state, and cleanup
reason:

- `inactive-managed`: known to `vim.pack`, installed on disk, but inactive in the current session.
- `disk-only`: installed under a managed package root but absent from active `vim.pack` state.
- `lockfile-only`: present in `nvim/nvim-pack-lock.json` but absent from active plugin state.
- `missing`: known to `vim.pack`, but the local plugin directory is already gone.

Safety boundaries are resolved at runtime from Neovim's package roots. `:PackClean` blocks paths
outside those roots, excludes active plugins, and reports every processed item as removed, skipped,
blocked, not found, or errored. Lockfile cleanup is explicit: stale entries are removed only for
confirmed candidates and the lockfile is rewritten as valid JSON.

If Snacks picker is unavailable during startup timing or a minimal/headless session, `:PackClean`
falls back to a `vim.ui.input` report path. The fallback intentionally keeps the same confirmation
gate and safety validation, but it cleans all listed candidates after confirmation because there is
no multi-select picker available.

Validate the command with:

```sh
stylua --check nvim
nvim --headless -u nvim/init.lua '+quitall'
nvim --headless -u nvim/init.lua '+command PackClean' '+quitall'
```

Interactive validation still needs a real Neovim UI: run `:PackClean`, confirm the picker or
fallback report opens, inspect disk-only/orphan, lockfile-only, active-exclusion, missing-path, and
unsafe-path cases in a controlled runtime, and repeat the cleanup to confirm idempotent reporting.

Rollback is a normal repository revert for config and lockfile changes. Removed plugin directories
can be restored by re-adding/restoring the plugin spec or lockfile entry, then starting Neovim so
`vim.pack` installs the plugin again.

## Statusline and Bufferline

The statusline is provided by `lualine.nvim` and renders mode, branch, filename, diagnostics, encoding, filetype, and cursor location in a single global statusline. The buffer list is provided by `bufferline.nvim` in `buffers` mode with LSP diagnostics and per-buffer close icons. Whether the buffer *row* itself is drawn is bufferline's own decision, governed by its `auto_toggle_bufferline` option; this configuration leaves that option as bufferline ships it and does not change it. A missing row and a missing tab are different questions, and the row is not what hides a buffer.

Buffer visibility follows one contract, implemented by the guard in
[`lua/config/buffers.lua`](lua/config/buffers.lua): a tab exists for every buffer you opened, generated
output takes none, and closing is final until you explicitly reopen. The guard only ever adds — it
re-lists an unlisted buffer when you come back to it, and it never unlists, unloads or wipes anything.

| Buffer | Tab | Why |
| --- | --- | --- |
| a query you opened from `:SybaseObjects` | yes, always | it is yours to come back to |
| a query you closed, then reopened | yes, again | the reopen is what brings the tab back |
| query output (`.dbout`, `nofile` drawers, `b:aogallo_no_tab`) | no | generated output is not somewhere to work |
| a closed query you have not reopened | no | closing is final; nothing revives it implicitly |

Nothing about this is persisted. The plugin (`aogallo/nvim-sybase`) keeps a closed query's text,
language and connection in memory for the session, so a restart does not bring drafts back; only what
you saved to disk does. Opening the same query twice is safe: the first buffer keeps the plain name and
the second gets a `.2`, `.3`, ... suffix instead of raising `Vim:E95`.

Bufferline markers: `h` on a buffer means it is loaded but not currently displayed, and no marker
means the buffer is displayed. That is a statement about the buffer, not a sign that its tab is
missing. `auto_toggle_bufferline` still governs whether the row itself shows; this configuration does
not change that behavior.

Source of truth for this behavior:

| Concern | File |
| --- | --- |
| the guard, the generated-output rules, the opt-out flag | `nvim/lua/config/buffers.lua` |
| the single wiring point for the guard | `nvim/plugin/editor.lua` |
| the single wiring point for the plugin's re-listing hook | `nvim/plugin/database.lua` |
| the regression tests | `nvim/tests/buffer_visibility_smoke.lua` |

Prerequisites: none. No plugin, no dependency and no keymap is involved; the guard uses only core
Neovim APIs and `bufferline.nvim` reads the result. Manual activation is not required either --
`buffers.setup()` runs from `nvim/plugin/editor.lua` at plugin source time, and the plugin's
query-draft registry attaches to it from `nvim/plugin/database.lua`; both are idempotent, so a reload
is harmless and there is nothing to call by hand. The opt-out flag for a future generated buffer that
matches neither the `.dbout` nor the `nofile` rule is `b:aogallo_no_tab`.

Troubleshooting -- **my query buffer has no tab**: check that you are looking at a query you opened,
not at query *output* (`.dbout` results intentionally take none), and check whether you closed the
buffer without reopening it. To bring it back, switch to it explicitly -- `<S-h>`/`<S-l>`, `:buffer N`,
or re-running the `:SybaseObjects` entry that produced it.

Buffer navigation uses `<S-h>` (next) and `<S-l>` (previous). These mappings are muted from which-key. Closing and buffer-list actions stay under the `<leader>b` domain (`<leader>bx`, `<leader>bo`, `<leader>bb`).

When Neovim starts without a file argument, the Snacks dashboard shows a header, quick keymaps, and recent files.

### Database indicator and query diagnostics

Both are plugin features now. `aogallo/nvim-sybase` exposes the pure readers
`sybase.context_label(bufnr)` and `sybase.context_conflict(bufnr)`, and reports a rejected query with the
server's own `Msg N, Level N` words (`lua/sybase/results.lua`) instead of leaving raw rows as the
answer. The statusline component and the local reporter are retired together with the local
implementation; the request to absorb the indicator is in the delivery report:
[aogallo/nvim-sybase#11](https://github.com/aogallo/nvim-sybase/issues/11).

Validate on the plugin side with its own suites: `tests/context_spec.lua`, `tests/results_spec.lua`
and the ported ones under `tests/legacy/`.

### Markdown and trailing whitespace on save

Saving a supported file type runs exactly one formatting path — the one already configured in
`nvim/plugin/conform.lua` — and no cleanup auto command is registered alongside it. The rules below
are the formatter's own, measured in `tests/markdown_whitespace_smoke.lua` rather than assumed:

| Input | Result | Why |
| --- | --- | --- |
| two trailing spaces with text after them in the same paragraph | preserved | CommonMark hard break; removing it changes the rendering |
| three or more trailing spaces mid-paragraph | reduced to exactly two | same hard break, normalized |
| two trailing spaces on the last line of a paragraph | removed | renders identically without them |
| two trailing spaces on a heading or table row | removed | not significant in those constructs |
| trailing spaces inside a fenced block or an indented example | removed | not significant to the example |

None of it changes the rendered document. Two qualifications, both verified rather than assumed:
the byte-for-byte content guarantees (leading indentation, tabs, and a line of only whitespace) hold
for the **whitespace-only fallback**, because a main formatter is free to collapse blank lines and
reindent code — which is what the Lua formatter here does. And on a machine **without** the main
Markdown formatter, the fallback trims bluntly and flattens this document's hard breaks; that
degradation is accepted and pre-existing for the non-project chain, which this feature now matches.

When a file type has no formatter at all, a save reports it: one warning naming the file type, on
**every** failing save rather than only the first, with no duplicate from the formatting toolchain.
The check never modifies the buffer, and it observes the same guards the formatter does
(`minifiles_active`, `skip_formatting`, `autoformat`, Java), so it cannot report a failure for a
save that was never going to be formatted.

The formatter chain is built in `nvim/lua/config/formatter_chains.lua` rather than inside the plugin
file, so it can be checked without the plugin being loaded. Both branches end with the whitespace-only
steps and both stop after the first available formatter: a missing main formatter degrades to
trimming instead of to nothing, and the trims never run alongside a formatter that would flatten the
hard breaks above.

Validate with:

```sh
nvim --headless -u NORC -c 'lua dofile("nvim/tests/formatter_chains_smoke.lua")' -c 'qa!'
nvim --headless -u nvim/init.lua -c 'lua dofile("nvim/tests/markdown_whitespace_smoke.lua")' -c 'qa!'
nvim --headless -u nvim/init.lua -c 'lua dofile("nvim/tests/no_formatter_warning_smoke.lua")' -c 'qa!'
```

```sh
stylua --check nvim
nvim --headless -u nvim/init.lua '+quitall'
```

Full manual validation steps live in `specs/archive/2026-08-14-001-install-statusline-bufferline/quickstart.md`.

## Dependency Strategy

`nvim/dependencies.tsv` is the reviewable source of truth for Neovim language servers,
formatters, linters, and supporting CLI tools. Some tools are intentionally external instead
of Mason-managed, for example `gopls`, `dprint`, `ty`, and `tsc`.

The validator checks both the shell `PATH` and Mason's default bin directory:

```text
$HOME/.local/share/nvim/mason/bin
```

It is non-destructive: it reports missing required and optional tools but does not install,
upgrade, delete, or link anything.

### TypeScript/JavaScript toolchain

The four TS/JS filetypes (`javascript`, `javascriptreact`, `typescript`, `typescriptreact`) use one
tool per role. The comparison and the versions behind this choice are in
`docs/ts-js-toolchain-analysis.md`.

| Role | Tool | Where it lives |
|---|---|---|
| Language server | `vtsls` | `nvim/lsp/vtsls.lua` — replaces the old `tsgo.lua` |
| Lint diagnostics | `biome lsp-proxy` | `nvim/lsp/biome.lua` |
| Formatting on save | `biome` CLI | `nvim/plugin/conform.lua` |
| Whole-project type check | `tsc --noEmit` | installed with `pnpm add -g typescript` |

`nvim/lsp/eslint.lua` stays for `astro` and `graphql`. `prettier` stays for Markdown, YAML, Less,
SCSS, JSON and JSONC, and `dprint` stays for JSON/JSONC, GraphQL and Markdown. Formatting for the
four TS/JS filetypes no longer tries `prettier` or `dprint` first. To type-check a project, run
`tsc --noEmit` from its root; `vtsls` shows the same diagnostics while editing.

### Java and Rust language servers

Java and Rust now have language servers, closing the coverage gap documented in
`docs/nvim-lazyvim-analysis.md` (§2.1 and §2.2). Both use the same portable `vim.lsp.Config`
mechanism as the other servers and are installed by Mason from macOS and Windows alike.

| Language | Server | Where it lives |
|---|---|---|
| Java | `jdtls` | `nvim/lsp/jdtls.lua` — Maven, Gradle and Ant roots |
| Rust | `rust-analyzer` | `nvim/lsp/rust_analyzer.lua` — Cargo roots, clippy on save |

Install them with `MasonInstall jdtls` and `MasonInstall rust-analyzer`, or let the Mason
startup list install them on the next attached startup. `conform.nvim` already declares
`lsp_format = 'prefer'` for Rust, so `rust-analyzer` is now the formatter it prefers.

This change covers language-server support only. The remaining pieces in improvements 2, 3, 5
and 6 of the analysis report — Java tests and debugging, `rustaceanvim`, `crates.nvim`, per-language
neotest adapters and `nvim-dap` — are deliberately out of scope here.

### todo-comments.nvim

`folke/todo-comments.nvim` highlights `TODO`, `FIXME`, `HACK`, and `WARN` annotations in both code
and Markdown, so a leftover marker is visible without opening a search. It is declared in
`nvim/plugin/editor.lua` with an empty `opts` table: the defaults are the whole intent, and the entry
carries no configuration surface. The version is pinned in `nvim/nvim-pack-lock.json`
(`31e3c38ce9b29781e4422fc0322eb0a21f4e8668`).

It belongs to neither story of the whitespace or database-context work; it rides along in the same
change because the constitution requires a new dependency to be declared and documented with the
change that introduces it. It is not covered by any spec here, and removing the `opts` table or the
lockfile pin would be a separate decision.

`setup/bootstrap-nvim-deps.sh` consumes the same manifest. It defaults to `--dry-run`; use
`--install` only when you want it to install supported missing tools. Optional tools are
skipped unless `--include-optional` is provided.

```sh
setup/bootstrap-nvim-deps.sh --dry-run
setup/bootstrap-nvim-deps.sh --install
setup/bootstrap-nvim-deps.sh --install --include-optional
```

### Optional Shell Tools

`shfmt` and `shellcheck` are intentionally optional. They improve shell-script formatting
and diagnostics in Neovim, but missing them must not block the baseline Neovim setup or
validation flow.

When `setup/validate-nvim-deps.sh` reports them as optional missing tools, choose one of two
valid paths:

- Install them when you want a fully provisioned shell-editing environment:

  ```sh
  setup/bootstrap-nvim-deps.sh --dry-run --include-optional
  setup/bootstrap-nvim-deps.sh --install --include-optional
  ```

  The current manifest resolves both through Homebrew: `brew install shfmt` and
  `brew install shellcheck`.

- Leave them absent when you do not need shell formatting or shell diagnostics. The validator
  will continue to report them as optional and should still exit successfully when required
  dependencies are present.

Mason-backed entries are reported with instructions instead of being installed by the shell
script. This keeps the bootstrap non-surprising until Mason installation is promoted to its
own explicit work unit.

`blink.cmp` V2 compiles its Rust fuzzy matcher before `setup()` on the first session after
installation (and on `PackChanged`), so `cargo` is required; a clear notification is emitted when
it is missing or the build fails instead of falling back silently to Lua.

On the first interactive startup, `nvim/plugin/treesitter.lua` installs the configured parsers in
the background and records their list hash in `stdpath('state')/nvim-treesitter-parsers-initialized`
so the work is not repeated on every startup. Headless startup never installs parsers. Use these
commands afterwards for repair or updates:

```vim
:TSInstallConfigured
:TSUpdateConfigured
```

### Treesitter Textobjects

The config adds `nvim-treesitter-textobjects` as a semantic editing layer on top of native
Vim textobjects. It does not override delimiter textobjects: keep using `a(`, `i(`, `ca(`,
and `va(` for parenthesis-oriented edits such as changing the contents of a Go `const (...)`
block. Use Treesitter textobjects when the target is semantic code structure instead of
punctuation.

Semantic selection mappings are available in visual and operator-pending mode:

| Mapping | Behavior |
|---------|----------|
| `af` | outer function |
| `if` | inner function |
| `ac` | outer class, type, or equivalent structure where the parser supports it |
| `ic` | inner class, type, or equivalent structure where the parser supports it |
| `ao` | outer comment where textobject queries support comments |
| `as` | local scope where locals queries support scopes |

Incremental structural selection uses repository-local mappings to avoid conflicting with
native `gn` selection behavior:

| Mapping | Mode | Behavior |
|---------|------|----------|
| `<leader>vs` | normal, visual | start selection at the nearest Treesitter node |
| `<leader>ve` | normal, visual | expand to the parent syntax node |
| `<leader>vr` | visual | shrink back to the previous node |

Structural movement is enabled only for conflict-free function/type navigation. Parameter swap
mappings are intentionally deferred until fixture validation proves them syntax-safe across the
supported languages.

| Mapping | Mode | Behavior |
|---------|------|----------|
| `]f` | normal, visual, operator-pending | next function start |
| `[f` | normal, visual, operator-pending | previous function start |
| `]t` | normal, visual, operator-pending | next class/type start |
| `[t` | normal, visual, operator-pending | previous class/type start |

Unsupported captures fail safely when a language parser or query does not expose the requested
structure. In that case, use the closest native textobject or a supported semantic mapping and
check parser/query health with:

```sh
nvim --headless -u nvim/init.lua '+checkhealth nvim-treesitter' '+quitall'
```

Validate textobjects with the fixtures in
`specs/archive/2026-07-29-002-nvim-treesitter-textobjects/fixtures/`:

```sh
stylua --check nvim
nvim --headless -u nvim/init.lua '+quitall'
nvim --headless -u nvim/init.lua '+checkhealth nvim-treesitter' '+quitall'
nvim --headless -u nvim/init.lua '+command TSInstallConfigured' '+command TSUpdateConfigured' '+quitall'
```

Manual validation should cover semantic selections, three levels of incremental selection,
native `a(`/`i(`/`ca(`/`va(` behavior in `sample.go`, and the enabled `]f`/`[f`/`]t`/`[t`
movement mappings. Roll back by removing the textobjects plugin entry and mapping setup from
`nvim/plugin/treesitter.lua`, syncing `nvim/nvim-pack-lock.json`, and re-running the validation
commands above.

## AWS YAML, CloudFormation, and SAM Editing

The editor uses layered YAML support:

- `yamlls` plus SchemaStore remains active for normal YAML files.
- `cfn_lsp` is CloudFormation-first and only attaches to buffers classified as
  CloudFormation or SAM templates.
- Serverless Framework files stay generic YAML by default because `serverless.yml` is not a
  CloudFormation/SAM template document.

This keeps Docker Compose, application configuration, notes, and other YAML formats free from
CloudFormation-only diagnostics and completion noise.

### Template Classification

CloudFormation/SAM classification is intentionally narrow. `nvim/lsp/cfn_lsp.lua` starts the
AWS CloudFormation language server only when a YAML/JSON buffer matches one of these signals:

- A CloudFormation/SAM filename such as `*.cfn.yaml`, `*.cloudformation.yaml`,
  `*.template.yaml`, `cloudformation*.yaml`, `cfn*.yaml`, `sam*.yaml`, or `template.yaml`.
- CloudFormation markers in the first part of the file, such as
  `AWSTemplateFormatVersion`, `Resources`, `Parameters`, `Mappings`, `Conditions`, `Outputs`,
  or resource types like `AWS::S3::Bucket`.
- SAM markers such as `Transform: AWS::Serverless-2016-10-31` or `AWS::Serverless::*`
  resources.
- A manual classification comment near the top of an ambiguous file:

  ```yaml
  # cfn-lsp: cloudformation
  # cfn-lsp: sam
  ```

When the CloudFormation language server attaches, Neovim records the classified context in
`vim.b.aws_template_context` as `cloudformation` or `sam`. Use this when troubleshooting which
AWS template context a suggestion or diagnostic belongs to:

```vim
:lua print(vim.b.aws_template_context or 'generic-yaml')
:LspInfo
```

### Local CloudFormation Language Server

The CloudFormation language server is optional and local-only. Missing it must not break normal
YAML editing.

Default path:

```text
~/.local/share/cfn-lsp/cfn-lsp-server-standalone.js
```

Install/update manually from the standalone bundle:

```sh
mkdir -p ~/.local/share/cfn-lsp
# Download a release from https://github.com/aws-cloudformation/cloudformation-languageserver/releases
# and unzip cfn-lsp-server-standalone.js into ~/.local/share/cfn-lsp/
```

To test another local bundle without changing shared config:

```sh
CFN_LSP_SERVER=/path/to/cfn-lsp-server-standalone.js nvim template.yaml
```

Do not commit downloaded language server bundles, generated parser binaries, caches, quarantine
state, or machine-specific absolute paths.

### Fallback Validation

Editor diagnostics are useful feedback, but `cfn-lint` is the fallback validation authority for
CloudFormation and SAM templates.

CloudFormation:

```sh
cfn-lint specs/archive/2026-07-24-001-aws-yaml-lsp/fixtures/cloudformation-valid.yaml
cfn-lint specs/archive/2026-07-24-001-aws-yaml-lsp/fixtures/cloudformation-invalid.yaml
```

SAM:

```sh
cfn-lint specs/archive/2026-07-24-001-aws-yaml-lsp/fixtures/sam-template.yaml
sam validate --lint --template-file specs/archive/2026-07-24-001-aws-yaml-lsp/fixtures/sam-template.yaml
```

Install optional fallback tools only when needed:

```sh
brew install cfn-lint aws-sam-cli
```

Missing `cfn-lint`, `sam`, or the CloudFormation language server is reported as optional by
`setup/validate-nvim-deps.sh`; it should not block unrelated Neovim startup.

### Support Strategy and Tradeoffs

CloudFormation is the first-class supported AWS template context because it has a concrete
document shape and direct validation tooling. SAM is supported as a CloudFormation extension:
files with the SAM transform or `AWS::Serverless::*` resources are classified for
CloudFormation/SAM assistance, and `sam validate --lint` is the documented fallback when editor
diagnostics are incomplete.

Serverless Framework is intentionally generic YAML by default. Although it can deploy AWS
resources, its top-level `service`, `provider`, `functions`, `plugins`, and `custom` sections are
Serverless Framework configuration, not a CloudFormation template. Treating it as
CloudFormation would create misleading diagnostics.

### YAML Parser and AWS LSP Troubleshooting

These are separate layers; fix the failing layer instead of treating every YAML error as an AWS
LSP problem.

#### macOS blocks `@tree-sitter-grammars+tree-sitter-yaml.node`

That warning points to the YAML Treesitter parser binary, not the CloudFormation language server.
Symptoms include YAML highlight/parser failures before AWS template analysis is trustworthy.

Validate parser health:

```sh
nvim --headless -u nvim/init.lua "+checkhealth nvim-treesitter" "+quitall"
```

Reinstall/update configured parsers:

```vim
:TSInstallConfigured
:TSUpdateConfigured
```

If macOS quarantine blocks a locally generated parser, remove or approve the local machine's
blocked parser state outside this repository. Do not commit parser binaries or security state.

#### CloudFormation language server internal errors

If generic YAML works but AWS template diagnostics fail or `cfn_lsp` exits, check the AWS layer:

```vim
:LspInfo
:messages
:lua print(vim.b.aws_template_context or 'generic-yaml')
```

Then confirm the local server path and Node.js are available:

```sh
node --version
test -r "${CFN_LSP_SERVER:-$HOME/.local/share/cfn-lsp/cfn-lsp-server-standalone.js}"
```

While the language server is unavailable, keep editing with generic YAML support and run the
fallback `cfn-lint` or `sam validate --lint` commands above.

If Node reports no native build for
`@tree-sitter-grammars/tree-sitter-yaml` on `darwin arm64`, the downloaded AWS bundle is missing
the Apple Silicon YAML parser prebuild. Reinstall the AWS release bundle first. If the release is
still missing `prebuilds/darwin-arm64/@tree-sitter-grammars+tree-sitter-yaml.node`, repair the
local bundle from the npm package and remove quarantine from the trusted local copy:

```sh
tmpdir=$(mktemp -d)
npm pack @tree-sitter-grammars/tree-sitter-yaml@0.7.1 --pack-destination "$tmpdir"
mkdir -p ~/.local/share/cfn-lsp/node_modules/@tree-sitter-grammars/tree-sitter-yaml/prebuilds/darwin-arm64
tar -xzf "$tmpdir"/tree-sitter-grammars-tree-sitter-yaml-0.7.1.tgz \
  -C "$tmpdir" \
  package/prebuilds/darwin-arm64/@tree-sitter-grammars+tree-sitter-yaml.node
cp "$tmpdir"/package/prebuilds/darwin-arm64/@tree-sitter-grammars+tree-sitter-yaml.node \
  ~/.local/share/cfn-lsp/node_modules/@tree-sitter-grammars/tree-sitter-yaml/prebuilds/darwin-arm64/
xattr -dr com.apple.quarantine ~/.local/share/cfn-lsp
```

That repair is machine-local setup. Do not commit the copied `.node` file or any quarantine state.

## Notifications and Message History

**LazyVim-like model**: `noice.nvim` owns the cmdline, messages, popupmenu and
`vim.notify` routing; `Snacks.notifier` is the toast renderer/history backend.
Native UI2 (`vim._core.ui2`) stays disabled in `nvim/init.lua` because UI2 and
noice cannot share `ext_cmdline`/`ext_messages` (neovim/neovim#38916).

Load order matters: Snacks is configured before noice so noice is the final
owner of `vim.notify` (no accidental override by setup order).

| Surface / key (normal mode) | Owner | Behavior |
|----------------------------|-------|----------|
| Cmdline / search prompt | noice | Bottom classic search (`preset.bottom_search`); command palette groups cmdline + popupmenu. |
| `vim.notify()` / LSP/adapter notifications | noice -> Snacks notifier | noice captures notify and renders through Snacks; `<leader>n` opens Snacks history. |
| Save message (`"file" written`) | noice route (`msg_show`, kind `bufwrite`) | Routed explicitly to `mini` so `:write` confirmations remain visible without re-enabling UI2. |
| Search count | noice (`messages.view_search = virtualtext`) | Shown as virtualtext (no lualine `searchcount`). |
| `<leader>n` | Snacks notifier | Notification history, including full multiline messages. |
| `<leader>un` | Snacks notifier | Dismiss all notifications. |
| `<leader>sn*` / `<S-Enter>` / `<c-f>/<c-b>` | noice | Noice commands, cmdline redirect and LSP scroll. |

`ss` and `sv` remain native split mappings; existing Ctrl-h/j/k/l window
navigation is unchanged. `<leader>` is Space.

`lua/notifications.lua` is an adapter for existing LSP, formatter, database, and
package-cleanup callers. It normalizes severity/title/icon/details and delegates
to `vim.notify` (owned by noice). It keeps no parallel history and does not
reinstall wrappers. DEBUG/TRACE stay out of the default toast level but remain
available in Snacks history.

The LSP progress notifications are rendered by noice (`lsp.progress`), and the
custom `LspProgress` handler plus `"<server> is attached"` toast that used to
duplicate them were removed from `lua/lsp.lua`.

### Validate

```vim
:lua vim.notify('Notification first line\nSecond line', vim.log.levels.WARN)
:lua require('notifications').notify('Adapter first line\nFull details', 'error', { title = 'Validation' })
:write
```

The notification should appear once (no duplicates), `<leader>n` should retain
full multiline content, and the save should show a visible write message.

```sh
nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/tests/ui2_snacks_smoke.lua
nvim --headless -u NONE -i NONE -l nvim/tests/ui2_attached_smoke.lua
nvim --headless -u nvim/init.lua '+quitall'
```

The smoke tests require the already installed Snacks and noice packages; they do
not install or update plugins. UI2 config remains in `nvim/lua/config/ui.lua`
(commented out on purpose) and must not be re-enabled while noice owns
`ext_cmdline`/`ext_messages`.

## Runtime and Tool Dependencies

On macOS, install the editor and JavaScript runtime through Homebrew:

```sh
brew install neovim node
```

The `node` formula provides both `node` and `npm`. Node.js is needed by JavaScript-based
language servers and package installers. It is a system prerequisite; Mason manages the
Neovim tools themselves.

The dependency inventory is `nvim/dependencies.tsv`. The guided installer runs a preflight,
installs missing required Homebrew prerequisites after confirmation, and validates those
system tools again. Mason-managed packages are reported as pending until the first normal,
interactive Neovim startup. The existing `nvim/plugin/mason.lua` configuration refreshes the
Mason registry and installs its `ensure_installed` package list; do not install those packages
again with global npm or pnpm commands.

After linking the configuration, launch Neovim once and allow Mason to finish installing the
configured servers, linters, and formatters. You can inspect or retry packages with `:Mason`
and `:MasonInstall`.

Run validation explicitly after that first startup:

```sh
setup/validate-nvim-deps.sh --post-install
```

## Linking

`setup/link-nvim-config.sh` manages the `~/.config/nvim` symlink safely. It defaults to
`--dry-run`, refuses to overwrite existing user config, and only backs up conflicts when
`--backup` is explicitly provided with `--apply`.

```sh
setup/link-nvim-config.sh --dry-run
setup/link-nvim-config.sh --apply
setup/link-nvim-config.sh --apply --backup
setup/link-nvim-config.sh --apply --remove
```

Removal is conservative: it removes only a symlink that points back to this repository's
`nvim/` directory. It refuses to delete unmanaged files or directories.

The guided installer in `installer/` uses this same script boundary. Its TUI previews Neovim
dependency and link work first, reports required, optional, Mason-backed, and manual items, and
requires confirmation before running install or apply steps. Manual AWS language server bundle
repair remains report-only guidance.

## Database Client (Sybase ASE)

Database work is provided by [`aogallo/nvim-sybase`](https://github.com/aogallo/nvim-sybase) on top of
`vim-dadbod`, `vim-dadbod-ui` and `vim-dadbod-completion`. The plugin ships the `sybase://` adapter, the
connection registry, the object browser, the source wizard, result recall, the completion gate and the
database-context readers; this repository only installs it and owns the keymaps.

Requirements: Neovim 0.10 or newer, `vim-dadbod` (mandatory), and an ASE-compatible `isql` client on
`PATH` or configured through `g:db_sybase_client`. The first plugin release supports `isql` only.

Install — this repository's `vim-pack` wiring in `nvim/plugin/database.lua`:

```lua
add {
    { src = 'tpope/vim-dadbod', auto_setup = false },
    { src = 'kristijanhusak/vim-dadbod-ui', auto_setup = false, on_setup = function()
        -- the four dadbod-ui settings kept here: nerd fonts, save location,
        -- vim.notify routing and the sybase "List" table helper
    end },
    { src = 'kristijanhusak/vim-dadbod-completion', auto_setup = false },
    {
        src = 'aogallo/nvim-sybase',
        module_name = 'sybase', -- the module is not the repository name
        opts = {
            -- client stays unset: it resolves from g:db_sybase_client, then
            -- from the 'isql' default (see the Options note below).
            timeout_ms = 30000,
            integrations = {
                register_reopen_handler = function(fn)
                    require('config.buffers').register_reopen_handler(fn)
                end,
            },
        },
    },
}
```

Keymaps — this repository's, since the plugin installs none (`nvim/lua/config/keymaps.lua`):

| Key | Command | Purpose |
|---|---|---|
| `<leader>qo` | `:SybaseObjects` | browse tables, views, procedures, functions and triggers |
| `<leader>qr` | `require('sybase').show_result()` | summon the last finished query result |
| `<leader>qc` | `:DBCompletionToggle` | completion gate on/off (`:DBCompletionRefresh` retries one connection) |
| `<leader>qu` | `:DBUIToggle` | open/close the dadbod-ui drawer |
| `<leader>S` | `require('config.db_exec').execute()` | execute the SQL buffer, asking for a connection when it has none (SQL buffers only) |

`:SybaseSource` starts the connection → database → object → DDL wizard and `:SybaseCancel` cancels a
pending request. `<leader>q` alone shows the `database` group instead of firing an action.

### Executing a SQL file opened outside DBUI

A `.sql` file opened from the file explorer does not pass through vim-dadbod-ui, so DBUI's own
`<leader>S` mapping is inert there (it points at a `<Plug>` that only DBUI query buffers define) and
`:w` never executes. `nvim/after/ftplugin/sql.lua` binds `<leader>S` for those buffers instead:

- The connection is resolved in Dadbod's order: `w:db` → `t:db` → `b:db` → `g:db` → `$DATABASE_URL`.
- With no connection, a picker lists every registered connection (the trusted Lua file, `g:dbs` and
  DBUI's `connections.json`, password masked) plus an **Add connection (DBUI)** entry. The choice is
  stored in `b:db` for that buffer and the query runs; later presses reuse it.
- A visual selection runs only the selected lines.
- The binding is session-only: it survives `:w` and `:edit` and disappears with the buffer or the
  editor. Nothing is written to the SQL file, so a shared script never carries connection metadata.
- DBUI query buffers keep their native mapping; `:DBExec` runs the buffer directly, `:DBExec!` asks
  for a connection again, and `:DBExec <name>` binds a named connection.

`:w` still only saves the file. Execute explicitly with `<leader>S` (or `:DBExec`).

Both static-row pickers in this repository — this one and `:PackClean` — hand their rows to Snacks as
`items`. A table passed as `finder` is read as a list of *finders*, so the picker resolves none of
them, finds zero items and closes with `No results` under the `Snacks Picker` title (issue #125).
`tests/picker_rows_smoke.lua` opens both with the real Snacks package and pins that behavior.

Connections live in one Lua file returning `{ name = 'sybase://…' }`: `~/.config/nvim/db-connections.lua`
by default, `NVIM_DB_CONNECTIONS` to point elsewhere, and `nvim/db-connections.example.lua` as the
committed, secret-free template. A connection added through `:DBUI` is available too. Never commit
credentials; prefer `$ENV_VAR` placeholders. The `sybase://` host is the **registered server name** (as
configured in `sql.ini`/`interfaces`) — do not append `:port`, since the port already lives in the server
definition.

Options (`require('sybase').setup`, and the legacy globals it still reads): `client` /
`g:db_sybase_client` (default `isql`), `width` / `g:db_sybase_width` (default `32000`), `source_mode` /
`g:db_sybase_source_mode` (`catalog` or `showsql`), `timeout_ms` (default `30000`).

`client` is intentionally not set in the tracked wiring, so the plugin reads `g:db_sybase_client` and
falls back to `isql`. A client path that exists on only one host belongs in
`~/.config/nvim/local.lua`, which `init.lua` loads before any plugin setup:

```lua
vim.g.db_sybase_client = 'C:/isql/bin/isql.exe'
```

`local.lua` is untracked. Keep it out of `git status` per clone with
`echo nvim/local.lua >> .git/info/exclude`. Nothing machine-specific is written to
`nvim/plugin/database.lua`, so updating the repository never conflicts with the override.

Documentation: `:help sybase` inside the plugin, and
[aogallo/nvim-sybase#11](https://github.com/aogallo/nvim-sybase/issues/11) for the piece-by-piece
analysis of the retired local implementation and the features it asks the plugin to keep.

### Validation

```sh
stylua --check nvim
nvim --headless -u nvim/init.lua '+quitall'
nvim --headless -u NORC -c 'lua dofile("nvim/tests/buffer_visibility_smoke.lua")' -c 'qa!'
nvim --headless -u NORC -c 'lua dofile("nvim/tests/keymap_groups_smoke.lua")' -c 'qa!'
nvim --headless -u NORC -c 'lua dofile("nvim/tests/db_exec_smoke.lua")' -c 'qa!'
# the picker row builders (issue #125): needs the installed Snacks, installs nothing
nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/tests/picker_rows_smoke.lua
# first-run bootstrap contracts (vim-pack spec, blink.cmp native matcher, Treesitter parsers)
nvim --headless -u NONE -i NONE -l nvim/tests/vim_pack_auto_setup_smoke.lua
nvim --headless -u NONE -i NONE --cmd 'set rtp^=./nvim' -l nvim/tests/blink_native_smoke.lua
nvim --headless -u NONE -i NONE -l nvim/tests/treesitter_first_run_smoke.lua
# whitespace feature (spec 009): the first is offline, the last two need the real configuration
nvim --headless -u NORC -c 'lua dofile("nvim/tests/formatter_chains_smoke.lua")' -c 'qa!'
nvim --headless -u nvim/init.lua -c 'lua dofile("nvim/tests/markdown_whitespace_smoke.lua")' -c 'qa!'
nvim --headless -u nvim/init.lua -c 'lua dofile("nvim/tests/no_formatter_warning_smoke.lua")' -c 'qa!'
```

The last two skip with exit 0 when the formatting toolchain is not loadable, so the block stays
green on a machine without it. `no_formatter_warning_smoke` relies on `shfmt` being absent, so it
says `SKIP`-style information rather than passing quietly if that binary ever appears.

Live-server scenarios (execution, browser, interactive consoles, source loading) are manual-only; the
plugin's own suite covers the offline contracts.


## Documenting a function

**Convention (required for new code, applied to all existing module functions):** every function
starts with a short header, in the language of the file, using these fields in this order:

```lua
-- M.is_generated_output(bufnr) -> boolean
-- Purpose: decide whether a buffer belongs to the generated-output class, which
--   must never gain a tab.
-- Called by: ensure_listed(); safe to call from tests without an editor setup
-- SQL: none
-- Args: bufnr = buffer number
-- Returns: true for a name ending in `.dbout`, a non-empty 'buftype', or a
--   buffer that set the opt-out flag; false otherwise
-- Side effects: none — a pure predicate
function M.is_generated_output(bufnr)
```

Rules that make the header useful rather than decorative:

- **Purpose** is the first line: `name: what it does`, not a restatement of the name.
- **Called by** names real callers (module + function, or the plugin that calls you) — this is what
  makes dead code obvious.
- **SQL** is the exact statement(s) with the interpolation shown as `<name>`/`<url>`, or `none`.
- **Args** gives each parameter's meaning, including the nil/empty cases that change behavior.
- **Returns** gives the shape (`string[]`, `{ok=…}`, list of dicts) and what an empty/failed result
  means.
- **Side effects** covers notifications, files, buffers, windows, `vim.g`/`b:` state — and the absence
  of all of them when the function is read-only.
- Note real limits where they exist (`Known limits:`).

Test helpers in `nvim/tests/` are exempt: they document the file's purpose and the harness at the
top instead of every helper.

## Local Overrides

Use environment variables for private or machine-specific settings:

| Variable | Purpose |
|----------|---------|
| `OBSIDIAN_NOTES_DIR` | Overrides the Obsidian workspace path. Defaults to `~/dev/notes`. |
| `GITLINKER_ENTERPRISE_HOST` | Enables enterprise GitLinker routing without committing a work-specific hostname. |

When these variables are absent, the shared configuration must continue to start without
requiring the private resource.

`~/.config/nvim/local.lua` is the general hook for per-machine Lua overrides: `init.lua` loads it
before any plugin setup, and it is not tracked. The Database section uses it for the Sybase client
path.

`setup/link-nvim-config.sh --apply` creates the default Obsidian notes directory if needed.
With no override, that directory is `~/dev/notes`.

## Obsidian Notes

Obsidian notes use `OBSIDIAN_NOTES_DIR` for the workspace path, falling back to
`~/dev/notes`. New notes created with `:Obsidian new {title}` derive the note ID and
Markdown filename from the provided title, so `:Obsidian new AWS CodePipeline` creates a
recognizable title-based filename instead of an opaque numeric ID.

Use `<leader>nn` (`New note`) to open `:Obsidian new ` and enter the note title from the
command line. The mapping is grouped under `<leader>n` as `notes` in Which-Key.

### Markdown Formatting in Notes Folders

Notes folders can stay lightweight. A plain Markdown directory, or an Obsidian-style vault
with Markdown files plus optional `.obsidian/` vault-local settings, is enough for basic
editing in Neovim. The shared formatter config does not require every notes folder to include
Node tooling, package manifests, or Prettier configuration.

Markdown uses project Prettier when the current file is under a portable project/config signal,
such as `package.json`, `.prettierrc*`, or `prettier.config.*`. Without those signals, Markdown
still attempts the shared Neovim Prettier formatter for normal Markdown cleanup, then falls
back to safe whitespace cleanup if Prettier is unavailable.

If a specific notes vault should use project-style Markdown formatting, add formatter config
to that vault intentionally. For example, adding a Prettier config or package manifest opts
that folder into the Prettier path; installing and managing formatter dependencies for that
vault remains optional and vault-specific.

When syncing notes across machines, keep secrets and machine-specific paths out of the vault.
Vault-local app settings such as `.obsidian/` are normal if you want to sync them, but package
manager state and formatter dependencies should only be added when the vault is deliberately
managed like a project.

Rollback is a normal repository revert of `nvim/plugin/markdown.lua`,
`nvim/plugin/editor.lua`, `nvim/plugin/conform.lua`, and this README. Existing notes created
in an Obsidian vault are user content and are not removed by reverting the configuration.
