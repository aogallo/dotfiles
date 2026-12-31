#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$(cd "${BASH_SOURCE[0]%/*}" && pwd)"
SOURCE="$ROOT_DIR/git/gitconfig"
README="$ROOT_DIR/git/README.md"
TARGET="$HOME/.gitconfig"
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

check_value() {
  local key="$1" expected="$2" actual
  if ! actual="$(git config --file "$SOURCE" --get "$key" 2>/dev/null)"; then
    record_failure "canonical gitconfig has no $key"
  elif [[ "$actual" != "$expected" ]]; then
    record_failure "canonical gitconfig $key is '$actual' (expected '$expected')"
  else
    record_ok "canonical gitconfig $key = $expected"
  fi
}

printf 'Git configuration validation\n'
printf 'Managed config: %s\n' "${SOURCE#$ROOT_DIR/}"
printf 'Active config: %s\n\n' "$TARGET"

if [[ ! -f "$SOURCE" ]]; then
  record_failure "missing canonical gitconfig: ${SOURCE#$ROOT_DIR/}"
elif [[ "$(< "$SOURCE")" != *"$MARKER"* ]]; then
  record_failure "canonical gitconfig is missing the managed marker"
else
  record_ok 'canonical gitconfig has managed marker'
fi

if [[ -f "$README" ]]; then
  record_ok 'git/README.md exists'
else
  record_failure 'missing git/README.md'
fi

if git config --file "$SOURCE" --list >/dev/null 2>&1; then
  record_ok 'canonical gitconfig parses as valid git config'
else
  record_failure 'canonical gitconfig does not parse as valid git config'
fi

if [[ -f "$SOURCE" ]]; then
  check_value 'core.editor' 'nvim'
  check_value 'init.defaultBranch' 'main'
  check_value 'merge.conflictstyle' 'zdiff3'
  check_value 'user.email' 'allan.gallo.guerra@gmail.com'
  check_value 'user.name' 'Allan Gallo'
fi

if grep -R -n -E '([A-Za-z_]*(TOKEN|SECRET|PASSWORD|PRIVATE_KEY)[A-Za-z_]*=|BEGIN (RSA|OPENSSH|EC) PRIVATE KEY|/Users/[A-Za-z0-9._-]+|/home/[A-Za-z0-9._-]+)' "$ROOT_DIR/git" >/dev/null 2>&1; then
  record_failure 'potential secret or private absolute path found under git/'
else
  record_ok 'shared git files avoid secrets and private absolute paths'
fi

if [[ -f "$TARGET" && ! -L "$TARGET" && "$(< "$TARGET")" == *"$MARKER"* ]]; then
  RESOLVED_EDITOR="$("$SCRIPT_DIR/resolve-editor.sh")"
  ACTIVE_EDITOR="$(git config --file "$TARGET" --get core.editor 2>/dev/null || true)"
  if [[ "$ACTIVE_EDITOR" == "$RESOLVED_EDITOR" ]]; then
    record_ok "active generated gitconfig uses resolved editor ($RESOLVED_EDITOR)"
  else
    record_failure "active generated gitconfig editor is '$ACTIVE_EDITOR' (expected '$RESOLVED_EDITOR')"
  fi
else
  printf 'skip     active ~/.gitconfig is not managed by this repository\n'
fi

printf '\nSummary: %d checks, %d failures\n' "$checks" "$failed"
[[ "$failed" -eq 0 ]]
