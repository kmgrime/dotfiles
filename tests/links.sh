#!/usr/bin/env bash
# Offline integration test: every destination is inside this disposable home.
set -euo pipefail
repo=$(cd -P "$(dirname "$0")/.." && pwd)
linker="$repo/setup-symlinks.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-links.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/test home" XDG_CONFIG_HOME="$tmp/config root" XDG_STATE_HOME="$tmp/state"
mkdir -p "$HOME/scripts" "$XDG_CONFIG_HOME"/{opencode,nvim,ghostty} "$tmp/bin"
echo original > "$HOME/.zshrc"
echo legacy > "$HOME/scripts/update.sh"
echo local > "$XDG_CONFIG_HOME/nvim/init.lua"
echo private > "$XDG_CONFIG_HOME/opencode/opencode.json"

originals_intact() {
  [[ ! -L $HOME/.zshrc && $(<"$HOME/.zshrc") == original ]]
  [[ $(<"$HOME/scripts/update.sh") == legacy ]]
  [[ ! -L $XDG_CONFIG_HOME/nvim && $(<"$XDG_CONFIG_HOME/nvim/init.lua") == local ]]
  [[ ! -L $HOME/.local/bin/update && ! -L $XDG_CONFIG_HOME/opencode/cli.json ]]
}

"$linker" --dry-run >/dev/null
originals_intact
[[ ! -e $XDG_STATE_HOME ]]

# A conflict late in the file list must prevent even the first link.
ln -s "$tmp/other" "$XDG_CONFIG_HOME/ghostty/config"
if "$linker" >"$tmp/log" 2>&1; then exit 1; fi
grep -q 'Already linked elsewhere' "$tmp/log"
originals_intact
unlink "$XDG_CONFIG_HOME/ghostty/config"

# Simulate an OS failure after both a file and a directory have been backed up.
cat > "$tmp/bin/ln" <<'EOF'
#!/bin/sh
if [ "$3" = "$XDG_CONFIG_HOME/nvim" ]; then exit 1; fi
exec /bin/ln "$@"
EOF
chmod +x "$tmp/bin/ln"
if PATH="$tmp/bin:$PATH" "$linker" >"$tmp/log" 2>&1; then exit 1; fi
grep -q Restored "$tmp/log"
originals_intact

"$linker"
[[ $HOME/.zshrc -ef $repo/.zshrc && $XDG_CONFIG_HOME/nvim -ef $repo/nvim ]]
[[ $XDG_CONFIG_HOME/opencode/cli.json -ef $repo/opencode/cli.json ]]
[[ ! -L $XDG_CONFIG_HOME/opencode && $(<"$XDG_CONFIG_HOME/opencode/opencode.json") == private ]]
"$HOME/.local/bin/update" --help >/dev/null
"$linker"
"$linker" --restore
originals_intact
echo 'Link preflight, rollback, re-run and restore passed.'
