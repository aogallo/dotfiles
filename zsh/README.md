# Zsh Configuration

Minimal, repository-managed zsh configuration for a clean restore.

## Managed Files

- `zsh/.zshrc` - portable interactive shell config (no oh-my-zsh, no p10k, no third-party autocomplete plugins).
- `zsh/.zshenv.example` - template for machine-specific environment values.
- `zsh/local.example.zsh` - template for personal aliases/toggles.
- `zsh/dependencies.tsv` - dependency manifest used by `setup/validate-zsh-config.sh`,
  `setup/bootstrap-zsh-deps.sh`, and the installer (`fzf` is required; the rest are optional).

## Design

- Native zsh completion (`compinit`) only. No `zsh-autocomplete` / `zsh-autosuggestions` / `zsh-syntax-highlighting`.
- No Powerlevel10k / oh-my-zsh (clean prompt; add your own later if you want).
- Guarded optional integrations: `fzf`, `zoxide`, `atuin`, `carapace`, `nvm` load only if installed.
- Homebrew shellenv is initialized when `brew` is present.

## Local-Only (not committed)

- `~/.zshenv.local` - environment variables and machine paths.
- `~/.zshrc.local` - personal aliases, project paths, behavior toggles.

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
