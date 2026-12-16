# Dotfiles

My Zsh, Ghostty, tmux and LazyVim setup, with Rose Pine Moon and JetBrainsMono
Nerd Font. The installers are Bash scripts and use prebuilt releases and packages.

## First install

Clone the repo somewhere you intend to keep it. Run the scripts as your user:

```sh
git clone https://github.com/kmgrime/dotfiles.git ~/git/dotfiles
cd ~/git/dotfiles
./setup-symlinks.sh --dry-run
./install.sh
```

`install.sh` checks for link conflicts, installs the tools and fonts, then links
the configs. Open a new Zsh session afterwards. Use `--chsh` to also change your
login shell, `--font UbuntuMono` to choose another Nerd Font or `--no-fonts` to
skip fonts. Ghostty's `font-family` settings are in `ghostty/config`.

| Platform | CPUs | Package manager |
| --- | --- | --- |
| Fedora | x86_64, ARM64 | DNF |
| Arch Linux | x86_64 | pacman |
| Ubuntu / Debian | x86_64, ARM64 | APT |
| macOS | Apple Silicon, Intel | [Homebrew](https://brew.sh/) |

Start with Bash and Git, plus Homebrew on macOS. The full tool install pulls in
missing `curl`, `jq`, `tar`, `gzip`, `unzip`, `openssl`, `xargs` and Linux fontconfig.
Only Linux package operations use `sudo`.

## Updates

```sh
update --check           # installed vs available; no installs or package refresh
update --check --force   # check upstream releases without using cached metadata
update                   # system packages, all tools, Linux Flatpaks and firmware
update --tools-only      # all tools without general system maintenance
update nvim fzf go       # just these tools
update --force nvim      # refresh Neovim release metadata and upgrade if needed
update --check opencode  # inspect a single tool
```

The `update` command points to `scripts/update.sh`. A full run upgrades the
system package set (Homebrew formulae and casks on macOS). On Linux it also
updates Flatpaks if available and lets `fwupdmgr` handle interactive firmware
updates. Reboot prompts require a terminal and confirmation.

The updater batches package queries and checks or downloads up to four releases
at once. It prints results in order and installs verified releases one at a time.
If a download fails, the other tools can still update and the command exits
with a list of failures.

Release metadata is cached for **30 minutes**. `--force` bypasses this cache;
it doesn't reinstall current versions or refresh OS indexes during a check.
`--check` leaves the cache untouched, so expired entries are checked online
until the next install or update refreshes them.

- **Native packages:** Ghostty, tmux, Git, Zsh, GCC, Lua and tree. Versions
  follow your configured repositories. A check uses local Linux package indexes,
  so the available version may be stale or unknown. On Arch, only a full `update`
  refreshes the package databases. Homebrew uses bottles and the Ghostty cask.
- **Ghostty on Linux:** an installed native package stays with its package
  manager. When a package is missing from the Fedora, Debian or Ubuntu sources,
  the updater uses the [community AppImage](https://github.com/pkgforge-dev/ghostty-appimage)
  and a user-local desktop launcher.
- **Stable prebuilt releases:** Neovim (`nvim`), Go (`go` and `gofmt`), OpenCode,
  fzf, lazygit, bat, ripgrep (`rg`), k9s, tree-sitter and fastfetch.
  The updater reuses cached asset metadata for unchanged GitHub tags to save
  API requests. It checks the published SHA-256
  (SHA-512 for OpenCode's native npm archive) and runs the staged binary before
  switching the command. No npm installation is required.

Versions live in `~/.local/opt/<tool>/`. Executables are linked into
`~/.local/bin/`, except OpenCode in `~/.opencode/bin/`. The first run switches
to managed releases even when a system copy has the same version. Previous
user binaries are saved under `${XDG_STATE_HOME:-~/.local/state}/dotfiles/binaries/`.
System copies remain installed. You can remove superseded version directories
once you have verified the new version and checked which links point to it.

```sh
./scripts/fontinstaller.sh --list
./scripts/fontinstaller.sh                         # JetBrainsMono
./scripts/fontinstaller.sh JetBrainsMono UbuntuMono # multiple families
```

## Configuration and recovery

```sh
./setup-symlinks.sh --dry-run
./setup-symlinks.sh
./setup-symlinks.sh --restore        # most recent link transaction
./setup-symlinks.sh --restore ID     # a specific backup from the installer output
```

Edits and pulls in this checkout are reflected through the links. Reload the
app or start a new shell to pick them up. Re-run the linker for newly added paths.
It saves displaced configs and a manifest under
`${XDG_STATE_HOME:-~/.local/state}/dotfiles/links/` and rolls back incomplete
link operations. A restore undoes those links, not package updates or Git edits.
Links pointing elsewhere are reported for manual resolution.

Zsh and tmux use home dotfiles. Neovim uses a directory link. Ghostty, tmux
helpers, lazygit, k9s, btop and OpenCode use selected files under
`$XDG_CONFIG_HOME` (default `~/.config`) or Ghostty's native macOS directory.
Only OpenCode's `cli.json`, two themes and tmux-status UI plugin are linked.
Keep OpenCode services, permissions, commands, credentials and Git identities
and signing configuration on the individual machine.

## Checks

```sh
shellcheck -ax -P SCRIPTDIR scripts/update.sh scripts/lib/prepare.sh scripts/fontinstaller.sh
shellcheck install.sh setup-symlinks.sh tmux/*.sh tests/*.sh
zsh -n .zshrc
yamllint k9s lazygit
bash tests/links.sh
bash tests/releases.sh
```

Both integration tests use disposable homes. The offline release fixture covers
cache bypass, out-of-order downloads, ordered activation and failure recovery.
