#!/usr/bin/env bash
set -euo pipefail

script=$(readlink "$0" || printf '%s' "$0")
lib=$(cd -P "$(dirname "$script")/lib" && pwd)
# shellcheck source=lib/common.sh
source "$lib/common.sh"
# shellcheck source=lib/releases.sh
source "$lib/releases.sh"

case ${1:-} in
  -h|--help)
    echo 'Usage: fontinstaller.sh [--list | FONT ...] (default: JetBrainsMono)'
    exit 0 ;;
  --list) check=1 ;;
esac
platform
need curl
need jq
github_release ryanoasis/nerd-fonts
if [[ ${1:-} == --list ]]; then
  jq -r '.assets[].name | select(endswith(".zip")) | rtrimstr(".zip")' <<< "$release" | sort
  exit 0
fi

need unzip
if [[ $# == 0 ]]; then set -- JetBrainsMono; fi
if [[ $os == darwin ]]; then
  fonts="$HOME/Library/Fonts"
else
  fonts="${XDG_DATA_HOME:-$HOME/.local/share}/fonts"
fi
for font in "$@"; do
  [[ $font =~ ^[A-Za-z0-9_-]+$ ]] || die "Invalid font family: $font"
  github_asset "$font.zip"
done

mkdir -p "$fonts"
work=$(mktemp -d "$fonts/.nerdfonts.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
changed=0
for font in "$@"; do
  github_asset "$font.zip"
  dest="$fonts/NerdFont-$font"
  if [[ -f $dest/.digest && $(<"$dest/.digest") == "$digest" && -n $(find "$dest" -name '*.[ot]tf' -print) ]]; then
    printf '%s %s is current\n' "$font" "$version"
    continue
  fi
  if [[ -L $dest || ( -e $dest && ! -f $dest/.digest ) ]]; then die "Unmanaged font folder: $dest"; fi
  download "$work/$font.zip"
  mkdir "$work/$font"
  unzip -qj "$work/$font.zip" '*.[ot]tf' -d "$work/$font"
  printf '%s\n' "$digest" > "$work/$font/.digest"
  if [[ -d $dest ]]; then mv "$dest" "$work/$font.old"; fi
  if ! mv "$work/$font" "$dest"; then
    if [[ -d $work/$font.old ]]; then mv "$work/$font.old" "$dest"; fi
    die "Could not activate $font"
  fi
  changed=1
  printf 'Installed %s %s in %s\n' "$font" "$version" "$dest"
done
if [[ $os == linux && $changed == 1 ]] && have fc-cache; then fc-cache -f "$fonts"; fi
