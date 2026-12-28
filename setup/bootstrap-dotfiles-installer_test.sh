#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT_DIR/setup/bootstrap-dotfiles-installer.sh"
TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-bootstrap-test-XXXXXX")"

cleanup() {
  rm -rf "$TEST_ROOT"
}
trap cleanup EXIT

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  [[ "$haystack" == *"$needle"* ]] || fail "$label: expected output to contain '$needle'"
}

assert_not_contains() {
  local haystack="$1"
  local needle="$2"
  local label="$3"
  [[ "$haystack" != *"$needle"* ]] || fail "$label: output unexpectedly contained '$needle'"
}

make_fakebin() {
  local name="$1"
  local dir="$TEST_ROOT/$name"
  mkdir -p "$dir"
  printf '%s\n' "$dir"
}

write_xcode_select() {
  local dir="$1"
  cat >"$dir/xcode-select" <<'XCODEEOF'
#!/usr/bin/env bash
case "${1:-}" in
  -p)
    if [[ "${BOOTSTRAP_TEST_CLT:-present}" == "present" ]]; then
      printf '/Library/Developer/CommandLineTools\n'
      exit 0
    fi
    exit 2
    ;;
  --install)
    printf 'xcode-select --install\n' >>"${BOOTSTRAP_TEST_LOG:?}"
    exit 0
    ;;
  *) exit 2 ;;
esac
XCODEEOF
  chmod +x "$dir/xcode-select"
}

write_brew() {
  local dir="$1"
  cat >"$dir/brew" <<'BREWEOF'
#!/usr/bin/env bash
case "${1:-}" in
  shellenv)
    prefix="$(cd "$(dirname "$0")/.." && pwd)"
    printf 'export HOMEBREW_PREFIX=%q\n' "$prefix"
    printf 'export PATH=%q:$PATH\n' "$prefix/bin"
    ;;
  install)
    printf 'brew install %s\n' "$2" >>"${BOOTSTRAP_TEST_LOG:?}"
    if [[ "$2" == "go" && -n "${BOOTSTRAP_TEST_INSTALL_GO_BIN:-}" ]]; then
      cat >"$BOOTSTRAP_TEST_INSTALL_GO_BIN" <<'GOEOF'
#!/usr/bin/env bash
printf 'go %s\n' "$*" >>"${BOOTSTRAP_TEST_LOG:?}"
GOEOF
      chmod +x "$BOOTSTRAP_TEST_INSTALL_GO_BIN"
    fi
    ;;
  *) exit 0 ;;
esac
BREWEOF
  chmod +x "$dir/brew"
}

write_apt_get() {
  local dir="$1"
  cat >"$dir/apt-get" <<'APTEOF'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >>"${BOOTSTRAP_TEST_LOG:?}"
if [[ "${1:-}" == "install" ]]; then
  for package in "$@"; do
    if [[ "$package" == "golang-go" && -n "${BOOTSTRAP_TEST_INSTALL_GO_BIN:-}" ]]; then
      cat >"$BOOTSTRAP_TEST_INSTALL_GO_BIN" <<'GOEOF'
#!/usr/bin/env bash
printf 'go %s\n' "$*" >>"${BOOTSTRAP_TEST_LOG:?}"
GOEOF
      chmod +x "$BOOTSTRAP_TEST_INSTALL_GO_BIN"
    fi
  done
fi
APTEOF
  chmod +x "$dir/apt-get"
}

write_sudo() {
  local dir="$1"
  cat >"$dir/sudo" <<'SUDOEOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"${BOOTSTRAP_TEST_LOG:?}"
exec "$@"
SUDOEOF
  chmod +x "$dir/sudo"
}

write_go() {
  local dir="$1"
  cat >"$dir/go" <<'GOEOF'
#!/usr/bin/env bash
printf 'go %s\n' "$*" >>"${BOOTSTRAP_TEST_LOG:?}"
GOEOF
  chmod +x "$dir/go"
}

base_env() {
  local fakebin="$1"
  local log="$2"
  shift 2
  env \
    BOOTSTRAP_TEST_LOG="$log" \
    BOOTSTRAP_TEST_MODE=1 \
    BOOTSTRAP_TEST_GO_BIN="$fakebin/go" \
    BOOTSTRAP_UNAME_S=Darwin \
    BOOTSTRAP_UNAME_M=arm64 \
    BOOTSTRAP_BREW_CANDIDATES="$fakebin/brew" \
    PATH="$fakebin:/usr/bin:/bin:/usr/sbin:/sbin" \
    "$@"
}

linux_env() {
  local fakebin="$1"
  local log="$2"
  shift 2
  env \
    BOOTSTRAP_TEST_LOG="$log" \
    BOOTSTRAP_TEST_MODE=1 \
    BOOTSTRAP_TEST_GO_BIN="$fakebin/go" \
    BOOTSTRAP_UNAME_S=Linux \
    BOOTSTRAP_UNAME_M=x86_64 \
    BOOTSTRAP_APT_GET="$fakebin/apt-get" \
    BOOTSTRAP_SUDO="$fakebin/sudo" \
    PATH="$fakebin:/usr/bin:/bin:/usr/sbin:/sbin" \
    "$@"
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{ print $1 }'
  else
    shasum -a 256 "$1" | awk '{ print $1 }'
  fi
}

test_macos_dry_run_and_minimal_path() {
  local fakebin log output minimal_output
  fakebin="$(make_fakebin macos-dry-run)"
  log="$TEST_ROOT/macos-dry-run.log"
  : >"$log"
  write_xcode_select "$fakebin"
  write_brew "$fakebin"
  write_go "$fakebin"

  output="$(base_env "$fakebin" "$log" "$SCRIPT" --dry-run)"
  assert_contains "$output" 'Platform: macos' 'macOS platform detection'
  assert_contains "$output" 'xcode_clt' 'macOS reports CLT'
  assert_contains "$output" 'homebrew' 'macOS reports Homebrew'
  assert_contains "$output" 'go' 'macOS reports Go'
  assert_contains "$output" 'launch' 'macOS reports launch path'
  assert_not_contains "$output" 'setup/link-nvim-config.sh' 'safety guard output'
  [[ ! -s "$log" ]] || fail 'macOS dry-run should not execute fake commands'

  minimal_output="$(env BOOTSTRAP_UNAME_S=Darwin BOOTSTRAP_UNAME_M=arm64 PATH="/usr/bin:/bin:/usr/sbin:/sbin" "$SCRIPT" --dry-run)"
  assert_contains "$minimal_output" 'Platform: macos' 'minimal PATH macOS platform'
  assert_contains "$minimal_output" 'homebrew' 'minimal PATH reports Homebrew'
  assert_contains "$minimal_output" 'go' 'minimal PATH reports Go'
}

test_macos_xcode_prompt_gate() {
  local fakebin log output status
  fakebin="$(make_fakebin xcode-missing)"
  log="$TEST_ROOT/xcode.log"
  : >"$log"
  write_xcode_select "$fakebin"
  write_brew "$fakebin"
  write_go "$fakebin"

  set +e
  output="$(BOOTSTRAP_TEST_CLT=missing base_env "$fakebin" "$log" "$SCRIPT" 2>&1)"
  status=$?
  set -e
  [[ "$status" -eq 75 ]] || fail "missing CLT should exit 75, got $status"
  assert_contains "$output" 'outcome: prompt_required' 'CLT prompt outcome'
  assert_contains "$output" 'Complete the Xcode Command Line Tools system prompt' 'CLT rerun guidance'
  assert_contains "$(<"$log")" 'xcode-select --install' 'CLT install initiated'
}

test_macos_go_install_uses_homebrew() {
  local fakebin log output
  fakebin="$(make_fakebin macos-go-install)"
  log="$TEST_ROOT/macos-go-install.log"
  : >"$log"
  write_xcode_select "$fakebin"
  write_brew "$fakebin"

  output="$(BOOTSTRAP_TEST_INSTALL_GO_BIN="$fakebin/go" base_env "$fakebin" "$log" "$SCRIPT" --no-binary)"
  assert_contains "$output" 'go               missing; installing' 'macOS Go installation starts'
  assert_contains "$output" 'outcome: ready' 'macOS Go installation reaches ready'
  assert_contains "$(<"$log")" 'brew install go' 'macOS installs Go with Homebrew'
  assert_contains "$(<"$log")" 'go run ./cmd/dotfiles-installer' 'macOS launches from source'
}

test_linux_dry_run_uses_apt_and_skips_macos_steps() {
  local fakebin log output
  fakebin="$(make_fakebin linux-dry-run)"
  log="$TEST_ROOT/linux-dry-run.log"
  : >"$log"
  write_apt_get "$fakebin"
  write_sudo "$fakebin"
  write_go "$fakebin"

  output="$(linux_env "$fakebin" "$log" "$SCRIPT" --dry-run)"
  assert_contains "$output" 'Platform: linux' 'Linux platform detection'
  assert_contains "$output" 'Architecture: amd64' 'Linux architecture detection'
  assert_contains "$output" 'xcode_clt        not required on Linux' 'Linux skips Xcode CLT'
  assert_contains "$output" 'package_manager  APT' 'Linux selects APT'
  assert_contains "$output" 'go' 'Linux reports Go'
  assert_not_contains "$output" 'homebrew' 'Linux does not use Homebrew'
  [[ ! -s "$log" ]] || fail 'Linux dry-run should not execute fake commands'
}

test_linux_aarch64_is_normalized_to_arm64() {
  local fakebin log output
  fakebin="$(make_fakebin linux-arm64)"
  log="$TEST_ROOT/linux-arm64.log"
  : >"$log"
  write_apt_get "$fakebin"
  write_sudo "$fakebin"
  write_go "$fakebin"

  output="$(linux_env "$fakebin" "$log" BOOTSTRAP_UNAME_M=aarch64 "$SCRIPT" --dry-run)"
  assert_contains "$output" 'Architecture: arm64' 'Linux aarch64 normalization'
}

test_linux_go_install_uses_apt() {
  local fakebin log output
  fakebin="$(make_fakebin linux-go-install)"
  log="$TEST_ROOT/linux-go-install.log"
  : >"$log"
  write_apt_get "$fakebin"
  write_sudo "$fakebin"

  output="$(BOOTSTRAP_TEST_INSTALL_GO_BIN="$fakebin/go" linux_env "$fakebin" "$log" "$SCRIPT" --no-binary)"
  assert_contains "$output" 'go               missing; installing' 'Linux Go installation starts'
  assert_contains "$output" 'outcome: ready' 'Linux Go installation reaches ready'
  assert_contains "$(<"$log")" 'apt-get update' 'APT package indexes are updated'
  assert_contains "$(<"$log")" 'apt-get install -y golang-go' 'Linux installs Go with APT'
  assert_contains "$(<"$log")" 'go run ./cmd/dotfiles-installer' 'Linux launches from source'
}

test_linux_without_apt_is_rejected() {
  local output status
  set +e
  output="$(env BOOTSTRAP_UNAME_S=Linux BOOTSTRAP_UNAME_M=x86_64 BOOTSTRAP_APT_GET=/missing/apt-get PATH="/usr/bin:/bin" "$SCRIPT" --dry-run 2>&1)"
  status=$?
  set -e
  [[ "$status" -ne 0 ]] || fail 'Linux without APT should be rejected'
  assert_contains "$output" 'apt-get is available' 'unsupported Linux package manager guidance'
}

test_binary_discovery_is_platform_specific() {
  local fakebin bindir log output
  fakebin="$(make_fakebin binary-discovery)"
  bindir="$TEST_ROOT/local-binaries"
  log="$TEST_ROOT/binary-discovery.log"
  mkdir -p "$bindir"
  : >"$log"
  write_xcode_select "$fakebin"
  write_brew "$fakebin"
  write_apt_get "$fakebin"
  write_sudo "$fakebin"
  write_go "$fakebin"
  cat >"$bindir/dotfiles-installer-darwin-arm64" <<'BINARYEOF'
#!/usr/bin/env bash
printf 'macOS binary launched\n' >>"${BOOTSTRAP_TEST_LOG:?}"
BINARYEOF
  cat >"$bindir/dotfiles-installer-linux-amd64" <<'BINARYEOF'
#!/usr/bin/env bash
printf 'Linux binary launched\n' >>"${BOOTSTRAP_TEST_LOG:?}"
BINARYEOF
  chmod +x "$bindir"/dotfiles-installer-*

  output="$(BOOTSTRAP_BINARY_DIR="$bindir" base_env "$fakebin" "$log" "$SCRIPT" --dry-run --prefer-binary)"
  assert_contains "$output" 'prebuilt_binary' 'macOS picks prebuilt binary'
  assert_contains "$output" 'dotfiles-installer-darwin-arm64' 'macOS picks Darwin artifact'
  assert_not_contains "$output" 'dotfiles-installer-linux-amd64' 'macOS does not pick Linux artifact'

  output="$(BOOTSTRAP_BINARY_DIR="$bindir" linux_env "$fakebin" "$log" "$SCRIPT" --dry-run --prefer-binary)"
  assert_contains "$output" 'prebuilt_binary' 'Linux picks prebuilt binary'
  assert_contains "$output" 'dotfiles-installer-linux-amd64' 'Linux picks Linux artifact'
  assert_not_contains "$output" 'dotfiles-installer-darwin-arm64' 'Linux does not pick Darwin artifact'
}

test_release_asset_name_and_checksum_validation() {
  local fakebin releasedir log output mismatch mismatch_output checksum
  fakebin="$(make_fakebin release-assets)"
  releasedir="$TEST_ROOT/release-assets"
  log="$TEST_ROOT/release-assets.log"
  mkdir -p "$releasedir"
  : >"$log"
  write_xcode_select "$fakebin"
  write_brew "$fakebin"
  write_apt_get "$fakebin"
  write_sudo "$fakebin"
  write_go "$fakebin"

  cat >"$releasedir/dotfiles-installer-darwin-arm64" <<'BINARYEOF'
#!/usr/bin/env bash
printf 'release binary launched\n' >>"${BOOTSTRAP_TEST_LOG:?}"
BINARYEOF
  chmod +x "$releasedir/dotfiles-installer-darwin-arm64"
  checksum="$(sha256_file "$releasedir/dotfiles-installer-darwin-arm64")"
  printf '%s  %s\n' "$checksum" 'dotfiles-installer-darwin-arm64' >"$releasedir/checksums-all.txt"

  output="$(BOOTSTRAP_RELEASE_BASE_URL="file://$releasedir" base_env "$fakebin" "$log" "$SCRIPT" --prefer-binary)"
  assert_contains "$output" 'release_binary' 'macOS release binary selected'
  assert_contains "$output" 'outcome: ready' 'macOS release binary reaches ready'
  assert_contains "$(<"$log")" 'release binary launched' 'macOS release binary executed'

  cat >"$releasedir/dotfiles-installer-linux-amd64" <<'BINARYEOF'
#!/usr/bin/env bash
printf 'Linux release binary launched\n' >>"${BOOTSTRAP_TEST_LOG:?}"
BINARYEOF
  chmod +x "$releasedir/dotfiles-installer-linux-amd64"
  checksum="$(sha256_file "$releasedir/dotfiles-installer-linux-amd64")"
  printf '%s  %s\n' "$checksum" 'dotfiles-installer-linux-amd64' >>"$releasedir/checksums-all.txt"
  : >"$log"

  output="$(BOOTSTRAP_RELEASE_BASE_URL="file://$releasedir" linux_env "$fakebin" "$log" "$SCRIPT" --prefer-binary)"
  assert_contains "$output" 'dotfiles-installer-linux-amd64' 'Linux downloads Linux release asset'
  assert_contains "$(<"$log")" 'Linux release binary launched' 'Linux release binary executed'

  mismatch="$TEST_ROOT/release-mismatch"
  mkdir -p "$mismatch"
  cp "$releasedir/dotfiles-installer-darwin-arm64" "$mismatch/dotfiles-installer-darwin-arm64"
  printf '%s  %s\n' '0000000000000000000000000000000000000000000000000000000000000000' 'dotfiles-installer-darwin-arm64' >"$mismatch/checksums-all.txt"
  : >"$log"
  mismatch_output="$(BOOTSTRAP_RELEASE_BASE_URL="file://$mismatch" base_env "$fakebin" "$log" "$SCRIPT" --prefer-binary)"
  assert_contains "$mismatch_output" 'checksum verification failed' 'checksum mismatch reported'
  assert_contains "$mismatch_output" 'go_run' 'checksum mismatch falls back to source'
  assert_not_contains "$(<"$log")" 'release binary launched' 'checksum mismatch does not execute binary'
}

test_macos_dry_run_and_minimal_path
test_macos_xcode_prompt_gate
test_macos_go_install_uses_homebrew
test_linux_dry_run_uses_apt_and_skips_macos_steps
test_linux_aarch64_is_normalized_to_arm64
test_linux_go_install_uses_apt
test_linux_without_apt_is_rejected
test_binary_discovery_is_platform_specific
test_release_asset_name_and_checksum_validation

printf 'ok - bootstrap-dotfiles-installer tests passed\n'