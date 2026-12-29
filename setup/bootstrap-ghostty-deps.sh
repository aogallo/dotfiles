#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT_DIR/ghostty/dependencies.tsv"
DRY_RUN=1

usage() {
  cat <<'EOF'
Usage: setup/bootstrap-ghostty-deps.sh [--dry-run] [--install] [--manifest path]

Reads ghostty/dependencies.tsv and installs supported missing required dependencies only when
--install is set. On macOS, Ghostty.app and the IosevkaTerm Nerd Font are installed through
their Homebrew casks; the optional ghostty CLI remains a manual PATH decision.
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
  local name="$1"
  local executable="$2"

  case "$name" in
    Ghostty.app)
      [[ -d "$executable" ]] || [[ -d "$HOME/Applications/Ghostty.app" ]]
      ;;
    "IosevkaTerm NF")
      [[ -f "$HOME/Library/Fonts/IosevkaTermNerdFont-Regular.ttf" ]] || \
        [[ -f "$HOME/Library/Fonts/IosevkaTermNerdFont-Bold.ttf" ]] || \
        [[ -f "$HOME/Library/Fonts/IosevkaTermNF-Regular.ttf" ]] || \
        [[ -f "$HOME/Library/Fonts/Iosevka.ttc" ]] || \
        /usr/bin/osascript -e 'tell application "Font Book" to get name of every font family' 2>/dev/null | grep -F "Iosevka" >/dev/null 2>&1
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

install_dependency() {
  local name="$1"
  local executable="$2"
  local install_hint="$3"
  local os
  os="${BOOTSTRAP_UNAME_S:-$(uname -s)}"

  if [[ "$os" != "Darwin" ]]; then
    case "$name" in
      Ghostty.app)
        printf 'manual   %s: install Ghostty from https://ghostty.org/download on %s\n' "$name" "$os"
        ;;
      "IosevkaTerm NF")
        printf 'manual   %s: install IosevkaTerm Nerd Font from https://github.com/ryanoasis/nerd-fonts on %s\n' "$name" "$os"
        ;;
      *)
        printf 'manual   %s: %s\n' "$name" "$install_hint"
        ;;
    esac
    return 0
  fi

  if [[ "$DRY_RUN" -eq 0 ]] && ! command -v brew >/dev/null 2>&1; then
    printf 'failed   Homebrew is required to install %s\n' "$name" >&2
    return 1
  fi

  case "$name" in
    Ghostty.app)
      run_or_print brew install --cask ghostty
      ;;
    "IosevkaTerm NF")
      run_or_print brew install --cask font-iosevka-term-nerd-font
      ;;
    *)
      printf 'manual   %s: %s\n' "$name" "$install_hint"
      ;;
  esac
}

printf 'Ghostty dependency bootstrap\n'
printf 'Mode: %s\n' "$([[ "$DRY_RUN" -eq 1 ]] && printf dry-run || printf install)"
printf 'Manifest: %s\n\n' "$MANIFEST"

checked=0
already_present=0
planned=0
skipped_optional=0
manual=0
failed=0

while IFS=$'\t' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))

  if has_dependency "$name" "$executable"; then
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
  if install_dependency "$name" "$executable" "$install_hint"; then
    if [[ "$DRY_RUN" -eq 0 ]] && ! has_dependency "$name" "$executable"; then
      manual=$((manual + 1))
      printf 'manual   %s: installed but still not detected; check PATH or Font Book\n' "$name"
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
