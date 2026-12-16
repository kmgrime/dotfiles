#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -P "$(dirname "$0")" && pwd)
font=JetBrainsMono
login=0
while (( $# )); do
  case $1 in
    --font)
      [[ ${2:-} =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || { echo 'Expected a Nerd Font family' >&2; exit 1; }
      font=$2
      shift ;;
    --no-fonts) font='' ;;
    --chsh) login=1 ;;
    -h|--help)
      echo 'Usage: ./install.sh [--font NAME | --no-fonts] [--chsh]'
      exit 0 ;;
    *) printf 'Unknown option: %s\n' "$1" >&2; exit 1 ;;
  esac
  shift
done

# Make sure a conflicting link cannot leave us with a half-configured shell.
"$repo/setup-symlinks.sh" --dry-run >/dev/null
"$repo/scripts/update.sh" --tools-only
if [[ -n $font ]]; then "$repo/scripts/fontinstaller.sh" "$font"; fi
"$repo/setup-symlinks.sh"
if [[ $login == 1 ]]; then
  shell=$(command -v zsh)
  if ! grep -Fxq "$shell" /etc/shells && [[ -x /bin/zsh ]]; then shell=/bin/zsh; fi
  if [[ $shell != "${SHELL:-}" ]]; then chsh -s "$shell"; fi
fi
echo 'Ready. Open a new zsh session to use the updated environment.'
