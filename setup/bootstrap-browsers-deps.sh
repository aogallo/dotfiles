#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/detect.sh
source "${DOTFILES_DETECT_LIB:-$SCRIPT_DIR/lib/detect.sh}"
MANIFEST="$ROOT_DIR/browsers/dependencies.tsv"
DRY_RUN=1

usage() {
  cat <<'EOF'
Usage: setup/bootstrap-browsers-deps.sh [--dry-run] [--install] [--manifest path]

Reads browsers/dependencies.tsv and installs supported missing required browsers only when
--install is set. On macOS, Google Chrome and Brave Browser are installed through their
Homebrew casks; Linux installation remains manual guidance.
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
  local kind cask
  kind="$(detect_kind_for "$name" "$executable")"
  cask="$(detect_cask_for "$name" || true)"
  detect_dependency "$name" "$executable" "$kind" "$cask"
}

cask_for() {
  case "$1" in
    Google\ Chrome)
      printf 'google-chrome'
      ;;
    Brave\ Browser)
      printf 'brave-browser'
      ;;
    *)
      return 1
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

printf 'Browser dependency bootstrap\n'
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

  if has_dependency "$name" "$executable"; then
    already_present=$((already_present + 1))
    detect_status_line ok "$name" "$executable"
    continue
  fi

  if [[ "$required" != 'yes' ]]; then
    skipped_optional=$((skipped_optional + 1))
    detect_status_line skip "$name" "$executable" ' [optional]'
    continue
  fi

  planned=$((planned + 1))
  os="${BOOTSTRAP_UNAME_S:-$(uname -s)}"
  cask=""
  cask="$(cask_for "$name")" || cask=""

  if [[ "$os" != "Darwin" || -z "$cask" ]]; then
    manual=$((manual + 1))
    printf 'manual   %s: %s\n' "$name" "$install_hint"
    continue
  fi

  if [[ "$DRY_RUN" -eq 0 ]] && ! command -v brew >/dev/null 2>&1; then
    failed=$((failed + 1))
    printf 'failed   Homebrew is required to install %s\n' "$name" >&2
    continue
  fi

  if run_or_print brew install --cask "$cask"; then
    if [[ "$DRY_RUN" -eq 0 ]] && ! has_dependency "$name" "$executable"; then
      manual=$((manual + 1))
      printf 'manual   %s: installed but still not detected; check %s\n' "$name" "$executable"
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
