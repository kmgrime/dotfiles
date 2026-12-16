#!/usr/bin/env bash
# Only manage explicitly listed destinations. In particular, OpenCode's config
# directory also contains per-machine permissions, commands and services.
set -euo pipefail
umask 077

repo=$(cd -P "$(dirname "$0")" && pwd)
config=${XDG_CONFIG_HOME:-$HOME/.config}
state=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/links
sources=() targets=() pending=()

die() { printf 'error: %s\n' "$*" >&2; exit 1; }
usage() { echo 'Usage: ./setup-symlinks.sh [--dry-run | --restore [BACKUP_ID]]'; }
case ${1:-} in
  -h|--help) usage; exit 0 ;;
  --restore) (( $# <= 2 )) || die "$(usage)" ;;
  --dry-run|'') (( $# <= 1 )) || die "$(usage)" ;;
  *) die "$(usage)" ;;
esac
for root in "$HOME" "$config" "$state" "$repo"; do
  [[ $root == /* && $root != *$'\t'* && $root != *$'\n'* ]] || die "Invalid root: $root"
done

link() {
  sources+=("$repo/$1")
  targets+=("$2")
}
link .zshrc "$HOME/.zshrc"
link .tmux.conf "$HOME/.tmux.conf"
link scripts/update.sh "$HOME/.local/bin/update"
for name in update.sh fontinstaller.sh; do
  # Keep old aliases working on machines that already have ~/scripts.
  if [[ ${1:-} == --restore || -e $HOME/scripts/$name || -L $HOME/scripts/$name ]]; then
    link "scripts/$name" "$HOME/scripts/$name"
  fi
done
link nvim "$config/nvim"
for file in tmux/{status-right,agent-status}.sh btop/{btop.conf,themes/rose-pine.theme} \
            ghostty/themes/gruvbox-dark-soft lazygit/config.yml k9s/{config,aliases}.yaml \
            opencode/cli.json opencode/themes/{rose-pine-moon,transparent}.json \
            opencode/plugins/tmux-status/tui.ts; do
  link "$file" "$config/$file"
done
for skin in "$repo"/k9s/skins/*.yaml; do
  link "k9s/skins/${skin##*/}" "$config/k9s/skins/${skin##*/}"
done
ghostty="$config/ghostty"
if [[ $(uname -s) == Darwin && -d $HOME/Library/Application\ Support/com.mitchellh.ghostty ]]; then
  ghostty="$HOME/Library/Application Support/com.mitchellh.ghostty"
fi
if [[ -e $ghostty/config.ghostty ]]; then
  link ghostty/config "$ghostty/config.ghostty"
else
  link ghostty/config "$ghostty/config"
fi

known_pair() {
  local i
  for i in "${!sources[@]}"; do
    if [[ ${sources[i]} == "$1" && ${targets[i]} == "$2" ]]; then return 0; fi
  done
  return 1
}

restore() {
  local phase=$1 index src dst
  while IFS=$'\t' read -r index src dst; do
    if [[ ! $index =~ ^[0-9]+$ ]] || ! known_pair "$src" "$dst"; then
      die "Unknown link in $run/manifest"
    fi
    if [[ -L $dst && $(readlink "$dst") == "$src" ]]; then
      if [[ $phase == apply ]]; then unlink "$dst"; fi
    elif [[ -L $dst || -e $dst ]]; then
      # A failed move or an already restored file has no saved counterpart.
      if [[ -e $run/$index ]]; then die "Refusing to overwrite $dst"; fi
      continue
    fi
    if [[ $phase == apply && -e $run/$index ]]; then mv "$run/$index" "$dst"; fi
  done < "$run/manifest"
  if [[ $phase == apply ]]; then
    mv "$run/manifest" "$run/restored"
    printf 'Restored %s\n' "$run"
  fi
}

if [[ ${1:-} == --restore ]]; then
  id=${2:-}
  if [[ -z $id && -f $state/latest ]]; then id=$(<"$state/latest"); fi
  [[ $id =~ ^[0-9]{8}-[0-9]{6}\.[a-zA-Z0-9]+$ ]] || die 'No valid backup ID'
  run="$state/$id"
  [[ -f $run/manifest ]] || die "No active backup at $run"
  restore check
  restore apply
  exit 0
fi

# Validate the entire plan before moving anything. Do not follow a previous
# whole-directory OpenCode link or silently retarget an unrelated symlink.
[[ ! -L $config/opencode ]] || die "Resolve the existing directory link at $config/opencode first"
for i in "${!sources[@]}"; do
  src=${sources[i]} dst=${targets[i]}
  [[ -e $src && ! -L $src ]] || die "Missing or external source: $src"
  if [[ $dst -ef $src ]]; then continue; fi
  [[ ! -L $dst ]] || die "Already linked elsewhere: $dst -> $(readlink "$dst")"
  parent=${dst%/*}
  dir=$parent
  while [[ $dir == "$config/"* ]]; do
    [[ ! -L $dir ]] || die "Refusing to write through directory link: $dir"
    dir=${dir%/*}
  done
  while [[ ! -d $parent ]]; do
    [[ ! -e $parent && ! -L $parent ]] || die "Not a directory: $parent"
    parent=${parent%/*}
    [[ -n $parent ]] || die "No parent for $dst"
  done
  [[ -w $parent ]] || die "Not writable: $parent"
  pending+=("$i")
  if [[ ${1:-} == --dry-run ]]; then printf 'link: %s -> %s\n' "$dst" "$src"; fi
done
if (( ${#pending[@]} == 0 )); then echo 'All links are current.'; exit 0; fi
if [[ ${1:-} == --dry-run ]]; then exit 0; fi

mkdir -p "$state"
run=$(mktemp -d "$state/$(date +%Y%m%d-%H%M%S).XXXXXXXX")
printf 'Backup: %s\n' "$run"
: > "$run/manifest"
trap 'restore apply' EXIT
trap 'exit 1' INT TERM HUP
for i in "${pending[@]}"; do
  src=${sources[i]} dst=${targets[i]}
  mkdir -p "${dst%/*}"
  printf '%s\t%s\t%s\n' "$i" "$src" "$dst" >> "$run/manifest"
  if [[ -e $dst ]]; then mv "$dst" "$run/$i"; fi
  ln -s "$src" "$dst"
  [[ -L $dst && $dst -ef $src ]] || die "Could not verify $dst"
done
printf '%s\n' "${run##*/}" > "$run/latest"
mv "$run/latest" "$state/latest"
trap - EXIT INT TERM HUP
printf 'Linked %d paths. Undo with ./setup-symlinks.sh --restore %s\n' "${#pending[@]}" "${run##*/}"
