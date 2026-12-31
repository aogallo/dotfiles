#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-tmux-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-tmux-deps-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT
export TEST_ROOT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1" needle="$2" label="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected '$needle' in output"
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/bin"
BASH_BIN="$(command -v bash)"
for tool in dirname uname id mkdir chmod; do
  ln -s "$(command -v "$tool")" "$TEST_ROOT/bin/$tool"
done
ln -s "$BASH_BIN" "$TEST_ROOT/bin/bash"
cat >"$TEST_ROOT/bin/sudo" <<'SUDOEOF'
#!/bin/sh
printf 'unexpected sudo execution during dry-run\n' >&2
exit 99
SUDOEOF
chmod +x "$TEST_ROOT/bin/sudo"

MANIFEST="$TEST_ROOT/dependencies.tsv"
printf 'tmux|tmux|yes|homebrew|brew install tmux|Terminal multiplexer\n' >"$MANIFEST"

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
if [ "$1" = "install" ]; then
  printf '%s\n' "$*" >>"$TEST_ROOT/brew.log"
  printf '#!/bin/sh\nexit 0\n' >"$TEST_ROOT/bin/tmux"
  chmod +x "$TEST_ROOT/bin/tmux"
fi
exit 0
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

macos_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_dry_run" 'dry-run  brew install tmux' 'macOS dry-run plans brew install tmux'
assert_contains "$macos_dry_run" '1 planned' 'dry-run counts tmux as planned'
[[ ! -e "$TEST_ROOT/brew.log" ]] || fail 'dry-run must not invoke brew'

linux_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Linux "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get install -y tmux' 'Linux dry-run plans APT install'
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get update' 'Linux dry-run plans APT update'

macos_install="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$macos_install" 'run      brew install tmux' 'install invokes brew'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install tmux' 'brew invoked for tmux'

present="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$present" 'ok       tmux (tmux)' 'installed tmux is detected'
assert_contains "$present" '1 present, 0 planned' 'no install planned when tmux is present'

rm -f "$TEST_ROOT/bin/tmux" "$TEST_ROOT/bin/brew"
mkdir -p "$TEST_ROOT/empty-bin"
ln -s "$(command -v dirname)" "$TEST_ROOT/empty-bin/dirname"
status=0
missing_brew="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/empty-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST" 2>&1)" || status=$?
[[ "$status" -eq 1 ]] || fail 'install without Homebrew should fail'
assert_contains "$missing_brew" 'failed   Homebrew is required' 'missing Homebrew is reported as a failure'

printf 'ok - bootstrap-tmux-deps tests passed\n'
