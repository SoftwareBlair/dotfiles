# Dotfiles for macOS and Linux

Zsh configuration and developer tools for a new computer. Supports macOS,
Arch, Fedora and Debian, including Linux derivatives identified through
`/etc/os-release`.

## Get started

Clone the repo where you plan to keep it. Shell configuration links point to
this checkout, so keep it in place after setup.

```bash
git clone https://github.com/SoftwareBlair/dotfiles.git
cd dotfiles

# Preview your choices without changing anything.
bash .scripts/setup.sh --dry-run

# Run setup.
bash .scripts/setup.sh
```

Run as your normal user. System packages may require `sudo`.

Setup walks through tool selection, Git settings and shell configuration, then
shows the complete plan. Changes start only after final confirmation. To revise
an answer, cancel and restart. A dry run shows the same plan and ends when you
press Enter.

| Control | Action |
| --- | --- |
| Up/Down | Move through a selection list |
| Space | Select or deselect an item |
| Enter | Continue |
| `a` / `n` | Select all / clear selections |
| `q` | Cancel a selection list |
| `--plain` | Use numbered selections and static output |
| `NO_COLOR=1` | Disable colors |
| `--help` | Show options and helper commands |

Plain selections accept numbers, `all` and `none`. Colors use the shared RGB
palette in `.zsh/colors.zsh`; use a terminal with true-color support. Redirected
output and `TERM=dumb` use plain text.

### Network and failures

Setup checks HTTPS access before tool selection. If the check fails, choose
Retry, Continue offline or Cancel. There is no `--offline` flag.

Offline mode skips tool selection and installation. Shell and Git configuration
can continue if Git is already installed. Configuration and uninstall helpers
skip the network check. If curl is missing, setup allows prerequisite
installation to proceed.

Installation is not transactional. If a task fails, earlier changes remain.
Setup reports the failed task and suggests retrying or previewing a revert.

Setup assumes the system is up to date. If installation fails, update your system
and retry. On Arch, run `sudo pacman -Syu` first; setup uses existing package
metadata to avoid a partial upgrade.

## Tools

Missing tools start selected. Installed tools are reused and hidden from
selection. Setup checks local availability; it does not check for updates or
upgrade existing tools.

| Group | Choices |
| --- | --- |
| Terminal | GitHub CLI, Git LFS, Starship, eza, Hack Nerd Font |
| Zsh plugins | Autosuggestions, syntax highlighting, z directory jumping |
| Languages | Go, Python with pip |
| JavaScript | Node LTS via NVM, Corepack, Yarn, pnpm, Bun |
| Containers | Docker engine and CLI (Linux only) |

Required prerequisites are always included:

| System | Prerequisites | Package manager |
| --- | --- | --- |
| macOS | Xcode Command Line Tools, Homebrew | Homebrew |
| Arch | Zsh, Git, curl, CA certificates | pacman |
| Fedora | Zsh, Git, curl, CA certificates | dnf |
| Debian | Zsh, Git, curl, CA certificates | apt-get |

Yarn and pnpm require Corepack; Corepack requires Node. Selecting a tool selects
its dependencies. Deselecting a dependency clears its dependents. Bun is independent.

Node setup reuses NVM and its default Node version, or installs Node LTS if no
default exists. Corepack, Yarn and pnpm are installed per Node version, and
availability checks use that default runtime without executing manager shims.
After switching Node versions, install Corepack and enable the managers for that
version too. An older default may need upgrading to support current managers.
Setup leaves project manifests unchanged.

Setup does not install GUI applications or Git editors.

<details>
<summary>Platform installation notes</summary>

- NVM uses its upstream installer, pinned to v0.40.8.
- Linux Starship and Bun binaries go in `~/.local/bin`. Bun's installer runs in a
  temporary directory without editing shell files; it needs `unzip`. macOS uses
  Homebrew for both tools.
- Linux z goes in `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z`.
- Hack Nerd Font uses Homebrew on macOS and `ttf-hack-nerd` on Arch. Fedora and
  Debian download Nerd Fonts v3.5.1 into
  `${XDG_DATA_HOME:-$HOME/.local/share}/fonts/HackNerdFont` and refresh the font cache.
- Debian adds GitHub's signed APT repository for `gh`. For eza, it uses a native
  package when available or adds the signed `deb.gierens.de` repository. These
  repositories remain configured after uninstall.
- Docker uses `docker` on Arch, `moby-engine` and `docker-cli` on Fedora, and
  `docker.io` on Debian, plus `docker-cli` when separately available. Existing
  Docker or Podman packages may conflict; setup does not remove them.
- Ubuntu Zsh plugins need Universe enabled. Immutable Fedora variants such as
  Silverblue need a separate method for host packages.

</details>

### After setup

Open a new Zsh terminal and select Hack Nerd Font Mono in your terminal settings.
Setup leaves your login shell and terminal font unchanged.

| Optional follow-up | Command |
| --- | --- |
| Make Zsh your login shell | `chsh -s "$(command -v zsh)"` |
| Sign in to GitHub CLI | `gh auth login` |
| Start Docker on Linux with systemd | `sudo systemctl enable --now docker` |
| Check Docker | `sudo docker run --rm hello-world` |
| Create a Python project environment | `python3 -m venv .venv` |
| Activate that environment | `source .venv/bin/activate` |

Setup does not add users to the Docker group or change Docker contexts.

## Configuration

Each linking step checks its reviewed source files before changing its destinations.

### Shell files

Setup shows each link as `destination -> repo source`:

```text
~/.zshrc  -> /path/to/dotfiles/.zshrc
~/.zshenv -> /path/to/dotfiles/.zshenv
```

Export `ZDOTDIR` before setup to use a different Zsh startup directory.
`.zshenv` sets `STARSHIP_CONFIG` to this checkout's `.config/starship.toml`.
An existing `~/.config/starship.toml` is left untouched. If you keep your own
`.zshenv`, set `STARSHIP_CONFIG` yourself to use the repo prompt.

Shell setup offers an optional personal `.zprofile`, then asks how to handle
existing configuration:

1. Back up and link the repo files (default).
2. Overwrite without a backup.
3. Keep existing files.

The choice applies to files that need replacement. Missing links are created;
correct links stay as they are. Backups are saved beside each file in
`<filename>.backup.XXXXXX/original`.

`.zprofile` is a regular file for your login-shell settings, with creation off by
default. Existing profiles, including symlinks, are kept. Setup links individual
files and leaves the rest of `~/.config` alone.

### Warp files

Link the repo's Warp settings, themes and tab configs separately:

```bash
bash .scripts/setup.sh --dry-run -c symlink_warp
bash .scripts/setup.sh -c symlink_warp
```

This helper targets Warp Stable, with the same backup choices and final review
as shell linking. It links individual files and leaves unrelated Warp files alone.
Uninstall offers to restore their backups or remove their links.

macOS uses `~/.warp`. Linux settings use
`${XDG_CONFIG_HOME:-$HOME/.config}/warp-terminal`; themes and tab configs use
`${XDG_DATA_HOME:-$HOME/.local/share}/warp-terminal`.
See [Warp's file locations](https://docs.warp.dev/terminal/settings/file-locations).

The repo settings and startup tab contain Mac-specific paths. Adjust the theme
path and startup directory for your computer. Warp settings changes may modify
the linked repo file; review those edits before committing.

### Git settings

Git setup is optional. It previews your existing identity and common settings,
then asks for your name, email and editor. Enter keeps an existing value; name
and email are required if neither is set. Existing global config files are backed
up, and unrelated keys are preserved. XDG Git config, includes and
`GIT_CONFIG_GLOBAL` overrides are supported.

Compatible GUI editors offer `--wait`, defaulting to yes. Terminal editors keep
their normal command; unknown editors offer `--wait` as an opt-in. Choosing Zed
also offers to link the repo settings and Houston theme, with backups.

One question applies the recommended Git settings together:

| Setting | Value / effect |
| --- | --- |
| `pull.rebase` | `true`, rebase when pulling |
| `fetch.pruneTags` | `true`, prune local tags when pruning |
| `rerere.enabled` | `true`, reuse conflict resolutions |
| `init.defaultBranch` | `main` |
| `alias.hist` | Formatted commit history |

Declining keeps those settings; your chosen identity and editor still apply.
The final review shows Git changes in `.gitconfig` format.

Commit signing is a separate choice. It defaults to No unless a signing program
and key setting are found. Setup preserves existing signing formats and programs,
and detects GPG for OpenPGP when needed. It does not inspect secret keys or test
signing. Verify signing before committing; choosing No sets `commit.gpgsign=false`.

## Uninstall

Preview first, then run uninstall from the checkout used for setup:

```bash
bash .scripts/setup.sh --dry-run -c uninstall
bash .scripts/setup.sh -c uninstall
```

1. Select configuration files to revert. Nothing starts selected.
2. Choose a dated backup if several exist. Enter selects the newest.
3. Optionally select recorded tools to remove.
4. Review the plan and confirm. Dry runs end with Enter.

Selecting a configuration restores its backup when available, otherwise removes
its managed file or link. Repo source files and historical backups are kept.
Before replacing a file, uninstall saves the current version in
`<filename>.recovery.XXXXXX/original` and prints the path.

If shell links point to another checkout, uninstall can offer that checkout's
installation record. Without a record, packages are kept. Records live under
`${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles`, separately for each checkout.
Keep the checkout and state directory available for future reverts.

### What stays

- Pre-existing packages and Node versions, unrelated configuration and Docker data.
- Edited personal files, unless you explicitly choose a backup to restore.
- Historical backups, including the one restored, and recovery copies.
- Homebrew, Xcode Command Line Tools, automatic package dependencies, APT keys and
  sources, and package caches.
- Support files needed by retained Node versions.

Uninstall rechecks files and backups before applying the plan. Changed Node
versions or plugins default to Keep; choosing removal also removes their added
contents. Edited individual tool files and installations changed after planning
are kept. Records remain for kept installations or failed removals so you can retry.

<details>
<summary>Restoration details</summary>

Unchanged Git files, setup-created `.zprofile` files and NVM default aliases can
be reverted when recorded. Older Git backups can be restored without an
ownership record. Personal Git and NVM symlinks are preserved during restoration;
recovery copies include their prior contents and a `link-target` file.

NVM removal checks recorded files rather than deleting the whole NVM directory.
Older records without inventories allow only empty-directory removal. Configuration
directories are kept. Package managers may ask for their own confirmation before
removing dependencies.

</details>

## Run a helper separately

Run helpers from the checkout, or use the full path to `setup.sh`:

```bash
bash .scripts/setup.sh -c configure_git
bash .scripts/setup.sh --dry-run -c symlink_dotfiles
```

| Helper | Action |
| --- | --- |
| `install_dependencies` | Choose tools interactively |
| `configure_git` | Set Git identity, editor and common settings |
| `symlink_dotfiles` | Link shell files; optionally create `.zprofile` |
| `symlink_warp` | Link Warp settings, themes and tab configs |
| `install_nvm` | Set up default Node, Corepack, Yarn and pnpm |
| `install_github_cli` | Install GitHub CLI |
| `install_starship` | Install Starship |
| `install_eza` | Install eza |
| `install_zsh_plugins` | Install autosuggestions, syntax highlighting and z |
| `install_hack_nerd_font` | Install Hack Nerd Font |
| `install_homebrew` | Install Homebrew (macOS only) |
| `install_xcode_command_line_tools` | Install Apple command-line tools (macOS only) |
| `uninstall` / `revert_setup` | Revert configuration and optionally remove tools |

Add `--dry-run` before `-c` to preview any helper. Standalone `install_nvm` may
update Corepack, Yarn and pnpm even if installed; use `install_dependencies` for
interactive selection.

## Verification

Install Bash, Zsh and ripgrep, then run:

```bash
bash .scripts/check-setup.sh
```

Checks use temporary home directories and mocked installation commands, with no
network requests. They cover setup and revert, package routing, Git settings,
backups, ownership, installer failures, previews and Zsh startup. They do not run
full installations on macOS, Fedora or Debian.

For focused checks, use `check-revert.sh`, `check-install.sh` or `check-links.sh`
in `.scripts`. Run `bash .scripts/check-bash-compat.sh` for empty-array compatibility, or use a
Bash 3.2 executable with the full suite to check macOS Bash support.

## License

[MIT](LICENSE).
