# Dotfiles for macOS and Linux

Zsh configuration and developer tools for a new computer. Supports macOS,
Arch, Fedora and Debian, plus derivatives detected through `/etc/os-release`.

## Setup

Keep the checkout in place after setup; configuration links point to it.

```bash
git clone https://github.com/SoftwareBlair/dotfiles.git
cd dotfiles
bash .scripts/setup.sh --dry-run
bash .scripts/setup.sh
```

Run as your normal user. Setup asks which tools and configuration you want, then
shows a plan for confirmation. System packages may require `sudo`. A dry run
follows the same prompts without applying changes; press Enter to exit.

Use Up/Down and Space to select tools, then Enter to continue. `a` selects all,
`n` clears selections and `q` cancels. To revise an earlier answer, cancel and restart.

| Option | Purpose |
| --- | --- |
| `--dry-run` | Preview setup or a helper |
| `--plain` | Use numbered selections and static output |
| `--help` | List options and helper commands |
| `NO_COLOR=1` | Disable colors (environment variable) |

Plain selections accept numbers, `all` and `none`. Redirected output is plain text.

If the HTTPS check fails, choose Retry, Continue offline or Cancel. Offline mode
skips installation. Shell configuration remains available; Git setup requires an
installed Git. There is no `--offline` flag. Configuration and uninstall helpers skip
network checks.

A failed installation can leave earlier changes in place. Update your system and
retry if needed. On Arch, run `sudo pacman -Syu` first.

## Tools

Missing tools start selected. Existing tools are reused and hidden from selection;
setup does not check for updates.

| Group | Choices |
| --- | --- |
| Terminal | GitHub CLI, Git LFS, Starship, eza, Hack Nerd Font |
| Zsh plugins | Autosuggestions, syntax highlighting, z directory jumping |
| Languages | Go, Python with pip |
| JavaScript | Node LTS via NVM, Corepack, Yarn, pnpm, Bun |
| Containers | Docker engine and CLI (Linux only) |

macOS requires Xcode Command Line Tools and Homebrew. Linux requires Zsh, Git,
curl and CA certificates. Missing prerequisites are always included.

Yarn and pnpm require Corepack and Node; dependencies are selected automatically.
Bun is independent. NVM reuses its default Node version, or installs LTS if none
exists. Node package managers belong to that version and may need setting up
again after switching versions. GUI applications and Git editors are installed separately.

After setup, open a new Zsh terminal and select a Nerd Font. To make Zsh your
login shell, run `chsh -s "$(command -v zsh)"`. Setup leaves both settings unchanged.
For GitHub CLI, run `gh auth login`. To start Docker on Linux with systemd, run
`sudo systemctl enable --now docker`.

## Configuration

### Shell

Setup links individual files:

```text
~/.zshrc  -> /path/to/dotfiles/.zshrc
~/.zshenv -> /path/to/dotfiles/.zshenv
```

Choose to back up existing files (default), overwrite them, or keep them. Missing
links are created; correct links stay in place. Backups go in
`<filename>.backup.XXXXXX/original`.

An optional `.zprofile` is a personal, regular file, with creation off by default.
Existing profiles are kept. Export `ZDOTDIR` before setup to use a custom startup directory.

`.zshenv` points `STARSHIP_CONFIG` at the repo's `.config/starship.toml`, leaving
any existing Starship config untouched. If you keep your own `.zshenv`, set that
variable yourself to use the repo prompt.

### Git

Git setup previews existing settings and preserves unrelated keys. It asks for
name, email and editor; Enter keeps an existing value. Compatible GUI editors offer
`--wait`, defaulting to yes. Zed users can also link the repo settings and Houston theme.

One question applies `pull.rebase=true`, `fetch.pruneTags=true`,
`rerere.enabled=true`, `init.defaultBranch=main` and the `hist` alias together.
Commit signing is separate, defaulting to No unless a program and key setting are
found. Setup does not test signing; verify it before committing.

### Warp

`symlink_warp` links settings, themes and tab configs for Warp Stable, with the
same backup choices and uninstall support. It uses `~/.warp` on macOS and Warp's
XDG config/data directories on Linux.

The repo files contain Mac-specific theme and startup paths; adjust them for your
computer. Warp settings changes may edit the linked repo file.

## AI tools

Shared engineering instructions live in `ai/AGENTS.md`. Personal skills maintained
in this repo live in `ai/skills/<name>/`; `council` is the first one.

Create or verify their links separately from terminal setup:

```bash
zsh ai/link.zsh --dry-run
zsh ai/link.zsh
```

The linker connects `ai/AGENTS.md` to `~/.codex/AGENTS.md` and
`~/.claude/CLAUDE.md`. It links each skill folder into `~/.agents/skills` for
Codex and `~/.claude/skills` for Claude Code. Existing links that resolve to the
same source are kept, including indirect links. Conflicting files, directories
or broken links stop the command before it creates any links; merge or move
those entries aside yourself. Other installed skills stay in place.

Edit shared files in this repo. Keep the checkout at its installed path, and
restart clients or start fresh sessions after changing discovery links. Do not
add a second Codex link under `~/.codex/skills` for the same skill.

Council still uses the separately installed skills named in its `SKILL.md`;
linking council does not install its dependencies or invoke its workflow.
Third-party skills and app-managed plugins remain managed by their installers.

Keep credentials, OAuth tokens, chat history, caches, project trust decisions,
and app databases outside this repo. In particular, do not link entire
`~/.claude` or `~/.codex` directories, or the stateful `~/.claude.json` file.
MCP endpoints and non-secret registration commands can be versioned separately;
each client keeps its own authentication. Client-specific settings should stay
in separate files rather than forcing Codex and Claude to share a schema.

Check the linker in an isolated temporary directory:

```bash
zsh -f .scripts/check-ai.zsh
```

## Uninstall

Run from the checkout used for setup:

```bash
bash .scripts/setup.sh --dry-run -c uninstall
bash .scripts/setup.sh -c uninstall
```

Select configuration to restore or unlink, choose a dated backup when several
exist, and optionally select recorded tools to remove. Nothing starts selected.
Review and confirm before changes begin.

Uninstall keeps repo sources, historical backups, pre-existing tools and unrelated
configuration. Before restoring a backup, it saves the current file in
`<filename>.recovery.XXXXXX/original`. Edited files are kept unless you choose a
backup; changed Node versions and plugins default to Keep.

Keep the installation records under `${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles`.
Without a record, packages are kept. Homebrew, Xcode tools, automatic package
dependencies, APT sources and keys, and Docker data remain after uninstall.

## Individual helpers

Use `-c` to run a helper. Add `--dry-run` before `-c` to preview it:

```bash
bash .scripts/setup.sh -c configure_git
bash .scripts/setup.sh --dry-run -c symlink_warp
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
| `uninstall` | Restore configuration and optionally remove tools |

Standalone `install_nvm` may update Corepack, Yarn and pnpm even if installed.
Use `install_dependencies` for interactive selection.

## Checks

With Bash, Zsh and ripgrep installed:

```bash
bash .scripts/check-setup.sh
```

The `check-*` scripts are tests. They use temporary homes and mocked installers,
with no network requests. The full suite also runs the Bash compatibility check
and the Zsh checks for the AI linker and shell helpers. Run them separately for
focused checks, or use a Bash 3.2 executable with the full suite to check
compatibility with macOS's bundled Bash.
They do not exercise full package installations on macOS, Fedora or Debian.
GitHub Actions runs the suite on Ubuntu and with macOS's bundled Bash 3.2.

## License

[MIT](LICENSE).
