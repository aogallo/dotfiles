#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-lazygit-config.sh"
LINKER="$ROOT_DIR/setup/link-lazygit-config.sh"
BASH_BIN="$(command -v bash)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-lazygit-config-test-XXXXXX")"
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
for tool in bash date mkdir mv rm dirname grep; do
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
assert_contains "$output" "canonical notARepository is 'quit'" 'canonical notARepository is validated'
assert_contains "$output" 'canonical gui.showBottomLine is false' 'canonical showBottomLine is validated'
assert_contains "$output" 'canonical gui.screenMode is full' 'canonical screenMode is validated'
assert_contains "$output" 'canonical os.editPreset is nvim' 'canonical editPreset is validated'
assert_contains "$output" '0 failures' 'validation passes without managed active config'

HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$LINKER" --apply >/dev/null
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$output" 'active generated config uses resolved editor (vim)' 'coherent generated config passes'

TARGET="$TEST_ROOT/home/Library/Application Support/lazygit/config.yml"
printf '# managed by dotfiles-installer\nos:\n  editPreset: nvim\n' >"$TARGET"
status=0
output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'incoherent generated editor must fail validation'
assert_contains "$output" 'active generated config uses resolved editor (vim)' 'incoherent editor is reported'

printf 'ok - validate-lazygit-config tests passed\n'
