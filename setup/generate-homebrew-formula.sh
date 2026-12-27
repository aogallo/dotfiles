#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="$ROOT_DIR/homebrew/dotfiles-installer.rb.in"
VERSION=""
CHECKSUMS=""
OUTPUT=""

usage() {
  cat <<'EOF'
Usage: setup/generate-homebrew-formula.sh --version <vX.Y.Z> --checksums <checksums.txt> [--output <path>]

Generates a Homebrew formula from the release checksums file.
Prints the formula to stdout unless --output is set.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="${2:-}"; shift 2 ;;
    --checksums) CHECKSUMS="${2:-}"; shift 2 ;;
    --output) OUTPUT="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ -z "$VERSION" || -z "$CHECKSUMS" ]]; then
  printf 'Missing required --version or --checksums\n' >&2
  usage >&2
  exit 2
fi

VERSION="${VERSION#v}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.]+)?$ ]]; then
  printf 'Invalid version %q (expected vX.Y.Z or X.Y.Z)\n' "$VERSION" >&2
  exit 2
fi

if [[ ! -f "$TEMPLATE" ]]; then
  printf 'Missing formula template: %s\n' "$TEMPLATE" >&2
  exit 2
fi
if [[ ! -f "$CHECKSUMS" ]]; then
  printf 'Missing checksums file: %s\n' "$CHECKSUMS" >&2
  exit 2
fi

sha_for() {
  local asset="$1" line sha
  while IFS= read -r line || [[ -n "$line" ]]; do
    # shasum -a 256 output: "<64 hex>  <filename>"
    if [[ "$line" =~ ^([0-9a-fA-F]{64})[[:space:]]+\*?(.+)$ ]]; then
      sha="${BASH_REMATCH[1]}"
      if [[ "${BASH_REMATCH[2]}" == "$asset" ]]; then
        printf '%s' "$(printf '%s' "$sha" | tr '[:upper:]' '[:lower:]')"
        return 0
      fi
    fi
  done < "$CHECKSUMS"
  printf 'Missing checksum for asset %s in %s\n' "$asset" "$CHECKSUMS" >&2
  return 1
}

SHA_ARM64="$(sha_for dotfiles-installer-darwin-arm64)"
SHA_AMD64="$(sha_for dotfiles-installer-darwin-amd64)"

sed \
  -e "s/__VERSION__/$VERSION/g" \
  -e "s/__SHA256_ARM64__/$SHA_ARM64/g" \
  -e "s/__SHA256_AMD64__/$SHA_AMD64/g" \
  "$TEMPLATE" > "${OUTPUT:-/dev/stdout}"

if [[ -n "$OUTPUT" ]]; then
  printf 'Generated Homebrew formula: %s\n' "$OUTPUT" >&2
fi
