#!/usr/bin/env bash
# Shared detection probes for repository setup scripts.
#
# Sourced (not executed) by setup/validate-* and setup/bootstrap-* scripts.
# Every probe returns 0 with DETECT_EVIDENCE set when found, or 1 otherwise.
# The following environment variables provide test isolation without changing
# production defaults:
#   DOTFILES_DETECT_APPLICATIONS_DIR  override /Applications
#   DOTFILES_DETECT_FONT_DIRS         colon-separated override font roots
#   DOTFILES_DETECT_MDFIND            override /usr/bin/mdfind
#   DOTFILES_DETECT_OSASCRIPT         override /usr/bin/osascript

detect_cask_for() {
  case "$1" in
    Ghostty.app) printf 'ghostty' ;;
    "IosevkaTerm NF") printf 'font-iosevka-term-nerd-font' ;;
    Google\ Chrome) printf 'google-chrome' ;;
    Brave\ Browser) printf 'brave-browser' ;;
    *) return 1 ;;
  esac
}

detect_kind_for() {
  local name="${1:-}" executable="${2:-}"
  case "$executable" in
    *.app)
      printf 'app'
      return
      ;;
  esac
  case "$name" in
    *.app) printf 'app' ;;
    "IosevkaTerm NF") printf 'font' ;;
    *) printf 'command' ;;
  esac
}

detect_status_line() {
  local status="$1" name="$2" executable="$3" suffix="${4:-}"
  printf '%-8s %s (%s)%s\n' "$status" "$name" "$executable" "$suffix"
}

detect_app() {
  local name="$1" executable="$2" cask="${3:-}"
  local app_name="${executable##*/}"
  [[ "$app_name" == *.app ]] || app_name="${name%.app}.app"

  local apps_root="${DOTFILES_DETECT_APPLICATIONS_DIR:-/Applications}"
  local -a candidates=("$apps_root/$app_name" "$HOME/Applications/$app_name")
  if [[ "$executable" == /Applications/* ]]; then
    candidates+=("$apps_root/${executable##*/}")
  elif [[ "$executable" == /* ]]; then
    candidates+=("$executable")
    if [[ "$executable" == *.app ]]; then
      candidates+=("$apps_root/${executable##*/}")
    fi
  fi

  local candidate
  for candidate in "${candidates[@]}"; do
    if [[ -d "$candidate" ]]; then
      DETECT_EVIDENCE="$candidate"
      return 0
    fi
  done

  if command -v brew >/dev/null 2>&1 && [[ -n "$cask" ]]; then
    if brew list --cask "$cask" >/dev/null 2>&1; then
      DETECT_EVIDENCE="brew list --cask $cask"
      return 0
    fi
  fi

  local mdfind_bin="${DOTFILES_DETECT_MDFIND-/usr/bin/mdfind}"
  if [[ -n "$mdfind_bin" && -x "$mdfind_bin" ]]; then
    local query="kMDItemKind == 'Application' && kMDItemFSName == '$app_name'"
    if "$mdfind_bin" "$query" 2>/dev/null | grep -q .; then
      DETECT_EVIDENCE="mdfind: $app_name"
      return 0
    fi
  fi

  DETECT_EVIDENCE=""
  return 1
}

detect_font() {
  local name="$1" executable="$2" cask="${3:-}"
  local -a patterns=()
  case "$name" in
    "IosevkaTerm NF") patterns=(IosevkaTermNerdFont IosevkaTermNF IosevkaTerm Iosevka) ;;
    *) patterns=("${executable%% *}" "$executable") ;;
  esac

  local -a dirs=()
  if [[ -n "${DOTFILES_DETECT_FONT_DIRS:-}" ]]; then
    IFS=':' read -r -a dirs <<<"$DOTFILES_DETECT_FONT_DIRS"
  fi
  dirs+=("$HOME/Library/Fonts" "/Library/Fonts")
  if command -v brew >/dev/null 2>&1 && [[ -n "$cask" ]]; then
    local caskroom
    caskroom="$(brew --caskroom 2>/dev/null || true)"
    if [[ -n "$caskroom" ]]; then
      dirs+=("$caskroom/$cask")
    fi
  fi

  local previous_nocasematch=0
  shopt -q nocasematch && previous_nocasematch=1
  shopt -s nocasematch

  local dir candidate pattern matched=1
  for dir in "${dirs[@]}"; do
    [[ -d "$dir" ]] || continue
    for candidate in "$dir"/* "$dir"/*/*; do
      [[ -f "$candidate" ]] || continue
      for pattern in "${patterns[@]}"; do
        if [[ "$candidate" == *"$pattern"* ]]; then
          DETECT_EVIDENCE="$candidate"
          matched=0
          break 2
        fi
      done
    done
  done

  if [[ "$matched" -ne 0 ]]; then
    local osascript_bin="${DOTFILES_DETECT_OSASCRIPT-/usr/bin/osascript}"
    local needle="Iosevka"
    [[ "$name" == "IosevkaTerm NF" ]] || needle="${patterns[0]}"
    if [[ -x "$osascript_bin" ]] && \
      "$osascript_bin" -e 'tell application "Font Book" to get name of every font family' 2>/dev/null | grep -F "$needle" >/dev/null 2>&1; then
      DETECT_EVIDENCE="Font Book: $needle"
      matched=0
    fi
  fi

  if [[ "$previous_nocasematch" -eq 0 ]]; then
    shopt -u nocasematch
  fi
  DETECT_EVIDENCE="${DETECT_EVIDENCE:-}"
  return "$matched"
}

detect_dependency() {
  local name="$1" executable="$2" kind="$3" cask="${4:-}"
  DETECT_EVIDENCE=""
  case "$kind" in
    app) detect_app "$name" "$executable" "$cask" ;;
    font) detect_font "$name" "$executable" "$cask" ;;
    *) command -v "$executable" >/dev/null 2>&1 ;;
  esac
}
