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

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/setup" "$TEST_ROOT/browsers" "$TEST_ROOT/Apps/Google Chrome.app" "$TEST_ROOT/Apps/Brave Browser.app"
cp "$SCRIPT" "$TEST_ROOT/setup/validate-browsers.sh"
printf 'Google Chrome|%s/Apps/Google Chrome.app|yes|homebrew|brew install --cask google-chrome|Primary browser\n' "$TEST_ROOT" >"$TEST_ROOT/browsers/dependencies.tsv"
printf 'Brave Browser|%s/Apps/Brave Browser.app|yes|homebrew|brew install --cask brave-browser|Privacy browser\n' "$TEST_ROOT" >>"$TEST_ROOT/browsers/dependencies.tsv"

status=0
output="$(HOME="$TEST_ROOT/home" bash "$TEST_ROOT/setup/validate-browsers.sh")" || status=$?
[[ "$status" -eq 0 ]] || fail 'validation should pass when both browser apps are present'
assert_contains "$output" 'ok       Google Chrome' 'installed Chrome is detected'
assert_contains "$output" 'ok       Brave Browser' 'installed Brave is detected'
assert_contains "$output" '0 required missing, 0 optional missing, 0 validation failures' 'required browsers are satisfied'

rm -rf "$TEST_ROOT/Apps/Brave Browser.app"
status=0
output="$(HOME="$TEST_ROOT/home" bash "$TEST_ROOT/setup/validate-browsers.sh")" || status=$?
[[ "$status" -eq 1 ]] || fail 'validation should fail when a required browser is missing'
assert_contains "$output" 'missing  Brave Browser' 'missing Brave is reported'
assert_contains "$output" 'brew install --cask brave-browser' 'install hint is shown'

printf 'ok - validate-browsers tests passed\n'
