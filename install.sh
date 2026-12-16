#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -P "$(dirname "$0")" && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
apps=(ghostty tmux neovim zsh opencode lazygit)

if [[ -L $config/opencode ]]; then
  echo "Keep $config/opencode local; only its UI files should be linked." >&2
  exit 1
fi

if (( $# == 0 )); then
  os=$(uname -s)
  if [[ $os == Linux ]]; then os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); fi
  case $os in
    fedora) sudo dnf install --skip-unavailable "${apps[@]}" ;;
    ubuntu|debian)
      sudo apt-get update
      available=()
      for app in "${apps[@]}"; do
        if LC_ALL=C apt-cache policy "$app" | grep -Eq 'Candidate: [^ (]'; then
          available+=("$app")
        else
          echo "Skipping $app: unavailable in configured APT repositories" >&2
        fi
      done
      if (( ${#available[@]} )); then sudo apt-get install "${available[@]}"; fi ;;
    arch) sudo pacman -S --needed "${apps[@]}" ;;
    Darwin)
      brew install --formula --force-bottle tmux neovim zsh opencode lazygit
      brew install --cask ghostty ;;
    *) echo "Unsupported platform: $os" >&2; exit 1 ;;
  esac
elif [[ $# != 1 || $1 != --links-only ]]; then
  echo 'Usage: ./install.sh [--links-only]' >&2
  exit 2
fi

link() {
  local src="$repo/$1" dst="${2:-$config/$1}" backup=''
  [[ -e $src ]] || { echo "Missing $src" >&2; exit 1; }
  if [[ $dst -ef $src ]]; then return; fi
  mkdir -p "${dst%/*}"
  if [[ -e $dst || -L $dst ]]; then
    backup=$(mktemp -d "$dst.bak.XXXXXXXX")
    mv "$dst" "$backup/"
    echo "Saved $dst in $backup"
  fi
  if ! ln -s "$src" "$dst"; then
    if [[ -n $backup ]]; then mv "$backup/${dst##*/}" "$dst"; fi
    return 1
  fi
}

link update.sh "$HOME/.local/bin/update"
link .zshrc "$HOME/.zshrc"
link .tmux.conf "$HOME/.tmux.conf"
link nvim
link tmux/status-right.sh
link tmux/agent-status.sh
link lazygit/config.yml

ghostty="$config/ghostty"
if [[ $(uname -s) == Darwin && -d $HOME/Library/Application\ Support/com.mitchellh.ghostty ]]; then
  ghostty="$HOME/Library/Application Support/com.mitchellh.ghostty"
fi
if [[ -e $ghostty/config.ghostty ]]; then
  link ghostty/config "$ghostty/config.ghostty"
else
  link ghostty/config "$ghostty/config"
fi
link ghostty/themes/gruvbox-dark-soft

# Link only the UI. Machine-specific OpenCode settings stay local.
link opencode/cli.json
link opencode/themes/rose-pine-moon.json
link opencode/themes/transparent.json
link opencode/plugins/tmux-status/tui.ts
echo 'Configs linked. Open a new Zsh session to use update.'
