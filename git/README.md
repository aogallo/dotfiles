# Git Configuration

Repository-managed git configuration, applied to `~/.gitconfig` by the dotfiles installer.

## Purpose & Source of Truth

- `git/gitconfig` is the canonical, versioned config (marked `# managed by dotfiles-installer`) with `[core] editor = nvim`, `[init] defaultBranch = main`, `[merge] conflictstyle = zdiff3`, and the agreed identity `[user] email`/`name`.
- `setup/link-git-config.sh` is the source of truth for applying it. It generates `~/.gitconfig` outside the repo, replacing only `core.editor` with `setup/resolve-editor.sh` (`nvim` if available, otherwise `vim`). It never modifies the tracked canonical file.
- `setup/resolve-editor.sh` is the single source of truth for editor resolution (shared with zsh and lazygit).

## Prerequisites

- `git` available on `PATH`.
- Destination `~/.gitconfig` (override `HOME` for isolated runs).

## Usage

```sh
bash setup/link-git-config.sh --dry-run                 # default, prints resolved editor without writing
bash setup/link-git-config.sh --apply --backup          # explicit backup if an unmanaged config exists
bash setup/link-git-config.sh --remove                  # removes only a config marked managed by dotfiles-installer
```

## Validation

```sh
bash setup/validate-git-config.sh
bash setup/resolve-editor_test.sh
bash setup/link-git-config_test.sh
git config --file git/gitconfig --list
```

## Local Overrides & Recovery

- Machine-specific git settings (SSH signing, credential helpers, worktree paths) belong in an ignored local override outside this repo, not in `git/gitconfig`.
- The only personal value committed here is the explicitly approved `[user] email`/`name` identity; no tokens, credentials or keys.
- If `--apply` refuses an unmanaged `~/.gitconfig`, rerun with `--backup` to move it into `~/.dotfiles_backup/git/` before writing.
- `--remove` refuses to delete a destination without the `# managed by dotfiles-installer` marker.

## Manual-Only Boundaries

GitHub SSH keys, account setup and Git identity changes beyond the agreed values remain manual; the installer never authenticates on the user's behalf.
