# Minimal zsh configuration managed by this dotfiles repo.
# Machine-specific values belong in ~/.zshenv.local and ~/.zshrc.local.

if [[ -n "${__DOTFILES_ZSHRC_LOADED:-}" ]]; then
  return 0
fi
__DOTFILES_ZSHRC_LOADED=1

zsh_path_prepend() {
  local entry="$1"
  [[ -n "$entry" && -d "$entry" ]] || return 0
  case ":$PATH:" in
    *":$entry:"*) ;;
    *) export PATH="$entry:$PATH" ;;
  esac
}

zsh_source_if_readable() {
  local file="$1"
  [[ -r "$file" ]] && source "$file"
}

zsh_resolve_editor() {
  local zshrc_path="${(%):-%x:A}"
  local resolver=""
  if [[ -n "$zshrc_path" ]]; then
    resolver="$(cd "$(dirname "$zshrc_path")/.." && pwd)/setup/resolve-editor.sh"
  fi
  if [[ -r "$resolver" ]]; then
    "$resolver"
    return
  fi
  # Fallback identical to setup/resolve-editor.sh (covered by the same test).
  if command -v nvim >/dev/null 2>&1; then
    printf 'nvim'
  else
    printf 'vim'
  fi
}

zsh_path_prepend "$HOME/.local/bin"
zsh_path_prepend "$HOME/.cargo/bin"

zsh_source_if_readable "$HOME/.zshenv.local"

# Homebrew (Apple Silicon or Intel macOS).
if [[ -z "${ZSH_SKIP_HOMEBREW_SHELLENV:-}" ]]; then
  if [[ -x "/opt/homebrew/bin/brew" ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x "/usr/local/bin/brew" ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  fi
fi

if [[ -z "${EDITOR:-}" ]]; then
  EDITOR="$(zsh_resolve_editor)"
fi
if [[ -z "${VISUAL:-}" ]]; then
  VISUAL="$(zsh_resolve_editor)"
fi
export EDITOR VISUAL

# Framework and prompt: Oh My Zsh with Powerlevel10k's upstream lean preset.
# Guarded so validation (ZSH_SKIP_OPTIONAL_INTEGRATIONS=1) and machines without
# Oh My Zsh keep native completion and a clean prompt.
if [[ -z "${ZSH_SKIP_OPTIONAL_INTEGRATIONS:-}" && -r "${ZSH:-$HOME/.oh-my-zsh}/oh-my-zsh.sh" ]]; then
  export ZSH="${ZSH:-$HOME/.oh-my-zsh}"
  export ZSH_CUSTOM="${ZSH_CUSTOM:-$ZSH/custom}"
  if (( ! ${+plugins} )); then
    plugins=()
  fi
  export ZSH_THEME="${ZSH_THEME:-powerlevel10k/powerlevel10k}"
  export POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD=true

  # Prefer a personal ~/.p10k.zsh when present; otherwise use the upstream lean preset.
  if [[ -r "$HOME/.p10k.zsh" ]]; then
    export POWERLEVEL9K_CONFIG_FILE="$HOME/.p10k.zsh"
  elif [[ -r "$ZSH_CUSTOM/themes/powerlevel10k/config/p10k-lean.zsh" ]]; then
    export POWERLEVEL9K_CONFIG_FILE="$ZSH_CUSTOM/themes/powerlevel10k/config/p10k-lean.zsh"
  fi

  zsh_source_if_readable "$ZSH/oh-my-zsh.sh"
else
  # Native completion (no third-party autocomplete plugin).
  autoload -Uz compinit
  compinit -C
fi

# History.
HISTFILE="${HISTFILE:-$HOME/.zsh_history}"
HISTSIZE=10000
SAVEHIST=10000
setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE

# Usable defaults.
setopt autocd interactivecomments
bindkey -e
# Ctrl+R remains unassigned (neither atuin nor incremental history search).
bindkey -r '^R'

# ls colors (BSD ls on macOS, GNU ls when available).
if command -v gls >/dev/null 2>&1; then
  alias ls='gls --color=auto'
elif [[ "$(uname -s)" == "Darwin" ]]; then
  alias ls='ls -G'
else
  alias ls='ls --color=auto'
fi
alias ll='ls -lh'
alias la='ls -lah'
alias lla='ls -al'

# Optional integrations (guarded). Only loaded when the tool is installed.
if [[ -z "${ZSH_SKIP_OPTIONAL_INTEGRATIONS:-}" ]]; then
  if command -v fzf >/dev/null 2>&1; then
    eval "$(fzf --zsh)"
  fi

  if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init zsh)"
  fi

  if command -v atuin >/dev/null 2>&1; then
    # Keep atuin's default order (most recent first); up arrow opens atuin.
    atuin_init="$(atuin init zsh --disable-ctrl-r 2>/dev/null || atuin init zsh)"
    eval "$atuin_init"
    bindkey '^[[A' atuin-up-search
    bindkey '^[OA' atuin-up-search
    bindkey -r '^R'
  fi

  if command -v carapace >/dev/null 2>&1; then
    export CARAPACE_BRIDGES="${CARAPACE_BRIDGES:-zsh,fish,bash,inshellisense}"
    zstyle ':completion:*' format $'\e[2;37mCompleting %d\e[m'
    source <(carapace _carapace)
  fi

  if [[ -r "$HOME/.nvm/nvm.sh" ]]; then
    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    source "$NVM_DIR/nvm.sh"
    zsh_source_if_readable "$NVM_DIR/bash_completion"
  fi
fi

zsh_source_if_readable "$HOME/.zshrc.local"
