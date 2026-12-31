#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-ghostty-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-ghostty-deps-test-XXXXXX")"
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

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"

  [[ "$haystack" != *"$needle"* ]] || fail "$label: output unexpectedly contained '$needle'"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v mkdir)" "$TEST_ROOT/bin/mkdir"
ln -s "$(command -v chmod)" "$TEST_ROOT/bin/chmod"

MANIFEST="$TEST_ROOT/dependencies.tsv"
printf 'Ghostty.app\t/Applications/Ghostty.app\tyes\tGhostty\tbrew install --cask ghostty\tTerminal application and config loader\n' >"$MANIFEST"
printf 'ghostty CLI\tghostty\tno\tGhostty\tExpose CLI on PATH\tOptional config smoke checks\n' >>"$MANIFEST"
printf 'IosevkaTerm NF\tIosevkaTerm NF\tyes\tNerd Fonts\tbrew install --cask font-iosevka-term-nerd-font\tShared font-family default\n' >>"$MANIFEST"

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
if [ "$1" = "install" ]; then
  printf '%s\n' "$*" >>"$TEST_ROOT/brew.log"
fi
if [ "$1" = "install" ] && [ "$2" = "--cask" ]; then
  case "$3" in
    ghostty)
      mkdir -p "$HOME/Applications/Ghostty.app"
      ;;
    font-iosevka-term-nerd-font)
      mkdir -p "$HOME/Library/Fonts"
      : >"$HOME/Library/Fonts/IosevkaTermNerdFont-Regular.ttf"
      ;;
  esac
fi
if [ "$1" = "list" ] && [ "$2" = "--cask" ]; then
  exit 1
fi
if [ "$1" = "--caskroom" ]; then
  printf '%s\n' "$TEST_ROOT/caskroom"
  exit 0
fi
exit 0
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

detect_env=(
  "HOME=$TEST_ROOT/home"
  "PATH=$TEST_ROOT/bin"
  "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps"
  "DOTFILES_DETECT_FONT_DIRS=$TEST_ROOT/fonts"
  "DOTFILES_DETECT_MDFIND="
  "DOTFILES_DETECT_OSASCRIPT="
)

macos_dry_run="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_dry_run" 'dry-run  brew install --cask ghostty' 'macOS dry-run plans Ghostty cask'
assert_contains "$macos_dry_run" 'dry-run  brew install --cask font-iosevka-term-nerd-font' 'macOS dry-run plans IosevkaTerm NF cask'
assert_contains "$macos_dry_run" 'skip     ghostty CLI' 'optional ghostty CLI remains skipped'
assert_contains "$macos_dry_run" '2 planned' 'dry-run plans both required casks'
[[ ! -e "$TEST_ROOT/brew.log" ]] || fail 'dry-run must not invoke brew'

linux_dry_run="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Linux "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_dry_run" 'manual   Ghostty.app' 'Linux reports Ghostty.app as manual'
assert_contains "$linux_dry_run" 'manual   IosevkaTerm NF' 'Linux reports IosevkaTerm NF as manual'
assert_not_contains "$linux_dry_run" 'apt-get' 'Linux does not claim unsupported APT cask installs'

macos_install="$(env "${detect_env[@]}" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$macos_install" 'run      brew install --cask ghostty' 'install runs Ghostty cask'
assert_contains "$macos_install" 'run      brew install --cask font-iosevka-term-nerd-font' 'install runs IosevkaTerm NF cask'
assert_contains "$macos_install" '0 manual/unresolved, 0 failed' 'installed required casks are detected'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install --cask ghostty' 'brew invoked for Ghostty'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install --cask font-iosevka-term-nerd-font' 'brew invoked for font'

# Remove the simulated installed app and font, and hide brew, to force a failure.
rm -rf "$TEST_ROOT/home/Applications/Ghostty.app" "$TEST_ROOT/home/Library/Fonts/IosevkaTermNerdFont-Regular.ttf"
mkdir -p "$TEST_ROOT/empty-bin"
ln -s "$(command -v dirname)" "$TEST_ROOT/empty-bin/dirname"
missing_brew_status=0
missing_brew="$(env "HOME=$TEST_ROOT/home" "PATH=$TEST_ROOT/empty-bin" "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps" "DOTFILES_DETECT_FONT_DIRS=$TEST_ROOT/fonts" "DOTFILES_DETECT_MDFIND=" "DOTFILES_DETECT_OSASCRIPT=" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST" 2>&1)" || missing_brew_status=$?
[[ "$missing_brew_status" -eq 1 ]] || fail 'install without Homebrew should fail'
assert_contains "$missing_brew" 'failed   Homebrew is required' 'missing Homebrew is reported as a failure'

# Non-standard caskroom font detection (outside ~/Library/Fonts).
rm -rf "$TEST_ROOT/home/Library/Fonts"
mkdir -p "$TEST_ROOT/caskroom/font-iosevka-term-nerd-font"
: >"$TEST_ROOT/caskroom/font-iosevka-term-nerd-font/IosevkaTermNF-Regular.ttf"
alternate_font="$(env "HOME=$TEST_ROOT/home" "PATH=$TEST_ROOT/bin" "DOTFILES_DETECT_APPLICATIONS_DIR=$TEST_ROOT/Apps" "DOTFILES_DETECT_FONT_DIRS=$TEST_ROOT/fonts" "DOTFILES_DETECT_MDFIND=" "DOTFILES_DETECT_OSASCRIPT=" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$alternate_font" 'ok       IosevkaTerm NF (IosevkaTerm NF)' 'font in Homebrew caskroom is detected'

printf 'ok - bootstrap-ghostty-deps tests passed\n'
