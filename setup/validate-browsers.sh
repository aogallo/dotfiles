#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))

  if [[ -d "$executable" ]] || [[ -d "$HOME/Applications/${executable##*/}" ]]; then
    present=$((present + 1))
    printf 'ok       %s (%s)\n' "$name" "$executable"
    continue
  fi

  if [[ "$required" == 'yes' ]]; then
    required_missing=$((required_missing + 1))
    failures=$((failures + 1))
    printf 'missing  %s (%s) [required]\n         source: %s\n         used by: %s\n         install: %s\n' "$name" "$executable" "$source" "$used_by" "$install_hint"
  else
    optional_missing=$((optional_missing + 1))
    printf 'optional %s (%s) [missing, non-blocking]\n         install: %s\n' "$name" "$executable" "$install_hint"
  fi
done <"$MANIFEST"

printf '\nSummary: %d checked, %d present, %d required missing, %d optional missing, %d validation failures\n' \
  "$checked" "$present" "$required_missing" "$optional_missing" "$failures"

[[ "$failures" -eq 0 ]]
