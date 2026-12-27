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

export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-nvim}"

zsh_path_prepend "$HOME/.local/bin"
zsh_path_prepend "$HOME/.cargo/bin"

zsh_source_if_readable "$HOME/.zshenv.local"

# Homebrew (Apple Silicon or Intel macOS).
if [[ -x "/opt/homebrew/bin/brew" ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x "/usr/local/bin/brew" ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

# Completion (native zsh). No third-party autocomplete plugin.
autoload -Uz compinit
compinit -C

# History.
HISTFILE="${HISTFILE:-$HOME/.zsh_history}"
HISTSIZE=10000
SAVEHIST=10000
setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE

# Usable defaults.
setopt autocd interactivecomments
bindkey -e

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

# Optional integrations (guarded). Only loaded when the tool is installed.
if [[ -z "${ZSH_SKIP_OPTIONAL_INTEGRATIONS:-}" ]]; then
  if command -v fzf >/dev/null 2>&1; then
    eval "$(fzf --zsh)"
  fi

  if command -v zoxide >/dev/null 2>&1; then
    eval "$(zoxide init zsh)"
  fi

  if command -v atuin >/dev/null 2>&1; then
    eval "$(atuin init zsh)"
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
