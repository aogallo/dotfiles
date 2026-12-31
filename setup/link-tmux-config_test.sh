#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/link-tmux-config.sh"
SOURCE="$ROOT_DIR/Tmux/tmux.conf"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/link-tmux-config-test-XXXXXX")"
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
for tool in date mkdir mv rm dirname readlink ln; do
  ln -s "$(command -v "$tool")" "$TEST_ROOT/bin/$tool"
done
ln -s "$BASH_BIN" "$TEST_ROOT/bin/bash"
TARGET="$TEST_ROOT/home/.tmux.conf"

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --dry-run)"
assert_contains "$output" 'dry-run  ln -s' 'dry-run prints planned link'
[[ ! -e "$TARGET" ]] || fail 'dry-run must not link'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'run      ln -s' 'apply links config'
[[ "$(readlink "$TARGET")" == "$SOURCE" ]] || fail 'target should link to canonical tmux.conf'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'skip     active config already links to repository source' 'apply is idempotent'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove)"
assert_contains "$output" 'run      rm' 'remove deletes managed symlink'
[[ ! -L "$TARGET" ]] || fail 'remove must delete managed symlink'

printf '# existing user config\n' >"$TARGET"
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'apply over unmanaged config must fail without --backup'
assert_contains "$output" 'failed   rerun with --apply --backup' 'apply explains backup requirement'

status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'remove must refuse unmanaged config'
[[ -f "$TARGET" ]] || fail 'unmanaged config must be preserved'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply --backup)"
assert_contains "$output" 'backup   ' 'apply --backup protects prior config'
[[ "$(readlink "$TARGET")" == "$SOURCE" ]] || fail 'target should link after backup'

printf 'ok - link-tmux-config tests passed\n'
