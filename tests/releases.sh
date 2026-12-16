#!/usr/bin/env bash
# Supply a local release in place of GitHub. No network or package manager needed.
set -euo pipefail
repo=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-releases.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PATH="$tmp/bin:$PATH" XDG_STATE_HOME="$tmp/state" XDG_CACHE_HOME="$tmp/cache"
export FIXTURE="$tmp"
mkdir -p "$HOME/.local/bin" "$tmp/bin"
cat > "$tmp/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -eu
printf '%s\n' "${!#}" >> "$FIXTURE/requests"
case ${!#} in
  https://github.com/junegunn/fzf/releases/latest) printf 'https://github.com/junegunn/fzf/releases/tag/v1.0.0' ;;
  https://api.github.com/repos/junegunn/fzf/releases/latest|https://api.github.com/repos/jesseduffield/lazygit/releases/latest)
    cat "$FIXTURE/release.json" ;;
  https://fixture.invalid/*)
    url=${!#}
    tool=${url##*/}
    while [[ $1 != -o ]]; do shift; done
    if [[ -p $FIXTURE/gate && $tool == fzf ]]; then
      # Force the second download to finish before the first, without sleeps.
      read -r -t 10 _ < "$FIXTURE/gate" || exit 1
    fi
    cp "$FIXTURE/archive" "$2"
    if [[ -p $FIXTURE/gate && $tool == lazygit ]]; then echo done > "$FIXTURE/gate"; fi ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/curl"

release() {
  printf '#!/bin/sh\necho %s\n' "$1" > "$tmp/fzf"
  chmod +x "$tmp/fzf"
  cp "$tmp/fzf" "$tmp/lazygit"
  tar -czf "$tmp/archive" -C "$tmp" fzf lazygit
  jq -n --arg ver "$1" --arg hash "$(openssl dgst -sha256 < "$tmp/archive" | awk '{print $NF}')" '
    {tag_name: ("v" + $ver), draft:false, prerelease:false,
     assets: [ ("linux", "darwin") as $os | ("amd64", "arm64") as $cpu |
       ($cpu | sub("amd64"; "x86_64")) as $lg |
       {name: "fzf-\($ver)-\($os)_\($cpu).tar.gz", digest: ("sha256:" + $hash),
        browser_download_url:"https://fixture.invalid/fzf"},
       {name: "lazygit_\($ver)_\($os)_\($lg).tar.gz", digest: ("sha256:" + $hash),
        browser_download_url:"https://fixture.invalid/lazygit"} ]}' > "$tmp/release.json"
}

cmd="$repo/scripts/update.sh"
exe="$HOME/.local/bin/fzf"
release 1.0.0
"$cmd" --check fzf
[[ ! -e $exe && ! -e $XDG_CACHE_HOME && ! -e $XDG_STATE_HOME ]]
"$cmd" fzf
[[ -L $exe && $("$exe" --version) == 1.0.0 ]]
first=$(readlink "$exe")
# A 15-minute-old entry is still fresh, but --force must see the new version.
release 1.1.0
if [[ $(uname -s) == Darwin ]]; then
  stamp=$(date -v-15M +%Y%m%d%H%M)
else
  stamp=$(date -d '15 minutes ago' +%Y%m%d%H%M)
fi
touch -t "$stamp" "$XDG_CACHE_HOME"/dotfiles/*.json
: > "$tmp/requests"
"$cmd" --check fzf > "$tmp/log"
[[ ! -s $tmp/requests ]]
"$cmd" --check --force fzf > "$tmp/log"
grep -q '1.0.0 .*-> 1.1.0' "$tmp/log"
[[ $(readlink "$exe") == "$first" ]]
# An unchanged public release tag needs neither a fresh API call nor a download.
unlink "$tmp/archive"
unlink "$tmp/release.json"
touch -t 202001010000 "$XDG_CACHE_HOME"/dotfiles/*.json
"$cmd" fzf
# Matching a version isn't sufficient when the old executable is unmanaged.
unlink "$exe"
cp "$first" "$exe"
"$cmd" fzf
[[ -L $exe ]]
cmp "$first" "$XDG_STATE_HOME"/dotfiles/binaries/*/fzf
release 2.0.0
printf 'bad download\n' >> "$tmp/archive"
if "$cmd" --force fzf > "$tmp/log" 2>&1; then exit 1; fi
grep -q 'Checksum mismatch' "$tmp/log"
[[ $(readlink "$exe") == "$first" && $("$exe" --version) == 1.0.0 ]]
release 3.0.0
# One unavailable tool must fail the command, but not block the other installs.
mkfifo "$tmp/gate"
exec 7<> "$tmp/gate"
if "$cmd" --force fzf rg lazygit ripgrep fzf > "$tmp/log" 2>&1; then exit 1; fi
exec 7>&-
grep -q 'Failed: rg$' "$tmp/log"
[[ $(grep -c '/BurntSushi/ripgrep/' "$tmp/requests") == 1 ]]
[[ $(awk '/^Activated/ {print $2}' "$tmp/log") == $'fzf\nlazygit' ]]
[[ $("$HOME/.local/bin/lazygit" --version) == 3.0.0 ]]
[[ $("$exe" --version) == 3.0.0 && $("$first" --version) == 1.0.0 ]]
echo 'Cache, forced checks, integrity, parallel downloads, partial failure and ordered activation passed.'
