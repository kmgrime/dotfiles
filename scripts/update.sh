#!/usr/bin/env bash
set -euo pipefail

# setup-symlinks.sh installs absolute links at ~/.local/bin/update and ~/scripts/update.sh.
script=$(readlink "$0" || printf '%s' "$0")
lib=$(cd -P "$(dirname "$script")/lib" && pwd)
# shellcheck source=lib/common.sh
source "$lib/common.sh"
# shellcheck source=lib/tools.sh
source "$lib/tools.sh"
# shellcheck source=lib/packages.sh
source "$lib/packages.sh"
# shellcheck source=lib/system.sh
source "$lib/system.sh"

usage() {
  cat <<'EOF'
Usage: update [--check] [--force] [--tools-only] [TOOL ...]
  No arguments  Upgrade OS packages, tools, Flatpak and interactive firmware.
  --tools-only  Install or upgrade the listed applications only (default: all).
  --check       Show local and available versions without installing anything.
  --force       Bypass cached release metadata, even with --check.
  TOOL ...      Select tools; skips system maintenance.

Tools: ghostty tmux git zsh gcc lua tree nvim go opencode fzf lazygit bat rg
       k9s tree-sitter fastfetch
EOF
}

check=0 force=0 full=1 all=0
native=() binaries=() requested=() failed=()
seen=' '
for tool in "$@"; do
  case $tool in
    -h|--help) usage; exit 0 ;;
    --check) check=1; full=0; continue ;;
    --force) force=1; continue ;;
    --tools-only) full=0; continue ;;
    neovim) tool=nvim ;;
    ripgrep) tool=rg ;;
  esac
  case $tool in
    ghostty|tmux|git|zsh|gcc|lua|tree) kind=native ;;
    nvim|go|opencode|fzf|lazygit|bat|rg|k9s|tree-sitter|fastfetch) kind=binary ;;
    *) usage >&2; die "Unknown tool or option: $tool" ;;
  esac
  # Aliases and repeated names must never launch competing workers.
  if [[ $seen == *" $tool "* ]]; then continue; fi
  seen+="$tool "
  requested+=("$tool")
  if [[ $kind == native ]]; then native+=("$tool"); else binaries+=("$tool"); fi
done
if (( ${#requested[@]} == 0 )); then
  all=1
  native=(ghostty tmux git zsh gcc lua tree)
  binaries=(nvim go opencode fzf lazygit bat rg k9s tree-sitter fastfetch)
  requested=("${native[@]}" "${binaries[@]}")
else
  full=0
fi

make_stage() {
  stage=$(mktemp -d "$1/dotfiles-update.XXXXXXXX")
  trap 'rm -rf "$stage"' EXIT
  trap 'exit 130' INT TERM HUP
}

finish_updates() {
  local tool result
  for tool in "$@"; do
    if [[ -s $stage/$tool.err ]]; then cat "$stage/$tool.err" >&2; fi
    if [[ ! -f $stage/$tool.out ]]; then
      if [[ -s $stage/$tool.pending ]]; then cat "$stage/$tool.pending"; fi
      failed+=("$tool")
      continue
    fi
    cat "$stage/$tool.out"
    if [[ $check == 1 || ! -f $stage/$tool.plan ]]; then continue; fi
    # Keep errexit inside each install, but continue with unrelated tools on failure.
    set +e
    (set -e; install_binary "$tool")
    result=$?
    set -e
    if (( result )); then failed+=("$tool"); fi
  done
}

platform
printf 'Platform: %s/%s\n' "$distro" "$arch"
if [[ $check == 1 ]]; then
  make_stage "${TMPDIR:-/tmp}"
  printf '%-12s %-14s    %-14s %s\n' Tool Installed Available Source
fi
if [[ $full == 1 ]]; then upgrade_system; fi
if (( ${#native[@]} )); then manage_packages "${native[@]}"; fi
if (( ${#binaries[@]} )); then
  need curl
  need jq
  need xargs
  if [[ $check == 0 ]]; then
    mkdir -p "$HOME/.local/opt"
    make_stage "$HOME/.local/opt"
    echo 'Checking releases and downloading updates...'
  fi
  # Both BSD and GNU xargs can keep four workers busy, including on Bash 3.2.
  # Individual result files distinguish partial failures from successful jobs.
  printf '%s\n' "${binaries[@]}" | xargs -n 1 -P 4 "$BASH" "$lib/prepare.sh" \
    "$stage" "$os" "$arch" "$check" "$force" || :
fi
if [[ $check == 1 ]]; then
  finish_updates "${requested[@]}"
elif (( ${#binaries[@]} )); then
  finish_updates "${binaries[@]}"
fi
if [[ $full == 1 && $os == linux ]]; then linux_extras; fi
if (( ${#failed[@]} )); then die "Failed: ${failed[*]}"; fi
