#!/usr/bin/env bash

tool_version() {
  local text
  case $1 in
    go) text=$(GOTOOLCHAIN=local "$2" version) || return 1 ;;
    k9s) text=$(NO_COLOR=1 "$2" version --short) || return 1 ;;
    lazygit)
      text=$("$2" --version) || return 1
      text=${text#*version=} ;;
    *) text=$("$2" --version) || return 1 ;;
  esac
  [[ $text =~ [0-9]+\.[0-9]+\.[0-9]+ ]] || return 1
  printf '%s\n' "${BASH_REMATCH[0]}"
}

# Normalize the different release layouts, retaining the whole runtime for bundles.
unpack() {
  local name=$1 file=$2 tree=$3 binary
  mkdir -p "$tree/bin"
  case $name in
    go|nvim) tar -xzf "$file" -C "$tree" --strip-components=1 ;;
    fastfetch) tar -xzf "$file" -C "$tree" --strip-components=2 ;;
    tree-sitter) gzip -dc "$file" > "$tree/bin/$name" ;;
    ghostty)
      # Extract the verified community AppImage once, without a FUSE dependency.
      chmod 755 "$file"
      (cd "$tree" && "$file" --appimage-extract >/dev/null)
      ln -s ../squashfs-root/AppRun "$tree/bin/ghostty" ;;
    *)
      mkdir "$work/raw"
      tar -xzf "$file" -C "$work/raw"
      binary=$(find "$work/raw" -name "$name" -type f -perm -100 -print)
      [[ -f $binary ]] || die "Expected one executable named $name in $url"
      mv "$binary" "$tree/bin/$name" ;;
  esac
  chmod 755 "$tree/bin/$name"
}

backup_binary() {
  local state="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/binaries" backup
  mkdir -p "$state"
  backup=$(mktemp -d "$state/$(date +%Y%m%d-%H%M%S).XXXXXXXX")
  cp -p "$1" "$backup/"
  printf 'Saved previous %s in %s\n' "$1" "$backup"
}

ghostty_launcher() {
  # A desktop session may not have the user's Zsh PATH.
  local dir="${XDG_DATA_HOME:-$HOME/.local/share}/applications" id=com.mitchellh.ghostty
  local desktop="$1/$id.desktop" entry="$dir/$id.desktop"
  if [[ -L $entry && $(readlink "$entry") == "$desktop" && -e $desktop ]]; then return; fi
  if [[ -e $entry || -L $entry ]]; then
    if [[ ! -L $entry || $(readlink "$entry") != "$HOME/.local/opt/ghostty/"*/"$id.desktop" ]]; then
      printf 'Keeping your existing %s\n' "$entry"
      return
    fi
  fi
  mkdir -p "$dir"
  awk -v bin="$HOME/.local/bin/ghostty" -v icon="$1/squashfs-root/$id.png" '
    /^TryExec=/ { print "TryExec=" bin; next }
    /^Exec=ghostty/ { print "Exec=\"" bin "\"" substr($0, 13); next }
    /^Icon=/ { print "Icon=" icon; next }
    { print }' "$1/squashfs-root/$id.desktop" > "$desktop"
  ln -sf "$desktop" "$entry"
}

# Inspect paths again before installation: they may have changed during a download.
binary_state() {
  local tool=$1 current name path
  root="$HOME/.local/opt/$tool"
  target="$root/$os-$arch-$version"
  bin="$HOME/.local/bin"
  commands=$tool old=missing owner=missing ready=yes
  if [[ $tool == opencode ]]; then bin="$HOME/.opencode/bin"; fi
  if [[ $tool == go ]]; then commands='go gofmt'; fi
  current=$(command -v "$tool" || :)
  if [[ -n $current ]]; then
    old=$(tool_version "$tool" "$current" 2>/dev/null || printf unknown)
    case $current in
      "$bin/$tool")
        owner=unmanaged
        if [[ -L $current && $(readlink "$current") == "$root/"*/bin/"$tool" ]]; then owner=managed; fi ;;
      /usr/bin/*|/bin/*|/opt/homebrew/*) owner=system ;;
      *) owner=external ;;
    esac
  fi

  for name in $commands; do
    path="$bin/$name"
    if [[ ! -x $path || ! -L $path || $(readlink "$path") != "$target/bin/$name" ]]; then
      ready=no
    fi
    if [[ -L $path && $(readlink "$path") != "$root/"*/bin/"$name" ]]; then
      die "$path is linked elsewhere; keeping it"
    elif [[ -e $path && ! -L $path ]]; then
      [[ -f $path && -x $path && $name == "$tool" && $old != unknown ]] || die "Unrecognized file at $path"
    fi
  done
  if [[ $check == 0 && ( -e $target || -L $target ) ]]; then
    [[ ! -L $target && -f $target/.digest && $(<"$target/.digest") == "$digest" ]] ||
      die "Unexpected contents in $target"
  fi
}

# Workers may fetch and verify archives, but never extract them or switch links.
prepare_binary() {
  local tool=$1
  if [[ $check == 1 && $tool == ghostty ]]; then echo 'Ghostty: using the community AppImage (pkgforge-dev)'; fi
  resolve_release "$tool"
  binary_state "$tool"
  printf '%-12s %-14s -> %-14s %s\n' "$tool" "$old" "$version" "$owner"
  if [[ $check == 1 ]]; then return; fi
  if [[ ! -d $target ]]; then
    download "$stage/$tool.archive"
  elif [[ $ready == yes && $old == "$version" && $tool != ghostty ]]; then
    return
  fi
  printf '%s\t%s\t%s\n' "$version" "$digest" "$url" > "$stage/$tool.plan"
}

# Only the parent runs installations, one at a time, in the requested order.
install_binary() {
  local tool=$1 name version digest url
  IFS=$'\t' read -r version digest url < "$stage/$tool.plan"
  binary_state "$tool"
  work='' links=''
  trap 'if [[ -n $work ]]; then rm -rf "$work"; fi; if [[ -n $links ]]; then rm -rf "$links"; fi' EXIT
  if [[ -d $target ]]; then
    if [[ $ready == yes && $old == "$version" ]]; then
      if [[ $tool == ghostty ]]; then ghostty_launcher "$target"; fi
      return
    fi
    [[ $(tool_version "$tool" "$target/bin/$tool") == "$version" ]] || die "Broken release: $target"
  else
    mkdir -p "$root"
    work=$(mktemp -d "$root/.install.XXXXXXXX")
    mv "$stage/$tool.archive" "$work/archive"
    unpack "$tool" "$work/archive" "$work/tree"
    [[ $(tool_version "$tool" "$work/tree/bin/$tool") == "$version" ]] ||
      die "Cannot run $tool $version on this system"
    printf '%s\n' "$digest" > "$work/tree/.digest"
    mv "$work/tree" "$target"
  fi

  mkdir -p "$bin"
  links=$(mktemp -d "$bin/.activate.XXXXXXXX")
  for name in $commands; do
    [[ -x $target/bin/$name ]] || die "Missing $name in $target"
    ln -s "$target/bin/$name" "$links/$name"
    if [[ -f $bin/$name && ! -L $bin/$name ]]; then backup_binary "$bin/$name"; fi
  done
  for name in $commands; do mv -f "$links/$name" "$bin/$name"; done
  if [[ $tool == ghostty ]]; then ghostty_launcher "$target"; fi
  printf 'Activated %s %s in %s\n' "$tool" "$version" "$bin"
}
