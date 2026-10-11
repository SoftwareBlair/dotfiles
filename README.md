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
local installations and reports either "Installed: update status unavailable" or
"Not installed". It skips tool selection, prerequisite installation, updates and
Node setup. Git and shell configuration can continue; Git configuration is skipped
if Git is missing. The final review marks tool installation as skipped. Installation
helpers also stop without making changes when offline mode is selected.
If curl is missing, the check reports that it is unavailable and allows prerequisite
installation to proceed. Configuration-only helpers and revert skip the network
check. A successful check does not guarantee that every package source is reachable.

Tool selection comes next. Missing tools start selected; installed
tools and available updates are optional. Use Up/Down to move, Space to toggle a tool, and Enter to accept the list. Press `a`
to select all, `n` to clear optional tools, or `q` to cancel. Plain terminals and
scripted input use numbers separated by spaces or commas, `all`, and `none`.
Required prerequisites are highlighted in mint and stay selected. Git LFS is an
optional tool. Zsh autosuggestions, syntax
highlighting and z have separate choices, as do Node, Corepack, Yarn, pnpm and Bun.
In this setup, Yarn and pnpm require Corepack and Node; Corepack requires Node.
Selecting a dependent tool selects its prerequisites. Deselecting Node or
Corepack also deselects the tools that require it. Deselected tools are left
unchanged by tool installation.
Review all selections together in the final "Review & confirm" section.
Tools confirmed as up to date are omitted from selection and reused when needed
as dependencies. Missing tools, available updates and unavailable update checks
remain selectable. If every tool is up to date, setup skips tool selection.

The list shows installed versions and update availability where they can be
checked. Native package checks use cached package-manager metadata without
refreshing it or asking for sudo. Cached results are labelled. Node LTS,
Corepack, cached Yarn/pnpm versions, z, Bun and upstream Starship use read-only upstream
requests with short timeouts. Checks that cannot determine a version or reach
upstream show "Installed: update status unavailable". Yarn/pnpm shims are not
executed during checks, since doing so can trigger a download. Package-manager versions and
upstream versions can differ. Selected updates wait for final confirmation.

Choose your Git settings and how to handle existing shell configuration.
On macOS, you also choose whether to
update Homebrew tools. Review all choices in the final overview, then confirm
to start installation and configuration. No or end-of-input
at that confirmation cancels without changes.

Within configuration sections, `Step X of Y` tracks the questions or files under
review. Each prompt explains the choices and shows the default. Shell setup has
two steps: choosing whether to create a personal `.zprofile`, then handling the
configuration links. Review & confirm has no step counter. Applying changes shows
progress for each task. Downloads use an animation in interactive terminals;
plain output shows labels instead.

Planning errors stop with a failure status; explicit cancellation leaves the machine
unchanged. A dry run asks the setup questions and shows the same plan. At the end, press
Enter to exit; there is no final Yes/No question. Packages, files and settings
remain unchanged. To preview a
revert, run `bash .scripts/setup.sh --dry-run -c uninstall`.

Colors are enabled in interactive terminals. The UI uses the shared RGB palette
in `.zsh/colors.zsh`:
`#AD5DCA` for section titles, `#FFC368` for steps, `#22C0CD` for values,
`#A0A5AF` for hints, and `#14D38D` for repo link paths and
completion messages. Use a terminal with true-color support. Set `NO_COLOR=1`
to remove colors. Add `--plain` for numbered selections and static output in a
terminal. Redirected output and terminals with `TERM=dumb` also use plain text.
Tool choices are grouped into terminal tools, languages, Node tooling and containers.
Use `b` for terminal tools or `d` for terminal tools plus Go, Python and Node.
Presets replace optional selections; you can still toggle each tool separately.
Required prerequisites remain included.

At the final review, enter `tools`, `git` or `shell` to revisit setup choices.
Uninstall accepts `config` or `packages`. Other sections keep their answers.
When editing Git details, Enter keeps the reviewed name, email and editor;
enter `-` for the editor to leave that setting unchanged. Enter exits a dry run.

Completion lists completed stages and relevant next steps. On failure, setup
reports the failed stage, completed stages and a command to preview a revert.
The installation record tracks tools actually added; retrying setup reuses
existing installations.

Shell helpers use that palette too. Starship styles reference named colors in
its `[palettes.dotfiles]` table.

When a command needs administrator access, `sudo` asks for your password in the
terminal. Input is hidden. Setup continues once authentication succeeds. If the
command fails or you cancel, setup stops and keeps any changes already made.
Only `sudo` handles your password; the script does not read or store it.

After setup, open a new Zsh terminal. To change your login shell, run
`chsh -s "$(command -v zsh)"`. Select a Nerd Font in your terminal settings.
Setup leaves your login shell and terminal font unchanged.

## Installed tools

The following tools are available in the multi-select list. Setup installs only
the selected tools and their dependencies, plus required prerequisites. Git LFS
is available on all supported systems through the native package manager.

| System | Package manager | Setup behavior |
| --- | --- | --- |
| macOS | Homebrew | Xcode CLI tools, Go, Python 3, GitHub CLI, Starship, eza, Zsh plugins, z, Hack Nerd Font |
| Arch | pacman | Required packages, including Docker, Go, Python 3, GitHub CLI, Starship, eza and Hack Nerd Font |
| Fedora | dnf | Core tools, Docker, Go, Python 3, GitHub CLI, Zsh plugins, eza and Hack Nerd Font |
| Debian | apt-get | Core tools, Docker, Go, Python 3, GitHub CLI, Zsh plugins, eza and Hack Nerd Font |

On Linux, setup installs missing Starship into `~/.local/bin` with its
[upstream installer](https://starship.rs/guide/). It clones the z directory-jumping
plugin into `${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z`.

On all systems, setup uses NVM's
[upstream installer](https://github.com/nvm-sh/nvm#installing-and-updating), pinned
to v0.40.8. It reuses existing NVM installations and default Node versions.
Setup selects the default Node version, installs the latest
[Corepack](https://github.com/nodejs/corepack), enables `yarn` and `pnpm` in that
NVM version's bin directory, and downloads Yarn stable and pnpm latest as the
defaults. Projects can select a different version through their `packageManager`
field. Setup leaves project manifests unchanged.

Corepack, Yarn and pnpm are installed per Node version. After switching to another
NVM version, install Corepack and enable the managers for that version too. Existing
standalone Yarn/pnpm binaries in the selected Node version may conflict with
Corepack's installation. Setup stops rather than overwriting them. An older
default Node version may need an upgrade to run current Corepack, Yarn and pnpm
releases.

Bun is an independent selection and does not require Node or Corepack. On macOS,
setup uses Homebrew's `oven-sh/bun/bun` formula. On Linux, it updates an existing
package-managed installation with its package manager, or uses the
[official Bun installer](https://bun.sh/docs/installation) to place the binary in
`~/.local/bin/bun`. The installer runs in a temporary directory and does not edit
your shell files. Linux setup installs `unzip` if needed. Setup records a new Bun
binary for optional removal during revert and preserves it if it has changed.

Setup installs terminal tools and fonts. It does not install GUI applications
or configure a Git editor.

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

The first shell step lists both files and asks how to handle existing files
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

Git details starts with three steps: name, email, and an optional editor command
with no default. Enter keeps the
existing editor setting. If you enter a command, setup asks whether to append
`--wait`, defaulting to yes; use this only with an editor that supports it.
For `zed`, the next question offers to link the repo settings and Houston theme,
also defaulting to yes. Existing files are backed up, correct links are kept,
and changes wait for final confirmation. Selecting no leaves Zed configuration
unchanged. Setup does not install Zed. Revert can restore these backups or remove
these repo links. Add credentials through private local configuration.

Rebase on pull (`pull.rebase`), commit signing (`commit.gpgsign`), tag pruning
(`fetch.pruneTags`) and recorded conflict resolutions (`rerere.enabled`) appear
in a fourth step as a multi-select. All start selected. Use Up/Down and Space
to toggle settings, then Enter to continue, just as with tools. Plain terminals
accept numbers, `all`, and `none`. Selected settings are set to true; deselected
settings are set to false. Signing requires a working signing key.
For OpenPGP signing, setup detects the GPG executable and sets `gpg.program` when
no program is already configured. It keeps existing signing formats and programs.
Setup checks the signing program and, for an existing OpenPGP keyring, looks for
an eligible secret key without unlocking keys or starting an agent. Finding a key
does not prove that signing works. Missing or unverified signing setup is shown
in the final review, with a choice to keep signing enabled (the default) or defer
it by setting `commit.gpgsign=false`. SSH and X.509 signing readiness remains
unverified. Setup does not install GPG or create keys.

Terminal editors such as Vim, Neovim and Nano keep their blocking command without
an added `--wait`. Known GUI editors such as Zed offer `--wait` with a Yes default;
unknown editors default to keeping the entered command. An existing `--wait` flag
is kept without adding another. Blank Git names and emails are retried, and Yes/No
questions reject invalid answers without discarding earlier choices.

Git LFS filters are configured only when Git LFS is installed or selected for
installation. Otherwise existing LFS settings are kept unchanged. If the selected
Git LFS installation fails, setup stops before adding its filters.

Tag pruning takes effect when pruning is enabled through `--prune`, `fetch.prune`
or remote settings; it can delete local tags absent from the remote. Setup leaves
those pruning settings and Git's normal tag-fetching behavior unchanged.

The shell loads plugins from Homebrew, Arch, Fedora or Debian package paths
when present. Zsh starts even if plugins are missing. Starship uses an absolute
config path, so changing directories does not change the prompt.
The clock, username, directory and prompt markers use explicit RGB colors
for consistent shades across terminal themes.
Use a terminal with true-color support; font rendering and terminal backgrounds
still depend on your terminal settings.

## Uninstall

```bash
bash .scripts/setup.sh -c uninstall
```

Run uninstall from the checkout used for setup. If your shell links point to
another checkout with an installation record, uninstall offers to use that
record for tool selection. Declining keeps those tools. Without a record,
uninstall keeps packages because it cannot determine which ones setup added.

The first step is a multi-select of configuration actions. Choose Restore to
replace a file or link with a backup, or Remove link to undo a symlink without
changing its source file. These choices are mutually exclusive for each file.
Nothing starts selected. Deselect both actions to keep the current configuration.
Only selected restores need a backup review; kept files appear in the final plan.
Zed settings and theme links appear by name. If the Zed configuration or themes
directory itself is a symlink, uninstall offers to remove that directory link
instead of touching files inside its source. Regular personal Zed files are kept.

Use Up/Down and Space to select actions, then Enter to continue. In plain input
mode, enter numbers to toggle selections. `all` selects restoration when a backup
exists and removal otherwise; `none` clears every selection. Press Enter on an
empty line to continue. Use `r` to select available restores or `l` to select
link/file removals; each shortcut replaces the previous selections.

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
uninstall asks whether to restore the complete file. The default keeps current
settings and backups. If setup created the file without a backup, uninstall can
remove it. Git files edited after setup are kept unless you choose a backup.
Restoration preserves personal
symlinks. Git backups from older setups can also be restored without an ownership
record. Without a backup or ownership record, existing Git settings are kept.

If setup updates an existing NVM default alias, it backs up that file and offers
the same restoration choice. Node versions that existed before setup are kept.

Before removing configuration, uninstall checks every planned target and selected
backup again. If either has changed, it stops before removing configuration.

It then lists recorded packages, runtimes and installed files in a multi-select.
Use Space to select individual installations for removal, then Enter to continue.
Nothing starts selected, so continuing without selections reverts configuration
only. The same number controls work in plain input mode. Required support files
are kept when a Node version is retained. Review the summary and confirm before
any changes start.
The selection list loads before file inspection. Only selected installations are
checked, with a progress bar; removal verifies their inventories again before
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
have no record. Git backups from older setup versions can be restored manually.
Backups you decline to restore remain available.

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
stop if run on Linux. Use `--help` for the command list. To run a step from another
directory, use the full path to the script.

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
