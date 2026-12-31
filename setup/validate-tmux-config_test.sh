#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-tmux-config.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-tmux-config-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected '$needle' in output"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"

status=0
missing="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'validation should fail when tmux is missing'
assert_contains "$missing" 'missing  tmux (tmux) [required]' 'required tmux is reported'
assert_contains "$missing" 'brew install tmux' 'install hint is shown'

cat >"$TEST_ROOT/bin/tmux" <<'EOF'
#!/bin/sh
if [ "$1" = "-V" ]; then
  printf 'tmux 3.11\n'
fi
exit 0
EOF
chmod +x "$TEST_ROOT/bin/tmux"

present="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$present" 'ok       tmux (tmux)' 'installed tmux is detected'
assert_contains "$present" 'ok       required file Tmux/tmux.conf' 'canonical config is present'
assert_contains "$present" 'ok       required file Tmux/dependencies.tsv' 'manifest is present'
assert_contains "$present" '0 required missing, 0 validation failures' 'validation passes'

printf 'ok - validate-tmux-config tests passed\n'
