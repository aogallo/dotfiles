#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/detect.sh
source "${DOTFILES_DETECT_LIB:-$SCRIPT_DIR/lib/detect.sh}"
MANIFEST="$ROOT_DIR/browsers/dependencies.tsv"

printf 'Browser dependency validation\n'
printf 'Manifest: %s\n\n' "$MANIFEST"

if [[ ! -f "$MANIFEST" ]]; then
  printf 'failed  Missing dependency manifest: %s\n' "$MANIFEST" >&2
  exit 1
fi

checked=0
present=0
required_missing=0
optional_missing=0
failures=0

has_dependency() {
  local name="$1"
  local executable="$2"
  local kind cask
  kind="$(detect_kind_for "$name" "$executable")"
  cask="$(detect_cask_for "$name" || true)"
  detect_dependency "$name" "$executable" "$kind" "$cask"
}

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))

  if has_dependency "$name" "$executable"; then
    present=$((present + 1))
    detect_status_line ok "$name" "$executable"
    continue
  fi

  if [[ "$required" == 'yes' ]]; then
    required_missing=$((required_missing + 1))
    failures=$((failures + 1))
    detect_status_line missing "$name" "$executable" ' [required]'
    printf '         source: %s\n         used by: %s\n         install: %s\n' "$source" "$used_by" "$install_hint"
  else
    optional_missing=$((optional_missing + 1))
    detect_status_line optional "$name" "$executable" ' [missing, non-blocking]'
    printf '         install: %s\n' "$install_hint"
  fi
done <"$MANIFEST"

printf '\nSummary: %d checked, %d present, %d required missing, %d optional missing, %d validation failures\n' \
  "$checked" "$present" "$required_missing" "$optional_missing" "$failures"

[[ "$failures" -eq 0 ]]
