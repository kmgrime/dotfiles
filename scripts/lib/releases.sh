#!/usr/bin/env bash
# Metadata and verified downloads. Never execute a remote install script.

fetch() {
  curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 \
    --max-time 300 --retry 2 "$@"
}

# Cache only successful metadata requests. A check can read the cache, never write it.
metadata() {
  local dir="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles" file data tmp cached_tag latest
  file="$dir/$1.json"
  if [[ ${force:-0} == 0 && -s $file && ! -L $file ]]; then
    if [[ -n $(find "$file" -mmin -30 -print) ]]; then
      cat "$file"
      return
    fi
    # A stable GitHub tag rarely changes. Confirm it cheaply before spending
    # another public API request on an identical asset list and checksums.
    if [[ -n ${3:-} ]]; then
      cached_tag=$(jq -er '.tag_name' "$file") || cached_tag=''
      latest=$(fetch --max-time 20 --head --no-location -o /dev/null -w '%{redirect_url}' \
        "https://github.com/$3/releases/latest") || latest=''
      if [[ -n $cached_tag && $latest == https://github.com/*/releases/tag/"$cached_tag" ]]; then
        if [[ ${check:-0} == 0 ]]; then touch -c "$file"; fi
        cat "$file"
        return
      fi
    fi
  fi
  data=$(fetch --max-time 30 "$2" | jq -ce 'select(type == "object" or type == "array")') || return 1
  if [[ ${check:-0} == 0 ]]; then
    mkdir -p "$dir" || return 1
    tmp=$(mktemp "$file.XXXXXXXX") || return 1
    printf '%s\n' "$data" > "$tmp" && mv -f "$tmp" "$file" || return 1
  fi
  printf '%s\n' "$data"
}

github_release() {
  release=$(metadata "${1//\//-}" "https://api.github.com/repos/$1/releases/latest" "$1")
  tag=$(jq -er 'select(.draft == false and .prerelease == false) | .tag_name' <<< "$release")
  version=${tag#v}
}

github_asset() {
  local asset
  asset=$(jq -er --arg name "$1" '.assets[] | select(.name == $name) |
    [.browser_download_url, .digest] | @tsv' <<< "$release") || die "Missing release asset: $1"
  IFS=$'\t' read -r url digest <<< "$asset"
  [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]] || die "No SHA-256 for $1"
}

download() {
  local file=$1 actual
  fetch -o "$file" "$url"
  case $digest in
    sha256:*)
      if have sha256sum; then
        actual=$(sha256sum < "$file")
      else
        actual=$(shasum -a 256 < "$file")
      fi
      actual="sha256:${actual%% *}"
      ;;
    sha512-*)
      actual="sha512-$(openssl dgst -sha512 -binary < "$file" | openssl base64 -A)"
      ;;
    *) die "Missing checksum for $url" ;;
  esac
  [[ $actual == "$digest" ]] || die "Checksum mismatch: $url"
}

go_release() {
  local file
  file=$(metadata go 'https://go.dev/dl/?mode=json' | jq -er --arg os "$os" --arg arch "$arch" '
    first(.[] | select(.stable) | .files[] | select(.kind == "archive" and .os == $os and .arch == $arch)) |
    [.version, .filename, .sha256] | @tsv')
  IFS=$'\t' read -r version url digest <<< "$file"
  version=${version#go}
  url="https://go.dev/dl/$url"
  digest="sha256:$digest"
}

opencode_release() {
  # The official V2 installer uses the native CLI archive from the npm registry.
  # Fetch it directly so npm, postinstall scripts and shell edits are unnecessary.
  local target="$os-$arch" info
  if [[ $arch == amd64 ]]; then
    target="$os-x64"
    if [[ $os == linux ]] && ! grep -qiw avx2 /proc/cpuinfo; then
      target+=-baseline
    elif [[ $os == darwin && $(sysctl -n hw.optional.avx2_0 2>/dev/null || :) != 1 ]]; then
      target+=-baseline
    fi
  fi
  version=$(metadata opencode https://opencode.ai/update/api/latest/cli/npm |
    jq -er '.version | select(test("^2[.][0-9]+[.][0-9]+$"))')
  info=$(metadata "opencode-$target-$version" "https://registry.npmjs.org/@opencode%2fcli-$target/$version" |
    jq -er '[.dist.tarball, .dist.integrity] | @tsv')
  IFS=$'\t' read -r url digest <<< "$info"
  [[ $digest == sha512-* ]] || die 'Missing OpenCode SHA-512 integrity information'
}

resolve_release() {
  # Each upstream uses its own spelling for Darwin and ARM64.
  local cpu=x86_64 rust=x86_64 node=x64 platform=linux triple=unknown-linux-gnu
  local ff=amd64 k9s_os=Linux
  if [[ $arch == arm64 ]]; then
    cpu=arm64 rust=aarch64 node=arm64 ff=aarch64
  elif [[ $os == linux ]]; then
    triple=unknown-linux-musl
  fi
  if [[ $os == darwin ]]; then
    platform=macos triple=apple-darwin k9s_os=Darwin
  fi
  case $1 in
    go) go_release ;;
    opencode) opencode_release ;;
    nvim)
      github_release neovim/neovim
      github_asset "nvim-$platform-$cpu.tar.gz" ;;
    fzf)
      github_release junegunn/fzf
      github_asset "fzf-$version-${os}_$arch.tar.gz" ;;
    lazygit)
      github_release jesseduffield/lazygit
      github_asset "lazygit_${version}_${os}_$cpu.tar.gz" ;;
    bat)
      github_release sharkdp/bat
      github_asset "bat-$tag-$rust-$triple.tar.gz" ;;
    rg)
      github_release BurntSushi/ripgrep
      github_asset "ripgrep-$version-$rust-$triple.tar.gz" ;;
    k9s)
      github_release derailed/k9s
      github_asset "k9s_${k9s_os}_$arch.tar.gz" ;;
    tree-sitter)
      github_release tree-sitter/tree-sitter
      github_asset "tree-sitter-$platform-$node.gz" ;;
    fastfetch)
      github_release fastfetch-cli/fastfetch
      if [[ $os == darwin ]]; then
        github_asset fastfetch-macos-universal.tar.gz
      else
        github_asset "fastfetch-linux-$ff.tar.gz"
      fi ;;
    ghostty)
      github_release pkgforge-dev/ghostty-appimage
      github_asset "Ghostty-$version-$rust.AppImage" ;;
    *) die "Unknown release: $1" ;;
  esac
  [[ $version =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "Invalid stable version for $1: $version"
}
