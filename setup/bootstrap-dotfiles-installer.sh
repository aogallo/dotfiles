#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DRY_RUN=0
PREFER_BINARY=0
ALLOW_BINARY=1
BREW_INSTALL_URL="${BOOTSTRAP_HOMEBREW_INSTALL_URL:-https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh}"
RELEASE_BASE_URL="${BOOTSTRAP_RELEASE_BASE_URL:-https://github.com/aogallo/dotfiles/releases/latest/download}"

PLATFORM=""
DETECTED_GOOS=""
DETECTED_ARCH=""
APT_GET_BIN=""
SUDO_BIN=""
APT_UPDATED=0
DOWNLOADED_RELEASE_BINARY=""
DOWNLOADED_RELEASE_DIR=""

usage() {
  cat <<'USAGE'
Usage: setup/bootstrap-dotfiles-installer.sh [--dry-run] [--prefer-binary] [--no-binary]
Prepares a macOS or Ubuntu/Debian Linux machine for the guided dotfiles installer.

Package managers:
  macOS                 Homebrew
  Ubuntu/Debian Linux   APT

Options:
  --dry-run        Report prerequisite state and planned actions without installing or launching.
  --prefer-binary  Prefer a compatible local or released dotfiles-installer binary.
  --no-binary      Skip prebuilt binary discovery and launch from source with go run.
  -h, --help       Show this help.

Outcomes:
  ready           Prerequisites are present and the installer launched, or would launch in dry-run.
  prompt_required Xcode Command Line Tools installation was initiated; complete the prompt and rerun.
  failed          A prerequisite install or launch failed; follow the printed next step.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --prefer-binary)
      PREFER_BINARY=1
      ALLOW_BINARY=1
      ;;
    --no-binary)
      ALLOW_BINARY=0
      PREFER_BINARY=0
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

status_line() {
  printf '%-16s %s\n' "$1" "$2"
}

fail() {
  printf 'failed: %s\n' "$1" >&2
  printf 'outcome: failed\n' >&2
  exit 1
}

safe_run() {
  case "${1:-}" in
    setup/link-nvim-config.sh|*/setup/link-nvim-config.sh|setup/link-ghostty-config.sh|*/setup/link-ghostty-config.sh|setup/link-zsh-config.sh|*/setup/link-zsh-config.sh|gh|ssh-keygen|git)
      fail "refusing forbidden bootstrap command: $*"
      ;;
  esac

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'dry-run         %s\n' "$*"
  else
    printf 'run             %s\n' "$*"
    "$@"
  fi
}

detect_platform() {
  local os arch
  os="${BOOTSTRAP_UNAME_S:-$(uname -s)}"
  arch="${BOOTSTRAP_UNAME_M:-$(uname -m)}"

  case "$os" in
    Darwin)
      PLATFORM="macos"
      DETECTED_GOOS="darwin"
      ;;
    Linux)
      PLATFORM="linux"
      DETECTED_GOOS="linux"
      APT_GET_BIN="${BOOTSTRAP_APT_GET:-$(command -v apt-get || true)}"
      if [[ -z "$APT_GET_BIN" || ! -x "$APT_GET_BIN" ]]; then
        fail "Linux is supported when apt-get is available (Ubuntu/Debian and derivatives)"
      fi
      SUDO_BIN="${BOOTSTRAP_SUDO:-$(command -v sudo || true)}"
      ;;
    *)
      fail "unsupported platform '$os'; supported platforms are macOS and Ubuntu/Debian Linux"
      ;;
  esac

  case "$arch" in
    arm64|aarch64)
      DETECTED_ARCH="arm64"
      ;;
    x86_64|amd64)
      DETECTED_ARCH="amd64"
      ;;
    *)
      fail "unsupported $PLATFORM architecture '$arch'; supported architectures are arm64 and amd64"
      ;;
  esac
}

check_xcode_clt() {
  if [[ "$PLATFORM" != "macos" ]]; then
    status_line "xcode_clt" "not required on Linux"
    return 0
  fi

  if command -v xcode-select >/dev/null 2>&1 && xcode-select -p >/dev/null 2>&1; then
    status_line "xcode_clt" "present ($(xcode-select -p 2>/dev/null))"
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    status_line "xcode_clt" "missing; would run xcode-select --install and stop for the macOS prompt"
    return 0
  fi

  status_line "xcode_clt" "missing; initiating macOS installation prompt"
  safe_run xcode-select --install || true
  printf 'outcome: prompt_required\n'
  printf 'Complete the Xcode Command Line Tools system prompt, then rerun:\n'
  printf '  setup/bootstrap-dotfiles-installer.sh\n'
  exit 75
}

brew_candidate_paths() {
  if [[ -n "${BOOTSTRAP_BREW_CANDIDATES:-}" ]]; then
    # shellcheck disable=SC2086 # intentional test-only word splitting for candidate paths
    printf '%s\n' $BOOTSTRAP_BREW_CANDIDATES
    return 0
  fi

  printf '%s\n' /opt/homebrew/bin/brew /usr/local/bin/brew
}

load_brew_shellenv() {
  local brew_path="$1"
  local prefix
  prefix="$(cd "$(dirname "$brew_path")/.." && pwd)"
  if [[ -x "$brew_path" ]]; then
    eval "$("$brew_path" shellenv)"
  else
    export PATH="$prefix/bin:$PATH"
    export HOMEBREW_PREFIX="$prefix"
  fi
}

find_brew() {
  local candidate
  if command -v brew >/dev/null 2>&1; then
    command -v brew
    return 0
  fi

  while IFS= read -r candidate; do
    [[ -n "$candidate" && -x "$candidate" ]] || continue
    load_brew_shellenv "$candidate"
    command -v brew
    return 0
  done < <(brew_candidate_paths)

  return 1
}

ensure_homebrew() {
  local brew_path
  [[ "$PLATFORM" == "macos" ]] || return 0

  if brew_path="$(find_brew)"; then
    status_line "homebrew" "present ($brew_path)"
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    status_line "homebrew" "missing; would install Homebrew"
    return 0
  fi

  if ! command -v curl >/dev/null 2>&1; then
    fail "curl is required to install Homebrew; install curl and rerun"
  fi

  status_line "homebrew" "missing; installing Homebrew"
  safe_run /bin/bash -c "$(curl -fsSL "$BREW_INSTALL_URL")"
  if ! brew_path="$(find_brew)"; then
    fail "Homebrew installation finished but brew was not found; open a new shell or add Homebrew to PATH, then rerun"
  fi

  status_line "homebrew" "installed ($brew_path)"
}

run_apt() {
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    safe_run "$APT_GET_BIN" "$@"
  elif [[ -n "$SUDO_BIN" ]]; then
    safe_run "$SUDO_BIN" "$APT_GET_BIN" "$@"
  else
    fail "installing Linux packages requires root privileges or sudo"
  fi
}

apt_install() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    status_line "apt" "would run apt-get update and install: $*"
    return 0
  fi

  if [[ "$APT_UPDATED" -eq 0 ]]; then
    status_line "apt" "updating package indexes"
    run_apt update
    APT_UPDATED=1
  fi

  run_apt install -y "$@"
}

ensure_curl() {
  if command -v curl >/dev/null 2>&1; then
    status_line "curl" "present ($(command -v curl))"
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ "$PLATFORM" == "macos" ]]; then
      status_line "curl" "missing; would run brew install curl"
    else
      status_line "curl" "missing; would install curl with APT"
    fi
    return 0
  fi

  status_line "curl" "missing; installing"
  if [[ "$PLATFORM" == "macos" ]]; then
    command -v brew >/dev/null 2>&1 || fail "Homebrew is required to install curl"
    safe_run brew install curl
  else
    apt_install curl
  fi

  command -v curl >/dev/null 2>&1 || fail "curl installation completed but curl is still unavailable"
}

find_go() {
  # Tests must control Go availability explicitly instead of inheriting Go
  # installations from the CI runner or the developer's machine.
  if [[ "${BOOTSTRAP_TEST_MODE:-0}" == "1" && -n "${BOOTSTRAP_TEST_GO_BIN:-}" ]]; then
    [[ -x "$BOOTSTRAP_TEST_GO_BIN" ]] || return 1
    printf '%s\n' "$BOOTSTRAP_TEST_GO_BIN"
    return 0
  fi

  command -v go
}

ensure_go() {
  local go_bin
  if go_bin="$(find_go)"; then
    status_line "go" "present ($go_bin)"
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ "$PLATFORM" == "macos" ]]; then
      status_line "go" "missing; would run brew install go"
    else
      status_line "go" "missing; would install golang-go with APT"
    fi
    return 0
  fi

  status_line "go" "missing; installing"
  if [[ "$PLATFORM" == "macos" ]]; then
    command -v brew >/dev/null 2>&1 || fail "Go is missing and Homebrew is unavailable; rerun after Homebrew is available"
    safe_run brew install go
  else
    apt_install golang-go
  fi

  go_bin="$(find_go)" || fail "Go installation completed but go is still unavailable; open a new shell or fix PATH, then rerun"
  status_line "go" "installed ($go_bin)"
}

binary_candidates() {
  local dir
  if [[ -n "${BOOTSTRAP_BINARY_DIR:-}" ]]; then
    printf '%s\n' \
      "$BOOTSTRAP_BINARY_DIR/dotfiles-installer-$DETECTED_GOOS-$DETECTED_ARCH" \
      "$BOOTSTRAP_BINARY_DIR/dotfiles-installer-$DETECTED_ARCH" \
      "$BOOTSTRAP_BINARY_DIR/dotfiles-installer"
  fi
  for dir in "$ROOT_DIR/bin" "$ROOT_DIR/dist" "$ROOT_DIR/installer/bin"; do
    printf '%s\n' \
      "$dir/dotfiles-installer-$DETECTED_GOOS-$DETECTED_ARCH" \
      "$dir/dotfiles-installer-$DETECTED_ARCH" \
      "$dir/dotfiles-installer"
  done
}

find_binary() {
  local candidate
  [[ "$ALLOW_BINARY" -eq 1 && "$PREFER_BINARY" -eq 1 ]] || return 1
  while IFS= read -r candidate; do
    [[ -n "$candidate" && -x "$candidate" ]] || continue
    printf '%s\n' "$candidate"
    return 0
  done < <(binary_candidates)

  return 1
}

release_asset_name() {
  printf 'dotfiles-installer-%s-%s\n' "$DETECTED_GOOS" "$DETECTED_ARCH"
}

sha256_file() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{ print $1 }'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{ print $1 }'
  else
    return 1
  fi
}

verify_release_checksum() {
  local asset="$1"
  local binary="$2"
  local checksum_file="$3"
  local expected actual

  expected="$(awk -v asset="$asset" '$2 == asset || $2 == "*" asset { print $1; exit }' "$checksum_file")"
  [[ -n "$expected" ]] || return 1
  actual="$(sha256_file "$binary")" || return 1
  expected="$(printf '%s' "$expected" | tr '[:upper:]' '[:lower:]')"
  actual="$(printf '%s' "$actual" | tr '[:upper:]' '[:lower:]')"
  [[ "$expected" == "$actual" ]]
}

download_release_binary() {
  local asset asset_url checksum_url tmpdir binary checksum_file
  DOWNLOADED_RELEASE_BINARY=""
  DOWNLOADED_RELEASE_DIR=""
  [[ "$ALLOW_BINARY" -eq 1 && "$PREFER_BINARY" -eq 1 ]] || return 1

  asset="$(release_asset_name)"
  asset_url="$RELEASE_BASE_URL/$asset"
  checksum_url="$RELEASE_BASE_URL/checksums-all.txt"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    status_line "release_binary" "would download $asset_url and verify checksums-all.txt"
    return 1
  fi

  if ! command -v curl >/dev/null 2>&1; then
    status_line "release_binary" "curl missing; falling back to go run"
    return 1
  fi
  if ! command -v sha256sum >/dev/null 2>&1 && ! command -v shasum >/dev/null 2>&1; then
    status_line "release_binary" "SHA-256 utility missing; falling back to go run"
    return 1
  fi

  tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-installer-release-XXXXXX")"
  binary="$tmpdir/$asset"
  checksum_file="$tmpdir/checksums-all.txt"

  if ! curl -fsSL "$asset_url" -o "$binary" || ! curl -fsSL "$checksum_url" -o "$checksum_file"; then
    rm -rf "$tmpdir"
    status_line "release_binary" "missing or unavailable; falling back to go run"
    return 1
  fi
  if ! verify_release_checksum "$asset" "$binary" "$checksum_file"; then
    rm -rf "$tmpdir"
    status_line "release_binary" "checksum verification failed; falling back to go run"
    return 1
  fi

  chmod +x "$binary"
  DOWNLOADED_RELEASE_BINARY="$binary"
  DOWNLOADED_RELEASE_DIR="$tmpdir"
}

run_source_installer() {
  # Bootstrap tests validate command selection; they must never launch the
  # interactive Bubble Tea application in a non-interactive CI process.
  if [[ "${BOOTSTRAP_TEST_MODE:-0}" == "1" ]]; then
    printf 'go run ./cmd/dotfiles-installer\n' >>"${BOOTSTRAP_TEST_LOG:?}"
    return 0
  fi

  (cd "$ROOT_DIR/installer" && safe_run go run ./cmd/dotfiles-installer)
}

launch_installer() {
  local binary status
  if binary="$(find_binary)"; then
    status_line "launch" "prebuilt_binary ($binary)"
    safe_run "$binary"
    printf 'outcome: ready\n'
    return 0
  fi

  if download_release_binary; then
    binary="$DOWNLOADED_RELEASE_BINARY"
    status_line "launch" "release_binary ($binary)"
    status_line "guidance" "starting downloaded release artifact from this terminal"
    if safe_run "$binary"; then
      rm -rf "$DOWNLOADED_RELEASE_DIR"
    else
      status=$?
      rm -rf "$DOWNLOADED_RELEASE_DIR"
      return "$status"
    fi
    printf 'outcome: ready\n'
    return 0
  fi

  if [[ "$PREFER_BINARY" -eq 1 && "$ALLOW_BINARY" -eq 1 ]]; then
    status_line "binary" "missing, unavailable, or unverifiable; falling back to go run"
  elif [[ "$ALLOW_BINARY" -eq 0 ]]; then
    status_line "binary" "disabled by --no-binary"
  fi

  ensure_go
  status_line "launch" "go_run (cd installer && go run ./cmd/dotfiles-installer)"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf 'dry-run         cd %s/installer && go run ./cmd/dotfiles-installer\n' "$ROOT_DIR"
  else
    run_source_installer
  fi

  printf 'outcome: ready\n'
}

printf 'Dotfiles installer bootstrap\n'
printf 'Mode: %s\n' "$(if [[ "$DRY_RUN" -eq 1 ]]; then printf dry-run; else printf apply; fi)"
printf 'Repository: %s\n' "$ROOT_DIR"

detect_platform
printf 'Platform: %s\n' "$PLATFORM"
printf 'Architecture: %s\n\n' "$DETECTED_ARCH"

check_xcode_clt
if [[ "$PLATFORM" == "macos" ]]; then
  ensure_homebrew
  status_line "package_manager" "Homebrew"
else
  status_line "package_manager" "APT ($APT_GET_BIN)"
fi
ensure_curl
launch_installer