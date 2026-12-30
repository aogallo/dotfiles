# Browsers

## Purpose
Declares and installs the two required desktop browsers (Google Chrome and Brave Browser) from
`browsers/dependencies.tsv`. There is no repo-managed browser configuration or symlink: this module
only detects and installs the applications.

## Source of truth
- `browsers/dependencies.tsv`: `name|executable|required|source|install_hint|used_by`. The executable
  column holds the macOS `.app` bundle path.
- `setup/validate-browsers.sh`: read-only detection of required browser apps.
- `setup/bootstrap-browsers-deps.sh`: dry-run by default; `--install` delegates to Homebrew casks.

## Prerequisites
- macOS with Homebrew for automated installation. On Linux, both browsers are reported as manual
  next steps (install from Google/Brave official channels).

## Usage
```sh
bash setup/validate-browsers.sh
bash setup/bootstrap-browsers-deps.sh --dry-run
bash setup/bootstrap-browsers-deps.sh --install   # explicit user confirmation
```

The installer invokes only these allowlisted argv combinations, always after showing a preview.

## Validation
```sh
bash setup/validate-browsers_test.sh
bash setup/bootstrap-browsers-deps_test.sh
bash -n setup/*.sh
```

## Local overrides
None. Browser profile settings stay outside this repository.

## Recovery
If detection fails after a successful cask install, check `/Applications/<Browser>.app` (or
`$HOME/Applications/<Browser>.app`) and rerun `bash setup/validate-browsers.sh`.

## Manual-only boundaries
Browser account sign-in, sync, profile preferences, extensions, and Linux installation from
vendor repositories remain manual.
