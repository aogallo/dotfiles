#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/validate-zsh-config.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/validate-zsh-config-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

# validate-zsh-config.sh runs `zsh -n` and sources .zshrc with zsh, so the
# validator itself cannot run on a machine without zsh (declared required in
# zsh/dependencies.tsv). Skip with an actionable message instead of failing on
# an empty `command -v zsh` symlink.
if ! command -v zsh >/dev/null 2>&1; then
  printf 'skip - validate-zsh-config tests require zsh on PATH (brew install zsh / sudo apt-get install zsh)\n'
  exit 0
fi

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
BASH_BIN="$(command -v bash)"
ln -s "$(command -v dirname)" "$TEST_ROOT/bin/dirname"
ln -s "$(command -v grep)" "$TEST_ROOT/bin/grep"
ln -s "$(command -v zsh)" "$TEST_ROOT/bin/zsh"
ln -s "$(command -v mv)" "$TEST_ROOT/bin/mv"
ln -s "$(command -v uname)" "$TEST_ROOT/bin/uname"

missing_status=0
missing_output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT" 2>&1)" || missing_status=$?
[[ "$missing_status" -eq 1 ]] || fail 'validation should fail when required dependencies are missing'
assert_contains "$missing_output" 'missing  oh-my-zsh (oh-my-zsh.sh) [required]' 'required Oh My Zsh is reported'
assert_contains "$missing_output" 'missing  powerlevel10k (powerlevel10k.zsh-theme) [required]' 'required Powerlevel10k is reported'
assert_contains "$missing_output" 'missing  fzf (fzf) [required]' 'required fzf is reported'
assert_contains "$missing_output" 'missing  zoxide (zoxide) [required]' 'required zoxide is reported'
assert_contains "$missing_output" 'missing  atuin (atuin) [required]' 'required atuin is reported'

for tool in fzf zoxide atuin; do
  cat >"$TEST_ROOT/bin/$tool" <<'STUBEOF'
#!/bin/sh
exit 0
STUBEOF
  chmod +x "$TEST_ROOT/bin/$tool"
done

mkdir -p "$TEST_ROOT/home/.oh-my-zsh/custom/themes/powerlevel10k/config"
export DOTFILES_TEST_OMZ_SOURCED="$TEST_ROOT/omz-sourced"
printf 'printf "sourced\\n" >"$DOTFILES_TEST_OMZ_SOURCED"\n' >"$TEST_ROOT/home/.oh-my-zsh/oh-my-zsh.sh"
printf '# stub\n' >"$TEST_ROOT/home/.oh-my-zsh/custom/themes/powerlevel10k/powerlevel10k.zsh-theme"
printf '# lean preset stub\n' >"$TEST_ROOT/home/.oh-my-zsh/custom/themes/powerlevel10k/config/p10k-lean.zsh"

present_output="$(HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" "$BASH_BIN" "$SCRIPT")"
assert_contains "$present_output" 'ok       oh-my-zsh (oh-my-zsh.sh)' 'installed Oh My Zsh is detected'
assert_contains "$present_output" 'ok       powerlevel10k (powerlevel10k.zsh-theme)' 'installed Powerlevel10k is detected'
assert_contains "$present_output" 'ok       fzf (fzf)' 'installed fzf is detected'
assert_contains "$present_output" 'ok       zoxide (zoxide)' 'installed zoxide is detected'
assert_contains "$present_output" 'ok       atuin (atuin)' 'installed atuin is detected'
assert_contains "$present_output" 'ok       alias lla is defined' 'lla alias is verified'
assert_contains "$present_output" 'ok       no pj alias or dependency in zsh/' 'pj absence is verified'
assert_contains "$present_output" 'ok       atuin up-arrow binding and unassigned Ctrl+R are configured' 'atuin bindings are verified'
assert_contains "$present_output" 'ok       Oh My Zsh with Powerlevel10k lean preset is configured' 'Oh My Zsh + p10k lean config is verified'
assert_contains "$present_output" '0 required missing' 'required zsh dependencies are satisfied'
assert_contains "$present_output" 'ok       repeated source keeps PATH stable' 'zshrc remains idempotent'

if HOME="$TEST_ROOT/home" PATH="$TEST_ROOT/bin" zsh -fc 'source "$1"; [[ "$ZSH_THEME" == "powerlevel10k/powerlevel10k" && "$POWERLEVEL9K_CONFIG_FILE" == */config/p10k-lean.zsh ]]' _ "$ROOT_DIR/zsh/.zshrc" && [[ -f "$DOTFILES_TEST_OMZ_SOURCED" ]]; then
  printf 'ok       zshrc sources Oh My Zsh with the p10k lean preset\n'
else
  fail 'zshrc did not source Oh My Zsh with the p10k lean preset'
fi

printf 'ok - validate-zsh-config tests passed\n'
