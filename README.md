# Dotfiles

Ghostty, tmux, Neovim, Zsh, OpenCode and lazygit.

```sh
./install.sh               # Install available packages and link configs
./install.sh --links-only  # Just link configs
update                     # Run the platform's package updates
```

Keep this checkout in place. The installer links your configs and
`~/.local/bin/update` to it. Existing files are saved in adjacent `.bak.*`
directories. Open a new Zsh session after setup.

`update` runs DNF on Fedora, APT on Ubuntu/Debian, pacman on Arch, or Homebrew
for macOS formulae and casks. Only packages from configured sources are managed.
Standalone installs need their own updates.

LazyVim requires Git and Neovim 0.11.2 or newer. Ghostty uses JetBrainsMono
Nerd Font Mono.

OpenCode links only its CLI preferences, themes and tmux status plugin.
The full Zsh configuration lives in `.zshrc`, linked to `~/.zshrc`.
