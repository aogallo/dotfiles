#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-nvim-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-nvim-deps-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  if [[ "$haystack" != *"$needle"* ]]; then
    printf 'not ok - %s: expected output to contain %s\\n' "$label" "$needle" >&2
    printf '%s\\n' '--- actual output ---' "$haystack" >&2
    exit 1
  fi
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  [[ "$haystack" != *"$needle"* ]] || fail "$label: output unexpectedly contained '$needle'"
}

write_sudo() {
  cat >"$TEST_ROOT/bin/sudo" <<'SUDOEOF'
#!/bin/sh
printf 'unexpected sudo execution during dry-run\\n' >&2
exit 99
SUDOEOF
  chmod +x "$TEST_ROOT/bin/sudo"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
write_sudo

MANIFEST="$TEST_ROOT/dependencies.tsv"
cat >"$MANIFEST" <<'EOF'
# name|executable|required|source|install_hint|used_by
Neovim|nvim|yes|homebrew|brew install neovim|init.lua
Node.js|node|yes|homebrew|brew install node|LSP
VTSLS|vtsls|yes|mason|Mason package vtsls|vtsls.lua
EOF

macos_output="$(HOME="$TEST_ROOT/home" MASON="$TEST_ROOT/mason" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_output" 'brew install neovim' 'macOS installs Neovim with Homebrew'
assert_contains "$macos_output" 'brew install node' 'macOS installs Node.js with Homebrew'
assert_not_contains "$macos_output" 'apt-get install' 'macOS does not use APT'
assert_contains "$macos_output" 'pending  VTSLS' 'Mason packages are deferred'

linux_output="$(HOME="$TEST_ROOT/home" MASON="$TEST_ROOT/mason" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Linux "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_output" 'apt-get update' 'Linux refreshes APT package indexes'
assert_contains "$linux_output" 'apt-get install -y neovim' 'Linux maps Neovim to APT'
assert_contains "$linux_output" 'apt-get install -y nodejs' 'Linux maps Node.js to APT'
assert_not_contains "$linux_output" 'brew install' 'Linux does not use Homebrew'
assert_contains "$linux_output" 'pending  VTSLS' 'Linux also defers Mason packages'

printf 'ok - bootstrap-nvim-deps tests passed\n'
