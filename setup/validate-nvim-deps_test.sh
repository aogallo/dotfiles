#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-nvim-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-nvim-deps-test-XXXXXX")"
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

MANIFEST="$TEST_ROOT/dependencies.tsv"
cat >"$MANIFEST" <<'EOF'
# name|executable|required|source|install_hint|used_by
Neovim|nvim|yes|homebrew|brew install neovim|init.lua
Node.js|node|yes|homebrew|brew install node|LSP
Rust toolchain|cargo|yes|homebrew|brew install rust|blink.lua
GitHub CLI|gh|yes|homebrew|brew install gh|github.lua
Fuzzy finder|fzf|yes|homebrew|brew install fzf|fzf-lua.lua
Lazygit|lazygit|yes|homebrew|brew install lazygit|editor.lua
OpenCode|opencode|yes|homebrew|brew install opencode|opencode.json
VTSLS|vtsls|yes|mason|Mason package vtsls|vtsls.lua
Optional|optional-tool|no|homebrew|brew install optional-tool|optional
Ty|ty|no|curl|Use the installer at https://astral.sh/ty|nvim/lsp/ty.lua
EOF

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"

# GitHub-hosted runners include Node.js in PATH. Use an isolated PATH so this
# test consistently simulates a clean machine with no system dependencies.
preflight="$(HOME="$TEST_ROOT/home" MASON="$TEST_ROOT/mason" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --preflight "$MANIFEST")"
assert_contains "$preflight" 'pending  Neovim' 'preflight Homebrew dependency'
assert_contains "$preflight" 'pending  Node.js' 'preflight Node dependency'
assert_contains "$preflight" 'pending  VTSLS' 'preflight Mason dependency'
assert_contains "$preflight" '0 required missing' 'preflight must not fail installable dependencies'

post_status=0
post_output="$(HOME="$TEST_ROOT/home" MASON="$TEST_ROOT/mason" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" --post-install "$MANIFEST" 2>&1)" || post_status=$?
[[ "$post_status" -eq 1 ]] || fail "post-install should fail for missing required system tools"
assert_contains "$post_output" 'missing  Neovim' 'post-install required dependency'
assert_contains "$post_output" 'missing  Node.js' 'post-install Node dependency'
assert_contains "$post_output" 'missing  Rust toolchain' 'post-install cargo dependency'
assert_contains "$post_output" 'missing  GitHub CLI' 'post-install gh dependency'
assert_contains "$post_output" 'missing  Fuzzy finder' 'post-install fzf dependency'
assert_contains "$post_output" 'missing  Lazygit' 'post-install lazygit dependency'
assert_contains "$post_output" 'missing  OpenCode' 'post-install opencode dependency'
assert_contains "$post_output" 'pending  VTSLS' 'post-install Mason remains pending'
assert_contains "$preflight" 'manual   Ty (ty) [manual/external, non-blocking]' 'manual/external bucket is reported separately'
assert_contains "$preflight" 'Categories: mason=1 installable=8 manual=1' 'three-bucket classification summary'
assert_contains "$preflight" 'Use the installer at https://astral.sh/ty' 'manual install hint is preserved'

printf 'ok - validate-nvim-deps tests passed\n'
