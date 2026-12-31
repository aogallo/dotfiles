#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-browsers.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-browsers-test-XXXXXX")"
TEST_ROOT="$(cd "$TEST_ROOT" && pwd -P)"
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

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/setup/lib" "$TEST_ROOT/browsers" "$TEST_ROOT/Apps/Google Chrome.app" "$TEST_ROOT/Apps/Brave Browser.app" "$TEST_ROOT/bin"
ln -s "$(command -v bash)" "$TEST_ROOT/bin/bash"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v grep)" "$TEST_ROOT/bin/grep"
cp "$SCRIPT" "$TEST_ROOT/setup/validate-browsers.sh"
cp "$ROOT_DIR/setup/lib/detect.sh" "$TEST_ROOT/setup/lib/detect.sh"
printf 'Google Chrome|%s/Apps/Google Chrome.app|yes|homebrew|brew install --cask google-chrome|Primary browser\n' "$TEST_ROOT" >"$TEST_ROOT/browsers/dependencies.tsv"
printf 'Brave Browser|%s/Apps/Brave Browser.app|yes|homebrew|brew install --cask brave-browser|Privacy browser\n' "$TEST_ROOT" >>"$TEST_ROOT/browsers/dependencies.tsv"

detect_env=(
  "HOME=$TEST_ROOT/home"
  "PATH=$TEST_ROOT/bin"
  "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps"
  "DOTFILES_DETECT_MDFIND="
)

status=0
output="$(env "${detect_env[@]}" bash "$TEST_ROOT/setup/validate-browsers.sh")" || status=$?
[[ "$status" -eq 0 ]] || fail 'validation should pass when both browser apps are present'
assert_contains "$output" 'ok       Google Chrome' 'installed Chrome is detected'
assert_contains "$output" 'ok       Brave Browser' 'installed Brave is detected'
assert_contains "$output" '0 required missing, 0 optional missing, 0 validation failures' 'required browsers are satisfied'

rm -rf "$TEST_ROOT/Apps/Brave Browser.app"
status=0
output="$(env "${detect_env[@]}" bash "$TEST_ROOT/setup/validate-browsers.sh")" || status=$?
[[ "$status" -eq 1 ]] || fail 'validation should fail when a required browser is missing'
assert_contains "$output" 'missing  Brave Browser' 'missing Brave is reported'
assert_contains "$output" 'brew install --cask brave-browser' 'install hint is shown'

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
if [ "$1" = "list" ] && [ "$2" = "--cask" ] && [ "$3" = "brave-browser" ]; then
  exit 0
fi
exit 1
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

output="$(env "HOME=$TEST_ROOT/home" "PATH=$TEST_ROOT/bin:$PATH" "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps" "DOTFILES_DETECT_MDFIND=" bash "$TEST_ROOT/setup/validate-browsers.sh")"
assert_contains "$output" 'ok       Brave Browser' 'browser installed via Homebrew cask is detected'
assert_contains "$output" '0 required missing, 0 optional missing, 0 validation failures' 'cask detection satisfies required browsers'

printf 'ok - validate-browsers tests passed\n'
