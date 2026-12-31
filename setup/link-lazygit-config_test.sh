#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/link-lazygit-config.sh"
BASH_BIN="$(command -v bash)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/link-lazygit-config-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected '$needle' in output"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin" "$TEST_ROOT/nvim-bin" "$TEST_ROOT/vim-bin"
for tool in bash date mkdir mv rm dirname; do
  ln -s "$(command -v "$tool")" "$TEST_ROOT/bin/$tool"
done
cat >"$TEST_ROOT/nvim-bin/nvim" <<'EOF'
#!/bin/sh
exit 0
EOF
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim"
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/vim-bin/vim"
chmod +x "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim" "$TEST_ROOT/vim-bin/vim"

SOURCE="$ROOT_DIR/lazygit/config.yml"
BEFORE="$(< "$SOURCE")"
TARGET="$TEST_ROOT/home/Library/Application Support/lazygit/config.yml"

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --dry-run)"
assert_contains "$output" 'Editor: nvim' 'dry-run resolves nvim'
assert_contains "$output" 'dry-run  generate' 'dry-run prints planned generation'
[[ ! -e "$TARGET" ]] || fail 'dry-run must not write the target'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'run      generate' 'apply generates the target'
grep -Eq '^[[:space:]]*editPreset: nvim[[:space:]]*$' "$TARGET" || fail 'generated target should use nvim'
grep -Fxq '# managed by dotfiles-installer' "$TARGET" || fail 'generated target should be marked'
grep -Eq "^notARepository: 'quit'" "$TARGET" || fail 'generated target should keep canonical settings'
[[ "$(< "$SOURCE")" == "$BEFORE" ]] || fail 'canonical source must not be modified'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'skip     generated target already up to date' 'apply is idempotent'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'Editor: vim' 'apply resolves vim fallback'
grep -Eq '^[[:space:]]*editPreset: vim[[:space:]]*$' "$TARGET" || fail 'generated target should fall back to vim'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove)"
assert_contains "$output" 'run      rm' 'remove deletes managed target'
[[ ! -e "$TARGET" ]] || fail 'remove must delete managed target'

mkdir -p "$(dirname "$TARGET")"
printf 'gui:\n  screenMode: half\n' >"$TARGET"
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'apply over unmanaged target must fail without --backup'
assert_contains "$output" 'failed   rerun with --apply --backup' 'apply explains backup requirement'
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'remove must refuse unmanaged target'
grep -Fq 'screenMode: half' "$TARGET" || fail 'remove must preserve unmanaged target'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply --backup)"
assert_contains "$output" 'backup   ' 'apply --backup protects prior config'
grep -Eq '^[[:space:]]*editPreset: nvim[[:space:]]*$' "$TARGET" || fail 'generated target should use nvim after backup'

printf 'ok - link-lazygit-config tests passed\n'
