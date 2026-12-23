#!/usr/bin/env bash
# Shared by install.sh and update.sh. Each tool runs in its own subshell.
set -euo pipefail

mode=${1:-}
case $mode in install|update|links|check) ;; *) exit 2 ;; esac
bin="$HOME/.local/bin"
os=$(uname -s)
if [[ $os == Linux ]]; then os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); fi

pacman_pkg() {
  case $1 in
    rg) echo ripgrep ;;
    tree-sitter) echo tree-sitter-cli ;;
    *) echo "$1" ;;
  esac
}

# Only Neovim, tmux and OpenCode stay tarball-native on Arch; other tools prefer
# pacman when available and fall back to tarballs otherwise.
native_tools=(nvim tmux)
optional_tools=(lazygit k9s fzf bat fastfetch rg tree-sitter go)
tools=("${native_tools[@]}")
if [[ $os == arch ]]; then
  for candidate in "${optional_tools[@]}"; do
    pkg=$(pacman_pkg "$candidate")
    if ! pacman -Qq "$pkg" >/dev/null 2>&1 && ! pacman -Si "$pkg" >/dev/null 2>&1; then
      tools+=("$candidate")
    fi
  done
else
  tools+=("${optional_tools[@]}")
fi

case $(uname -m) in
  x86_64|amd64)
    arch=amd64 cpu=x86_64 node=x64 ff=amd64 triple=x86_64-unknown-linux-musl ;;
  aarch64|arm64)
    arch=arm64 cpu=arm64 node=arm64 ff=aarch64 triple=aarch64-unknown-linux-gnu ;;
  *) echo "Unsupported Linux architecture: $(uname -m)" >&2; exit 1 ;;
esac

die() { echo "$tool: $*" >&2; exit 1; }
fetch() {
  curl -qfsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 \
    --retry 2 --max-time 30 "$@"
}

# Pin the URL and checksum to the same stable release, even if latest changes.
github() {
  local json tag
  json=$(fetch "https://api.github.com/repos/$1/releases/latest")
  tag=$(jq -er 'select(.draft == false and .prerelease == false) | .tag_name' <<< "$json")
  version=${tag#v}
  asset=${2/VERSION/$version}
  digest=$(jq -er --arg file "$asset" '.assets[] | select(.name == $file) | .digest' <<< "$json") ||
    die "missing release or checksum for $asset"
  url="https://github.com/$1/releases/download/$tag/$asset"
}

release() {
  local json variant
  case $tool in
    nvim) github neovim/neovim "nvim-linux-$cpu.tar.gz" ;;
    tmux) github tmux/tmux-builds "tmux-VERSION-linux-$cpu.tar.gz" ;;
    lazygit) github jesseduffield/lazygit "lazygit_VERSION_linux_$cpu.tar.gz" ;;
    k9s) github derailed/k9s "k9s_Linux_$arch.tar.gz" ;;
    fzf) github junegunn/fzf "fzf-VERSION-linux_$arch.tar.gz" ;;
    bat) github sharkdp/bat "bat-vVERSION-$triple.tar.gz" ;;
    fastfetch) github fastfetch-cli/fastfetch "fastfetch-linux-$ff.tar.gz" ;;
    rg) github BurntSushi/ripgrep "ripgrep-VERSION-$triple.tar.gz" ;;
    tree-sitter) github tree-sitter/tree-sitter "tree-sitter-linux-$node.gz" ;;
    go)
      json=$(fetch 'https://go.dev/dl/?mode=json' | jq -ce --arg arch "$arch" '
        first(.[] | select(.stable) | .files[] |
          select(.kind == "archive" and .os == "linux" and .arch == $arch))')
      version=$(jq -er '.version' <<< "$json")
      version=${version#go}
      asset="go$version.linux-$arch.tar.gz"
      digest=sha256:$(jq -er --arg file "$asset" 'select(.filename == $file) | .sha256' <<< "$json")
      url="https://go.dev/dl/$asset" ;;
    opencode)
      variant=$node
      if [[ $node == x64 ]] && ! grep -qw avx2 /proc/cpuinfo; then variant=x64-baseline; fi
      asset="opencode-linux-$variant.tar.gz"
      json=$(fetch https://opencode.ai/update/api/latest/cli/opencode)
      version=$(jq -er '.version | select(startswith("2."))' <<< "$json")
      digest=sha256:$(jq -er --arg file "$asset" '.metadata.files[$file].sha256' <<< "$json")
      url=$(jq -er --arg file "$asset" '.metadata.files[$file].url' <<< "$json")
      [[ $url == https://opencode.ai/* ]] || die 'unexpected CLI download URL' ;;
  esac
  if [[ $tool == tmux ]]; then
    [[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?[a-z]?$ ]] || die 'invalid stable version'
  else
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'invalid stable version'
  fi
  [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || die "invalid SHA-256 for $asset"
}

tool_version() {
  local text
  case $tool in
    go) text=$(GOTOOLCHAIN=local "$1" version) || return 1 ;;
    k9s) text=$(NO_COLOR=1 "$1" version --short | awk '$1 == "Version" {print $2}') || return 1 ;;
    lazygit) text=$("$1" --version) || return 1; text=${text#*version=} ;;
    tmux) text=$("$1" -V) || return 1 ;;
    *) text=$("$1" --version) || return 1 ;;
  esac
  if [[ $tool == tmux ]]; then
    [[ $text =~ ([0-9]+\.[0-9]+(\.[0-9]+)?[a-z]?)([[:space:],]|$) ]] || die "unrecognized version from $1"
  else
    [[ $text =~ ([0-9]+\.[0-9]+\.[0-9]+)([[:space:],]|$) ]] || die "unrecognized version from $1"
  fi
  printf '%s\n' "${BASH_REMATCH[1]}"
}

stage() {
  local actual
  mkdir -p "$1"
  work=$(mktemp -d "$1/.install.XXXXXXXX")
  trap 'rm -rf -- "$work"' EXIT
  echo "Downloading $asset"
  fetch --max-time 300 -o "$work/archive" "$url"
  actual=$(sha256sum < "$work/archive")
  [[ $digest == "sha256:${actual%% *}" ]] || die "SHA-256 mismatch for $asset"

  mkdir -p "$work/tree/bin"
  case $tool in
    # Keep the runtime, libraries and data files alongside their executables.
    nvim|go) tar -xzf "$work/archive" -C "$work/tree" --strip-components=1 ;;
    fastfetch) tar -xzf "$work/archive" -C "$work/tree" --strip-components=2 ;;
    tree-sitter) gzip -dc "$work/archive" > "$work/tree/bin/$tool" ;;
    bat|rg) tar -xOzf "$work/archive" "${asset%.tar.gz}/$tool" > "$work/tree/bin/$tool" ;;
    *) tar -xOzf "$work/archive" "$tool" > "$work/tree/bin/$tool" ;;
  esac
  chmod 755 "$work/tree/bin/$tool"
  verify_tree "$work/tree"
  printf '%s\n' "$digest" > "$work/tree/.digest"
}

verify_tree() {
  local path=$1 found
  [[ -x $path/bin/$tool && -f $path/bin/$tool ]] || die "missing executable in $path"
  case $tool in
    go) [[ -x $path/bin/gofmt && -d $path/src ]] || die 'incomplete Go installation' ;;
    nvim) [[ -d $path/share/nvim/runtime ]] || die 'missing Neovim runtime' ;;
  esac
  found=$(tool_version "$path/bin/$tool")
  [[ $found == "$version" ]] || die "expected $version, got $found"
}

check_path() {
  local resolved
  resolved=$(type -P "$1" || :)
  if [[ ! $resolved -ef $2 ]]; then
    echo "$1 resolves to ${resolved:-nothing}; expected $2. Start a fresh Zsh." >&2
    # A first install can precede the first Zsh session. During update this
    # must fail so that we never offer to remove an RPM still in use.
    if [[ $mode == check || $mode == update ]]; then exit 1; fi
  fi
}

# Refuse conflicts before switching either half of a pair such as go/gofmt.
check_destination() {
  local dst="$bin/$1" shortcut="$HOME/bin/$1"
  if [[ -L $dst ]]; then
    [[ $(readlink "$dst") == "$HOME/.local/opt/$tool"/linux-*/bin/"$1" ]] || die "keeping unrelated link: $dst"
  elif [[ -e $dst ]]; then
    [[ ($1 == k9s || $1 == tmux) && -f $dst && -x $dst ]] || die "keeping existing file: $dst"
  fi
  if [[ -e $shortcut || -L $shortcut ]]; then
    [[ -L $shortcut && $(readlink "$shortcut") == "$dst" ]] || die "keeping existing path: $shortcut"
  fi
}

# Only these commands get priority over /usr/bin. Leave other user files alone.
shortcut() {
  local src="$bin/$1" dst="$HOME/bin/$1"
  [[ -f $src && -x $src ]] || die "not executable: $src"
  if [[ $mode != check && ! -e $dst && ! -L $dst ]]; then
    mkdir -p "$HOME/bin"
    ln -sT "$src" "$dst"
  fi
  [[ -L $dst && $(readlink "$dst") == "$src" && $dst -ef $src ]] || die "expected $dst -> $src"
  check_path "$1" "$src"
}

manage_tool() {
  local root="$HOME/.local/opt/$tool" target name src dst backup
  local names=("$tool")
  if [[ $tool == go ]]; then names+=(gofmt); fi
  for name in "${names[@]}"; do check_destination "$name"; done
  if [[ $mode == links ]]; then
    for name in "${names[@]}"; do
      if [[ -e $bin/$name || -L $bin/$name ]]; then shortcut "$name"; fi
    done
    return
  fi

  if [[ $mode == check ]]; then
    [[ -x $bin/$tool ]] || die "missing $bin/$tool"
    version=$(tool_version "$bin/$tool")
  else
    release
  fi
  target="$root/linux-$arch-$version"
  if [[ $mode != check && ! -e $target && ! -L $target ]]; then
    stage "$root"
    mv -T "$work/tree" "$target"
  else
    [[ ! -L $target && -f $target/.digest ]] || die "unexpected release directory: $target"
    if [[ $mode != check && $(<"$target/.digest") != "$digest" ]]; then
      die "saved release checksum differs for $target"
    fi
    verify_tree "$target"
  fi

  for name in "${names[@]}"; do
    src="$target/bin/$name" dst="$bin/$name"
    if [[ $mode != check && ( ! -L $dst || $(readlink "$dst") != "$src" ) ]]; then
      if [[ -f $dst && ! -L $dst ]]; then
        # The previous k9s updater installed a regular file. Retain any different binary.
        if ! cmp -s "$src" "$dst"; then
          backup=$(mktemp -d "$dst.bak.XXXXXXXX")
          cp -p "$dst" "$backup/"
          echo "Saved $dst in $backup"
        fi
      fi
      mkdir -p "$bin"
      ln -sfT "$src" "$dst"
    fi
    [[ -L $dst && $dst -ef $src ]] || die "expected $dst -> $src"
    shortcut "$name"
  done
  echo "$tool $version"
}

manage_opencode() {
  local dir="$HOME/.opencode/bin" cli
  if [[ $mode == links ]]; then return; fi
  cli="$dir/opencode"
  if [[ ! -x $cli ]]; then cli=$(type -P opencode || :); fi
  if [[ -z $cli ]]; then
    [[ $mode != check ]] || die 'missing CLI'
    [[ ! -e $dir/opencode && ! -L $dir/opencode ]] || die "keeping existing path: $dir/opencode"
    release
    stage "$dir"
    cli="$dir/opencode"
    mv -T "$work/tree/bin/opencode" "$cli"
  elif [[ $mode == update ]]; then
    "$cli" upgrade
  fi
  check_path opencode "$cli"
  "$cli" --version
}

# Keep errexit inside each installation, but finish unrelated tools on failure.
failed=()
for tool in "${tools[@]}" opencode; do
  set +e
  (
    set -e
    if [[ $tool == opencode ]]; then manage_opencode; else manage_tool; fi
  )
  result=$?
  set -e
  if (( result )); then failed+=("$tool"); fi
done
if (( ${#failed[@]} )); then echo "Failed: ${failed[*]}" >&2; exit 1; fi
