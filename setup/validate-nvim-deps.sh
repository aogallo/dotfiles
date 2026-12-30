#!/usr/bin/env bash

set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="post-install"
MANIFEST="$ROOT_DIR/nvim/dependencies.tsv"

usage() {
  cat <<'EOF'
Usage: setup/validate-nvim-deps.sh [--preflight|--post-install] [manifest]

--preflight     Report missing Homebrew dependencies as pending installation.
--post-install Fail when required Homebrew dependencies remain missing.
--post-install is the default. Mason-managed packages remain pending until
the first interactive Neovim startup, when nvim/plugin/mason.lua installs them.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --preflight)
      MODE="preflight"
      ;;
    --post-install)
      MODE="post-install"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      if [[ $# -eq 0 ]]; then
        printf 'Missing manifest path after --\n' >&2
        exit 2
      fi
      MANIFEST="$1"
      ;;
    -*)
      printf 'Unknown option: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
    *)
      MANIFEST="$1"
      ;;
  esac
  shift
done

MASON_BIN="${MASON:-$HOME/.local/share/nvim/mason}/bin"
CFN_LSP_SERVER="${CFN_LSP_SERVER:-$HOME/.local/share/cfn-lsp/cfn-lsp-server-standalone.js}"

if [[ ! -f "$MANIFEST" ]]; then
  printf 'Missing dependency manifest: %s\n' "$MANIFEST" >&2
  exit 2
fi

found=0
missing_required=0
missing_optional=0
pending_install=0
pending_mason=0

has_executable() {
  local executable="$1"
  if [[ "$executable" == 'cfn-lsp-server-standalone.js' ]]; then
    [[ -f "$CFN_LSP_SERVER" && -r "$CFN_LSP_SERVER" ]]
    return
  fi

  command -v "$executable" >/dev/null 2>&1 || [[ -x "$MASON_BIN/$executable" ]]
}

is_mason_source() {
  [[ "$1" == "mason" || "$1" == mason/* ]]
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

printf 'Neovim dependency validation\n'
printf 'Mode: %s\n' "$MODE"
printf 'Manifest: %s\n' "$MANIFEST"
printf 'Mason bin: %s\n\n' "$MASON_BIN"

bucket_mason=0
bucket_installable=0
bucket_manual=0
required_manual_missing=0

while IFS='|' read -r name executable required source install_hint used_by; do
  [[ -z "${name:-}" || "${name:0:1}" == '#' ]] && continue

  found=$((found + 1))
  category="$(classify_dependency "$source" "$install_hint")"
  case "$category" in
    mason) bucket_mason=$((bucket_mason + 1)) ;;
    installable) bucket_installable=$((bucket_installable + 1)) ;;
    manual) bucket_manual=$((bucket_manual + 1)) ;;
  esac

  if has_executable "$executable"; then
    printf 'ok       %s (%s)\n' "$name" "$executable"
    continue
  fi

  if [[ "$category" == 'mason' ]]; then
    pending_mason=$((pending_mason + 1))
    printf 'pending  %s (%s) [Mason first interactive Neovim startup]\n' "$name" "$executable"
  elif [[ "$category" == 'manual' ]]; then
    if [[ "$required" == 'yes' ]]; then
      required_manual_missing=$((required_manual_missing + 1))
      printf 'manual   %s (%s) [required; manual action needed]\n' "$name" "$executable"
    else
      printf 'manual   %s (%s) [manual/external, non-blocking]\n' "$name" "$executable"
    fi
  elif [[ "$required" == 'yes' && "$MODE" == "preflight" ]]; then
    pending_install=$((pending_install + 1))
    printf 'pending  %s (%s) [installable; required, installer will install this prerequisite]\n' "$name" "$executable"
  elif [[ "$required" == 'yes' ]]; then
    missing_required=$((missing_required + 1))
    printf 'missing  %s (%s) [required; installable]\n' "$name" "$executable"
  else
    missing_optional=$((missing_optional + 1))
    printf 'optional %s (%s) [installable, missing, non-blocking]\n' "$name" "$executable"
  fi

  printf '         source: %s\n' "$source"
  printf '         used by: %s\n' "$used_by"
  printf '         install: %s\n' "$install_hint"
  if [[ "$name" == AWS* || "$executable" == cfn-lint || "$executable" == sam ]]; then
    printf '         note: AWS template tooling is optional; generic YAML and baseline Neovim validation continue without it.\n'
  fi
done <"$MANIFEST"

printf '\nSummary: %d checked, %d required missing, %d pending install, %d pending Mason, %d optional missing, %d required manual\n' \
  "$found" "$missing_required" "$pending_install" "$pending_mason" "$missing_optional" "$required_manual_missing"
printf 'Categories: mason=%d installable=%d manual=%d\n' "$bucket_mason" "$bucket_installable" "$bucket_manual"

if [[ "$missing_required" -gt 0 ]]; then
  exit 1
fi

exit 0
