#!/usr/bin/env bash
# Shared by the updater and the font installer. Keep compatible with Bash 3.2.

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
need() { have "$1" || die "Missing $1. Run ./install.sh to install prerequisites."; }

platform() {
  case $(uname -s) in
    Darwin)
      os=darwin
      distro=macos
      PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
      export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK=1
      ;;
    Linux)
      os=linux
      distro=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')
      case $distro in
        fedora|arch|ubuntu|debian) ;;
        *) die "Unsupported distribution: $distro" ;;
      esac
      ;;
    *) die "Supported platforms: Fedora, Arch, Ubuntu, Debian and macOS" ;;
  esac

  case $(uname -m) in
    x86_64|amd64) arch=amd64 ;;
    arm64|aarch64) arch=arm64 ;;
    *) die "Unsupported CPU: $(uname -m)" ;;
  esac
  if [[ $os == darwin && $(sysctl -n sysctl.proc_translated 2>/dev/null || :) == 1 ]]; then
    arch=arm64
  fi
  if [[ $distro == arch && $arch != amd64 ]]; then
    die 'Only x86_64 Arch Linux is supported'
  fi
  export PATH="$HOME/.local/bin:$HOME/.opencode/bin:$PATH"
}
