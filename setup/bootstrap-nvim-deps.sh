#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="$ROOT_DIR/nvim/dependencies.tsv"
MASON_BIN="${MASON:-$HOME/.local/share/nvim/mason}/bin"
DRY_RUN=1
INCLUDE_OPTIONAL=0

usage() {
  cat <<'EOF'
Usage: setup/bootstrap-nvim-deps.sh [--dry-run] [--install] [--include-optional] [--manifest path]

Reads nvim/dependencies.tsv and installs supported missing system dependencies only when
--install is set. Neovim, Node.js, Rust/cargo, GitHub CLI, fzf, lazygit, and opencode are
provisioned with Homebrew on macOS. Mason-backed packages are intentionally left to
nvim/plugin/mason.lua, which installs them when Neovim starts interactively for the first time.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --install)
      DRY_RUN=0
      ;;
    --include-optional)
      INCLUDE_OPTIONAL=1
      ;;
    --manifest)
      shift
      if [[ $# -eq 0 ]]; then
        printf 'Missing manifest path after --manifest\n' >&2
        exit 2
      fi
      MANIFEST="$1"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ ! -f "$MANIFEST" ]]; then
  printf 'Missing dependency manifest: %s\n' "$MANIFEST" >&2
  exit 2
fi

has_executable() {
  local executable="$1"
  command -v "$executable" >/dev/null 2>&1 || [[ -x "$MASON_BIN/$executable" ]]
}

classify_dependency() {
  local source="${1:-}"
  local hint="${2:-}"
  case "$source" in
    [Mm][Aa][Ss][Oo][Nn]|[Mm][Aa][Ss][Oo][Nn]/*)
      printf 'mason'
      return
      ;;
  esac
  case "${source}${hint}" in
    *[Mm][Aa][Nn][Uu][Aa][Ll]*|*[Ee][Xx][Tt][Ee][Rr][Nn][Aa][Ll]*|*[Cc][Uu][Rr][Ll]*|*[Pp][Ll][Uu][Gg][Ii][Nn]*)
      printf 'manual'
      return
      ;;
  esac
  case "$hint" in
    'brew install '*|'apt-get '*|'go install '*|'pnpm '*|'npm '*)
      printf 'installable'
      ;;
    *)
      printf 'manual'
      ;;
  esac
}

run_or_print() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'dry-run  %s\n' "$*"
  else
    printf 'run      %s\n' "$*"
    "$@"
  fi
}

install_homebrew_dependency() {
  local executable="$1"
  case "$executable" in
    nvim)
      run_or_print brew install neovim
      ;;
    node|npm)
      run_or_print brew install node
      ;;
    cargo)
      run_or_print brew install rust
      ;;
    *)
      run_or_print brew install "$executable"
      ;;
  esac
}

install_linux_dependency() {
  local executable="$1"
  local package=""

  case "$executable" in
    nvim)
      package="neovim"
      ;;
    node)
      package="nodejs"
      ;;
    npm)
      package="npm"
      ;;
    cargo)
      package="cargo"
      ;;
    fzf)
      package="fzf"
      ;;
    lazygit)
      package="lazygit"
      ;;
    *)
      printf 'manual   %s: no supported APT mapping on Linux\n' "$executable"
      return 0
      ;;
  esac

  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    run_or_print apt-get update
    run_or_print apt-get install -y "$package"
  elif command -v sudo >/dev/null 2>&1; then
    run_or_print sudo apt-get update
    run_or_print sudo apt-get install -y "$package"
  else
    printf 'manual   %s: install %s with APT using root or sudo\n' "$executable" "$package"
  fi
}

install_dependency() {
  local name="$1"
  local executable="$2"
  local source="$3"
  local install_hint="$4"
  local os
  os="${BOOTSTRAP_UNAME_S:-$(uname -s)}"

  case "$source" in
    homebrew)
      if [[ "$os" == "Darwin" ]]; then
        if [[ "$DRY_RUN" -eq 0 ]] && ! command -v brew >/dev/null 2>&1; then
          printf 'failed   Homebrew is required to install %s\n' "$name" >&2
          return 1
        fi
        install_homebrew_dependency "$executable"
      elif [[ "$os" == "Linux" ]]; then
        install_linux_dependency "$executable"
      else
        printf 'manual   %s: unsupported operating system %s\n' "$name" "$os"
      fi
      ;;
    pnpm)
      case "$executable" in
        tsgo)
          run_or_print pnpm install -g @typescript/native-preview
          ;;
        *)
          printf 'manual   %s: %s\n' "$name" "$install_hint"
          ;;
      esac
      ;;
    npm)
      case "$executable" in
        bash-language-server)
          run_or_print pnpm add -g bash-language-server
          ;;
        stylelint-lsp)
          run_or_print npm install -g stylelint-lsp
          ;;
        *)
          printf 'manual   %s: %s\n' "$name" "$install_hint"
          ;;
      esac
      ;;
    go)
      case "$executable" in
        gopls)
          run_or_print go install golang.org/x/tools/gopls@latest
          ;;
        *)
          printf 'manual   %s: %s\n' "$name" "$install_hint"
          ;;
      esac
      ;;
    curl|external|plugin|*)
      printf 'manual   %s: %s\n' "$name" "$install_hint"
      ;;
  esac
}

printf 'Neovim dependency bootstrap\n'
printf 'Mode: %s\n' "$([[ "$DRY_RUN" -eq 1 ]] && printf dry-run || printf install)"
printf 'Include optional: %s\n' "$([[ "$INCLUDE_OPTIONAL" -eq 1 ]] && printf yes || printf no)"
printf 'Manifest: %s\n\n' "$MANIFEST"

checked=0
already_present=0
planned=0
skipped_optional=0
pending_mason=0
manual=0
failed=0
bucket_mason=0
bucket_installable=0
bucket_manual=0

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue
  checked=$((checked + 1))
  category="$(classify_dependency "$source" "$install_hint")"
  case "$category" in
    mason) bucket_mason=$((bucket_mason + 1)) ;;
    installable) bucket_installable=$((bucket_installable + 1)) ;;
    manual) bucket_manual=$((bucket_manual + 1)) ;;
  esac

  if has_executable "$executable"; then
    already_present=$((already_present + 1))
    printf 'ok       %s (%s)\n' "$name" "$executable"
    continue
  fi

  if [[ "$category" == 'mason' ]]; then
    pending_mason=$((pending_mason + 1))
    printf 'pending  %s (%s) [Mason first interactive Neovim startup]\n' "$name" "$executable"
    continue
  fi

  if [[ "$category" == 'manual' ]]; then
    manual=$((manual + 1))
    printf 'manual   %s (%s) [manual/external] %s\n' "$name" "$executable" "$install_hint"
    continue
  fi

  if [[ "$required" != 'yes' && "$INCLUDE_OPTIONAL" -ne 1 ]]; then
    skipped_optional=$((skipped_optional + 1))
    printf 'skip     %s (%s) [optional; installable]\n' "$name" "$executable"
    continue
  fi

  planned=$((planned + 1))
  before_status=0
  has_executable "$executable" || before_status=$?
  install_dependency "$name" "$executable" "$source" "$install_hint" || failed=$((failed + 1))

  if [[ "$DRY_RUN" -eq 0 && "$before_status" -ne 0 ]]; then
    if ! has_executable "$executable"; then
      manual=$((manual + 1))
    fi
  fi
done <"$MANIFEST"

printf '\nSummary: %d checked, %d present, %d planned, %d pending Mason, %d optional skipped, %d manual/unresolved, %d failed\n' \
  "$checked" "$already_present" "$planned" "$pending_mason" "$skipped_optional" "$manual" "$failed"
printf 'Categories: mason=%d installable=%d manual=%d\n' "$bucket_mason" "$bucket_installable" "$bucket_manual"

if [[ "$failed" -gt 0 ]]; then
  exit 1
fi

exit 0
