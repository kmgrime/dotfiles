#!/usr/bin/env bash
set -euo pipefail

if (( $# )); then echo 'Usage: update' >&2; exit 2; fi

os=$(uname -s)
if [[ $os == Linux ]]; then os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); fi

# Continue independent updates if one source is unavailable.
status=0
case $os in
  fedora)
    rpms=(tmux k9s neovim lazygit fzf bat fastfetch ripgrep tree-sitter-cli)
    sudo dnf update --exclude="$(IFS=,; echo "${rpms[*]}")" || status=$? ;;
  ubuntu|debian)
    { sudo apt-get update && sudo apt-get upgrade; } || status=$? ;;
  arch) sudo pacman -Syu || status=$? ;;
  Darwin)
    brew update
    brew upgrade --formula --force-bottle
    brew upgrade --cask --greedy
    exit 0 ;;
  *) echo "Unsupported platform: $os" >&2; exit 1 ;;
esac

# Both ~/.local/bin/update and ~/scripts/update.sh point to this file.
script=$(readlink -f "${BASH_SOURCE[0]}")
"$BASH" "${script%/*}/scripts/linux-tools.sh" update || status=$?

# Offer the migration only after all replacements have been verified. Keep
# DNF's transaction preview and confirmation, including any dependent RPMs.
if [[ $os == fedora && $status == 0 ]]; then
  duplicates=()
  for package in "${rpms[@]}"; do
    if rpm -q --quiet "$package"; then duplicates+=("$package"); fi
  done
  if (( ${#duplicates[@]} )); then
    sudo dnf remove --no-autoremove "${duplicates[@]}" || status=$?
  fi
fi

if command -v flatpak >/dev/null; then
  flatpak update || status=$?
fi
exit "$status"
