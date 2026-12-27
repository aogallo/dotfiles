#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/generate-homebrew-formula.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-formula-test-XXXXXX")"

cleanup() {
  rm -rf "$TEST_ROOT"
}
trap cleanup EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected output to contain '$needle'"
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  [[ "$haystack" != *"$needle"* ]] || fail "$label: output unexpectedly contained '$needle'"
}

ARM_SHA="1111111111111111111111111111111111111111111111111111111111111111"
AMD_SHA="2222222222222222222222222222222222222222222222222222222222222222"
cat >"$TEST_ROOT/checksums.txt" <<EOF
$ARM_SHA  dotfiles-installer-darwin-arm64
$AMD_SHA  dotfiles-installer-darwin-amd64
EOF

OUTPUT="$TEST_ROOT/dotfiles-installer.rb"
bash "$SCRIPT" --version v1.2.3 --checksums "$TEST_ROOT/checksums.txt" --output "$OUTPUT"
FORMULA="$(cat "$OUTPUT")"

assert_contains "$FORMULA" 'version "1.2.3"' 'version'
assert_contains "$FORMULA" "releases/download/v1.2.3/dotfiles-installer-darwin-arm64" 'arm64 url'
assert_contains "$FORMULA" "sha256 \"$ARM_SHA\"" 'arm64 sha256'
assert_contains "$FORMULA" "releases/download/v1.2.3/dotfiles-installer-darwin-amd64" 'amd64 url'
assert_contains "$FORMULA" "sha256 \"$AMD_SHA\"" 'amd64 sha256'
assert_not_contains "$FORMULA" '__VERSION__' 'no version placeholder'
assert_not_contains "$FORMULA" '__SHA256_' 'no sha placeholder'

if command -v ruby >/dev/null 2>&1; then
  ruby -c "$OUTPUT" >/dev/null || fail 'generated formula is not valid Ruby'
fi

if bash "$SCRIPT" --version v1.2.3 --checksums /nonexistent --output "$TEST_ROOT/unused.rb" >/dev/null 2>&1; then
  fail 'missing checksums should fail'
fi

cat >"$TEST_ROOT/partial-checksums.txt" <<EOF
$ARM_SHA  dotfiles-installer-darwin-arm64
EOF
if bash "$SCRIPT" --version v1.2.3 --checksums "$TEST_ROOT/partial-checksums.txt" --output "$TEST_ROOT/unused.rb" >/dev/null 2>&1; then
  fail 'missing amd64 asset checksum should fail'
fi

printf 'ok - generate-homebrew-formula tests passed\n'
