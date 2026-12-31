# Zsh Configuration

Portable, repository-managed zsh configuration with Oh My Zsh and Powerlevel10k (lean preset)
provisioned together with zsh dependencies.

## Managed Files

- `zsh/.zshrc` - portable interactive shell config; loads Oh My Zsh with `ZSH_THEME="powerlevel10k/powerlevel10k"` and selects Powerlevel10k's upstream `config/p10k-lean.zsh` preset when installed.
- `zsh/.zshenv.example` - template for machine-specific environment values.
- `zsh/local.example.zsh` - template for personal aliases/toggles.
- `zsh/dependencies.tsv` - dependency manifest used by `setup/validate-zsh-config.sh`,
  `setup/bootstrap-zsh-deps.sh`, and the installer (`zsh`, `oh-my-zsh`, `powerlevel10k`, `fzf`,
  `zoxide`, `atuin` are required; `carapace` and `nvm` are optional).

## Design

- Oh My Zsh provides the framework and theme loader; Powerlevel10k uses the **lean** style from
  its upstream `config/p10k-lean.zsh` preset (not the interactive `p10k configure` wizard,
  which stays disabled with `POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true`).
- No third-party autocomplete plugins; native zsh completion (`compinit`) is used when Oh My Zsh
  is absent or `ZSH_SKIP_OPTIONAL_INTEGRATIONS=1` is set.
- Guarded optional integrations: `fzf`, `zoxide`, `atuin`, `carapace`, `nvm` load only if installed.
- Homebrew shellenv is initialized when `brew` is present, and `EDITOR`/`VISUAL` resolve via
  `setup/resolve-editor.sh`.
- Ctrl+R remains unassigned; up arrow opens atuin when installed.

## Prerequisites and Provisioning

`setup/bootstrap-zsh-deps.sh --install` installs the required dependencies in one confirmed run:

- macOS: `zsh`, `fzf`, `zoxide`, `atuin` via Homebrew.
- Oh My Zsh: official installer with `RUNZSH=no CHSH=no KEEP_ZSHRC=yes`, so it does not switch
  your login shell, start a shell mid-run, or overwrite an existing `~/.zshrc`.
- Powerlevel10k: `git clone --depth=1 https://github.com/romkatv/powerlevel10k.git` into
  `${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k`, which contains the lean preset.
- Also ensures `~/dev/projects` exists and registers it with `zoxide` when available.

The guided installer calls this same bootstrap after confirmation (`zsh-bootstrap-install`), so
installing zsh through the installer brings Oh My Zsh and the lean Powerlevel10k theme with it.
`--dry-run` only reports the planned actions.

## Directory Jumping and History (zoxide and atuin)

`zoxide` and `atuin` are required dependencies promoted in `zsh/dependencies.tsv`; zsh loads them
only when installed. No `pj` alias is defined — use zoxide directly:

- `z <fragment>` — jump to the best-matching frequent/recent directory.
- `zi` — interactive directory selection with fzf.
- `zoxide query -l` — list registered directories.
- `zoxide add "$HOME/dev/projects"` / `zoxide remove <path>` — register or remove a directory.
  `setup/bootstrap-zsh-deps.sh --install` creates `~/dev/projects` and registers it with zoxide when
  available; `--dry-run` only prints the planned commands.

Atuin keeps its default ordering (most recent first, last command at the top). The up arrow opens
atuin's history search (`atuin-up-search`) and Ctrl+R is explicitly unbound (`bindkey -r '^R'`),
so there is no conflicting incremental history binding. The alias `lla='ls -al'` is available in
the shared config.

## Local-Only (not committed)

- `~/.zshenv.local` - environment variables and machine paths (can also override `ZSH_THEME`
  or `plugins` before Oh My Zsh loads).
- `~/.zshrc.local` - personal aliases, project paths, behavior toggles.
- `~/.p10k.zsh` - optional personal Powerlevel10k configuration; when present it takes precedence
  over the upstream lean preset.

## Validate

```sh
./setup/validate-zsh-config.sh
bash setup/bootstrap-zsh-deps.sh --dry-run
bash setup/bootstrap-zsh-deps.sh --install   # explicit confirmation
```

## Apply Manually

```sh
ln -sfn /path/to/dotfiles/zsh/.zshrc ~/.zshrc
cp zsh/.zshenv.example ~/.zshenv.local   # then edit
cp zsh/local.example.zsh ~/.zshrc.local   # then edit
```

The installer can also link this config after confirmation (`Link repository zsh config`).
`setup/link-zsh-config.sh` defaults to dry-run, requires `--backup` to move an unmanaged active
`~/.zshrc`, and `--remove` only deletes symlinks pointing at this repo.

## Recovery and Manual-Only Boundaries

- Rerun the dry-run commands first; backups live under `~/.dotfiles_backup/zsh/`.
- Removing Oh My Zsh or Powerlevel10k manually (`~/.oh-my-zsh`) is a user action; `.zshrc`
  falls back to native completion and a plain prompt when they are absent.
- Changing the login shell (`chsh`) and macOS security approvals remain manual and are never
  performed by the bootstrap.
