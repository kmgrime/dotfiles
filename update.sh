#!/usr/bin/env bash
set -euo pipefail

if (( $# )); then echo 'Usage: update' >&2; exit 2; fi

os=$(uname -s)
if [[ $os == Linux ]]; then os=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"'); fi

case $os in
  fedora) sudo dnf update ;;
  ubuntu|debian)
    sudo apt-get update
    sudo apt-get upgrade ;;
  arch) sudo pacman -Syu ;;
  Darwin)
    brew update
    brew upgrade --formula --force-bottle
    brew upgrade --cask --greedy ;;
  *) echo "Unsupported platform: $os" >&2; exit 1 ;;
esac
