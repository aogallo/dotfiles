# Tmux Configuration

This directory contains the shared tmux configuration for the dotfiles repository.

## Purpose & Source of Truth

- `Tmux/tmux.conf` is the committed source of truth for shared tmux behavior.
- `Tmux/dependencies.tsv` declares `tmux` (`name|executable|required|source|install_hint|used_by`).
- `setup/bootstrap-tmux-deps.sh` is the source of truth for installing tmux with Homebrew on macOS (or APT on Linux); `setup/link-tmux-config.sh` is the source of truth for non-destructive activation of `~/.tmux.conf`.
- Machine-specific tmux settings belong in a local override, not in `Tmux/tmux.conf`.

## Prerequisites

- macOS with Homebrew (or Linux with APT and `sudo`) to install `tmux`.
- The installer confirms each action before delegating allowlisted scripts; `--dry-run` is the default everywhere.

## Quick Path

1. Preview and provision tmux:

   ```sh
   bash setup/bootstrap-tmux-deps.sh --dry-run
   bash setup/validate-tmux-config.sh
   ```

   With confirmation, the installer runs `setup/bootstrap-tmux-deps.sh --install`.

2. Preview your existing local config before replacing or linking anything:

   ```sh
   test -e ~/.tmux.conf && ls -l ~/.tmux.conf
   ```

3. Activate this config with the non-destructive linker:

   ```sh
   bash setup/link-tmux-config.sh --dry-run
   bash setup/link-tmux-config.sh --apply --backup   # only if an unmanaged ~/.tmux.conf exists
   ```

4. Reload tmux after activation:

   ```sh
   tmux source-file ~/.tmux.conf
   ```

5. Install TPM and plugins manually from inside tmux:

   ```sh
   git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm
   ```

   ```text
   prefix + I
   ```

## What This Config Does

| Area | Behavior |
|------|----------|
| Plugins | Uses TPM with sensible defaults, clipboard yank, Vim/tmux navigation, resurrect, tmux which-key, and tmuxifier. |
| Terminal color | Uses `tmux-256color` and true-color overrides. |
| Mouse and indexing | Enables mouse support and starts windows/panes at index 1. |
| Copy mode | Uses vi copy mode and sends `y` to `pbcopy` on macOS. |
| Pane workflow | Uses `prefix + v` for horizontal splits and `prefix + d` for vertical splits in the current path. |
| Navigation | Uses repeatable `prefix + h/j/k/l` pane movement and arrow-key resizing. |
| Reload | Uses `prefix + r` to reload `~/.tmux.conf` and show a confirmation message. |
| Scratch session | Uses `M-g` to toggle a `scratch` popup session from the current pane path. |

## Validation

```sh
bash setup/bootstrap-tmux-deps_test.sh
bash setup/validate-tmux-config_test.sh
bash setup/link-tmux-config_test.sh
bash setup/validate-tmux-config.sh
bash setup/link-tmux-config.sh --dry-run
```

After activation, use these checks inside tmux:

```sh
tmux source-file ~/.tmux.conf
tmux list-keys | grep 'source-file ~/.tmux.conf'
```

Confirm `prefix + r` reloads the config and `M-g` opens or hides the scratch popup.

## Recovery & Local Overrides

- `setup/link-tmux-config.sh --apply` refuses an unmanaged `~/.tmux.conf` unless `--backup` is passed; the prior file moves into `~/.dotfiles_backup/tmux/`.
- `setup/link-tmux-config.sh --remove` deletes only a symlink pointing at `Tmux/tmux.conf` in this repo.
- If activation causes problems, restore your previous `~/.tmux.conf` backup or run `--remove`. Repository rollback is a normal git revert of documentation or `Tmux/tmux.conf` changes.
- Keep shared behavior in `Tmux/tmux.conf`; keep machine-specific changes in your local tmux config or another ignored local file.
- After changing plugins, reload tmux and use TPM's install/update bindings from inside tmux.

## Manual-Only Boundaries

TPM clone/install/update (`prefix + I`), keyboard/VIA steps, and interactive tmux keypresses remain manual; the installer only installs tmux and previews/activates config after confirmation.
