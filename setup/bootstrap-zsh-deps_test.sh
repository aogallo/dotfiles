#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-zsh-deps.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/bootstrap-zsh-deps-test-XXXXXX")"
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
cat >"$TEST_ROOT/bin/sudo" <<'SUDOEOF'
#!/bin/sh
printf 'unexpected sudo execution during dry-run\n' >&2
exit 99
SUDOEOF
chmod +x "$TEST_ROOT/bin/sudo"

MANIFEST="$TEST_ROOT/dependencies.tsv"
cat >"$MANIFEST" <<'EOF'
# name|executable|required|source|install_hint|used_by
zsh|zsh|yes|macos|Provided by macOS or install with Homebrew (brew install zsh)|Shell runtime
Fuzzy finder|fzf|yes|homebrew|brew install fzf|Fuzzy finder shell integration
zoxide|zoxide|no|homebrew|brew install zoxide|Optional directory jumping
nvm|nvm.sh|no|manual|Install nvm into ~/.nvm|Optional Node version management
EOF

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_ROOT/brew.log"
for tool in zsh fzf; do
  if [ "$1" = "install" ] && [ "$2" = "$tool" ]; then
    printf '#!/bin/sh\nexit 0\n' >"$TEST_ROOT/bin/$tool"
    chmod +x "$TEST_ROOT/bin/$tool"
  fi
done
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

macos_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_dry_run" 'dry-run  brew install zsh' 'macOS dry-run plans zsh'
assert_contains "$macos_dry_run" 'dry-run  brew install fzf' 'macOS dry-run plans fzf'
assert_contains "$macos_dry_run" 'skip     zoxide' 'optional zoxide remains skipped'
assert_contains "$macos_dry_run" 'skip     nvm' 'optional nvm remains skipped'
assert_contains "$macos_dry_run" '2 planned' 'dry-run plans both required tools'
[[ ! -e "$TEST_ROOT/brew.log" ]] || fail 'dry-run must not invoke brew'

linux_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Linux "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get install -y zsh' 'Linux plans zsh with APT'
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get install -y fzf' 'Linux plans fzf with APT'
assert_not_contains "$linux_dry_run" 'brew install' 'Linux does not run Homebrew'

macos_install="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$macos_install" 'run      brew install zsh' 'install runs brew for zsh'
assert_contains "$macos_install" 'run      brew install fzf' 'install runs brew for fzf'
assert_contains "$macos_install" '0 manual/unresolved, 0 failed' 'installed required tools are detected'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install zsh' 'brew invoked for zsh'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install fzf' 'brew invoked for fzf'

rm -f "$TEST_ROOT/bin/zsh" "$TEST_ROOT/bin/fzf"
mkdir -p "$TEST_ROOT/empty-bin"
ln -s "$(command -v dirname)" "$TEST_ROOT/empty-bin/dirname"
missing_brew_status=0
missing_brew="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/empty-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST" 2>&1)" || missing_brew_status=$?
[[ "$missing_brew_status" -eq 1 ]] || fail 'install without Homebrew should fail'
assert_contains "$missing_brew" 'failed   Homebrew is required' 'missing Homebrew is reported as a failure'

printf 'ok - bootstrap-zsh-deps tests passed\n'
