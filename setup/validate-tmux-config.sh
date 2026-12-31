#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT_DIR/Tmux/dependencies.tsv"
CONFIG="$ROOT_DIR/Tmux/tmux.conf"
README="$ROOT_DIR/Tmux/README.md"

checked=0
missing_required=0
failed=0

printf 'Tmux configuration validation\n'
printf 'Managed config: %s\n' "${CONFIG#$ROOT_DIR/}"
printf 'Manifest: %s\n\n' "${MANIFEST#$ROOT_DIR/}"

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))
  if command -v "$executable" >/dev/null 2>&1; then
    printf 'ok       %s (%s)\n' "$name" "$executable"
  elif [[ "$required" == 'yes' ]]; then
    missing_required=$((missing_required + 1))
    printf 'missing  %s (%s) [required]\n' "$name" "$executable"
    printf '         source: %s\n' "$source"
    printf '         used by: %s\n' "$used_by"
    printf '         install: %s\n' "$install_hint"
  else
    printf 'optional %s (%s) [missing]\n' "$name" "$executable"
  fi
done <"$MANIFEST"

for file in "$CONFIG" "$MANIFEST" "$README"; do
  if [[ -f "$file" ]]; then
    printf 'ok       required file %s\n' "${file#$ROOT_DIR/}"
  else
    printf 'missing  required file %s\n' "${file#$ROOT_DIR/}" >&2
    failed=$((failed + 1))
  fi
done

if command -v tmux >/dev/null 2>&1; then
  if tmux -V >/dev/null 2>&1; then
    printf 'ok       tmux binary reports version\n'
  else
    printf 'failed   tmux binary did not report version\n' >&2
    failed=$((failed + 1))
  fi
fi

printf '\nSummary: %d dependencies checked, %d required missing, %d validation failures\n' \
  "$checked" "$missing_required" "$failed"

if [[ "$missing_required" -gt 0 || "$failed" -gt 0 ]]; then
  exit 1
fi

exit 0
