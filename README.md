# Dotfiles

Keep the checkout at `~/git/dotfiles`. The installer links the configuration
files and both update commands directly to it.

```sh
./install.sh               # Install the tools and link the configuration
./install.sh --links-only  # Link configs and existing tools without downloading
./install.sh --check       # Verify the links, executable paths and local versions
update                     # Update packages and tools
```

Open a new Zsh session after installation. In an existing Zsh pane, run
`source ~/.zshrc` to load the new search order and clear cached commands.
`~/.local/bin/update` and `~/scripts/update.sh` both point to `update.sh`.

## Linux (amd64 and arm64)

| Programs | Installation and updates |
| --- | --- |
| Ghostty, Zsh, Git, GCC, Lua, tree, Helm and prerequisites | Configured DNF (Fedora), APT (Ubuntu/Debian) or pacman (Arch) repositories, where available |
| Neovim, tmux | Latest stable GitHub tarballs (`neovim/neovim`, `tmux/tmux-builds`) |
| lazygit, k9s, fzf, bat, Fastfetch, ripgrep (`rg`), Tree-sitter, Go | `pacman` on Arch Linux when available (tarball fallback if unavailable); GitHub / go.dev archives on other Linux distros |
| OpenCode | Verified v2 CLI from opencode.ai if missing; `opencode upgrade` on update |
| Existing Flatpak apps | `flatpak update` when Flatpak is installed |

Both entry points use `scripts/linux-tools.sh`. It checks each archive's SHA-256
and the executable version before switching links. Versioned installations stay
under `~/.local/opt`, including the Neovim runtime and Go toolchain. For example:

```text
~/bin/k9s -> ~/.local/bin/k9s -> ~/.local/opt/k9s/linux-amd64-<version>/bin/k9s
```

Zsh puts `~/bin` and `~/.opencode/bin` first. Other programs in `~/.local/bin`
stay behind system packages. The installer refuses to replace unrelated tool
links. A failed update leaves the last working release of that tool in place,
continues with other tools and returns a nonzero status.

On Fedora, `update` excludes the GitHub tools from DNF upgrades. After the
system and tool updates succeed, DNF offers to remove any duplicate RPMs.
Review the transaction before confirming: this can remove packaged completions
and invalidate a pending offline update. Apply queued system updates first.

## Configuration and other platforms

Conflicting configuration files are saved in adjacent `.bak.*` directories.
On macOS the installer and updater use Homebrew formulae and casks.

LazyVim requires Git and Neovim 0.11.2 or newer. Ghostty uses JetBrainsMono
Nerd Font Mono.

OpenCode links only its CLI preferences, themes and tmux status plugin.
The full Zsh configuration lives in `.zshrc`, linked to `~/.zshrc`.

### Hyprland & Quickshell (Fedora and Arch Linux)

On Linux, `install.sh` links `hypr/`, `quickshell/`, `quickshell-lock/`, and
`systemd/user/hyprland-session.target` into `~/.config` and installs the desktop
packages (Hyprland 0.57+ Lua config, Quickshell 0.3+ bar/launcher/OSD/lockscreen,
`grim` + `slurp` + `wl-clipboard`, `brightnessctl`, `playerctl`, `wireplumber`,
`upower`, `bluez`, `nm-connection-editor`, and tray libraries):

- **Fedora:** `install.sh` automatically enables the `sdegler/hyprland`,
  `errornointernet/quickshell`, and `scottames/ghostty` COPRs and installs the
  RPMs (`tuned-ppd`, `NetworkManager`, `python3`, etc.). Because JetBrainsMono
  Nerd Font is not in the default Fedora repos, install it manually from
  [ryanoasis/nerd-fonts](https://github.com/ryanoasis/nerd-fonts/releases) into
  `~/.local/share/fonts/JetBrainsMono` and run `fc-cache -fv`.
- **Arch Linux:** All packages (including `hyprland`, `quickshell`, `ghostty`,
  `power-profiles-daemon`, and `ttf-jetbrains-mono-nerd`) are installed from
  official `[extra]` via `pacman`. Enable system services once if needed:
  `sudo systemctl enable --now NetworkManager bluetooth power-profiles-daemon`.
- **Wallpaper:** Place or symlink your wallpaper at `~/.config/background` (used
  by both `hyprpaper` and `quickshell-lock`).
- **SDDM login screen (optional, Arch & Fedora):** Run `./sddm/install.sh`
  (or `./sddm/install.sh --enable` to switch `display-manager.service`) to
  install the Qt6 Rose Pine SDDM theme (`sddm/`), `~/.config/background`
  wallpaper, cursor setup (`xorg-xsetroot`), and monitor layout (`Xsetup`).

Run `bash tests/linux.sh` for an offline test with a temporary home, local
release fixtures and simulated package managers.
