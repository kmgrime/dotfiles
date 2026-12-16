#!/usr/bin/env bash
# Native tools follow the versions offered by the configured package repositories.

as_root() {
  if (( EUID == 0 )); then "$@"; else sudo "$@"; fi
}

# Each query returns "package version" lines. Managers may sort their output,
# omit missing packages or return nonzero along with valid partial results.
installed_packages() {
  case $distro in
    fedora) rpm -q --qf '%{NAME} %{VERSION}-%{RELEASE}\n' "$@" ;;
    arch) pacman -Q "$@" ;;
    ubuntu|debian)
      dpkg-query -W -f='${Package} ${Status} ${Version}\n' "$@" | awk '/ installed / {print $1, $NF}' ;;
  esac
}

available_packages() {
  case $distro in
    fedora)
      dnf -q --cacheonly repoquery --available --latest-limit=1 \
        --queryformat '%{name} %{version}-%{release}\n' "$@" ;;
    arch)
      LC_ALL=C pacman -Si "$@" | awk '/^Name +:/ {pkg=$3} /^Version +:/ {print pkg, $3}' ;;
    ubuntu|debian)
      LC_ALL=C apt-cache policy "$@" | awk '
        /^[^[:space:]]/ {split($1, name, ":")}
        /Candidate:/ && $2 != "(none)" {print name[1], $2}' ;;
  esac
}

lookup_version() {
  local name version
  while read -r name version; do
    if [[ $name == "$1" ]]; then printf '%s' "$version"; return; fi
  done <<< "$2"
}

link_gnu_gcc() {
  # The macOS /usr/bin/gcc is Apple Clang; Homebrew gives GNU GCC a version suffix.
  local prefix gcc dest="$HOME/.local/bin/gcc"
  prefix=$(brew --prefix gcc)
  for gcc in "$prefix"/bin/gcc-[0-9]*; do
    [[ -x $gcc && ${gcc##*/} =~ ^gcc-[0-9]+$ ]] || continue
    if [[ -L $dest && $(readlink "$dest") == "$prefix"/bin/gcc-* ]]; then
      ln -sf "$gcc" "$dest"
    elif [[ -e $dest || -L $dest ]]; then
      die "GNU GCC is at $gcc; keeping your existing $dest"
    else
      mkdir -p "$HOME/.local/bin"
      ln -s "$gcc" "$dest"
    fi
    return
  done
  die "No versioned gcc executable found in $prefix/bin"
}

brew_packages() {
  local pkg gcc=0
  local formulae=()
  for pkg in "$@"; do
    if [[ $pkg == ghostty ]]; then
      if brew list --cask ghostty >/dev/null 2>&1; then
        brew upgrade --cask ghostty
      else
        brew install --cask ghostty
      fi
    else
      formulae+=("$pkg")
      if [[ $pkg == gcc ]]; then gcc=1; fi
    fi
  done
  if (( ${#formulae[@]} )); then brew install --formula --force-bottle "${formulae[@]}"; fi
  if (( gcc )); then link_gnu_gcc; fi
}

manage_packages() {
  local tool pkg old latest cmd info installed='' available=''
  local names=() packages=() upgrades=()
  if [[ $distro == macos ]]; then
    have brew || die 'Install Homebrew first: https://brew.sh/'
  fi
  if [[ $check == 0 && $full == 0 ]]; then
    case $distro in
      ubuntu|debian) as_root apt-get update ;;
      macos) brew update ;;
    esac
  fi
  for tool in "$@"; do
    pkg=$tool
    if [[ $tool == lua && ( $distro == ubuntu || $distro == debian ) ]]; then pkg=lua5.4; fi
    names+=("$pkg")
  done
  if [[ $all == 1 && $check == 0 ]]; then
    for cmd in curl jq tar gzip unzip openssl; do
      if ! have "$cmd"; then names+=("$cmd"); fi
    done
    if ! have xargs; then names+=(findutils); fi
    if [[ $os == linux ]] && ! have fc-cache; then names+=(fontconfig); fi
  fi

  if [[ $distro == macos && $check == 1 ]]; then
    need jq
    info=$(brew info --json=v2 "${names[@]}")
    installed=$(jq -r '(.formulae[] | [.name, .installed[-1].version]),
      (.casks[] | [.token, .installed]) | @tsv' <<< "$info")
    available=$(jq -r '(.formulae[] | [.name, .versions.stable]),
      (.casks[] | [.token, .version]) | @tsv' <<< "$info")
  elif [[ $os == linux && ( $check == 1 || $distro == fedora ) ]]; then
    installed=$(installed_packages "${names[@]}" 2>/dev/null) || :
    if [[ $check == 1 ]]; then
      available=$(available_packages "${names[@]}" 2>/dev/null) || :
    fi
  elif [[ ( $distro == debian || $distro == ubuntu ) && " ${names[*]} " == *' ghostty '* ]]; then
    installed=$(installed_packages ghostty 2>/dev/null) || :
  fi

  for pkg in "${names[@]}"; do
    old=$(lookup_version "$pkg" "$installed")
    latest=$(lookup_version "$pkg" "$available")
    if [[ $pkg == ghostty && $os == linux && $distro != arch ]]; then
      if [[ $check == 0 && -z $old && ! -L $HOME/.local/bin/ghostty ]]; then
        if [[ $distro == fedora ]]; then
          latest=$(dnf -q repoquery --available ghostty)
        else
          available=$(available_packages ghostty)
          latest=$(lookup_version ghostty "$available")
        fi
      fi
      if [[ -L $HOME/.local/bin/ghostty || ( -z $old && -z $latest ) ]]; then
        if [[ $check == 0 ]]; then echo 'Ghostty: using the community AppImage (pkgforge-dev)'; fi
        binaries+=(ghostty)
        continue
      fi
    fi
    if [[ $check == 1 ]]; then
      tool=$pkg
      if [[ $pkg == lua5.4 ]]; then tool=lua; fi
      printf '%-12s %-14s -> %-14s %s\n' "$tool" "${old:-missing}" "${latest:-unknown}" "$distro/$pkg" > "$stage/$tool.out"
    elif [[ $distro == fedora && -n $old ]]; then
      upgrades+=("$pkg")
    else
      packages+=("$pkg")
    fi
  done
  if [[ $check == 1 ]]; then return; fi
  if [[ $distro == fedora ]]; then
    if (( ${#packages[@]} )); then as_root dnf -y install "${packages[@]}"; fi
    if [[ $full == 0 ]] && (( ${#upgrades[@]} )); then
      as_root dnf -y upgrade --refresh "${upgrades[@]}"
    fi
    return
  fi
  if (( ${#packages[@]} == 0 )); then return; fi
  case $distro in
    # Never refresh pacman's databases separately from a full system upgrade.
    arch) as_root pacman -S --needed --noconfirm "${packages[@]}" ;;
    ubuntu|debian) as_root apt-get install -y "${packages[@]}" ;;
    macos) brew_packages "${packages[@]}" ;;
  esac
}
