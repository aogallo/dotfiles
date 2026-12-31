# Lazygit Configuration

Repository-managed lazygit settings, applied to the user's lazygit config by the dotfiles installer.

## Purpose & Source of Truth

- `lazygit/config.yml` is the canonical, versioned config (`notARepository: 'quit'`, `gui.showBottomLine: false`, `gui.screenMode: full`, `os.editPreset: nvim`, marked `# managed by dotfiles-installer`).
- `setup/link-lazygit-config.sh` is the source of truth for applying it. It generates the destination outside the repo, replacing only `os.editPreset` with `setup/resolve-editor.sh` (`nvim` if available, otherwise `vim`). It never modifies the tracked canonical file.
- `setup/resolve-editor.sh` is the single source of truth for editor resolution (shared with zsh and git).

## Prerequisites

- macOS destination: `~/Library/Application Support/lazygit/config.yml` (override `HOME` for isolated runs).
- `lazygit` itself is installed separately (Homebrew cask); this module manages its configuration only.

## Usage

```sh
bash setup/link-lazygit-config.sh --dry-run                 # default, prints resolved editor without writing
bash setup/link-lazygit-config.sh --apply --backup          # explicit backup if an unmanaged config exists
bash setup/link-lazygit-config.sh --remove                  # removes only a config marked managed by dotfiles-installer
```

The installer delegates these allowlisted commands after confirmation.

## Validation

```sh
bash setup/validate-lazygit-config.sh
bash setup/resolve-editor_test.sh
bash setup/link-lazygit-config_test.sh
```

## Local Overrides & Recovery

- Machine-specific lazygit settings belong in a separate local override, not in `lazygit/config.yml`.
- If `--apply` refuses an unmanaged destination, rerun with `--backup` to move the existing file into `~/.dotfiles_backup/lazygit/` before writing the generated config.
- `--remove` refuses to delete a destination without the `# managed by dotfiles-installer` marker.

## Manual-Only Boundaries

Installing/using lazygit interactively, TPM keybindings and VIA keyboard import remain manual.
