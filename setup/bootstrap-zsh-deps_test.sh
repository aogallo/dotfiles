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
zoxide|zoxide|yes|homebrew|brew install zoxide|Directory jumping integration (z, zi; no pj)
atuin|atuin|yes|homebrew|brew install atuin|Shell history integration
nvm|nvm.sh|no|manual|Install nvm into ~/.nvm|Optional Node version management
EOF

cat >"$TEST_ROOT/bin/brew" <<'BREWEOF'
#!/bin/sh
if [ "$1" = "install" ]; then
  printf '%s\n' "$*" >>"$TEST_ROOT/brew.log"
fi
for tool in zsh fzf zoxide atuin; do
  if [ "$1" = "install" ] && [ "$2" = "$tool" ]; then
    printf '#!/bin/sh\nexit 0\n' >"$TEST_ROOT/bin/$tool"
    chmod +x "$TEST_ROOT/bin/$tool"
  fi
done
BREWEOF
chmod +x "$TEST_ROOT/bin/brew"

cat >"$TEST_ROOT/bin/zoxide" <<'ZOXIDEEOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_ROOT/zoxide.log"
exit 0
ZOXIDEEOF
chmod +x "$TEST_ROOT/bin/zoxide"
rm -f "$TEST_ROOT/bin/zoxide"

macos_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$macos_dry_run" 'dry-run  brew install zsh' 'macOS dry-run plans zsh'
assert_contains "$macos_dry_run" 'dry-run  brew install fzf' 'macOS dry-run plans fzf'
assert_contains "$macos_dry_run" 'dry-run  brew install zoxide' 'macOS dry-run plans required zoxide'
assert_contains "$macos_dry_run" 'dry-run  brew install atuin' 'macOS dry-run plans required atuin'
assert_contains "$macos_dry_run" 'skip     nvm' 'optional nvm remains skipped'
assert_contains "$macos_dry_run" '4 planned' 'dry-run plans all four required tools'
assert_contains "$macos_dry_run" "dry-run  mkdir -p $TEST_ROOT/home/dev/projects" 'dry-run reports ~/dev/projects creation'
[[ ! -e "$TEST_ROOT/home/dev/projects" ]] || fail 'dry-run must not create ~/dev/projects'
[[ ! -e "$TEST_ROOT/brew.log" ]] || fail 'dry-run must not invoke brew'
[[ ! -e "$TEST_ROOT/zoxide.log" ]] || fail 'dry-run must not invoke zoxide'

linux_dry_run="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Linux "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$MANIFEST")"
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get install -y zsh' 'Linux plans zsh with APT'
assert_contains "$linux_dry_run" 'dry-run  sudo apt-get install -y fzf' 'Linux plans fzf with APT'
assert_not_contains "$linux_dry_run" 'brew install' 'Linux does not run Homebrew'

# Applied run: installs required tools, creates ~/dev/projects and registers it in zoxide.
macos_install="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$macos_install" 'run      brew install zsh' 'install runs brew for zsh'
assert_contains "$macos_install" 'run      brew install fzf' 'install runs brew for fzf'
assert_contains "$macos_install" 'run      brew install zoxide' 'install runs brew for zoxide'
assert_contains "$macos_install" 'run      brew install atuin' 'install runs brew for atuin'
assert_contains "$macos_install" "run      mkdir -p $TEST_ROOT/home/dev/projects" 'install creates ~/dev/projects'
assert_contains "$macos_install" "run      zoxide add $TEST_ROOT/home/dev/projects" 'install registers ~/dev/projects in zoxide'
[[ -d "$TEST_ROOT/home/dev/projects" ]] || fail 'applied install must create ~/dev/projects'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install zoxide' 'brew invoked for zoxide'
assert_contains "$(cat "$TEST_ROOT/brew.log")" 'install atuin' 'brew invoked for atuin'

cat >"$TEST_ROOT/bin/zoxide" <<'ZOXIDEEOF'
#!/bin/sh
printf '%s\n' "$*" >>"$TEST_ROOT/zoxide.log"
exit 0
ZOXIDEEOF
chmod +x "$TEST_ROOT/bin/zoxide"
second_install="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$second_install" "run      zoxide add $TEST_ROOT/home/dev/projects" 'applied install registers ~/dev/projects idempotently'
assert_contains "$(cat "$TEST_ROOT/zoxide.log")" "add $TEST_ROOT/home/dev/projects" 'zoxide add invoked'

# Applied run with zoxide absent still succeeds after creating ~/dev/projects.
rm -rf "$TEST_ROOT/home/dev/projects"
mkdir -p "$TEST_ROOT/no-zoxide-bin"
for tool in bash dirname mkdir chmod; do
  ln -s "$(command -v "$tool")" "$TEST_ROOT/no-zoxide-bin/$tool"
done
for tool in brew zsh fzf atuin; do
  cp "$TEST_ROOT/bin/$tool" "$TEST_ROOT/no-zoxide-bin/$tool"
done
no_zoxide="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/no-zoxide-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST")"
assert_contains "$no_zoxide" 'zoxide not installed' 'missing zoxide is reported without failing'
[[ -d "$TEST_ROOT/home/dev/projects" ]] || fail 'directory must exist even without zoxide'

rm -f "$TEST_ROOT/bin/zsh" "$TEST_ROOT/bin/fzf" "$TEST_ROOT/bin/zoxide" "$TEST_ROOT/bin/atuin"
mkdir -p "$TEST_ROOT/empty-bin"
ln -s "$(command -v dirname)" "$TEST_ROOT/empty-bin/dirname"
missing_brew_status=0
missing_brew="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/empty-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$MANIFEST" 2>&1)" || missing_brew_status=$?
[[ "$missing_brew_status" -eq 1 ]] || fail 'install without Homebrew should fail'
assert_contains "$missing_brew" 'failed   Homebrew is required' 'missing Homebrew is reported as a failure'

# Oh My Zsh + Powerlevel10k: dry-run previews without touching HOME; install
# uses the official installer (with KEEP_ZSHRC=yes) and clones the p10k theme.
mkdir -p "$TEST_ROOT/omz-home" "$TEST_ROOT/omz-bin" "$TEST_ROOT/omz-logs"
ln -s "$(command -v dirname)" "$TEST_ROOT/omz-bin/dirname"
ln -s "$(command -v mkdir)" "$TEST_ROOT/omz-bin/mkdir"
ln -s "$(command -v sh)" "$TEST_ROOT/omz-bin/sh"
printf '#!/bin/sh\nexit 0\n' >"$TEST_ROOT/omz-bin/zsh"
chmod +x "$TEST_ROOT/omz-bin/zsh"
cat >"$TEST_ROOT/omz-bin/curl" <<'CURLEOF'
#!/bin/sh
printf '%s\n' "$*" >>"$DOTFILES_TEST_CURL_LOG"
printf '%s\n' 'mkdir -p "$HOME/.oh-my-zsh"' 'printf "# stub oh-my-zsh\n" >"$HOME/.oh-my-zsh/oh-my-zsh.sh"'
CURLEOF
chmod +x "$TEST_ROOT/omz-bin/curl"
cat >"$TEST_ROOT/omz-bin/git" <<'GITEOF'
#!/bin/sh
printf '%s\n' "$*" >>"$DOTFILES_TEST_GIT_LOG"
case "$1" in
  clone)
    dest="$4"
    mkdir -p "$dest/.git" "$dest/config"
    printf '# stub powerlevel10k\n' >"$dest/powerlevel10k.zsh-theme"
    printf '# stub lean preset\n' >"$dest/config/p10k-lean.zsh"
    ;;
esac
GITEOF
chmod +x "$TEST_ROOT/omz-bin/git"

OMZ_MANIFEST="$TEST_ROOT/omz-dependencies.tsv"
cat >"$OMZ_MANIFEST" <<'EOF'
# name|executable|required|source|install_hint|used_by
zsh|zsh|yes|macos|brew install zsh|Shell runtime
oh-my-zsh|oh-my-zsh.sh|yes|oh-my-zsh|Official installer|Zsh framework
powerlevel10k|powerlevel10k.zsh-theme|yes|powerlevel10k|git clone powerlevel10k|Lean prompt theme
EOF
export DOTFILES_TEST_CURL_LOG="$TEST_ROOT/omz-logs/curl.log"
export DOTFILES_TEST_GIT_LOG="$TEST_ROOT/omz-logs/git.log"

omz_dry_run="$(HOME="$TEST_ROOT/omz-home" PATH="$TEST_ROOT/omz-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --dry-run --manifest "$OMZ_MANIFEST")"
assert_contains "$omz_dry_run" 'dry-run  RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"' 'dry-run previews Oh My Zsh official installer with KEEP_ZSHRC'
assert_contains "$omz_dry_run" "dry-run  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git $TEST_ROOT/omz-home/.oh-my-zsh/custom/themes/powerlevel10k" 'dry-run previews Powerlevel10k clone'
assert_contains "$omz_dry_run" '2 planned' 'dry-run plans Oh My Zsh and Powerlevel10k'
[[ ! -e "$TEST_ROOT/omz-home/.oh-my-zsh" ]] || fail 'dry-run must not install Oh My Zsh'
[[ ! -e "$DOTFILES_TEST_CURL_LOG" && ! -e "$DOTFILES_TEST_GIT_LOG" ]] || fail 'dry-run must not invoke curl or git'

omz_install="$(HOME="$TEST_ROOT/omz-home" PATH="$TEST_ROOT/omz-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$OMZ_MANIFEST")"
assert_contains "$omz_install" 'run      RUNZSH=no CHSH=no KEEP_ZSHRC=yes' 'install runs Oh My Zsh official installer with KEEP_ZSHRC'
assert_contains "$omz_install" "run      git clone --depth=1 https://github.com/romkatv/powerlevel10k.git $TEST_ROOT/omz-home/.oh-my-zsh/custom/themes/powerlevel10k" 'install clones Powerlevel10k'
[[ -r "$TEST_ROOT/omz-home/.oh-my-zsh/oh-my-zsh.sh" ]] || fail 'install must create Oh My Zsh'
[[ -r "$TEST_ROOT/omz-home/.oh-my-zsh/custom/themes/powerlevel10k/config/p10k-lean.zsh" ]] || fail 'Powerlevel10k must include the lean preset'
assert_contains "$(cat "$DOTFILES_TEST_CURL_LOG")" '-fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh' 'official Oh My Zsh installer URL was fetched'

omz_second="$(HOME="$TEST_ROOT/omz-home" PATH="$TEST_ROOT/omz-bin" BOOTSTRAP_UNAME_S=Darwin "$BASH_BIN" "$SCRIPT" --install --manifest "$OMZ_MANIFEST")"
assert_contains "$omz_second" 'ok       oh-my-zsh (oh-my-zsh.sh)' 'Oh My Zsh is detected on rerun'
assert_contains "$omz_second" 'ok       powerlevel10k (powerlevel10k.zsh-theme)' 'Powerlevel10k is detected on rerun'
assert_contains "$omz_second" '0 planned' 'rerun plans no new installs'
[[ "$(wc -l <"$DOTFILES_TEST_GIT_LOG" | tr -d ' ')" -eq 1 ]] || fail 'existing Powerlevel10k checkout is not cloned again'

printf 'ok - bootstrap-zsh-deps tests passed\n'
