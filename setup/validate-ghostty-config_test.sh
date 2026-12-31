#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-ghostty-config.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-ghostty-config-test-XXXXXX")"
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
    printf 'not ok - %s: expected output to contain %s\n' "$label" "$needle" >&2
    printf '%s\n' '--- actual output ---' "$haystack" >&2
    exit 1
  fi
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin" "$TEST_ROOT/Apps"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v grep)" "$TEST_ROOT/bin/grep"

detect_env=(
  "HOME=$TEST_ROOT/home"
  "PATH=$TEST_ROOT/bin"
  "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps"
  "DOTFILES_DETECT_FONT_DIRS=$TEST_ROOT/fonts"
  "DOTFILES_DETECT_MDFIND="
  "DOTFILES_DETECT_OSASCRIPT="
)

missing_status=0
missing_output="$(env "${detect_env[@]}" "$BASH_BIN" "$SCRIPT" 2>&1)" || missing_status=$?
[[ "$missing_status" -eq 1 ]] || fail 'validation should fail when required Ghostty.app is missing'
assert_contains "$missing_output" 'missing  Ghostty.app (/Applications/Ghostty.app) [required]' 'required Ghostty.app is reported'
assert_contains "$missing_output" 'missing  IosevkaTerm NF (IosevkaTerm NF) [required]' 'required IosevkaTerm NF is reported'

mkdir -p "$TEST_ROOT/home/Applications/Ghostty.app" "$TEST_ROOT/home/Library/Fonts"
: >"$TEST_ROOT/home/Library/Fonts/IosevkaTermNerdFont-Regular.ttf"

present_output="$(env "${detect_env[@]}" "$BASH_BIN" "$SCRIPT")"
assert_contains "$present_output" 'ok       Ghostty.app (/Applications/Ghostty.app)' 'installed Ghostty.app in $HOME/Applications is detected'
assert_contains "$present_output" 'ok       IosevkaTerm NF (IosevkaTerm NF)' 'font in ~/Library/Fonts is detected'
assert_contains "$present_output" 'ok       managed config quits after last window closes' 'quit-after-last-window-closed is enforced'
assert_contains "$present_output" '0 required missing' 'required dependencies are satisfied'
assert_contains "$present_output" '0 validation failures' 'no validation failures'

rm -rf "$TEST_ROOT/home/Applications/Ghostty.app" "$TEST_ROOT/home/Library/Fonts"
mkdir -p "$TEST_ROOT/Apps/Ghostty.app" "$TEST_ROOT/fonts"
: >"$TEST_ROOT/fonts/IosevkaTermNF-Regular.ttf"

alternate_output="$(env "${detect_env[@]}" "$BASH_BIN" "$SCRIPT")"
assert_contains "$alternate_output" 'ok       Ghostty.app (/Applications/Ghostty.app)' 'app in alternate applications root is detected'
assert_contains "$alternate_output" 'ok       IosevkaTerm NF (IosevkaTerm NF)' 'font in alternate font root is detected'
assert_contains "$alternate_output" '0 required missing' 'alternate roots satisfy required dependencies'

printf 'ok - validate-ghostty-config tests passed\n'
