#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -P "$(dirname "$0")" && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
mode=install
case $#:${1:-} in
  0:) ;;
  1:--links-only) mode=links ;;
  1:--check) mode=check ;;
  *) echo 'Usage: ./install.sh [--links-only | --check]' >&2; exit 2 ;;
esac

if [[ -L $config/opencode ]]; then
  echo "Keep $config/opencode local; only its UI files should be linked." >&2
  exit 1
fi

if [[ $mode == install ]]; then
  apps=(ghostty zsh git gcc tree helm ca-certificates curl jq tar gzip coreutils diffutils gawk)
  hypr_common=(
    hyprland hyprpaper hypridle hyprlock hyprpolkitagent
    xdg-desktop-portal-hyprland xdg-desktop-portal-gtk
    quickshell grim slurp wl-clipboard
    brightnessctl playerctl wireplumber upower bluez
    nm-connection-editor libappindicator-gtk3 libdbusmenu-gtk3
    glib2 util-linux
  )
  fedora_hypr=(
    "${hypr_common[@]}"
    NetworkManager tuned-ppd python3
  )
  arch_hypr=(
    "${hypr_common[@]}"
    hyprshutdown
    networkmanager power-profiles-daemon pipewire pipewire-pulse
    bluez-utils python ttf-jetbrains-mono-nerd
  )
  os=$(uname -s)
  if [[ $os == Linux ]]; then os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); fi
  case $os in
    fedora)
      for copr in sdegler/hyprland errornointernet/quickshell scottames/ghostty; do
        owner=${copr%/*}
        project=${copr#*/}
        if [[ ! -e /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:$owner:$project.repo ]]; then
          sudo dnf copr enable -y "$copr"
        fi
      done
      if ! rpm -q --quiet "${apps[@]}" lua "${fedora_hypr[@]}"; then
        sudo dnf install --skip-unavailable "${apps[@]}" lua "${fedora_hypr[@]}"
      fi ;;
    ubuntu|debian)
      sudo apt-get update
      available=()
      for app in "${apps[@]}" lua5.4; do
        if LC_ALL=C apt-cache policy "$app" | grep -Eq 'Candidate: [^ (]'; then
          available+=("$app")
        else
          echo "Skipping $app: unavailable in configured APT repositories" >&2
        fi
      done
      if (( ${#available[@]} )); then sudo apt-get install "${available[@]}"; fi ;;
    arch)
      arch_cli=()
      for pkg in lazygit k9s fzf bat fastfetch ripgrep tree-sitter-cli go; do
        if pacman -Qq "$pkg" >/dev/null 2>&1 || pacman -Si "$pkg" >/dev/null 2>&1; then
          arch_cli+=("$pkg")
        fi
      done
      sudo pacman -S --needed "${apps[@]}" lua "${arch_cli[@]}" "${arch_hypr[@]}" ;;
    Darwin)
      brew install --formula --force-bottle tmux neovim zsh opencode lazygit
      brew install --cask ghostty ;;
    *) echo "Unsupported platform: $os" >&2; exit 1 ;;
  esac
fi

link() {
  local src="$repo/$1" dst="${2:-$config/$1}" backup=''
  [[ -e $src ]] || { echo "Missing $src" >&2; exit 1; }
  if [[ -L $dst && $dst -ef $src ]]; then return; fi
  if [[ $mode == check ]]; then
    echo "Missing or incorrect link: $dst -> $src" >&2
    exit 1
  fi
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
link update.sh "$HOME/scripts/update.sh"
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
if [[ -e $ghostty/config.ghostty || -L $ghostty/config.ghostty ]]; then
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

for cmd in "$HOME/.local/bin/update" "$config/tmux/status-right.sh" "$config/tmux/agent-status.sh"; do
  [[ -x $cmd ]] || { echo "Not executable: $cmd" >&2; exit 1; }
done
if [[ $(uname -s) == Linux ]]; then
  link hypr
  link quickshell
  link quickshell-lock
  link systemd/user/hyprland-session.target
  [[ -x $config/hypr/screenshot.sh ]] || { echo "Not executable: $config/hypr/screenshot.sh" >&2; exit 1; }
  "$BASH" "$repo/scripts/linux-tools.sh" "$mode"
fi
if [[ $mode == check ]]; then
  [[ $(command -v update || :) -ef $repo/update.sh ]] || { echo 'Check PATH for update' >&2; exit 1; }
  echo "Verified links and commands from $repo"
else
  echo 'Configs linked. Open a new Zsh session to use the updated commands.'
  if [[ $mode == install ]]; then
    case ${os:-} in
      fedora)
        cat <<'EOF'

Hyprland & Quickshell post-install (Fedora):
  1. Install JetBrainsMono Nerd Font (not in default Fedora repos):
     Download JetBrainsMono.tar.xz from https://github.com/ryanoasis/nerd-fonts/releases,
     extract into ~/.local/share/fonts/JetBrainsMono, and run: fc-cache -fv
  2. Set a wallpaper image at ~/.config/background (used by hyprpaper and quickshell-lock).
  3. Log out and select Hyprland at your display manager.
EOF
        ;;
      arch)
        cat <<'EOF'

Hyprland & Quickshell post-install (Arch Linux):
  1. Enable system services if not already active:
     sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon
  2. Set a wallpaper image at ~/.config/background (used by hyprpaper and quickshell-lock).
  3. Log out and select Hyprland (or run start-hyprland from a TTY).
EOF
        ;;
    esac
  fi
fi
