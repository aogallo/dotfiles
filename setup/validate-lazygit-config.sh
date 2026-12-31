#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "${BASH_SOURCE[0]%/*}" && pwd)"
SOURCE="$ROOT_DIR/lazygit/config.yml"
README="$ROOT_DIR/lazygit/README.md"
TARGET="$HOME/Library/Application Support/lazygit/config.yml"
MARKER='# managed by dotfiles-installer'
checks=0
failed=0

record_ok() {
  checks=$((checks + 1))
  printf 'ok       %s\n' "$1"
}

record_failure() {
  checks=$((checks + 1))
  failed=$((failed + 1))
  printf 'failed   %s\n' "$1" >&2
}

check_line() {
  local pattern="$1" label="$2" file="${3:-$SOURCE}"
  if grep -E -q "$pattern" "$file"; then
    record_ok "$label"
  else
    record_failure "$label (expected '$pattern')"
  fi
}

printf 'Lazygit configuration validation\n'
printf 'Managed config: %s\n' "${SOURCE#$ROOT_DIR/}"
printf 'Active config: %s\n\n' "$TARGET"

if [[ ! -f "$SOURCE" ]]; then
  record_failure "missing canonical config.yml: ${SOURCE#$ROOT_DIR/}"
  printf '\nSummary: %d checks, %d failures\n' "$checks" "$failed"
  exit 1
fi

if [[ "$(< "$SOURCE")" == *"$MARKER"* ]]; then
  record_ok 'canonical config.yml has managed marker'
else
  record_failure 'canonical config.yml is missing the managed marker'
fi

if [[ -f "$README" ]]; then
  record_ok 'lazygit/README.md exists'
else
  record_failure 'missing lazygit/README.md'
fi

if grep -n -v -E '^([[:space:]]*#.*|[[:space:]]*$|[[:space:]]*[A-Za-z0-9._-]+:[[:space:]]*.*)$' "$SOURCE" >/dev/null 2>&1; then
  record_failure 'canonical config.yml contains lines outside key: value YAML syntax'
else
  record_ok 'canonical config.yml uses key: value syntax'
fi

check_line "^notARepository: 'quit'[[:space:]]*\$" "canonical notARepository is 'quit'"
check_line '^[[:space:]]*showBottomLine: false[[:space:]]*$' 'canonical gui.showBottomLine is false'
check_line '^[[:space:]]*screenMode: full[[:space:]]*$' 'canonical gui.screenMode is full'
check_line '^[[:space:]]*editPreset: nvim[[:space:]]*$' 'canonical os.editPreset is nvim'

if grep -R -n -E '([A-Za-z_]*(TOKEN|SECRET|PASSWORD|PRIVATE_KEY)[A-Za-z_]*=|BEGIN (RSA|OPENSSH|EC) PRIVATE KEY|/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+)' "$ROOT_DIR/lazygit" >/dev/null 2>&1; then
  record_failure 'potential secret or private absolute path found under lazygit/'
else
  record_ok 'shared lazygit files avoid secrets and private absolute paths'
fi

if [[ -f "$TARGET" && ! -L "$TARGET" && "$(< "$TARGET")" == *"$MARKER"* ]]; then
  RESOLVED_EDITOR="$("$SCRIPT_DIR/resolve-editor.sh")"
  check_line "^[[:space:]]*editPreset: ${RESOLVED_EDITOR}[[:space:]]*\$" "active generated config uses resolved editor ($RESOLVED_EDITOR)" "$TARGET"
else
  printf 'skip     active lazygit config is not managed by this repository\n'
fi

printf '\nSummary: %d checks, %d failures\n' "$checks" "$failed"
[[ "$failed" -eq 0 ]]
