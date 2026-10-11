# Dotfiles for macOS and Linux

Zsh configuration and a terminal setup script for macOS, Arch, Fedora and Debian.
Setup detects Linux derivatives through `ID` and `ID_LIKE` in `/etc/os-release`.

## Installation

Clone the repository where you plan to keep it. You can also use an existing
checkout or Git worktree. Setup leaves it in place.

```bash
git clone https://github.com/SoftwareBlair/dotfiles.git
cd dotfiles
bash .scripts/setup.sh --dry-run
bash .scripts/setup.sh
```

Run setup as your normal user. Downloads need network access; system packages
use `sudo`. Before tool checks, setup tests HTTPS access with short timeouts.
If the check fails, choose Retry, Continue offline or Cancel. Offline mode checks
local installations and reports either "Installed" or
"Not installed". It skips tool selection, prerequisite installation and
Node setup. Git and shell configuration can continue; Git configuration is skipped
if Git is missing. The final review marks tool installation as skipped. Installation
helpers also stop without making changes when offline mode is selected.
If curl is missing, the check reports that it is unavailable and allows prerequisite
installation to proceed. Configuration-only helpers and revert skip the network
check. A successful check does not guarantee that every package source is reachable.

Tool selection comes next. Local checks show **Installed** or **Not installed**.
Existing tools are reused and omitted from selection; setup does not check for
updates or upgrade them. Missing tools start selected. Use Up/Down and Space to
toggle tools, then Enter to continue. Press `a` to select all, `n` to clear
optional selections, or `q` to cancel. Plain input accepts numbers, `all` and `none`.

Tools are grouped into terminal tools, languages, JavaScript tooling and containers.
Linux requires Zsh, Git, curl and CA certificates; macOS requires Xcode Command
Line Tools and Homebrew. These prerequisites are always included. Existing ones
are reused, and missing ones appear in the final review. Zsh plugins, Node,
Corepack, Yarn, pnpm and Bun remain individual choices.
Yarn and pnpm require Corepack and Node in this setup. Selecting a dependent tool
selects its prerequisites; deselecting a prerequisite clears its dependents.
Availability checks do not execute Yarn/pnpm shims or contact upstream services.

Choose your Git settings and how to handle existing shell configuration.
The final review groups tool actions, Git settings and configuration files.
Confirm that plan to install missing tools and apply configuration. No or
end-of-input at that confirmation cancels without changes.

Git identity uses three steps for name, email and editor. Each prompt explains
the choices and shows the default. Single-question sections have no counter.
Shell setup has two steps: choosing whether to create a personal `.zprofile`,
then handling the configuration links. Review & confirm has no step counter. Applying changes shows
progress for each task. Downloads use an animation in interactive terminals;
plain output shows labels instead.

Planning errors stop with a failure status; explicit cancellation leaves the machine
unchanged. A full setup dry run asks the setup questions and shows the same plan.
At the end, press Enter to exit; there is no final Yes/No question. Packages, files and settings
remain unchanged. To preview a revert, run `bash .scripts/setup.sh --dry-run -c uninstall`.

Colors are enabled in interactive terminals. The UI uses the shared RGB palette
in `.zsh/colors.zsh`:
`#AD5DCA` for section titles, `#FFC368` for steps, `#22C0CD` for values,
`#A0A5AF` for hints, and `#14D38D` for repo link paths and
completion messages. Use a terminal with true-color support. Set `NO_COLOR=1`
to remove colors. Add `--plain` for numbered selections and static output in a
terminal. Redirected output and terminals with `TERM=dumb` also use plain text.
Review & confirm offers apply or cancel. To change an earlier answer, cancel
and restart setup. Dry runs finish when you press Enter. Completion shows relevant
next steps. When setup reports a failure, it names the task and explains how to
retry or preview a revert.

Shell helpers use that palette too. Starship styles reference named colors in
its `[palettes.dotfiles]` table.

When a command needs administrator access, `sudo` asks for your password in the
terminal. Input is hidden. Setup continues once authentication succeeds. If the
command fails or you cancel during installation, changes already made remain.
Installation is not transactional. Only `sudo` handles your password; the script does not read or store it.

After setup, open a new Zsh terminal. To change your login shell, run
`chsh -s "$(command -v zsh)"`. Select a Nerd Font in your terminal settings.
Setup leaves your login shell and terminal font unchanged.

## Installed tools

The following tools are available in the multi-select list. Setup installs only
the selected tools and their dependencies, plus required prerequisites. Git LFS
is available on all supported systems through the native package manager.

| System | Package manager | Setup behavior |
| --- | --- | --- |
| macOS | Homebrew | Xcode CLI tools and Homebrew are prerequisites; Docker is omitted. |
| Arch | pacman | Native packages for terminal tools, languages, Docker and fonts. |
| Fedora | dnf | Native packages plus upstream installers for Starship, Bun, z and fonts. |
| Debian | apt-get | Native packages, signed APT sources for gh/eza, and upstream installers for Starship, Bun, z and fonts. |

On Linux, setup installs missing Starship into `~/.local/bin` with its
[upstream installer](https://starship.rs/guide/). It clones the z directory-jumping
plugin into `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z`.

On all systems, setup uses NVM's
[upstream installer](https://github.com/nvm-sh/nvm#installing-and-updating), pinned
to v0.40.8. It reuses existing NVM installations and default Node versions.
Setup activates the default Node version. Selected missing Node tools use
[Corepack](https://github.com/nodejs/corepack), Yarn stable and pnpm latest.
Existing installations are reused. Manager shims are enabled in that NVM
version's bin directory. Projects can select a different version through their `packageManager`
field. Setup leaves project manifests unchanged.

Corepack, Yarn and pnpm are installed per Node version. After switching to another
NVM version, install Corepack and enable the managers for that version too. Existing
standalone Yarn/pnpm binaries in the selected Node version may conflict with
Corepack's installation. Setup stops rather than overwriting them. An older
default Node version may need an upgrade to run current Corepack, Yarn and pnpm
releases.

Bun is an independent selection and does not require Node or Corepack. On macOS,
setup uses Homebrew's `oven-sh/bun/bun` formula. On Linux, it reuses an existing
installation, or uses the
[official Bun installer](https://bun.sh/docs/installation) to place the binary in
`~/.local/bin/bun`. The installer runs in a temporary directory and does not edit
your shell files. Linux setup installs `unzip` if needed. Setup records a new Bun
binary for optional removal during revert and preserves it if it has changed.

Setup installs terminal tools and fonts. It does not install GUI applications
or install Git editors.

Setup assumes your system is up to date and does not run a full system update.
Package metadata is refreshed when needed to install tools. Arch installs use
existing repository metadata to avoid partial upgrades. If setup or installed
tools have issues, update your system and retry setup. On Arch, run
`sudo pacman -Syu` first. Setup shows this reminder when it finishes or an
installation fails.

Setup installs [Hack Nerd Font](https://github.com/retteghy/hack-nerd-font) through
Homebrew on macOS and `ttf-hack-nerd` on Arch. On Fedora and Debian, it downloads
the Hack archive from Nerd Fonts v3.5.1 into
`${XDG_DATA_HOME:-$HOME/.local/share}/fonts/HackNerdFont` and refreshes the font
cache. This requires `fontconfig` and `unzip`. Setup reuses existing Hack Nerd Font
installations. Select Hack Nerd Font Mono in your terminal settings.

Setup follows [eza's installation instructions](https://github.com/eza-community/eza/blob/main/INSTALL.md)
and uses Fedora's official package. On Debian, it first checks for a native APT
package. If none is available, it installs `gpg`, adds the documented
`deb.gierens.de` repository with a dedicated signing key, refreshes APT and
installs eza. The repository stays configured for future updates.
The `l` and `grid` aliases use `ls` when eza is absent; the custom `tree` helper
requires eza.

[GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) is installed
as `gh` through Homebrew on macOS and dnf on Fedora, or as `github-cli` on Arch.
On Debian, setup adds GitHub's signed APT repository and installs `gh`.
The repository stays configured for updates. After setup, run `gh auth login`
to sign in to your account.

Docker uses distro packages on Linux: `docker` on Arch, `moby-engine` and
`docker-cli` on Fedora, and `docker.io` on Debian. Setup also installs
`docker-cli` when APT offers it separately. Package versions follow the distro's
repositories. Existing installations from Docker's own repository or Podman's
Docker compatibility package may conflict. The package manager reports conflicts;
setup does not remove existing packages to resolve them.

macOS setup skips Docker and Colima. On Linux with systemd, run
`sudo systemctl enable --now docker`, then
`sudo docker run --rm hello-world`. Linux package installation may start the
service automatically depending on the distro. Setup does not add users to the
Docker group or change Docker contexts.

Go comes from `go` on Homebrew/Arch, `golang` on Fedora, and `golang-go` on
Debian. Python 3 includes pip and virtual-environment support; APT also
installs `python3-venv`. Check with `go version`, `python3 --version` and
`python3 -m pip --version`. For a project environment, run
`python3 -m venv .venv` and `source .venv/bin/activate` before installing Python
packages.

On Ubuntu, Zsh plugin packages require the Universe repository. Fedora support
covers systems managed by dnf. Immutable variants such as Silverblue need a
separate way to install host packages. Setup stops before making changes on
unsupported distro families.

## Configuration and backups

Setup links individual files:

- `${ZDOTDIR:-$HOME}/.zshrc`
- `${ZDOTDIR:-$HOME}/.zshenv`

`.zshenv` sets `STARSHIP_CONFIG` to this checkout's `.config/starship.toml`,
resolving the checkout through its symlink. Setup leaves any existing
`${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml` untouched. If you keep your
existing `.zshenv`, add that environment variable yourself to use the repo prompt.

The prompts show each destination and its source in this checkout. Setup also
offers to create `${ZDOTDIR:-$HOME}/.zprofile`, a regular file with comments where
you can add your own login-shell settings. The default is to leave it absent.
Setup keeps existing profiles, including symlinks, unchanged.

The second shell step lists both files and asks how to handle existing files
or foreign links. The choice applies to all listed files that need replacement:

1. Save a backup, then link the configuration. This is the default.
2. Overwrite the existing configuration without a backup.
3. Keep the existing configuration.

Backups go into sibling `<filename>.backup.XXXXXX` directories as `original`.
Missing links are created regardless of the replacement choice. Running setup
again leaves correct links alone. Files you keep retain their current
configuration, so the repo's shell features may need manual integration.

Setup leaves the rest of `~/.config` alone. Keep the checkout in place so the
links continue to work.

If you use a custom Zsh startup directory, export `ZDOTDIR` before running setup.
Setup installs the shell files there and leaves the home-directory startup files
alone.

Git configuration is optional. If a global configuration already exists, setup
lists the configuration files once, then shows your identity and common settings
with colored values before asking whether to configure Git. Credential, URL and
custom values are omitted from the
preview. Declining leaves the configuration unchanged. If you approve, setup
backs up the existing files and keeps unrelated keys. It recognizes `~/.gitconfig`, the XDG Git configuration and
`GIT_CONFIG_GLOBAL` overrides.

The final review groups planned Git settings into `.gitconfig` sections with
colored values. Comments mark optional settings that will be left unchanged.

Git details asks for your name, email and optional editor command. Enter keeps
the displayed name or email, including values loaded from Git includes. If no
value exists, that field is required. Enter also keeps an existing editor setting.
Compatible GUI editors offer `--wait`, defaulting to yes; terminal editors keep their normal blocking command. Unknown editors offer
`--wait` only as an opt-in. Zed users can also link the repo settings and Houston
theme, with backups for existing files. Setup does not install Zed.

The Git behavior section explains each recommended setting. One default-yes
question applies them together:
`pull.rebase=true`, `fetch.pruneTags=true`, `rerere.enabled=true`,
`init.defaultBranch=main` and the `hist` alias. Declining leaves those settings
unchanged. Name, email and an entered editor still apply.

Commit signing has a separate question. The default is No unless a signing program
and key setting are found. Setup inspects the configured
signing format, program and key setting, but does not execute the signing program,
inspect secret keys or test signing. For OpenPGP, it detects GPG when no program
is configured. Existing signing formats and programs are preserved. Verify signing
before committing, or choose No to set `commit.gpgsign=false`.

## Uninstall

```bash
bash .scripts/setup.sh -c uninstall
```

Run uninstall from the checkout used for setup. If your shell links point to
another checkout with an installation record, uninstall offers to use that
record for tool selection. Declining keeps those tools. Without a record,
uninstall keeps packages because it cannot determine which ones setup added.

The first step lists each configuration once. Selecting a file restores its
backup when available; otherwise it removes its managed file or symlink.
Source files and historical backups are kept. Nothing starts selected.
Personal files without a backup or an unchanged setup ownership record are kept.
Zed settings, theme and directory links are handled without changing link sources.

Use Up/Down and Space, then Enter to continue. Plain input accepts numbers,
`all` and `none`. When several backups exist, choose one from the dated list.

Backups are offered even for edited files or links to another checkout. They
are listed newest first, with dates and times. If there are several, choose a
backup by number; Enter selects the newest. All historical backups, including
the selected one, remain in place after restoration. Before replacing an existing
file or link, revert saves it in a sibling `<filename>.recovery.XXXXXX/original`
and prints that path. Recovery copies are kept separately from the historical
backup chooser. For personal Git or NVM symlinks, the recovery copy contains the
previous file contents; `link-target` records the original symlink destination.
Configuration directories are kept rather than replaced with a backup.

The final review shows colored file actions and symlink arrows. Files with no
existing configuration or backup are omitted. An unchanged `.zprofile` created
by setup can be selected for removal; edited profiles are kept.

New Git changes are recorded too. For an unchanged Git file with a backup,
uninstall offers restoration of the complete file. Nothing is selected by default. If setup created the file without a backup, uninstall can
remove it. Git files edited after setup are kept unless you choose a backup.
Restoration preserves personal
symlinks. Git backups from older setups can also be restored without an ownership
record. Without a backup or ownership record, existing Git settings are kept.

If setup updates an existing NVM default alias, it backs up that file and offers
the same restoration choice. Node versions that existed before setup are kept.

Before removing configuration, uninstall checks every planned target and selected
backup again. If either has changed, it stops before removing configuration.

It then offers optional removal by tool. Recorded packages and support files for
the same tool follow that choice. Use Space to select tools, then Enter to continue.
Nothing starts selected, so continuing without selections reverts configuration
only. The same number controls work in plain input mode. Required support files
are kept when a Node version is retained. Review the summary and confirm before
any changes start.
The selection list loads before file inspection. Only selected installations are
checked; removal verifies their inventories again before
deleting anything.
Setup records the packages it explicitly installs, new Node versions, Corepack
and individual tool/font files. Uninstall uses those records to decide what it
can remove. It keeps an existing Node version even if setup created its default
alias. It checks an inventory of NVM files instead of recursively removing the
entire NVM directory.

If a recorded Node version or plugin has changed files or additional packages,
uninstall asks whether to keep it. The default is to keep it. If you choose
removal, those additional contents go too, as shown in the summary. Keeping a
Node version also keeps its Corepack installation and NVM support. Other Node
versions you installed stay in place. Uninstall keeps edited individual files
without asking. It also keeps installations that change after planning starts.

Uninstall deletes a record only after removing its installation. If you keep an
installation or removal fails, the record stays so you can retry. For older
records without inventories, uninstall removes only empty directories and keeps
files. Packages present before setup stay installed.

Package managers may ask you to confirm changes to dependencies.
Homebrew, Xcode CLI tools, automatically installed dependencies, APT repository
keys and sources, and package caches remain. Uninstall keeps Docker data.

Installation records live under `${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles`,
with separate records for each checkout location. Keep the checkout and state
directory in place. Uninstall cannot safely remove earlier installations that
have no record. Uninstall also offers Git backups from older setup versions, even without an
ownership record. Backups you decline to restore remain available.

## Run individual steps

From the checkout, run any of these steps separately:

```bash
bash .scripts/setup.sh -c install_dependencies
bash .scripts/setup.sh -c symlink_dotfiles
bash .scripts/setup.sh -c configure_git
bash .scripts/setup.sh -c install_nvm
bash .scripts/setup.sh -c install_github_cli
```

`install_starship`, `install_eza`, `install_hack_nerd_font` and
`install_zsh_plugins` also use the detected platform. On Linux,
`install_zsh_plugins` installs missing system Zsh plugins and z. macOS-only steps
stop if run on Linux. Tool helpers run the network check before confirmation;
configuration and revert helpers skip it. Standalone `install_nvm` reuses the
default Node version, or installs an LTS version if no default exists, then
provisions Corepack latest, Yarn stable and pnpm latest. It may update those
package managers even when they are already installed. Use `install_dependencies`
for interactive tool selection.

Use `bash .scripts/setup.sh --help` for the command list. There is no `--offline`
flag; choose Continue offline when the network check fails. To run a step from
another directory, use the full path to the script.

## Verification

```bash
bash .scripts/check-setup.sh
```

Install Bash, Zsh and ripgrep before running the checks. They use a temporary home
directory, mock installation commands and make no network requests.

The checks cover distro detection and package routing, including Docker, Go,
Python, GitHub CLI, eza, fonts and signed APT repositories. They also check
NVM/Corepack setup for Yarn and pnpm, reused Node versions, package ownership
records, interrupted installs, later user additions and removal retries.

Configuration checks cover permission to replace existing files, Git backups and
preservation, repeated linking, custom Zsh and XDG paths, optional profiles,
backup selection, uninstall choices, dry runs and final-confirmation cancellation.
They start an actual Zsh shell through the installed symlink and verify that
external fixture files stay unchanged when Zsh, XDG, NVM and Git paths are
inherited from the environment.

These checks do not run full installations on Fedora, Debian or macOS.

`bash .scripts/check-revert.sh` exercises setup followed by revert against real
files and Git in a temporary home. It covers backup restoration, partial Git
writes, dry runs, cancellation, later edits and replacement symlinks. No packages
are installed or removed.

To check empty-array handling in setup planning, package tracking and selectors,
run `bash .scripts/check-bash-compat.sh`. Use a Bash 3.2 executable in place of
`bash` to check compatibility with the version bundled with macOS. This check
also uses a temporary home and mocks installation commands.

## License

[MIT](LICENSE).
