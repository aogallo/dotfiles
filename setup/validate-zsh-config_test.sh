#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-zsh-config.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-zsh-config-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

# validate-zsh-config.sh runs `zsh -n` and sources .zshrc with zsh, so the
# validator itself cannot run on a machine without zsh (declared required in
# zsh/dependencies.tsv). Skip with an actionable message instead of failing on
# an empty `command -v zsh` symlink.
if ! command -v zsh >/dev/null 2>&1; then
  printf 'skip - validate-zsh-config tests require zsh on PATH (brew install zsh / sudo apt-get install zsh)\n'
  exit 0
fi

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  if [[ "$haystack" != *"$needle"* ]]; then
    printf 'not ok - %s: expected output to contain %s\n' "$label" "$needle" >&2
    printf '%s\n' '--- actual output ---' "$haystack" >&2
    exit 1
  fi
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v grep)" "$TEST_ROOT/bin/grep"
ln -s "$(command -v zsh)" "$TEST_ROOT/bin/zsh"
ln -s "$(command -v mv)" "$TEST_ROOT/bin/mv"
ln -s "$(command -v uname)" "$TEST_ROOT/bin/uname"

missing_status=0
missing_output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" 2>&1)" || missing_status=$?
[[ "$missing_status" -eq 1 ]] || fail 'validation should fail when required fzf is missing'
assert_contains "$missing_output" 'missing  fzf (fzf) [required]' 'required fzf is reported'

cat >"$TEST_ROOT/bin/fzf" <<'FZFEOF'
#!/bin/sh
exit 0
FZFEOF
chmod +x "$TEST_ROOT/bin/fzf"

present_output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$present_output" 'ok       fzf (fzf)' 'installed fzf is detected'
assert_contains "$present_output" '0 required missing' 'required zsh dependencies are satisfied'
assert_contains "$present_output" 'ok       repeated source keeps PATH stable' 'zshrc remains idempotent'

printf 'ok - validate-zsh-config tests passed\n'
