#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/link-git-config.sh"
BASH_BIN="$(command -v bash)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/link-git-config-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected '$needle' in output"
}

assert_not_contains() {
  local haystack="$1" needle="$2" label="$3"
  [[ "$haystack" != *"$needle"* ]] || fail "$label: unexpected '$needle' in output"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin" "$TEST_ROOT/nvim-bin" "$TEST_ROOT/vim-bin"
for tool in bash date mkdir mv rm dirname git grep; do
  ln -s "$(command -v "$tool")" "$TEST_ROOT/bin/$tool"
done
cat >"$TEST_ROOT/nvim-bin/nvim" <<'EOF'
#!/bin/sh
exit 0
EOF
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim"
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/vim-bin/vim"
chmod +x "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim" "$TEST_ROOT/vim-bin/vim"

SOURCE="$ROOT_DIR/git/gitconfig"
BEFORE="$(< "$SOURCE")"
TARGET="$TEST_ROOT/home/.gitconfig"

# Dry-run prints resolved editor and writes nothing.
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --dry-run)"
assert_contains "$output" 'Editor: nvim' 'dry-run resolves nvim'
assert_contains "$output" 'dry-run  generate' 'dry-run prints planned generation'
[[ ! -e "$TARGET" ]] || fail 'dry-run must not write the target'

# Applied run with nvim generates a managed target outside the repo.
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'run      generate' 'apply generates the target'
[[ "$(git config --file "$TARGET" --get core.editor)" == 'nvim' ]] || fail 'generated target should use nvim'
grep -Fxq '# managed by dotfiles-installer' "$TARGET" || fail 'generated target should be marked'
[[ "$(git config --file "$TARGET" --get user.email)" == 'allan.gallo.guerra@gmail.com' ]] || fail 'generated target should include git identity'
[[ "$(< "$SOURCE")" == "$BEFORE" ]] || fail 'canonical source must not be modified'

# Re-applying with the same editor is idempotent.
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'skip     generated target already up to date' 'apply is idempotent'

# Applied run without nvim regenerates the managed target with vim.
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply)"
assert_contains "$output" 'Editor: vim' 'apply resolves vim fallback'
[[ "$(git config --file "$TARGET" --get core.editor)" == 'vim' ]] || fail 'generated target should fall back to vim'

# --remove deletes only marked targets.
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove)"
assert_contains "$output" 'run      rm' 'remove deletes managed target'
[[ ! -e "$TARGET" ]] || fail 'remove must delete managed target'

# Unmanaged target requires --backup before --apply and is never deleted by --remove.
printf '[core]\n\teditor = nano\n' >"$TARGET"
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'apply over unmanaged target must fail without --backup'
assert_contains "$output" 'failed   rerun with --apply --backup' 'apply explains backup requirement'
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --remove 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'remove must refuse unmanaged target'
[[ -f "$TARGET" ]] || fail 'remove must preserve unmanaged target'

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --apply --backup)"
assert_contains "$output" 'backup   ' 'apply --backup protects prior config'
[[ "$(git config --file "$TARGET" --get core.editor)" == 'nvim' ]] || fail 'generated target should use nvim after backup'

printf 'ok - link-git-config tests passed\n'
