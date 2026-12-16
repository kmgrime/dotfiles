#!/usr/bin/env bash

upgrade_system() {
  case $distro in
    fedora) as_root dnf -y upgrade --refresh ;;
    arch) as_root pacman -Syu --noconfirm ;;
    ubuntu|debian)
      as_root apt-get update
      as_root apt-get upgrade -y ;;
    macos)
      have brew || die 'Install Homebrew first: https://brew.sh/'
      brew update
      brew upgrade --formula --force-bottle
      brew upgrade --cask ;;
  esac
}

linux_extras() {
  local kernel='' answer result
  if have flatpak; then
    flatpak update -y || failed+=(flatpak)
  fi
  if have fwupdmgr; then
    # fwupd handles its own device consent and reboot prompts via polkit.
    if [[ -t 0 && -t 1 ]]; then
      fwupdmgr refresh || printf 'Firmware metadata was not refreshed.\n' >&2
      result=0
      fwupdmgr update || result=$?
      if [[ $result != 0 && $result != 2 ]]; then failed+=(firmware); fi
    else
      printf 'Skipping interactive firmware updates (no terminal).\n'
    fi
  fi
  if [[ $distro == fedora ]] && rpm -q kernel-core >/dev/null 2>&1; then
    kernel=$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' kernel-core | sort -V | tail -n 1)
  fi
  if [[ -e /run/reboot-required || ( -n $kernel && $kernel != "$(uname -r)" ) ||
        ( $distro == arch && ! -d /usr/lib/modules/$(uname -r) ) ]]; then
    printf 'A reboot is recommended.\n'
    if [[ -t 0 && -t 1 ]] && have systemctl && read -r -p 'Reboot now? [y/N] ' answer; then
      case $answer in y|Y|yes|YES) systemctl reboot ;; esac
    fi
  fi
}
