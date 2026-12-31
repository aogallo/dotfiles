# Developer Environment Configurations

[![.github/workflows/release-installer.yml](https://github.com/aogallo/dotfiles/actions/workflows/release-installer.yml/badge.svg)](https://github.com/aogallo/dotfiles/actions/workflows/release-installer.yml)

## Contribution Workflow

Implementation commits must not go directly to `main`. Create a feature branch, commit the
work there with conventional commit messages, and submit it through a pull request linked to
the approved issue for the change. Before creating a pull request, verify whether the active
specification is related to the PR and ask whether that specification should be closed when
the PR completes the solution. The contributor — including any AI agent — must not merge
their own pull request or push to `main`; the workflow stops at PR creation and the developer
reviews and merges.

## Module README Standard

Every maintained module directory must include a `README.md`. Treat it as the module's operating
manual, not as decoration.

Each module README should cover:

- Purpose: what the module configures and why it exists.
- Source of truth: important files, scripts, manifests, and generated/local files.
- Prerequisites: required and optional tools, fonts, apps, services, or OS assumptions.
- Usage: how the module is activated, linked, validated, updated, and used day to day.
- Manual installation: steps that remain outside automation.
- Installer support: what the guided installer can safely validate, install, link, sync, or report.
- Validation: commands or checks that prove the module is healthy.
- Customization: local override files and private/work-specific boundaries.
- Recovery: rollback, unlink, backup restore, and interrupted-run guidance.
- Manual-only boundaries: risky or user-consent actions that must not be automated silently.

## Spec Artifact Navigation

Spec Kit artifacts should be easy to resume after days away from a change. In `tasks.md`, every
user-story phase must include a `Story Link` pointing to the matching heading in `spec.md`.
Setup, foundational, polish, and convergence phases stay unlinked unless they clearly belong to a
specific user story.

Use a visible legend near the top of `tasks.md`:

- `T###`: stable task ID.
- `[P]`: task can run in parallel because it has no dependency on incomplete work and touches
  different files.
- `[US#]`: task belongs to the linked user story phase.

## Dotfiles Installer

Minimal baseline (this repo): Homebrew + `go` + `rust` + `uv` + `zsh` + Ghostty (cask).  
Everything else is optional and installed incrementally through the installer/manifests.

### Install (recommended, Gentle-AI style: Homebrew formula)

The primary install path is the `aogallo/tap` Homebrew tap (same model as `gentle-ai`):

```sh
brew tap aogallo/tap
brew install aogallo/tap/dotfiles-installer

# then run the guided installer from your dotfiles checkout
cd ~/dotfiles
dotfiles-installer
```

The formula distributes the `dotfiles-installer` binary via GitHub Releases (darwin arm64/amd64).
It is generated from `homebrew/dotfiles-installer.rb.in` and `dist/checksums.txt` by
`setup/generate-homebrew-formula.sh`, and published to `aogallo/homebrew-tap` automatically by
`.github/workflows/release-installer.yml` when the `HOMEBREW_TAP_TOKEN` secret is configured
(requires a `aogallo/homebrew-tap` repo with `main` and a token with push access to it).

The binary reads this repo's manifests (`Brewfile`, `nvim/`, `zsh/`, `ghostty/`, `browsers/`
dependency manifests) and only runs allowlisted, confirmation-gated actions — you approve each
change. The `browsers` module installs Google Chrome and Brave Browser on macOS via Homebrew casks.

### Clean-machine bootstrap (fallback)

If the formula/tap is not published yet (or for first-run on a clean macOS machine), use the
bootstrap. It is intentionally small and detection-first so it can run before Go is installed:

```sh
setup/bootstrap-dotfiles-installer.sh --dry-run
setup/bootstrap-dotfiles-installer.sh
```

The bootstrap checks Xcode Command Line Tools, Homebrew, and Go, then launches the guided
installer. If Xcode Command Line Tools are missing, the non-dry-run path initiates
`xcode-select --install`, stops with `prompt_required`, and asks you to complete the macOS
system prompt before rerunning the bootstrap.

Useful bootstrap modes:

```sh
setup/bootstrap-dotfiles-installer.sh --dry-run
setup/bootstrap-dotfiles-installer.sh --prefer-binary   # use local/release binary when available
setup/bootstrap-dotfiles-installer.sh --no-binary       # run from source (go run)
PATH="/usr/bin:/bin:/usr/sbin:/sbin" setup/bootstrap-dotfiles-installer.sh --dry-run
```

`--prefer-binary` uses a compatible local prebuilt `dotfiles-installer` binary when available; if
none is found, it downloads the latest GitHub Release asset for the detected macOS architecture and
verifies it with `checksums.txt` before execution. Go is still installed when missing (needed for
development/Neovim tooling). `--no-binary` always launches from source with
`cd installer && go run ./cmd/dotfiles-installer`. Dry-run mode never installs Homebrew or Go and
never invokes `xcode-select --install`.

The bootstrap deliberately does not run broad setup or identity/configuration actions. It never
performs GitHub account setup, SSH key generation, Git identity changes, or config linkers. Use
the guided installer and module-specific dry-run commands for those reports and confirmations.

The guided installer lives in `installer/` as an isolated Go module. During development, run
commands from that directory:

```sh
cd installer && go run ./cmd/dotfiles-installer
cd installer && go test ./...
```

The TUI starts with `start installation`, `sync configs`, `Upgrade tools`, and `quit`. It uses
Neovim-style `j`/`k` navigation and defaults to dry-run, report, and confirmation gates before
any mutating action. Existing setup scripts remain the source of truth; the installer previews
and reports first, then delegates only approved commands such as:

```sh
setup/validate-nvim-deps.sh
setup/bootstrap-nvim-deps.sh --dry-run
setup/link-nvim-config.sh --dry-run
setup/validate-zsh-config.sh
setup/link-zsh-config.sh --dry-run
setup/validate-ghostty-config.sh
setup/link-ghostty-config.sh --dry-run
```

Manual-only boundaries stay manual/report-only until a later spec designs safe automation:
keyboard VIA import, TPM keypress installation, macOS security approvals, GitHub SSH/account
and AWS CloudFormation language server bundle repair.

Rollback and recovery stay module-specific. Neovim and Ghostty link scripts refuse unmanaged
overwrites by default, can create backups only with explicit `--backup`, and remove only
repository-managed links. For troubleshooting, rerun the dry-run command first, inspect the final
installer report for skipped/failed/manual items, then use the relevant module README below.

### Installer releases

The first stable installer release is `v1.0.0`, representing the merged PR #49 installer behavior.
Future installer UX/UI redesign work should use a later version unless the active release spec is
changed before publication.

Release assets are published through `.github/workflows/release-installer.yml` when a `v*` tag is
pushed:

- `dotfiles-installer-darwin-arm64`
- `dotfiles-installer-darwin-amd64`
- `checksums.txt`

The workflow also publishes `Formula/dotfiles-installer.rb` to `aogallo/homebrew-tap` when
`HOMEBREW_TAP_TOKEN` is configured, so `brew install aogallo/tap/dotfiles-installer` picks up the
new version.

See `installer/README.md` for the manual release playbook, automated release behavior, and
post-publish verification checklist.

## Keyboard

### Iris Keyboard

The shared VIA configuration for the Iris Rev. 5 keyboard lives in
`keyboard/iris_rev__5.json`. See `keyboard/README.md` for validation and rollback guidance.

#### Remapping each key

I use `Via Configurator App`, you can follow this [Via Usage Guide](https://www.usevia.app/)
Also review the Via documentation [Via web site](https://docs.keeb.io/via)

### Hombebrew

Install Hombebrew execute this command

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

For more information about Hombebrew you can visit this [web-site](https://brew.sh/)

## Font

The shared Ghostty baseline uses `IosevkaTerm NF`, installed automatically by the installer through
Homebrew (`brew install --cask font-iosevka-term-nerd-font`). If you prefer another font, override
`font-family` in a local Ghostty config file.

## iTerm2

Click [here](https://iterm2.com/) to read the documenation about `iterm2`

**NOTE**: change the key maps to `Natural Text Editing`

Go to Preferences -> Profile -> Keys -> Key Mappings

Click in `Presets` and choose `Natural Text Editing`

**Configure the font in iTerm2**

Go to Preferences -> Profile -> Text -> Font

Choose the `JetBrainsMono Nerd Font Mono` font and active the `Use ligatures` option.

## Ghostty

The repo's terminal is Ghostty (`brew install --cask ghostty`), managed together with its config
and font in `ghostty/dependencies.tsv`. iTerm2 remains an optional alternative; choose
`JetBrainsMono Nerd Font Mono` with ligatures there if you use it.

## NVIM

![neovim_logo](https://github.com/user-attachments/assets/61f55e5d-e434-4f5e-b986-b0ed7fe11a3c)


Install nvim by brew

```bash
brew install nvim
```

For more information about Neovim you can visit this [neovim](https://neovim.io/)

This repository's Neovim configuration is documented in `nvim/README.md`. Use that file for
validation, dependency checks, linking, local overrides, and rollback guidance.

## Tmux

### Tmux installation

To install tmux go to Installation section in this <a target="_blank" href="https://github.com/tmux/tmux#welcome-to-tmux">tmux repository</a>

This repository's tmux configuration is documented in `Tmux/README.md`. Use that file for
TPM setup, activation, reload, plugin behavior, validation, and rollback guidance.

## Create a symbolic link

See `nvim/README.md` for the safe Neovim linking workflow. It documents the dry-run path and
refuses to overwrite unmanaged local configuration by default.

## Zsh

The repository-managed zsh configuration lives in `zsh/`. It includes Oh My Zsh and Powerlevel10k's lean preset (`config/p10k-lean.zsh`), installed together with the zsh dependencies by `setup/bootstrap-zsh-deps.sh --install` (and by the guided installer after confirmation). See `zsh/README.md` for dependency validation, local-only override boundaries, and safe-linking/recovery guidance.

## Install Stylua formatter

This is the repository with all information about StyLua: [Stylua](https://github.com/JohnnyMorganz/StyLua)

To install Stylua with Homebew, run the following:

```bash
brew install stylua
```

[ripgrep](https://github.com/BurntSushi/ripgrep)

## Csharp language

Installing the lsp and formatter

```bash
dotnet tool install --global csharp-ls &&
dotnet tool install csharpier -g
```

## Images in Neovim

I use `snacks/image` so the following are the requirements:

- Install ImageMagick

### Mac OS X

```bash
brew install imagemagick
```

```bash
brew install ghostscript
```
