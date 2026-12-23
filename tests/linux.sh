#!/usr/bin/env bash
# Offline integration test. All destinations and package managers are isolated.
set -euo pipefail
repo=$(cd -P "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/dotfiles.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/test home" XDG_CONFIG_HOME="$tmp/config root" FIXTURE="$tmp"
mkdir -p "$tmp/bin" "$HOME/scripts" "$XDG_CONFIG_HOME"/{opencode,ghostty}
# Only these host utilities can be resolved. Even an installed system OpenCode
# must not be reachable by the test's simulated update command.
for cmd in bash dirname mktemp mkdir ln mv rm cp cat chmod grep tr tar gzip sha256sum jq readlink awk cmp unlink; do
  ln -s "$(type -P "$cmd")" "$tmp/bin/$cmd"
done
export PATH="$HOME/bin:$HOME/.opencode/bin:$tmp/bin:$HOME/.local/bin"
echo private > "$XDG_CONFIG_HOME/opencode/opencode.json"
echo previous > "$HOME/scripts/update.sh"
ln -s "$tmp/missing" "$XDG_CONFIG_HOME/ghostty/config.ghostty"

cat > "$tmp/bin/mock" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case ${0##*/} in
  uname)
    if [[ $1 == -s ]]; then echo "${KERNEL:-Linux}"; else echo "${CPU:-x86_64}"; fi ;;
  sed)
    if [[ ${!#} == /etc/os-release ]]; then echo "${OS_ID:-fedora}"; else exec /usr/bin/sed "$@"; fi ;;
  rpm) [[ $* == '-q --quiet fzf' || $* == '-q --quiet k9s' ]] ;;
  pacman)
    case $1 in
      -Qq) exit 1 ;;
      -Si) [[ ${2:-} != "${PACMAN_MISSING:-}" ]] ;;
      *) exit 1 ;;
    esac ;;
  sudo|brew|flatpak)
    echo "${0##*/} $*" >> "$FIXTURE/log"
    if [[ $* == 'dnf update '* ]]; then exit "${PACKAGE_RC:-0}"; fi ;;
  curl)
    url=${!#}
    echo "$url" >> "$FIXTURE/log"
    case $url in
      https://api.github.com/repos/*/releases/latest)
        repo=${url#https://api.github.com/repos/}
        cat "$FIXTURE/${repo%%/*}.json" ;;
      'https://go.dev/dl/?mode=json') cat "$FIXTURE/go.json" ;;
      https://opencode.ai/update/api/latest/cli/opencode) cat "$FIXTURE/opencode.json" ;;
      https://*/download/*|https://go.dev/dl/*|https://opencode.ai/files/*)
        while [[ $1 != -o ]]; do shift; done
        cp "$FIXTURE/${url##*/}" "$2" ;;
      *) exit 22 ;;
    esac ;;
esac
EOF
chmod +x "$tmp/bin/mock"
for cmd in uname sed rpm pacman sudo brew flatpak curl; do ln -s mock "$tmp/bin/$cmd"; done

# Each tool gets its actual archive layout. Scripts replace the downloaded executables.
fixture() {
  local tool=$1 source=$2 asset=$3 tag=$4 prefix=${5:-} hash
  local tree="$tmp/files/$tool-$version" member=$tool
  mkdir -p "$tree/$prefix"
  local ver=$version
  if [[ $tool == tmux ]]; then ver=${version%.*}; ver="${ver}a"; fi
  cat > "$tree/$prefix$tool" <<EOF
#!/bin/sh
if [ "\$1" = upgrade ]; then echo 'opencode upgrade' >> "\$FIXTURE/log"; exit 0; fi
if [ "\$1" = -V ]; then echo 'tmux $ver'; exit 0; fi
echo 'Version v$ver'
EOF
  chmod 755 "$tree/$prefix$tool"
  case $tool in
    go) mkdir -p "$tree/go/src"; cp "$tree/go/bin/go" "$tree/go/bin/gofmt" ;;
    nvim) mkdir -p "$tree/nvim/share/nvim/runtime" ;;
  esac
  if [[ $tool == tree-sitter ]]; then
    gzip -c "$tree/$tool" > "$tmp/$asset"
  else
    if [[ -n $prefix ]]; then member=${prefix%%/*}; fi
    tar -czf "$tmp/$asset" -C "$tree" "$member"
  fi
  hash=$(sha256sum < "$tmp/$asset")
  hash=${hash%% *}
  case $tool in
    go) printf '[{"stable":true,"files":[{"kind":"archive","os":"linux","arch":"%s","version":"%s","filename":"%s","sha256":"%s"}]}]' "$arch" "$tag" "$asset" "$hash" ;;
    opencode) printf '{"version":"%s","metadata":{"files":{"%s":{"sha256":"%s","url":"https://opencode.ai/files/%s"}}}}' "$version" "$asset" "$hash" "$asset" ;;
    *) printf '{"tag_name":"%s","draft":false,"prerelease":false,"assets":[{"name":"%s","digest":"sha256:%s"}]}' "$tag" "$asset" "$hash" ;;
  esac > "$tmp/$source.json"
}

releases() {
  local version=$1 arch=$2 cpu=x86_64 triple=x86_64-unknown-linux-musl node=x64 ff=amd64 cli=x64
  if [[ $arch == arm64 ]]; then
    cpu=arm64 triple=aarch64-unknown-linux-gnu node=arm64 ff=aarch64 cli=arm64
  elif ! grep -qw avx2 /proc/cpuinfo; then cli=x64-baseline; fi
  local tmux_ver="${version%.*}a"
  fixture nvim neovim "nvim-linux-$cpu.tar.gz" "v$version" nvim/bin/
  fixture tmux tmux "tmux-$tmux_ver-linux-$cpu.tar.gz" "v$tmux_ver"
  fixture lazygit jesseduffield "lazygit_${version}_linux_$cpu.tar.gz" "v$version"
  fixture k9s derailed "k9s_Linux_$arch.tar.gz" "v$version"
  fixture fzf junegunn "fzf-$version-linux_$arch.tar.gz" "v$version"
  fixture bat sharkdp "bat-v$version-$triple.tar.gz" "v$version" "bat-v$version-$triple/"
  fixture fastfetch fastfetch-cli "fastfetch-linux-$ff.tar.gz" "$version" fastfetch/usr/bin/
  fixture rg BurntSushi "ripgrep-$version-$triple.tar.gz" "$version" "ripgrep-$version-$triple/"
  fixture tree-sitter tree-sitter "tree-sitter-linux-$node.gz" "v$version"
  fixture go go "go$version.linux-$arch.tar.gz" "go$version" go/bin/
  fixture opencode opencode "opencode-linux-$cli.tar.gz" "$version"
}

install="$repo/install.sh"
update="$HOME/.local/bin/update"
"$install" --links-only
[[ ! -e $tmp/log && -L $update && $update -ef $repo/update.sh ]]
[[ -L $HOME/scripts/update.sh && $HOME/scripts/update.sh -ef $repo/update.sh ]]
grep -qx previous "$HOME"/scripts/update.sh.bak.*/update.sh
[[ $XDG_CONFIG_HOME/ghostty/config.ghostty -ef $repo/ghostty/config ]]
[[ ! -L $XDG_CONFIG_HOME/opencode && $(<"$XDG_CONFIG_HOME/opencode/opencode.json") == private ]]
releases 2.0.0 amd64
# The previous k9s installer left a regular file, sometimes with a different version.
printf '#!/bin/sh\necho "Version v1.9.0"\n' > "$HOME/.local/bin/k9s"
chmod +x "$HOME/.local/bin/k9s"
"$install"
"$install" --check
grep -q 'v1.9.0' "$HOME"/.local/bin/k9s.bak.*/k9s
grep -q '^sudo dnf install .*ghostty zsh git gcc tree helm ' "$tmp/log"
for cmd in nvim tmux lazygit k9s fzf bat fastfetch rg tree-sitter go gofmt; do
  [[ -L $HOME/bin/$cmd && -L $HOME/.local/bin/$cmd && -x $HOME/bin/$cmd ]]
done
: > "$tmp/log"
"$HOME/scripts/update.sh"
grep -qx 'sudo dnf update --exclude=tmux,k9s,neovim,lazygit,fzf,bat,fastfetch,ripgrep,tree-sitter-cli' "$tmp/log"
grep -qx 'sudo dnf remove --no-autoremove k9s fzf' "$tmp/log"
grep -qx 'flatpak update' "$tmp/log"
grep -qx 'opencode upgrade' "$tmp/log"
if grep -q '/download/' "$tmp/log"; then exit 1; fi
echo 'PASS: links, native packages, fresh installs, full update from legacy symlink and current-version skip'

releases 2.1.0 amd64
echo corrupt >> "$tmp/k9s_Linux_amd64.tar.gz"
: > "$tmp/log"
if "$update" > "$tmp/out" 2>&1; then exit 1; fi
grep -q 'SHA-256 mismatch' "$tmp/out"
[[ $(k9s version --short) == 'Version v2.0.0' && $(rg --version) == 'Version v2.1.0' ]]
if grep -q 'dnf remove' "$tmp/log"; then exit 1; fi
grep -qx 'flatpak update' "$tmp/log"
echo 'PASS: checksum failure preserves the working command and allows other updates'

releases 2.2.0 arm64
: > "$tmp/log"
rc=0
CPU=aarch64 PACKAGE_RC=37 "$update" || rc=$?
[[ $rc == 37 && $(readlink "$HOME/.local/bin/go") == */linux-arm64-2.2.0/bin/go ]]
if grep -q 'dnf remove' "$tmp/log"; then exit 1; fi
CPU=aarch64 "$install" --check
unlink "$HOME/bin/rg"
if CPU=aarch64 "$install" --check > "$tmp/out" 2>&1; then exit 1; fi
[[ ! -L $HOME/bin/rg ]]
CPU=aarch64 "$install" --links-only
CPU=aarch64 "$install" --check
echo 'PASS: arm64, independent updates, non-mutating link check and shortcut repair'

# A valid symlink can still be shadowed or point to an unrelated program.
ln -s "$HOME/bin/bat" "$tmp/bin/rg"
if PATH="$tmp/bin:$PATH" CPU=aarch64 "$install" --check > "$tmp/out" 2>&1; then exit 1; fi
grep -q 'rg resolves to' "$tmp/out"
unlink "$HOME/bin/gofmt"
ln -s "$HOME/bin/bat" "$HOME/bin/gofmt"
if CPU=aarch64 "$install" --links-only > "$tmp/out" 2>&1; then exit 1; fi
grep -q 'keeping existing path:' "$tmp/out"
[[ $(readlink "$HOME/bin/gofmt") == "$HOME/bin/bat" ]]
echo 'PASS: shadowed commands detected and unrelated shortcuts preserved'

: > "$tmp/log"
KERNEL=Darwin "$update"
[[ $(cat "$tmp/log") == $'brew update\nbrew upgrade --formula --force-bottle\nbrew upgrade --cask --greedy' ]]
echo 'PASS: macOS remains Homebrew-only'

# Arch prefers pacman when available, falls back to tarball if unavailable,
# and keeps only nvim, tmux and opencode tarball-native.
releases 2.2.0 amd64
arch_home="$tmp/arch home"
arch_cfg="$tmp/arch config"
mkdir -p "$arch_home/scripts" "$arch_cfg"/{opencode,ghostty}
: > "$tmp/log"
HOME="$arch_home" XDG_CONFIG_HOME="$arch_cfg" PATH="$arch_home/bin:$arch_home/.opencode/bin:$tmp/bin:$arch_home/.local/bin"   OS_ID=arch PACMAN_MISSING=bat "$install"
HOME="$arch_home" XDG_CONFIG_HOME="$arch_cfg" PATH="$arch_home/bin:$arch_home/.opencode/bin:$tmp/bin:$arch_home/.local/bin"   OS_ID=arch PACMAN_MISSING=bat "$install" --check
grep -q '^sudo pacman -S --needed .*lazygit k9s fzf fastfetch ripgrep tree-sitter-cli go ' "$tmp/log"
if grep -q '^sudo pacman -S --needed .* bat ' "$tmp/log"; then exit 1; fi
for cmd in nvim tmux bat; do
  [[ -L $arch_home/bin/$cmd && -L $arch_home/.local/bin/$cmd && -x $arch_home/bin/$cmd ]]
done
for cmd in lazygit k9s fzf fastfetch rg tree-sitter go gofmt; do
  [[ ! -e $arch_home/bin/$cmd && ! -L $arch_home/bin/$cmd ]]
done
[[ -x $arch_home/.opencode/bin/opencode ]]
echo 'PASS: Arch prefers pacman, falls back to tarball when missing, keeps nvim/tmux/opencode tarball-native'
