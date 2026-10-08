# Dotfiles for macOS and Linux

Terminal-focused Zsh configuration with setup for macOS, Arch, Fedora,
and Debian. Linux derivatives are detected using `ID` and
`ID_LIKE` from `/etc/os-release`.

## Installation

Clone the repository anywhere you want to keep it. An existing checkout or Git
worktree also works; setup does not move it.

```bash
git clone https://github.com/SoftwareBlair/dotfiles.git
cd dotfiles
bash .scripts/setup.sh --dry-run
bash .scripts/setup.sh
```

Setup needs network access and uses `sudo` for system packages. Run it as your
normal user. Setup first collects your Git settings, configuration replacement
choices and macOS update preferences. It shows a summary and asks whether to
continue. Only answering yes to that final prompt starts installation and
configuration. Declining or reaching the end of input makes no changes.
When an administrator command runs, `sudo` pauses in the foreground for your
password if authentication is needed. Type it in the terminal (characters are
hidden); the command and setup continue after successful authentication. If the
command fails or you cancel, setup stops. Completed earlier changes remain.
Passwords are handled by `sudo` and are never read or stored by the script.
Open a new Zsh terminal afterward.
Setup does not change your login shell or terminal font. If needed, run
`chsh -s "$(command -v zsh)"` and select a Nerd Font in your terminal settings.

| System | Package manager | Setup behavior |
| --- | --- | --- |
| macOS | Homebrew | Xcode CLI tools, Go, Python 3, GitHub CLI, Starship, eza, Zsh plugins, z, Hack Nerd Font |
| Arch | pacman | Full system update with required packages, including Docker, Go, Python 3, GitHub CLI, Starship, eza and Hack Nerd Font |
| Fedora | dnf | Core tools, Docker, Go, Python 3, GitHub CLI, Zsh plugins, eza and Hack Nerd Font |
| Debian | apt-get | Core tools, Docker, Go, Python 3, GitHub CLI, Zsh plugins, eza and Hack Nerd Font |

On Linux, missing Starship is installed into `~/.local/bin` using its
[upstream installer](https://starship.rs/guide/). The z directory-jumping plugin
is cloned into `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z`.
NVM uses its [upstream installer](https://github.com/nvm-sh/nvm#installing-and-updating),
pinned to v0.40.8, on all systems. Existing NVM installations and default Node
versions are reused. Setup selects the default Node version, installs the latest
[Corepack](https://github.com/nodejs/corepack), enables `yarn` and `pnpm` in that
NVM version's bin directory, and downloads Yarn stable and pnpm latest as the
default package managers. Projects can select a different version through their
`packageManager` field. No project manifests are modified.

These tools are installed per Node version. After switching to another NVM
version, install Corepack and enable the managers for that version too. Existing
standalone Yarn/pnpm binaries in the selected Node version may conflict with
Corepack's installation; setup does not force-overwrite them. An older default
Node version may need upgrading to support current Corepack and package-manager
releases.

Setup installs terminal tools and fonts. It does not install GUI applications
or configure a Git editor.

[Hack Nerd Font](https://github.com/retteghy/hack-nerd-font) uses Homebrew on macOS
and `ttf-hack-nerd` on Arch. On Fedora and Debian, setup downloads the Hack
archive from Nerd Fonts v3.5.1 into
`${XDG_DATA_HOME:-$HOME/.local/share}/fonts/HackNerdFont` and refreshes the font
cache. `fontconfig` and `unzip` support that installation. Existing Hack Nerd
Font installations are reused. Select **Hack Nerd Font Mono** in your terminal.

[eza's installation instructions](https://github.com/eza-community/eza/blob/main/INSTALL.md)
use Fedora's official package. On Debian, setup prefers a native APT
candidate. If none exists, it installs `gpg`, adds the documented
`deb.gierens.de` repository with a dedicated signing key, refreshes APT and
installs eza. This repository remains configured for subsequent updates.
The `l` and `grid` aliases use `ls` when eza is absent; the custom `tree` helper
requires eza.

[GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) is installed
as `gh` through Homebrew on macOS and dnf on Fedora, or as `github-cli` on Arch.
On Debian, setup adds GitHub’s signed APT repository and installs `gh`;
the repository remains configured for updates. After setup, run `gh auth login`
to sign in to your account.

Docker uses distro packages on Linux: `docker` on Arch, `moby-engine` and
`docker-cli` on Fedora, and `docker.io` on Debian. Setup also installs
`docker-cli` when APT offers it separately. Package versions follow the distro's
repositories. Existing installations from Docker's own repository or Podman's
Docker compatibility package may conflict; the package manager reports those
conflicts without setup removing packages automatically.

Docker installation is limited to Linux; macOS setup does not install Docker
or Colima.
On Linux with systemd, run `sudo systemctl enable --now docker`, then
`sudo docker run --rm hello-world`. Linux package installation may start the
service automatically depending on the distro. Setup does not add users to the
Docker group or change Docker contexts.

Go comes from `go` on Homebrew/Arch, `golang` on Fedora, and `golang-go` on
Debian. Python 3 includes pip and virtual-environment support; APT also
installs `python3-venv`. Check with `go version`, `python3 --version` and
`python3 -m pip --version`. For a project environment, run
`python3 -m venv .venv` and `source .venv/bin/activate` before installing Python
packages.

On Ubuntu, Zsh plugin packages require the Universe repository. On Fedora,
this installer targets traditional dnf-managed systems. Immutable variants
such as Silverblue need a separate host package installation workflow.
Unsupported distro families stop before setup changes anything.

## Configuration and backups

Setup links individual files:

- `${ZDOTDIR:-$HOME}/.zshrc`
- `${ZDOTDIR:-$HOME}/.zshenv`
- `${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml`

For each existing file or foreign link, setup asks whether to replace it. The
default is to keep it; declining or reaching the end of input leaves it unchanged.
Approved replacements are moved into a sibling `<filename>.backup.XXXXXX`
directory as `original`. Re-running setup leaves correct links alone. Skipped
files continue to use your existing configuration, so the repo's shell features
may not be active until you choose to install or integrate them.
The rest of your `~/.config` directory stays in place. Keep the checkout at its
installed location so the links continue to work.

If you use a custom Zsh startup directory, export `ZDOTDIR` before running setup.
Setup installs the shell files there and leaves the home-directory startup files
alone.

Git configuration is optional. If a global configuration already exists, setup
asks before updating its managed settings. Declining leaves it unchanged.
Approved updates back up the existing files and preserve unrelated keys such as
your editor and signing settings. Setup recognizes `~/.gitconfig`, the XDG Git
configuration and `GIT_CONFIG_GLOBAL` overrides.

The shell loads plugins from Homebrew, Arch, Fedora or Debian package paths
when present. Missing plugins do not prevent shell startup. Starship's config
uses an absolute path, so changing directories does not change the prompt.
The clock, username, directory and prompt markers use explicit RGB colors
for consistent shades across terminal themes.
Use a terminal with true-color support; font rendering and terminal backgrounds
still depend on your terminal settings.

## Uninstall

```bash
bash .scripts/setup.sh -c uninstall
```

Uninstall checks each repo-managed shell and Starship file for backups first.
When a backup exists, it offers to restore the newest one. Declining removes
that repo link, leaving the file absent. Files or links belonging to another
configuration are kept.

It then asks whether to also uninstall packages added by setup. The default is
configuration-only. A summary and final confirmation appear before any changes.
Package removal records newly installed explicit packages, Node versions,
Corepack and individual tool/font files. An existing Node version is kept even
if setup creates its default alias. NVM files have an inventory; uninstall never
recursively removes the entire NVM directory.

If a recorded Node version or plugin has changed files or additional packages,
uninstall asks whether to keep it, with keeping it as the default. Choosing to
remove it also removes those additional contents, as shown in the summary.
Retaining a Node version preserves its Corepack installation and NVM support.
Other user-installed Node versions are kept. Edited individual files are kept
without another prompt. Changes detected after planning cause that installation
to be kept.

Records are removed only when the corresponding installation is removed.
Retained or failed removals keep their records, so uninstall can be retried.
Legacy directory records without inventories are removed only if empty;
legacy files are kept. Packages present before setup are kept.
Package managers may require another confirmation for dependency consequences.
Homebrew, Xcode CLI tools, automatically installed dependencies, APT repository
keys and sources, and package caches remain. Docker data is not deleted.

Installation records live under `${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles`,
keyed by checkout location. Keep the checkout and state directory in place.
Earlier installations without a record cannot be automatically removed safely.
Git settings are kept; to revert approved Git changes, restore the corresponding
backup manually. Backups that you decline to restore remain available.

## Run individual steps

Run commands from any directory using the path to the script:

```bash
bash .scripts/setup.sh -c install_dependencies
bash .scripts/setup.sh -c symlink_dotfiles
bash .scripts/setup.sh -c configure_git
bash .scripts/setup.sh -c install_nvm
bash .scripts/setup.sh -c install_github_cli
```

`install_starship`, `install_eza`, `install_hack_nerd_font` and
`install_zsh_plugins` also select the platform-specific implementation. On Linux, `install_zsh_plugins` installs any missing system Zsh plugins and z.
Mac-only steps reject Linux execution. Use `--help` for the command list.

## Verification

```bash
bash .scripts/check-setup.sh
```

The check exercises distro detection, mocked package-manager calls including Linux Docker, Go and Python,
NVM/Corepack provisioning for Yarn and pnpm, existing-configuration consent,
Git preservation and backups, final-confirmation cancellation, uninstall choices,
package ownership tracking, reused Node versions, later user additions,
interrupted installations and removal retries, custom Zsh startup directories, backup
preservation, repeated linking, GitHub CLI routing and signed APT setup,
eza repository fallback, font installation,
XDG config paths and an actual Zsh startup
through the installed symlink. It uses a temporary home directory and does not
install packages or access the network. The checks isolate inherited Zsh, XDG,
NVM and Git configuration paths, and verify that external fixture files remain
unchanged. Bash, Zsh and ripgrep must be installed.
These checks do not verify full installations on Fedora, Debian or macOS.

## License

[MIT](LICENSE).
