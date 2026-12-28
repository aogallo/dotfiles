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
  [[ "$1" == *"$2"* ]] || fail "$3: expected '$2'"
}

MANIFEST="$TEST_ROOT/dependencies.tsv"
cat >"$MANIFEST" <<'EOF'
# name|executable|required|source|install_hint|used_by
Neovim|nvim|yes|homebrew|brew install neovim|init.lua
Node.js|node|yes|homebrew|brew install node|LSP
npm|npm|yes|homebrew|brew install node|Mason
VTSLS|vtsls|yes|mason|Mason package vtsls|vtsls.lua
EOF

macos_output="$(BOOTSTRAP_UNAME_S=Darwin "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_output" 'brew install neovim' 'macOS installs Neovim with Homebrew'
assert_contains "$macos_output" 'brew install node' 'macOS installs Node.js with Homebrew'
assert_contains "$macos_output" 'pending  VTSLS' 'Mason packages are deferred'

linux_output="$(BOOTSTRAP_UNAME_S=Linux "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_output" 'apt-get install -y neovim' 'Linux maps Neovim to APT'
assert_contains "$linux_output" 'apt-get install -y nodejs' 'Linux maps Node.js to APT'
assert_contains "$linux_output" 'apt-get install -y npm' 'Linux maps npm to APT'
assert_contains "$linux_output" 'pending  VTSLS' 'Linux also defers Mason packages'

printf 'ok - bootstrap-nvim-deps tests passed\n'
