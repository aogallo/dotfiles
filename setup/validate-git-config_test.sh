#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-git-config.sh"
LINKER="$ROOT_DIR/setup/link-git-config.sh"
BASH_BIN="$(command -v bash)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-git-config-test-XXXXXX")"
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

output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$output" 'canonical gitconfig core.editor = nvim' 'canonical editor is validated'
assert_contains "$output" 'canonical gitconfig user.email = allan.gallo.guerra@gmail.com' 'agreed identity is validated'
assert_contains "$output" '0 failures' 'validation passes without managed active config'

HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$LINKER" --apply >/dev/null
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$output" 'active generated gitconfig uses resolved editor (vim)' 'coherent generated config passes'

printf '[core]\n\teditor = nvim\n# managed by dotfiles-installer\n' >"$TEST_ROOT/home/.gitconfig"
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'incoherent generated editor must fail validation'
assert_contains "$output" "active generated gitconfig editor is 'nvim' (expected 'vim')" 'incoherent editor is reported'

printf 'ok - validate-git-config tests passed\n'
