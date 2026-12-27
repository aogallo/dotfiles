# Minimal Homebrew baseline for restoring this machine.
#
# Install with:  brew bundle
# Verify with:   brew bundle check
#
# Scope: only the prerequisites to run setup/bootstrap-dotfiles-installer.sh and
# installer/, plus rust/cargo and uv. Everything else is installed incrementally
# through the installer as each tool is approved, so this file stays intentionally
# small. No Powerlevel10k, no extra shell plugins, no extra casks or apps.

brew "go"      # Required by the bootstrap when no binary is available, and by Go tooling
brew "zsh"     # Shell runtime and syntax validation for the zsh module
brew "rust"    # Rust toolchain (rustup / cargo)
brew "uv"      # Python package and project manager

cask "ghostty" # Terminal application and config loader for the ghostty module
