#!/usr/bin/env bash
set -euo pipefail

enable=false
case $#:${1:-} in
  0:) ;;
  1:--enable) enable=true ;;
  *) echo 'Usage: ./sddm/install.sh [--enable]' >&2; exit 2 ;;
esac

dir=$(cd -P "$(dirname "$0")" && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')

case $os in
  arch)
    sudo pacman -S --needed sddm xorg-xsetroot xorg-xrandr ;;
  fedora)
    sudo dnf install -y sddm xsetroot xrandr ;;
  *)
    echo "Unsupported OS for SDDM install: $os" >&2
    exit 1 ;;
esac

sudo install -d -m 755 /etc/sddm /etc/sddm.conf.d /usr/share/sddm/themes/rose-pine
sudo install -m 644 "$dir/10-custom.conf" /etc/sddm.conf.d/10-custom.conf
sudo install -m 755 "$dir/Xsetup" /etc/sddm/Xsetup
sudo install -m 644 "$dir/themes/rose-pine/metadata.desktop" /usr/share/sddm/themes/rose-pine/metadata.desktop
sudo install -m 644 "$dir/themes/rose-pine/theme.conf" /usr/share/sddm/themes/rose-pine/theme.conf
sudo install -m 644 "$dir/themes/rose-pine/Main.qml" /usr/share/sddm/themes/rose-pine/Main.qml

if [[ -f $config/background ]]; then
  sudo install -m 644 "$config/background" /usr/share/sddm/themes/rose-pine/background.png
fi

if [[ -f /var/lib/AccountsService/icons/$USER ]]; then
  sudo install -d -m 755 /usr/share/sddm/faces
  sudo ln -sf "/var/lib/AccountsService/icons/$USER" "/usr/share/sddm/faces/$USER.face.icon"
fi

if [[ ! -f /var/lib/sddm/state.conf && -f /usr/share/wayland-sessions/hyprland.desktop ]]; then
  sudo install -d -m 750 -o sddm -g sddm /var/lib/sddm
  printf '[Last]\nSession=/usr/share/wayland-sessions/hyprland.desktop\nUser=%s\n' "$USER" \
    | sudo tee /var/lib/sddm/state.conf >/dev/null
  sudo chown sddm:sddm /var/lib/sddm/state.conf
  sudo chmod 644 /var/lib/sddm/state.conf
fi

if [[ $enable == true ]]; then
  sudo systemctl enable --force sddm.service
  echo "SDDM config installed and enabled for next reboot."
else
  echo "SDDM config installed. Run 'sudo systemctl enable --force sddm.service' to activate it."
fi
