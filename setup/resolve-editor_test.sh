#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/resolve-editor.sh"
BASH_BIN="$(command -v bash)"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/resolve-editor-test-XXXXXX")"
trap 'rm -rf "$TEST_ROOT"' EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

mkdir -p "$TEST_ROOT/home" "$TEST_ROOT/nvim-bin" "$TEST_ROOT/vim-bin" "$TEST_ROOT/empty-bin" "$TEST_ROOT/zsh-bin"
cat >"$TEST_ROOT/nvim-bin/nvim" <<'EOF'
#!/bin/sh
exit 0
EOF
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim"
cp "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/vim-bin/vim"
chmod +x "$TEST_ROOT/nvim-bin/nvim" "$TEST_ROOT/nvim-bin/vim" "$TEST_ROOT/vim-bin/vim"

[[ "$(PATH="$TEST_ROOT/nvim-bin" "$BASH_BIN" "$SCRIPT")" == 'nvim' ]] || fail 'nvim on PATH should resolve to nvim'
[[ "$(PATH="$TEST_ROOT/vim-bin" "$BASH_BIN" "$SCRIPT")" == 'vim' ]] || fail 'vim without nvim should resolve to vim'
[[ "$(PATH="$TEST_ROOT/empty-bin" "$BASH_BIN" "$SCRIPT")" == 'vim' ]] || fail 'editor missing on PATH should fall back to vim'

# zsh/.zshrc inline fallback must match the shared helper for both PATH states.
ZSH_BIN="$(command -v zsh || true)"
if [[ -n "$ZSH_BIN" ]]; then
  ln -s "$ZSH_BIN" "$TEST_ROOT/zsh-bin/zsh"
  ln -s "$(command -v dirname)" "$TEST_ROOT/zsh-bin/dirname"
  ln -s "$(command -v uname)" "$TEST_ROOT/zsh-bin/uname"
  ln -s "$(command -v mv)" "$TEST_ROOT/zsh-bin/mv"
  ln -s "$BASH_BIN" "$TEST_ROOT/zsh-bin/bash"
  zsh_nvim="$(env -u EDITOR -u VISUAL HOME="$TEST_ROOT/home" ZSH_SKIP_OPTIONAL_INTEGRATIONS=1 ZSH_SKIP_HOMEBREW_SHELLENV=1 PATH="$TEST_ROOT/nvim-bin:$TEST_ROOT/zsh-bin" "$ZSH_BIN" -fc "source '$ROOT_DIR/zsh/.zshrc'; print -r -- \"\$EDITOR \$VISUAL\"")"
  zsh_vim="$(env -u EDITOR -u VISUAL HOME="$TEST_ROOT/home" ZSH_SKIP_OPTIONAL_INTEGRATIONS=1 ZSH_SKIP_HOMEBREW_SHELLENV=1 PATH="$TEST_ROOT/vim-bin:$TEST_ROOT/zsh-bin" "$ZSH_BIN" -fc "source '$ROOT_DIR/zsh/.zshrc'; print -r -- \"\$EDITOR \$VISUAL\"")"
  [[ "$zsh_nvim" == 'nvim nvim' ]] || fail "zsh should resolve nvim nvim, got '$zsh_nvim'"
  [[ "$zsh_vim" == 'vim vim' ]] || fail "zsh should resolve vim vim, got '$zsh_vim'"
fi

printf 'ok - resolve-editor tests passed\n'
