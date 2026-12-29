#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT_DIR/zsh/dependencies.tsv"
DRY_RUN=1

usage() {
  cat <<'EOF'
Usage: setup/bootstrap-zsh-deps.sh [--dry-run] [--install] [--manifest path]

Reads zsh/dependencies.tsv and installs supported missing required dependencies only when
--install is set. On macOS, zsh and fzf are provisioned with Homebrew; optional shell
integrations (zoxide, atuin, carapace, nvm) remain opt-in manual additions.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --install)
      DRY_RUN=0
      ;;
    --manifest)
      shift
      if [[ $# -eq 0 ]]; then
        printf 'Missing manifest path after --manifest\n' >&2
        exit 2
      fi
      MANIFEST="$1"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ ! -f "$MANIFEST" ]]; then
  printf 'Missing dependency manifest: %s\n' "$MANIFEST" >&2
  exit 2
fi

has_dependency() {
  local executable="$1"

  case "$executable" in
    *.sh|*.zsh)
      [[ -r "$HOME/.oh-my-zsh/$executable" ]] || \
        [[ -r "${HOMEBREW_PREFIX:-/opt/homebrew}/share/$executable" ]] || \
        [[ -r "/usr/local/share/$executable" ]]
      ;;
    nvm.sh)
      [[ -r "$HOME/.nvm/nvm.sh" ]]
      ;;
    *)
      command -v "$executable" >/dev/null 2>&1
      ;;
  esac
}

run_or_print() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'dry-run  %s\n' "$*"
  else
    printf 'run      %s\n' "$*"
    "$@"
  fi
}

install_linux_dependency() {
  local name="$1"
  local executable="$2"
  local package=""

  case "$executable" in
    zsh|fzf)
      package="$executable"
      ;;
    *)
      printf 'manual   %s: no supported APT mapping on Linux\n' "$name"
      return 0
      ;;
  esac

  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    run_or_print apt-get update
    run_or_print apt-get install -y "$package"
  elif command -v sudo >/dev/null 2>&1; then
    run_or_print sudo apt-get update
    run_or_print sudo apt-get install -y "$package"
  else
    printf 'manual   %s: install %s with APT using root or sudo\n' "$name" "$package"
  fi
}

install_dependency() {
  local name="$1"
  local executable="$2"
  local source="$3"
  local install_hint="$4"
  local os
  os="${BOOTSTRAP_UNAME_S:-$(uname -s)}"

  case "$source" in
    homebrew|macos)
      if [[ "$os" == "Darwin" ]]; then
        if [[ "$DRY_RUN" -eq 0 ]] && ! command -v brew >/dev/null 2>&1; then
          printf 'failed   Homebrew is required to install %s\n' "$name" >&2
          return 1
        fi
        run_or_print brew install "$executable"
      elif [[ "$os" == "Linux" ]]; then
        install_linux_dependency "$name" "$executable"
      else
        printf 'manual   %s: unsupported operating system %s\n' "$name" "$os"
      fi
      ;;
    *)
      printf 'manual   %s: %s\n' "$name" "$install_hint"
      ;;
  esac
}

printf 'Zsh dependency bootstrap\n'
printf 'Mode: %s\n' "$([[ "$DRY_RUN" -eq 1 ]] && printf dry-run || printf install)"
printf 'Manifest: %s\n\n' "$MANIFEST"

checked=0
already_present=0
planned=0
skipped_optional=0
manual=0
failed=0

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))

  if has_dependency "$executable"; then
    already_present=$((already_present + 1))
    printf 'ok       %s (%s)\n' "$name" "$executable"
    continue
  fi

  if [[ "$required" != 'yes' ]]; then
    skipped_optional=$((skipped_optional + 1))
    printf 'skip     %s (%s) [optional]\n' "$name" "$executable"
    continue
  fi

  planned=$((planned + 1))
  if install_dependency "$name" "$executable" "$source" "$install_hint"; then
    if [[ "$DRY_RUN" -eq 0 ]] && ! has_dependency "$executable"; then
      manual=$((manual + 1))
      printf 'manual   %s: installed but still not detected; check PATH\n' "$name"
    fi
  else
    failed=$((failed + 1))
  fi
done <"$MANIFEST"

printf '\nSummary: %d checked, %d present, %d planned, %d optional skipped, %d manual/unresolved, %d failed\n' \
  "$checked" "$already_present" "$planned" "$skipped_optional" "$manual" "$failed"

if [[ "$failed" -gt 0 ]]; then
  exit 1
fi

exit 0
