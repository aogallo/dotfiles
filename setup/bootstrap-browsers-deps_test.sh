#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-browsers-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-browsers-deps-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT
export TEST_ROOT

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

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
ln -s "$(command -v bash)" "$TEST_ROOT/bin/bash"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v mkdir)" "$TEST_ROOT/bin/mkdir"
ln -s "$(command -v chmod)" "$TEST_ROOT/bin/chmod"

MANIFEST="$TEST_ROOT/dependencies.tsv"
printf 'Google Chrome|%s/Apps/Google Chrome.app|yes|homebrew|brew install --cask google-chrome|Primary browser\n' "$TEST_ROOT" >"$MANIFEST"
printf 'Brave Browser|%s/Apps/Brave Browser.app|yes|homebrew|brew install --cask brave-browser|Privacy browser\n' "$TEST_ROOT" >>"$MANIFEST"

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
if [ "$1" = "install" ]; then
  printf '%s\n' "$*" >>"$TEST_ROOT/brew.log"
fi
if [ "$1" = "install" ] && [ "$2" = "--cask" ]; then
  case "$3" in
    google-chrome)
      mkdir -p "$TEST_ROOT/Apps/Google Chrome.app"
      ;;
    brave-browser)
      mkdir -p "$TEST_ROOT/Apps/Brave Browser.app"
      ;;
  esac
fi
if [ "$1" = "list" ] && [ "$2" = "--cask" ]; then
  exit 1
fi
exit 0
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

detect_env=(
  "HOME=$TEST_ROOT/home"
  "PATH=$TEST_ROOT/bin"
  "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps"
  "DOTFILES_DETECT_MDFIND="
)

macos_dry_run="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Darwin bash "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_dry_run" 'dry-run  brew install --cask google-chrome' 'macOS dry-run plans Chrome cask'
assert_contains "$macos_dry_run" 'dry-run  brew install --cask brave-browser' 'macOS dry-run plans Brave cask'
assert_contains "$macos_dry_run" '2 planned' 'dry-run plans both browsers'
[[ ! -e "$TEST_ROOT/brew.log" ]] || fail 'dry-run must not invoke brew'

linux_dry_run="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Linux bash "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_dry_run" 'manual   Google Chrome: brew install --cask google-chrome' 'Linux reports Chrome as manual'
assert_contains "$linux_dry_run" 'manual   Brave Browser: brew install --cask brave-browser' 'Linux reports Brave as manual'

macos_install="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Darwin bash "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$macos_install" 'run      brew install --cask google-chrome' 'install runs Chrome cask'
assert_contains "$macos_install" 'run      brew install --cask brave-browser' 'install runs Brave cask'
assert_contains "$macos_install" '0 manual/unresolved, 0 failed' 'installed browsers are detected'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install --cask google-chrome' 'brew invoked for Chrome'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install --cask brave-browser' 'brew invoked for Brave'

rm -rf "$TEST_ROOT/Apps"
mkdir -p "$TEST_ROOT/empty-bin"
ln -s "$(command -v bash)" "$TEST_ROOT/empty-bin/bash"
ln -s "$(command -v dirname)" "$TEST_ROOT/empty-bin/dirname"
missing_brew_status=0
missing_brew="$(env "HOME=$TEST_ROOT/home" "PATH=$TEST_ROOT/empty-bin" "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps" "DOTFILES_DETECT_MDFIND=" BOOTSTRAP_UNAME_S=Darwin bash "$SCRIPT" --install --manifest "$MANIFEST" 2>&1)" || missing_brew_status=$?
[[ "$missing_brew_status" -eq 1 ]] || fail 'install without Homebrew should fail'
assert_contains "$missing_brew" 'failed   Homebrew is required' 'missing Homebrew is reported as a failure'

printf 'ok - bootstrap-browsers-deps tests passed\n'
