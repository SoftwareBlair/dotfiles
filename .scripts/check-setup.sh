#!/usr/bin/env bash
# Run without network access, sudo, or writes to the real home directory.
set -euo pipefail
CHECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
export HOME="$CHECK_TMP/home"
export ZDOTDIR="$HOME"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_STATE_HOME="$HOME/.local/state"
export NVM_DIR="$HOME/.nvm"
export STARSHIP_CONFIG="$XDG_CONFIG_HOME/starship.toml"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS DOTFILES_KERNEL DOTFILES_OS_RELEASE
mkdir -p "$HOME"
# Load deterministic installer fixtures without network requests or Bun writes.
load_setup_fixture() {
    source "$CHECK_DIR/setup.sh"
    install_bun() { :; }
    probe_tool_status() { TOOL_STATE=missing TOOL_VERSION='' TOOL_CACHED=false; }
    network_probe() { NETWORK_STATE=online; }
}
load_setup_fixture
"${BASH}" "$CHECK_DIR/check-network.sh"
"${BASH}" "$CHECK_DIR/check-revert.sh"
"${BASH}" "$CHECK_DIR/check-git.sh"
"${BASH}" "$CHECK_DIR/check-flow.sh"

# Captured prompts must remain readable and honor NO_COLOR and dumb terminals.
(
    [[ "$Teal" == $'\033[38;2;34;192;205m' ]]
    [[ "$Gray" == $'\033[38;2;160;165;175m' ]]
    [[ "$Mint" == $'\033[38;2;20;211;141m' ]]
    zsh -f -s -- "$DOTFILES_DIR" <<'COLOR_CHECK'
source "$1/.zsh/colors.zsh"
[[ "$Teal" == $'\033[38;2;34;192;205m' &&
   "$Gray" == $'\033[38;2;160;165;175m' &&
   "$Mint" == $'\033[38;2;20;211;141m' ]]
COLOR_CHECK
    TERM=xterm-256color NO_COLOR=1 ui_init
    [[ -z "$UI_ACCENT$UI_BOLD$UI_RESET" ]]
    TERM=dumb ui_init
    [[ -z "$UI_ACCENT$UI_BOLD$UI_RESET" ]]
    (
        TERM=xterm-256color ui_init
        ui_title 'Prompt check'
        ui_ask 'Continue?' '[y/N] default: cancel'
        ui_item 'Keep' 'path with %s and spaces'
        PLATFORM=macos SETUP_PLANNED=true update_starship=n
        starship() { return 0; }
        install_starship
    ) > "$CHECK_TMP/prompt-output"
    ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/prompt-output"
    rg -Fq 'path with %s and spaces' "$CHECK_TMP/prompt-output"
    rg -Fq 'Starship is already installed.' "$CHECK_TMP/prompt-output"
)

# Shared Homebrew installation preserves formula/cask arguments and update choices.
(
    PLATFORM=macos SETUP_PLANNED=true
    fixture_installed=false fixture_update=n
    homebrew_tool_present() { [[ "$fixture_installed" == true ]]; }
    brew() { printf '%s\n' "$*" >> "$CHECK_TMP/homebrew-helper-commands"; }
    for fixture_tool in starship eza font; do
        install_homebrew_tool "$fixture_tool" "$fixture_tool" fixture_update > /dev/null
    done
    printf '%s\n' 'install starship' 'install eza' 'install --cask font-hack-nerd-font' > "$CHECK_TMP/homebrew-helper-expected"
    cmp "$CHECK_TMP/homebrew-helper-expected" "$CHECK_TMP/homebrew-helper-commands"
    fixture_installed=true
    install_homebrew_tool font Font fixture_update > /dev/null
    cmp "$CHECK_TMP/homebrew-helper-expected" "$CHECK_TMP/homebrew-helper-commands"
    fixture_update=y
    install_homebrew_tool font Font fixture_update > /dev/null
    [[ "$(tail -1 "$CHECK_TMP/homebrew-helper-commands")" == 'upgrade font-hack-nerd-font' ]]
    SETUP_PLANNED=false
    install_homebrew_tool eza eza fixture_update <<< n > /dev/null
    [[ "$(wc -l < "$CHECK_TMP/homebrew-helper-commands")" -eq 4 ]]
)

# Keep palette definitions out of callers; terminal controls such as clearing
# a spinner line are allowed because they do not apply color or text styling.
(
    for file in "$CHECK_DIR"/*.sh "$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR"/.zsh/*.zsh; do
        case "$file" in */check-setup.sh|*/colors.zsh) continue ;; esac
        if rg -n '\\(033|e|x1[bB])\[[0-9;]*m|#[[:xdigit:]]{6}' "$file"; then
            echo "Inline color found outside the shared palette: $file" >&2
            exit 1
        fi
    done
    # Exercise the actual Starship command with multiline status and paths
    # containing spaces, without requiring Starship itself for the offline check.
    section=false command=false
    while IFS= read -r line; do
        if [[ "$line" == '[custom.git_status]' ]]; then section=true; continue; fi
        if [[ "$section" == true && "$line" == "command = '''" ]]; then command=true; continue; fi
        if [[ "$command" == true ]]; then
            [[ "$line" != "'''" ]] || break
            printf '%s\n' "$line" >> "$CHECK_TMP/git-status-command"
        fi
    done < "$DOTFILES_DIR/.config/starship.toml"
    [[ -s "$CHECK_TMP/git-status-command" ]]
    git() { printf '%s\n' '?? new file' ' M modified file' 'A  staged file'; }
    source "$CHECK_TMP/git-status-command" > "$CHECK_TMP/git-status-colors"
    actual="$(cat "$CHECK_TMP/git-status-colors")"
    expected="$(printf '%b' "${Red}● ${Off}${Yellow}● ${Off}${Green}● ${Off}")"
    [[ "$actual" == "$expected" ]]
)

# Prerequisite checks report missing and installed requirements without installs.
(
    [[ "$(installation_status_text current)" == 'Installed: up to date' ]]
    [[ "$(installation_status_text update)" == 'Installed: out of date' ]]
    [[ "$(installation_status_text missing)" == 'Not installed' ]]
    [[ "$(installation_status_text unknown)" == 'Installed: update status unavailable' ]]
    # Verify the shared palette mapping independently of terminal color support.
    UI_SUCCESS="$Mint" UI_PROGRESS="$Yellow" UI_MISSING="$Red" UI_MUTED="$Gray"
    [[ "$(ui_installation_color current)" == "$Mint" ]]
    [[ "$(ui_installation_color update)" == "$Yellow" ]]
    [[ "$(ui_installation_color missing)" == "$Red" ]]
    [[ "$(ui_installation_color unknown)" == "$Gray" ]]
    ui_init
    package_installed() { [[ "$1" == git ]]; }
    native_tool_status() { TOOL_STATE=current; }
    run_with_sudo() { echo 'Prerequisite check requested installation' >&2; exit 1; }
    for PLATFORM in arch fedora debian; do
        check_prerequisites > "$CHECK_TMP/prerequisite-output"
        rg -q 'Zsh.*Not installed' "$CHECK_TMP/prerequisite-output"
        rg -q 'Git.*Installed: up to date' "$CHECK_TMP/prerequisite-output"
        rg -q 'curl.*Not installed' "$CHECK_TMP/prerequisite-output"
        rg -q 'CA certificates.*Not installed' "$CHECK_TMP/prerequisite-output"
        ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/prerequisite-output"
    done
    ! rg -q 'Checking [0-9]+ of' "$CHECK_TMP/prerequisite-output"
    rg -qx 'Prerequisites' "$CHECK_TMP/prerequisite-output"
    ! rg -q '\[=+\]' "$CHECK_TMP/prerequisite-output"
    {
        ui_scan_progress 0 4
        ui_scan_progress 2 4
        ui_scan_progress 4 4
    } > "$CHECK_TMP/progress-output"
    [[ "$(cat "$CHECK_TMP/progress-output")" == '  [============================================================] 100%' ]]
    PLATFORM=macos
    xcode-select() { [[ "$1" == -p ]] && return 1; }
    command() {
        if [[ "$*" == '-v brew' ]]; then return 1; fi
        builtin command "$@"
    }
    check_prerequisites > "$CHECK_TMP/prerequisite-output"
    rg -q 'Xcode Command Line Tools.*Not installed' "$CHECK_TMP/prerequisite-output"
    rg -q 'Homebrew.*Not installed' "$CHECK_TMP/prerequisite-output"
    xcode-select() { [[ "$1" == -p ]]; }
    command() {
        if [[ "$*" == '-v brew' ]]; then return 0; fi
        builtin command "$@"
    }
    check_prerequisites > "$CHECK_TMP/prerequisite-output"
    [[ "$(rg -c 'Installed: update status unavailable' "$CHECK_TMP/prerequisite-output")" == 2 ]]
)

# Different name/version lengths, including missing versions, keep statuses aligned.
(
    PLATFORM=arch
    package_installed() { return 1; }
    probe_tool_status() {
        TOOL_VERSION=1.0.0 TOOL_STATE=current TOOL_CACHED=false
        case "$1" in
            eza) TOOL_VERSION=2:22.333.444-1 TOOL_STATE=update ;;
            bun) TOOL_VERSION='' TOOL_STATE=missing ;;
            corepack) TOOL_VERSION=0.31.0 TOOL_STATE=unknown ;;
        esac
    }
    plan_tools <<< $'none\n' > "$CHECK_TMP/aligned-tools-output"
    awk '
        /Tool availability/ {table=1}
        /Tool checks complete/ {table=0}
        table && match($0, /Installed:|Not installed/) {
            if (count && position != RSTART) failed=1
            position=RSTART; count++
        }
        END {exit (failed || count != 16)}
    ' "$CHECK_TMP/aligned-tools-output"
    ! rg -q 'Checking [0-9]+ of' "$CHECK_TMP/aligned-tools-output"
)

# Current tools are hidden; visible numbering maps to the correct tool and
# selecting all still activates already-current Node/Corepack dependencies.
(
    PLATFORM=arch
    package_installed() { return 1; }
    probe_tool_status() {
        TOOL_VERSION=1.0.0 TOOL_STATE=current TOOL_CACHED=false
        case "$1" in gh) TOOL_STATE=update ;; yarn) TOOL_STATE=missing TOOL_VERSION='' ;; bun) TOOL_STATE=unknown ;; esac
    }
    plan_tools <<< $'none\n3\n' > "$CHECK_TMP/filtered-tools-output"
    tool_selected bun && ! tool_selected gh && ! tool_selected yarn
    selection="$(sed -n '/Navigate.*Numbers toggle/,$p' "$CHECK_TMP/filtered-tools-output")"
    [[ "$selection" == *'1) [ ]'*'GitHub CLI'*'2) [ ]'*'Yarn'*'3) [ ]'*'Bun'* ]]
    [[ "$selection" != *'Starship'* && "$selection" != *'Node LTS'* ]]
    awk '
        /^  [0-9]+\) \[/ && match($0, /Installed:|Not installed/) {
            if (count && position != RSTART) failed=1
            position=RSTART; count++
        }
        END {exit (failed || count == 0)}
    ' "$CHECK_TMP/filtered-tools-output"
    plan_tools <<< $'all\n' > "$CHECK_TMP/filtered-tools-output"
    tool_selected yarn && tool_selected node && tool_selected corepack
    ! tool_requested node && ! tool_requested corepack
    probe_tool_status() { TOOL_VERSION=1.0.0 TOOL_STATE=current TOOL_CACHED=false; }
    plan_tools </dev/null > "$CHECK_TMP/all-current-output"
    rg -q 'All optional tools are up to date' "$CHECK_TMP/all-current-output"
    ! rg -q 'Navigate.*Numbers toggle' "$CHECK_TMP/all-current-output"
)

# Configuration values and symlink arrows align without widening Yes/No choices.
(
    GIT_PLAN_NAME='Example User' GIT_PLAN_EMAIL='user@example.invalid'
    GIT_PLAN_REBASE=true GIT_PLAN_EDITOR='' GIT_PLAN_SIGN=true
    GIT_PLAN_PRUNE_TAGS=true GIT_PLAN_RERERE=true GIT_PLAN_GPG_PROGRAM=/usr/bin/gpg
    ZED_PLAN_ENABLED=false ZED_PLAN_TARGETS=()
    show_git_choices > "$CHECK_TMP/aligned-git-output"
    awk '
        /^    [[:alnum:]]+ + = / {
            column=index($0, " = ")
            if (position && position != column) failed=1
            position=column; rows++
        }
        END {exit (failed || rows < 8)}
    ' "$CHECK_TMP/aligned-git-output"
    rg -q '^  \[user\]$' "$CHECK_TMP/aligned-git-output"
    rg -q '^    # editor: not set; keep current setting$' "$CHECK_TMP/aligned-git-output"
    LINK_PLAN_TARGETS=("$HOME/.zshrc" "$HOME/.zshenv" "$HOME/settings.json")
    LINK_PLAN_SOURCES=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR/.config/zed/settings.json")
    LINK_PLAN_ACTIONS=(create replace overwrite)
    show_link_choices > "$CHECK_TMP/aligned-links-output"
    awk '
        / -> / {
            if (count && position != index($0, " -> ")) failed=1
            position=index($0, " -> "); count++
        }
        END {exit (failed || count != 3)}
    ' "$CHECK_TMP/aligned-links-output"
    UI_LABEL_WIDTH=24 ui_ask 'Fixture question?' '[y/N]' 'Proceed.' 'Skip.' > "$CHECK_TMP/compact-choices-output"
    rg -q '^  Yes  Proceed\.$' "$CHECK_TMP/compact-choices-output"
    rg -q '^  No   Skip\.$' "$CHECK_TMP/compact-choices-output"
)

# A nested run inherits external configuration paths but must never touch them.
# The child skips this block to avoid recursively spawning more checks.
if [[ "${DOTFILES_CHECK_ISOLATION_CHILD:-}" != 1 ]]; then
    external="$CHECK_TMP/external"
    mkdir -p "$external/zsh" "$external/config/git" "$external/data" \
        "$external/cache" "$external/nvm"
    printf 'existing shell configuration\n' > "$external/zsh/.zshrc"
    printf 'existing shell environment\n' > "$external/zsh/.zshenv"
    printf 'existing prompt\n' > "$external/config/starship.toml"
    printf '[user]\n name = Existing User\n' > "$external/config/git/config"
    printf 'return 99\n' > "$external/nvm/nvm.sh"
    cp -a "$external" "$CHECK_TMP/expected-external"
    if ! DOTFILES_CHECK_ISOLATION_CHILD=1 ZDOTDIR="$external/zsh" \
        XDG_CONFIG_HOME="$external/config" XDG_DATA_HOME="$external/data" \
        XDG_CACHE_HOME="$external/cache" NVM_DIR="$external/nvm" \
        STARSHIP_CONFIG="$external/config/starship.toml" \
        GIT_CONFIG_GLOBAL="$external/config/git/config" \
        DOTFILES_KERNEL=unsupported DOTFILES_OS_RELEASE="$external/missing-release" \
        bash "$CHECK_DIR/check-setup.sh" > "$CHECK_TMP/isolation-output" 2>&1; then
        cat "$CHECK_TMP/isolation-output"
        exit 1
    fi
    diff -r "$CHECK_TMP/expected-external" "$external"
fi

check_platform() {
    printf 'ID=%s\nID_LIKE="%s"\n' "$1" "$2" > "$CHECK_TMP/os-release"
    DOTFILES_KERNEL=Linux DOTFILES_OS_RELEASE="$CHECK_TMP/os-release" detect_platform
    [[ "$PLATFORM" == "$3" ]]
}
check_platform cachyos arch arch
check_platform arch '' arch
check_platform fedora '' fedora
check_platform nobara 'fedora' fedora
check_platform ubuntu debian debian
check_platform linuxmint 'ubuntu debian' debian
check_platform debian '' debian
DOTFILES_KERNEL=Darwin detect_platform
[[ "$PLATFORM" == macos ]]
if DOTFILES_KERNEL=FreeBSD detect_platform 2>/dev/null; then
    echo 'Unexpected support for FreeBSD' >&2; exit 1
fi
if check_platform unknown '' unsupported 2>/dev/null; then
    echo 'Unexpected support for unknown distro' >&2; exit 1
fi

# Exercise the actual package command paths without running package managers.
check_package_probe="$(declare -f package_installed)"
package_installed() { return 1; }
sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/commands"; }
dnf() { return 0; }
apt-cache() { echo '  Candidate: 0.23.0-1'; }
install_linux_starship() { :; }
install_linux_plugins() { :; }
install_linux_hack_nerd_font() { :; }
configure_github_cli_apt_repository() { :; }
for PLATFORM in arch fedora debian; do
    : > "$CHECK_TMP/commands"
    install_dependencies
    case "$PLATFORM" in
        arch) rg -q '^pacman -S --needed zsh git curl ca-certificates$' "$CHECK_TMP/commands" ;;
        fedora) rg -q '^dnf install golang python3 python3-pip moby-engine docker-cli git-lfs$' "$CHECK_TMP/commands" ;;
        debian) rg -q '^apt-get update$' "$CHECK_TMP/commands"
                rg -q '^apt-get install golang-go python3 python3-pip python3-venv docker.io git-lfs$' "$CHECK_TMP/commands"
                rg -q '^apt-get install docker-cli$' "$CHECK_TMP/commands"
                rg -q '^apt-get install gh$' "$CHECK_TMP/commands" ;;
    esac
done

# Older APT distributions bundle the CLI in docker.io instead of docker-cli.
(
    apt-cache() {
        if [[ "$2" == docker-cli ]]; then echo '  Candidate: (none)'
        else echo '  Candidate: 0.23.0-1'; fi
    }
    PLATFORM=debian
    : > "$CHECK_TMP/commands"
    install_dependencies
    rg -q '^apt-get install .* docker.io git-lfs$' "$CHECK_TMP/commands"
    if rg -q '^apt-get install docker-cli$' "$CHECK_TMP/commands"; then
        echo 'Attempted to install unavailable split Docker CLI' >&2; exit 1
    fi
)

eval "$check_package_probe"

# Check GitHub CLI's standalone routes and repeatable signed APT configuration.
(
    load_setup_fixture
    brew() { printf 'brew %s\n' "$*" >> "$CHECK_TMP/commands"; }
    dpkg() { [[ "$*" == --print-architecture ]]; echo arm64; }
    curl() {
        [[ "$2" == https://cli.github.com/packages/githubcli-archive-keyring.gpg ]]
        printf 'fixture signing key\n' > "$4"
    }
    sudo() {
        printf '%s\n' "$*" >> "$CHECK_TMP/commands"
        if [[ "$1" == install && "${@: -1}" == /etc/apt/sources.list.d/github-cli.list ]]; then
            cp "$4" "$CHECK_TMP/github-cli.list"
        elif [[ "$1" == install && "${@: -1}" == /etc/apt/keyrings/githubcli-archive-keyring.gpg ]]; then
            cp "$4" "$CHECK_TMP/githubcli-archive-keyring.gpg"
        fi
    }
    for PLATFORM in macos arch fedora debian; do
        : > "$CHECK_TMP/commands"
        install_github_cli
        case "$PLATFORM" in
            macos) rg -q '^brew install gh$' "$CHECK_TMP/commands" ;;
            arch) rg -q '^pacman -S --needed github-cli$' "$CHECK_TMP/commands" ;;
            fedora) rg -q '^dnf install gh$' "$CHECK_TMP/commands" ;;
            debian) rg -q '^apt-get install gh$' "$CHECK_TMP/commands" ;;
        esac
    done
    [[ "$(cat "$CHECK_TMP/github-cli.list")" == 'deb [arch=arm64 signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main' ]]
    [[ -s "$CHECK_TMP/githubcli-archive-keyring.gpg" ]]
    install_github_cli
    [[ "$(wc -l < "$CHECK_TMP/github-cli.list")" -eq 1 ]]
    # The full macOS setup must call the GitHub CLI installer too.
    PLATFORM=macos
    install_xcode_command_line_tools() { :; }
    install_homebrew() { :; }
    install_hack_nerd_font() { :; }
    install_starship() { :; }
    install_eza() { :; }
    install_zsh_plugins() { :; }
    : > "$CHECK_TMP/commands"
    install_dependencies
    rg -q '^brew install gh$' "$CHECK_TMP/commands"
    rg -q '^brew install go python git-lfs$' "$CHECK_TMP/commands"
    if rg -q '^brew .*\b(docker|colima)\b' "$CHECK_TMP/commands"; then
        echo 'Unexpected macOS Docker installation' >&2; exit 1
    fi
)

# Provision package managers with both a missing and an existing Node default.
(
    export NVM_DIR="$CHECK_TMP/nvm"
    mkdir -p "$NVM_DIR"
    cat > "$NVM_DIR/nvm.sh" <<'FIXTURE'
nvm() {
    printf 'nvm %s\n' "$*" >> "$CHECK_TMP/node-commands"
    case "$1" in
        version) echo "$fixture_default" ;;
        alias) fixture_default=v24.0.0 ;;
        use) export NVM_BIN="$NVM_DIR/versions/node/$fixture_default/bin" ;;
    esac
}
FIXTURE
    npm() {
        [[ "$PWD" == "$HOME" ]]
        [[ "$NVM_BIN" == "$NVM_DIR/versions/node/v24.0.0/bin" ]]
        printf 'npm %s\n' "$*" >> "$CHECK_TMP/node-commands"
    }
    corepack() { printf 'corepack %s\n' "$*" >> "$CHECK_TMP/node-commands"; }
    for fixture_default in N/A v24.0.0; do
        : > "$CHECK_TMP/node-commands"
        install_nvm
        rg -q '^nvm use default$' "$CHECK_TMP/node-commands"
        rg -q '^npm install --global corepack@latest$' "$CHECK_TMP/node-commands"
        rg -Fq "corepack enable --install-directory $NVM_BIN yarn" "$CHECK_TMP/node-commands"
        rg -q '^corepack install --global yarn@stable$' "$CHECK_TMP/node-commands"
        rg -q '^corepack install --global pnpm@latest$' "$CHECK_TMP/node-commands"
    done
    TOOL_SELECTION_SET=true
    TOOL_IDS=(node corepack yarn pnpm)
    TOOL_STATES=(current missing missing missing)
    TOOL_CHOICES=(true true true false)
    fixture_default=v24.0.0
    : > "$CHECK_TMP/node-commands"
    install_nvm
    rg -q '^corepack install --global yarn@stable$' "$CHECK_TMP/node-commands"
    ! rg -q '^corepack .*pnpm' "$CHECK_TMP/node-commands"
    TOOL_CHOICES=(true false false false)
    : > "$CHECK_TMP/node-commands"
    install_nvm
    ! rg -q '^npm install|^corepack ' "$CHECK_TMP/node-commands"
    if rg -q '^nvm install' "$CHECK_TMP/node-commands"; then
        echo 'Reinstalled Node despite an existing default' >&2; exit 1
    fi
)

# Test eza's native and repository fallback paths without touching /etc.
(
    load_setup_fixture
    command() {
        if [[ "$1" == -v && "$2" == eza ]]; then return 1; fi
        builtin command "$@"
    }
    curl() {
        [[ "$2" == https://raw.githubusercontent.com/eza-community/eza/main/deb.asc ]]
        printf 'fixture signing key\n' > "$4"
    }
    gpg() {
        [[ "$*" == '--batch --yes --dearmor -o '* ]]
        printf 'fixture dearmored key\n' > "$5"
    }
    sudo() {
        printf '%s\n' "$*" >> "$CHECK_TMP/commands"
        if [[ "$1" == install && "${@: -1}" == /etc/apt/sources.list.d/gierens.list ]]; then
            cp "$4" "$CHECK_TMP/gierens.list"
        fi
    }
    PLATFORM=fedora
    : > "$CHECK_TMP/commands"
    install_linux_eza
    rg -q '^dnf install eza$' "$CHECK_TMP/commands"
    PLATFORM=debian
    : > "$CHECK_TMP/commands"
    install_linux_eza
    rg -q '^apt-get install eza$' "$CHECK_TMP/commands"
    [[ ! -f "$CHECK_TMP/gierens.list" ]]
    apt-cache() { echo '  Candidate: (none)'; }
    install_linux_eza
    rg -q '^apt-get install gpg$' "$CHECK_TMP/commands"
    [[ "$(cat "$CHECK_TMP/gierens.list")" == 'deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main' ]]
    # Running the fallback again must replace the same repository file.
    install_linux_eza
    [[ "$(wc -l < "$CHECK_TMP/gierens.list")" -eq 1 ]]
)

# Exercise font copying, XDG location, cache refresh and repeat-install skipping.
(
    load_setup_fixture
    PLATFORM=fedora
    export XDG_DATA_HOME="$CHECK_TMP/data"
    fc-list() {
        if [[ -f "$XDG_DATA_HOME/fonts/HackNerdFont/HackNerdFontMono-Regular.ttf" ]]; then
            echo 'Hack Nerd Font Mono'
        fi
    }
    fc-cache() { printf '%s\n' "$*" > "$CHECK_TMP/font-cache"; }
    curl() {
        [[ "$2" == https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/Hack.zip ]]
        printf 'fixture archive\n' > "$4"
        echo download >> "$CHECK_TMP/font-downloads"
    }
    unzip() {
        mkdir -p "$4"
        printf 'fixture font\n' > "$4/HackNerdFontMono-Regular.ttf"
        printf 'fixture license\n' > "$4/LICENSE.txt"
    }
    install_linux_hack_nerd_font
    [[ "$(cat "$XDG_DATA_HOME/fonts/HackNerdFont/HackNerdFontMono-Regular.ttf")" == 'fixture font' ]]
    [[ -f "$XDG_DATA_HOME/fonts/HackNerdFont/LICENSE.txt" ]]
    [[ "$(cat "$CHECK_TMP/font-cache")" == "-f $XDG_DATA_HOME/fonts/HackNerdFont" ]]
    install_linux_hack_nerd_font
    [[ "$(wc -l < "$CHECK_TMP/font-downloads")" -eq 1 ]]
)

PLATFORM=debian
mkdir -p "$HOME/.config"
printf 'keep me\n' > "$HOME/.config/desktop-settings"
printf 'original zshrc\n' > "$HOME/.zshrc"
symlink_dotfiles <<< '1'
[[ -L "$HOME/.zshrc" && -L "$HOME/.zshenv" ]]
[[ ! -L "$HOME/.config" && ! -e "$HOME/.config/starship.toml" ]]
[[ "$(cat "$HOME/.config/desktop-settings")" == 'keep me' ]]
backups=("$HOME"/.zshrc.backup.*/original)
[[ ${#backups[@]} == 1 && "$(cat "${backups[0]}")" == 'original zshrc' ]]
symlink_dotfiles
backups=("$HOME"/.zshrc.backup.*/original)
[[ ${#backups[@]} == 1 ]]
export XDG_CONFIG_HOME="$HOME/custom-config"
symlink_dotfiles
[[ ! -e "$XDG_CONFIG_HOME/starship.toml" ]]
unset XDG_CONFIG_HOME

# Keep existing files and foreign links when replacement is declined or input ends.
(
    export ZDOTDIR="$CHECK_TMP/preserved-zsh"
    export XDG_CONFIG_HOME="$CHECK_TMP/preserved-config"
    mkdir -p "$ZDOTDIR" "$XDG_CONFIG_HOME"
    printf 'existing zshrc\n' > "$ZDOTDIR/.zshrc"
    printf 'existing zshenv\n' > "$CHECK_TMP/foreign-zshenv"
    ln -s "$CHECK_TMP/foreign-zshenv" "$ZDOTDIR/.zshenv"
    printf 'existing prompt\n' > "$XDG_CONFIG_HOME/starship.toml"
    symlink_dotfiles </dev/null
    [[ "$(cat "$ZDOTDIR/.zshrc")" == 'existing zshrc' ]]
    [[ "$(readlink "$ZDOTDIR/.zshenv")" == "$CHECK_TMP/foreign-zshenv" ]]
    [[ "$(cat "$XDG_CONFIG_HOME/starship.toml")" == 'existing prompt' ]]
    shopt -s nullglob
    backups=("$ZDOTDIR"/*.backup.* "$ZDOTDIR"/.*.backup.* "$XDG_CONFIG_HOME"/*.backup.*)
    [[ ${#backups[@]} == 0 ]]
    # Approved replacement backs up shell links and keeps the existing prompt.
    symlink_dotfiles <<'APPROVALS'
1
1
APPROVALS
    [[ -L "$ZDOTDIR/.zshrc" && -L "$ZDOTDIR/.zshenv" && "$(cat "$XDG_CONFIG_HOME/starship.toml")" == 'existing prompt' ]]
    backups=("$ZDOTDIR"/.zshrc.backup.*/original)
    [[ "$(cat "${backups[0]}")" == 'existing zshrc' ]]
    backups=("$ZDOTDIR"/.zshenv.backup.*/original)
    [[ "$(readlink "${backups[0]}")" == "$CHECK_TMP/foreign-zshenv" ]]
    EXPECT_DOTFILES_DIR="$DOTFILES_DIR" zsh -d -i -c '
        [[ "$DOTFILES_DIR" == "$EXPECT_DOTFILES_DIR" ]] && (( $+aliases[gs] )) &&
        [[ "$STARSHIP_CONFIG" == "$EXPECT_DOTFILES_DIR/.config/starship.toml" ]]'
)

# Declining existing Git updates leaves bytes unchanged; consent preserves other keys.
(
    export GIT_CONFIG_GLOBAL="$CHECK_TMP/existing.gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    printf '[user]\n name = Existing User\n email = old@example.invalid\n[core]\n editor = vi\n' > "$GIT_CONFIG_GLOBAL"
    cp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/expected.gitconfig"
    configure_git <<'DECLINE'
n
DECLINE
    cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/expected.gitconfig"
    configure_git <<'UPDATE'
y
Updated User
new@example.invalid

none

UPDATE
    [[ "$(git config --global user.name)" == 'Updated User' ]]
    [[ "$(git config --global core.editor)" == vi ]]
    backups=("$GIT_CONFIG_GLOBAL".backup.*/original)
    [[ ${#backups[@]} == 1 ]]
    cmp "${backups[0]}" "$CHECK_TMP/expected.gitconfig"
    # Without a global override, also detect an XDG-only Git configuration.
    unset GIT_CONFIG_GLOBAL
    export XDG_CONFIG_HOME="$CHECK_TMP/git-xdg"
    mkdir -p "$XDG_CONFIG_HOME/git"
    cp "$CHECK_TMP/expected.gitconfig" "$XDG_CONFIG_HOME/git/config"
    configure_git <<'DECLINE'
n
DECLINE
    cmp "$XDG_CONFIG_HOME/git/config" "$CHECK_TMP/expected.gitconfig"
    [[ ! -e "$HOME/.gitconfig" ]]
)

# The full wizard gathers choices without changes, then applies only after yes.
(
    export HOME="$CHECK_TMP/wizard-home" ZDOTDIR="$CHECK_TMP/wizard-home"
    export XDG_CONFIG_HOME="$HOME/.config" GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    mkdir -p "$XDG_CONFIG_HOME"
    printf 'original rc\n' > "$HOME/.zshrc"
    printf 'original env\n' > "$HOME/.zshenv"
    printf 'original prompt\n' > "$XDG_CONFIG_HOME/starship.toml"
    printf '[user]\n name = Original User\n' > "$GIT_CONFIG_GLOBAL"
    cp -a "$HOME" "$CHECK_TMP/wizard-original"
    install_dependencies() { echo dependencies >> "$CHECK_TMP/wizard-applied"; git-lfs() { :; }; }
    install_nvm() { echo node >> "$CHECK_TMP/wizard-applied"; }
    # Approve every choice but decline the final continuation.
    main <<'CANCEL' > "$CHECK_TMP/wizard-output"

y
Planned User
planned@example.invalid

none

n
1
n
CANCEL
    diff -r "$CHECK_TMP/wizard-original" "$HOME"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    # A dry run accepts the same choices, including final yes, without applying.
    main --dry-run <<'DRY_RUN' > "$CHECK_TMP/dry-run-output"

y
Planned User
planned@example.invalid

none

n
1
y
DRY_RUN
    diff -r "$CHECK_TMP/wizard-original" "$HOME"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    rg -q 'Dry run complete' "$CHECK_TMP/dry-run-output"
    ! rg -q '^Applying changes' "$CHECK_TMP/dry-run-output"
    rg -q 'Step 4 of 4' "$CHECK_TMP/dry-run-output"
    ! rg -q 'Step 7 of 7|Existing Git configuration found' "$CHECK_TMP/dry-run-output"
    rg -q 'Step 2 of 2' "$CHECK_TMP/dry-run-output"
    shell_flow="$(cat "$CHECK_TMP/dry-run-output")"
    [[ "$shell_flow" == *'Step 1 of 2  Personal login profile'*'Create a personal .zprofile file?'*'Step 2 of 2  Link configuration files'* ]]
    main --dry-run -c install_dependencies <<< $'\ny' > "$CHECK_TMP/dry-run-output"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    # EOF at final confirmation must also leave all files untouched.
    main <<'END_INPUT' > "$CHECK_TMP/wizard-output"

y
Planned User
planned@example.invalid

none

n
1
END_INPUT
    diff -r "$CHECK_TMP/wizard-original" "$HOME"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    main <<'APPLY' > "$CHECK_TMP/wizard-output"

y
Planned User
planned@example.invalid

none

n
1
y
APPLY
    [[ "$(cat "$CHECK_TMP/wizard-applied")" == $'dependencies\nnode' ]]
    [[ "$(git config --global user.name)" == 'Planned User' ]]
    [[ -L "$HOME/.zshrc" && -L "$HOME/.zshenv" && "$(cat "$XDG_CONFIG_HOME/starship.toml")" == 'original prompt' ]]
    rg -q 'Continue with setup' "$CHECK_TMP/wizard-output"
    rg -q 'Troubleshooting.*update your system and retry setup' "$CHECK_TMP/wizard-output"
    awk '
        /^Review & confirm$/ { review=1 }
        review && /^  (Platform|Repository|Required|Personal profile) +/ {
            match($0, /^  [[:alnum:] ]+  +/)
            if (column && column != RLENGTH) exit 1
            column=RLENGTH; rows++
        }
        END { if (rows < 4) exit 1 }
    ' "$CHECK_TMP/wizard-output"
    # Individual steps use the same final confirmation.
    main -c install_dependencies <<< $'\nn' > "$CHECK_TMP/wizard-output"
    [[ "$(wc -l < "$CHECK_TMP/wizard-applied")" -eq 2 ]]
)

# Uninstall plans remain read-only until the final confirmation.
(
    export HOME="$CHECK_TMP/uninstall-home" ZDOTDIR="$CHECK_TMP/uninstall-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
    mkdir -p "$XDG_CONFIG_HOME" "$HOME/.zshrc.backup.fixture" "$HOME/tool"
    printf 'original shell\n' > "$HOME/.zshrc.backup.fixture/original"
    ln -s "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
    ln -s "$DOTFILES_DIR/.zshenv" "$HOME/.zshenv"
    printf 'unrelated prompt\n' > "$XDG_CONFIG_HOME/starship.toml"
    detect_platform() { PLATFORM=arch; }
    package_installed() { [[ "$1" == go && ! -e "$CHECK_TMP/uninstall-packages" ]]; }
    sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/uninstall-packages"; }
    setup_state_file
    mkdir -p "${SETUP_STATE_FILE%/*}"
    printf 'arch\tgo\narch\talready-removed\ndirectory\t%s/tool\n' "$HOME" > "$SETUP_STATE_FILE"
    cp -a "$HOME" "$CHECK_TMP/uninstall-original"
    # Dry-run approvals must not remove recorded packages or alter their ledger.
    main --dry-run -c uninstall <<< $'all\n\nall\n\ny' > "$CHECK_TMP/uninstall-output"
    diff -r "$CHECK_TMP/uninstall-original" "$HOME"
    [[ ! -e "$CHECK_TMP/uninstall-packages" ]]
    # Restore backup and remove packages selected, final answer no: no changes.
    main -c uninstall <<< $'all\n\nall\n\nn' > "$CHECK_TMP/uninstall-output"
    diff -r "$CHECK_TMP/uninstall-original" "$HOME"
    [[ ! -e "$CHECK_TMP/uninstall-packages" ]]
    # Config-only is the default empty answer; keeps packages and ledger.
    main -c uninstall <<< $'all\n\n\ny' > "$CHECK_TMP/uninstall-output"
    [[ "$(cat "$HOME/.zshrc")" == 'original shell' ]]
    [[ ! -e "$HOME/.zshenv" && ! -L "$HOME/.zshenv" ]]
    [[ "$(cat "$XDG_CONFIG_HOME/starship.toml")" == 'unrelated prompt' ]]
    [[ -f "$SETUP_STATE_FILE" && -d "$HOME/tool" ]]
    [[ ! -e "$CHECK_TMP/uninstall-packages" ]]
    # Keep the retained shell backup; explicitly select packages then confirm.
    main -c uninstall <<< $'none\n\nall\n\ny' > "$CHECK_TMP/uninstall-output"
    [[ "$(cat "$CHECK_TMP/uninstall-packages")" == 'pacman -R -- go' ]]
    [[ ! -e "$SETUP_STATE_FILE" && ! -d "$HOME/tool" ]]
    [[ "$(cat "$HOME/.zshrc")" == 'original shell' ]]
    # Declining backup restoration removes only the repo link, keeps backup.
    ln -s "$DOTFILES_DIR/.zshenv" "$HOME/.zshenv"
    mkdir "$HOME/.zshenv.backup.fixture"
    printf 'old environment\n' > "$HOME/.zshenv.backup.fixture/original"
    main -c uninstall <<< $'3\n\ny' > "$CHECK_TMP/uninstall-output"
    [[ ! -L "$HOME/.zshenv" && -f "$HOME/.zshenv.backup.fixture/original" ]]
)

# Git details counts name, email, editor, then the settings multi-select.
(
    export HOME="$CHECK_TMP/fresh-progress-home" ZDOTDIR="$CHECK_TMP/fresh-progress-home"
    export XDG_CONFIG_HOME="$HOME/.config" GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    mkdir -p "$HOME"
    main --dry-run -c configure_git <<< $'y\nNew User\nnew@example.invalid\n\nnone\n\ny' > "$CHECK_TMP/progress-output"
    rg -q 'Step 4 of 4' "$CHECK_TMP/progress-output"
    ! rg -q 'Existing Git configuration found' "$CHECK_TMP/progress-output"
    main --dry-run -c symlink_dotfiles <<< $'n\ny' > "$CHECK_TMP/progress-output"
    rg -q 'No choices needed' "$CHECK_TMP/progress-output"
    ! rg -q 'Replace it after' "$CHECK_TMP/progress-output"
    [[ ! -e "$HOME/.gitconfig" && ! -e "$HOME/.zshrc" && ! -e "$HOME/.zshenv" && ! -e "$XDG_CONFIG_HOME" ]]
)

# Multiple backups are ordered by age, selectable, and never restored in dry run.
(
    export HOME="$CHECK_TMP/backup-choice-home" ZDOTDIR="$CHECK_TMP/backup-choice-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
    local_new="$HOME/.zshrc.backup.A-new/original"
    local_old="$HOME/.zshrc.backup.Z-old/original"
    mkdir -p "${local_new%/original}" "${local_old%/original}"
    printf 'newer shell\n' > "$local_new"
    printf 'older shell\n' > "$local_old"
    touch -t 202601010000 "${local_old%/original}"
    touch -t 202602010000 "${local_new%/original}"
    ln -s "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
    detect_platform() { PLATFORM=arch; }
    sudo() { echo 'Dry run unexpectedly used sudo' >&2; exit 1; }
    cp -a "$HOME" "$CHECK_TMP/backup-choice-original"
    # Invalid input is retried. The older backup remains selected in the plan.
    main --dry-run -c uninstall <<< $'all\n\n999999999999999999999999\n2\ny' > "$CHECK_TMP/backup-choice-output"
    [[ "${UNINSTALL_BACKUPS[0]}" == "$local_old" ]]
    rg -q 'Enter a listed backup number' "$CHECK_TMP/backup-choice-output"
    rg -q '2026-02-01' "$CHECK_TMP/backup-choice-output"
    rg -q '2026-01-01' "$CHECK_TMP/backup-choice-output"
    diff -r "$CHECK_TMP/backup-choice-original" "$HOME"
    # Enter selects the newest backup; EOF at selection cancels safely.
    main --dry-run -c uninstall <<< $'all\n\n\ny' > "$CHECK_TMP/backup-choice-output"
    [[ "${UNINSTALL_BACKUPS[0]}" == "$local_new" ]]
    main --dry-run -c uninstall <<< y > "$CHECK_TMP/backup-choice-output"
    diff -r "$CHECK_TMP/backup-choice-original" "$HOME"
    # A normal run also waits for final approval before restoring the choice.
    main -c uninstall <<< $'all\n\n2\nn' > "$CHECK_TMP/backup-choice-output"
    diff -r "$CHECK_TMP/backup-choice-original" "$HOME"
    main -c uninstall <<< $'all\n\n2\ny' > "$CHECK_TMP/backup-choice-output"
    [[ "$(cat "$HOME/.zshrc")" == 'older shell' ]]
    [[ -f "$local_new" && -f "$local_old" ]]
)

# A privileged step waits for sudo to finish and propagates failures.
(
    SUDO_NOTICE_SHOWN=false
    sudo() {
        printf 'waiting\n' >> "$CHECK_TMP/sudo-flow"
        local response
        read -r response
        [[ "$response" == authenticated ]] || return 7
        printf 'privileged command\n' >> "$CHECK_TMP/sudo-flow"
    }
    run_with_sudo test-command <<< authenticated 2> "$CHECK_TMP/sudo-notice"
    printf 'continued\n' >> "$CHECK_TMP/sudo-flow"
    [[ "$(cat "$CHECK_TMP/sudo-flow")" == $'waiting\nprivileged command\ncontinued' ]]
    rg -q 'input is hidden' "$CHECK_TMP/sudo-notice"
    if run_with_sudo test-command <<< canceled 2> "$CHECK_TMP/sudo-error"; then
        echo 'Unexpected continuation after sudo failure' >&2
        exit 1
    else
        [[ "$?" -eq 7 ]]
    fi
    rg -q 'failed or was canceled' "$CHECK_TMP/sudo-error"
)

# Record only packages absent before installation; retain provenance on repeats.
(
    export XDG_STATE_HOME="$CHECK_TMP/tracking-state"
    PLATFORM=arch
    package_installed() { [[ "$1" == git || ( "$1" == go && "${MOCK_INSTALLED:-false}" == true ) ]]; }
    begin_install_tracking
    MOCK_INSTALLED=true
    finish_install_tracking
    [[ "$(cat "$SETUP_STATE_FILE")" == $'arch\tgo' ]]
    begin_install_tracking
    finish_install_tracking
    [[ "$(cat "$SETUP_STATE_FILE")" == $'arch\tgo' ]]
)

# NVM ownership follows actual new versions, and preserves later additions.
(
    export HOME="$CHECK_TMP/ownership-home" NVM_DIR="$CHECK_TMP/ownership-home/.nvm"
    export XDG_STATE_HOME="$HOME/state"
    PLATFORM=arch
    mkdir -p "$NVM_DIR/versions/node/v-existing/bin"
    cat > "$NVM_DIR/nvm.sh" <<'OWNERSHIP_NVM'
nvm() {
    case "$1" in
        version) echo "${MOCK_DEFAULT:-N/A}" ;;
        install)
            if [[ "$MOCK_MODE" != reuse ]]; then
                mkdir -p "$NVM_DIR/versions/node/$MOCK_VERSION/bin"
                printf 'runtime\n' > "$NVM_DIR/versions/node/$MOCK_VERSION/bin/node"
                [[ "$MOCK_MODE" != fail ]] || return 13
            fi ;;
        alias) MOCK_DEFAULT="$MOCK_VERSION" ;;
        use) export NVM_BIN="$NVM_DIR/versions/node/$MOCK_VERSION/bin" ;;
    esac
}
OWNERSHIP_NVM
    package_installed() { return 1; }
    npm() { return 0; }
    corepack() { return 0; }
    begin_install_tracking
    MOCK_MODE=reuse MOCK_VERSION=v-existing
    install_nvm
    [[ ! -f "$SETUP_STATE_FILE" ]]
    unset MOCK_DEFAULT
    MOCK_MODE=new MOCK_VERSION=v-created
    install_nvm
    grep -Fq "$(printf 'node\t%s' "$NVM_DIR/versions/node/v-created")" "$SETUP_STATE_FILE"
    # A missing default on rerun reuses the version without expanding ownership.
    cp "$SETUP_STATE_FILE" "$CHECK_TMP/ownership-ledger"
    unset MOCK_DEFAULT
    MOCK_MODE=reuse
    install_nvm
    cmp "$SETUP_STATE_FILE" "$CHECK_TMP/ownership-ledger"
    # Model NVM itself installed by setup, then add user versions and packages.
    track_tree nvm_files "$NVM_DIR"
    mkdir -p "$NVM_DIR/versions/node/v-user/bin" "$NVM_DIR/versions/node/v-created/lib/node_modules/user-tool"
    printf 'user package\n' > "$NVM_DIR/versions/node/v-created/lib/node_modules/user-tool/index.js"
    plan_package_removal <<< $'all\n\n'
    [[ "${UNINSTALL_PACKAGE_ACTIONS[0]}" == keep ]]
    remove_tracked_packages
    [[ -f "$NVM_DIR/versions/node/v-created/lib/node_modules/user-tool/index.js" && -f "$NVM_DIR/nvm.sh" ]]
    grep -Fq "$(printf 'node\t%s' "$NVM_DIR/versions/node/v-created")" "$SETUP_STATE_FILE"
    # Explicitly allow removing the changed version; unrelated versions remain.
    plan_package_removal <<< $'all\n\nn'
    remove_tracked_packages
    [[ ! -d "$NVM_DIR/versions/node/v-created" && -d "$NVM_DIR/versions/node/v-user" && -f "$NVM_DIR/nvm.sh" ]]
    # Incomplete Node installs are recorded even when installation returns failure.
    unset MOCK_DEFAULT
    MOCK_MODE=fail MOCK_VERSION=v-partial
    if install_nvm; then echo 'Unexpected success from failed Node install' >&2; exit 1
    else [[ "$?" == 13 ]]; fi
    set -u
    grep -Fq "$(printf 'node\t%s' "$NVM_DIR/versions/node/v-partial")" "$SETUP_STATE_FILE"
    # Preserve changes that arrive after the final planning stage.
    plan_package_removal <<< $'all\n'
    printf 'late user file\n' > "$NVM_DIR/versions/node/v-partial/late-file"
    remove_tracked_packages
    [[ -f "$NVM_DIR/versions/node/v-partial/late-file" && -f "$NVM_DIR/nvm.sh" ]]
)

# Individual files preserve edits, while unchanged files can be removed.
(
    export XDG_STATE_HOME="$CHECK_TMP/file-state"
    PLATFORM=arch
    begin_install_tracking
    printf 'original\n' > "$CHECK_TMP/owned-font"
    track_owned_file "$CHECK_TMP/owned-font"
    printf 'edited\n' > "$CHECK_TMP/owned-font"
    plan_package_removal <<< $'all\n'
    remove_tracked_packages
    [[ -f "$CHECK_TMP/owned-font" && -f "$SETUP_STATE_FILE" ]]
    printf 'original\n' > "$CHECK_TMP/owned-font"
    plan_package_removal <<< $'all\n'
    remove_tracked_packages
    [[ ! -e "$CHECK_TMP/owned-font" && ! -e "$SETUP_STATE_FILE" ]]
)

# Partial package removal keeps only unresolved records, and retries converge.
(
    export XDG_STATE_HOME="$CHECK_TMP/removal-state"
    PLATFORM=arch
    MOCK_GO=true MOCK_PYTHON=true MOCK_FAILURE=true
    package_installed() {
        case "$1" in go) [[ "$MOCK_GO" == true ]] ;; python) [[ "$MOCK_PYTHON" == true ]] ;; *) return 1 ;; esac
    }
    begin_install_tracking
    track_install arch go
    track_install arch python
    sudo() {
        MOCK_GO=false
        [[ "$MOCK_FAILURE" != true ]] || return 9
        MOCK_PYTHON=false
    }
    plan_package_removal <<< $'all\n'
    if remove_tracked_packages; then echo 'Unexpected success from failed removal' >&2; exit 1
    else [[ "$?" == 9 ]]; fi
    [[ "$(cat "$SETUP_STATE_FILE")" == $'arch\tpython' ]]
    MOCK_FAILURE=false
    plan_package_removal <<< $'all\n'
    remove_tracked_packages
    [[ ! -e "$SETUP_STATE_FILE" ]]
    plan_package_removal <<< $'all\n'
    remove_tracked_packages
)

# Arch installation keeps cached metadata; full upgrades are never automatic.
(
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/update-commands"; }
    install_arch_packages git
    [[ "$(cat "$CHECK_TMP/update-commands")" == 'pacman -S --needed git' ]]
    detect_platform() { PLATFORM=arch; }
    main --dry-run -c install_dependencies <<< $'\ny' > "$CHECK_TMP/update-dry-output"
    [[ "$(wc -l < "$CHECK_TMP/update-commands")" -eq 1 ]]
    ! rg -q 'System update|Update installed system software' "$CHECK_TMP/update-dry-output"
    show_setup_troubleshooting > "$CHECK_TMP/troubleshooting-output"
    rg -q 'update your system and retry setup.*sudo pacman -Syu' "$CHECK_TMP/troubleshooting-output"
)

# Git checkboxes validate a whole input before toggling and cancel on EOF.
(
    local_test_output="$CHECK_TMP/git-checkboxes"
    UI_SELECT_LABELS=(One Two Three Four)
    UI_SELECT_DETAILS=('first setting' 'second setting' 'third setting' 'fourth setting')
    UI_SELECT_CHOICES=(true true true true)
    ui_multiselect <<< $'1 99\n2,4\n' > "$local_test_output"
    [[ "${UI_SELECT_CHOICES[*]}" == 'true false true false' ]]
    rg -q 'Enter listed numbers' "$local_test_output"
    ! LC_ALL=C grep -q $'\033' "$local_test_output"
    ui_multiselect <<< $'none\nall\n' > "$local_test_output"
    [[ "${UI_SELECT_CHOICES[*]}" == 'true true true true' ]]
    if ui_multiselect <<< q > "$local_test_output"; then exit 1; fi
    if ui_multiselect < /dev/null > "$local_test_output"; then exit 1; fi
)

# Rebase defaults to true; selecting no explicitly disables existing rebase.
(
    export GIT_CONFIG_GLOBAL="$CHECK_TMP/pull.gitconfig"
    git config --global pull.rebase true
    plan_git_configuration <<< $'y\nExample User\nuser@example.com\n\nnone\n\n' > "$CHECK_TMP/pull-summary"
    show_git_choices >> "$CHECK_TMP/pull-summary"
    rg -q 'rebase + = false' "$CHECK_TMP/pull-summary"
    ! rg -q 'Rebase on pull.*n' "$CHECK_TMP/pull-summary"
    SETUP_PLANNED=true
    configure_git
    [[ "$(git config --global pull.rebase)" == false ]]
    plan_git_configuration <<< $'y\nExample User\nuser@example.com\n\n2 3 4\n\n' > "$CHECK_TMP/pull-summary"
    [[ "$GIT_PLAN_REBASE" == true ]]
    configure_git
    [[ "$(git config --global pull.rebase)" == true ]]
)

# Git options are reviewed before mutation; default-yes answers, editor wait,
# GPG detection and existing signing formats use the real Git config writer.
(
    export HOME="$CHECK_TMP/git-options-home" ZDOTDIR="$CHECK_TMP/git-options-home"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config"
    mkdir -p "$HOME"
    detect_platform() { PLATFORM=arch; }
    type() {
        if [[ "$*" == '-P gpg' ]]; then printf '%s\n' "$CHECK_TMP/bin/gpg";
        else builtin type "$@"; fi
    }
    git config --global core.editor vi
    cp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/git-options-original"
    choices=$'y\nSigning User\nsigning@example.invalid\nzed\n\n\n1\n\n\ny'
    main --dry-run -c configure_git <<< "$choices" > "$CHECK_TMP/git-options-output"
    cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/git-options-original"
    rg -q 'Step 4 of 4' "$CHECK_TMP/git-options-output"
    [[ "$GIT_PLAN_EDITOR" == 'zed --wait' && "$GIT_PLAN_SIGN" == true &&
       "$GIT_PLAN_PRUNE_TAGS" == true && "$GIT_PLAN_RERERE" == true ]]
    main -c configure_git <<< "$choices" > "$CHECK_TMP/git-options-output"
    [[ "$(git config --global core.editor)" == 'zed --wait' ]]
    [[ "$(git config --global commit.gpgsign)" == true ]]
    [[ "$(git config --global fetch.pruneTags)" == true ]]
    [[ "$(git config --global rerere.enabled)" == true ]]
    [[ "$(git config --global gpg.program)" == "$CHECK_TMP/bin/gpg" ]]
    ! git config --global --get pull.tags
    ! git config --global --get fetch.prune
    git config --global gpg.program /existing/gpg
    plan_git_configuration <<< $'y\nSigning User\nsigning@example.invalid\n\n\n' > "$CHECK_TMP/git-options-output"
    [[ -z "$GIT_PLAN_EDITOR" && -z "$GIT_PLAN_GPG_PROGRAM" ]]
    git config --global --unset gpg.program
    git config --global gpg.format ssh
    plan_git_configuration <<< $'y\nSigning User\nsigning@example.invalid\n\n\n' > "$CHECK_TMP/git-options-output"
    [[ -z "$GIT_PLAN_GPG_PROGRAM" ]]
    git config --global --unset gpg.format
    type() { return 1; }
    plan_git_configuration <<< $'y\nSigning User\nsigning@example.invalid\nn\n\ninvalid\n\n\n' > "$CHECK_TMP/git-options-output"
    rg -q 'Enter listed numbers' "$CHECK_TMP/git-options-output"
    rg -q 'signing program is missing' "$CHECK_TMP/git-options-output"
    [[ -z "$GIT_PLAN_GPG_PROGRAM" && "$GIT_PLAN_SIGN" == true ]]
)

# Zed configuration is optional, follows --wait, and uses the same confirmation
# and backup/restore behavior as shell links without replacing other themes.
(
    export HOME="$CHECK_TMP/zed-home" ZDOTDIR="$CHECK_TMP/zed-home"
    export XDG_CONFIG_HOME="$HOME/config" XDG_STATE_HOME="$HOME/state"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    mkdir -p "$XDG_CONFIG_HOME/zed/themes"
    printf 'old settings\n' > "$XDG_CONFIG_HOME/zed/settings.json"
    printf 'old Houston\n' > "$XDG_CONFIG_HOME/zed/themes/houston.json"
    printf 'other theme\n' > "$XDG_CONFIG_HOME/zed/themes/other.json"
    detect_platform() { PLATFORM=arch; }
    choices=$'y\nZed User\nzed@example.invalid\n/usr/bin/zed\n\n\n2 3 4\n\ny'
    cp -a "$HOME" "$CHECK_TMP/zed-original"
    main --dry-run -c configure_git <<< "$choices" > "$CHECK_TMP/zed-output"
    diff -r "$CHECK_TMP/zed-original" "$HOME"
    [[ "$ZED_PLAN_ENABLED" == true && "$GIT_PLAN_EDITOR" == '/usr/bin/zed --wait' ]]
    rg -q 'Step 4 of 4' "$CHECK_TMP/zed-output"
    main -c configure_git <<< "${choices%y}n" > "$CHECK_TMP/zed-output"
    diff -r "$CHECK_TMP/zed-original" "$HOME"
    main -c configure_git <<< "$choices" > "$CHECK_TMP/zed-output"
    [[ "$(readlink "$XDG_CONFIG_HOME/zed/settings.json")" == "$DOTFILES_DIR/.config/zed/settings.json" ]]
    [[ "$(readlink "$XDG_CONFIG_HOME/zed/themes/houston.json")" == "$DOTFILES_DIR/.config/zed/themes/houston.json" ]]
    [[ "$(cat "$XDG_CONFIG_HOME/zed/themes/other.json")" == 'other theme' ]]
    main -c configure_git <<< "$choices" > "$CHECK_TMP/zed-output"
    backups=("$XDG_CONFIG_HOME/zed"/settings.json.backup.*/original)
    [[ ${#backups[@]} == 1 && "$(cat "${backups[0]}")" == 'old settings' ]]
    # Restore both Zed backups, keep Git settings, keep packages, then confirm.
    main -c uninstall <<< $'1 3\n\ny' > "$CHECK_TMP/zed-output"
    [[ "$(cat "$XDG_CONFIG_HOME/zed/settings.json")" == 'old settings' ]]
    [[ "$(cat "$XDG_CONFIG_HOME/zed/themes/houston.json")" == 'old Houston' ]]
    main -c configure_git <<< $'y\nZed User\nzed@example.invalid\nzed\nn\nn\nnone\n\ny' > "$CHECK_TMP/zed-output"
    [[ "$ZED_PLAN_ENABLED" == false && "$GIT_PLAN_EDITOR" == zed ]]
    [[ "$(cat "$XDG_CONFIG_HOME/zed/settings.json")" == 'old settings' ]]
    main --dry-run -c configure_git <<< $'y\nOther User\nother@example.invalid\nvim\nnone\n\ny' > "$CHECK_TMP/zed-output"
    ! rg -q 'Link the repo Zed settings' "$CHECK_TMP/zed-output"
)

# A personal profile is a regular owned file; dry runs and edited files are safe.
(
    export HOME="$CHECK_TMP/profile-home" ZDOTDIR="$CHECK_TMP/profile-home/zsh"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    mkdir -p "$HOME"
    detect_platform() { PLATFORM=arch; }
    main --dry-run -c symlink_dotfiles <<< $'y\ny' > "$CHECK_TMP/profile-output"
    [[ ! -e "$ZDOTDIR" && ! -e "$XDG_STATE_HOME" ]]
    main -c symlink_dotfiles <<< $'y\ny' > "$CHECK_TMP/profile-output"
    [[ -f "$ZDOTDIR/.zprofile" && ! -L "$ZDOTDIR/.zprofile" ]]
    setup_state_file
    rg -Fq "$(printf 'owned_file\t%s' "$ZDOTDIR/.zprofile")" "$SETUP_STATE_FILE"
    main -c uninstall <<< $'all\n\ny' > "$CHECK_TMP/profile-output"
    [[ ! -e "$ZDOTDIR/.zprofile" ]]
    main -c symlink_dotfiles <<< $'y\ny' > "$CHECK_TMP/profile-output"
    printf '# my settings\n' >> "$ZDOTDIR/.zprofile"
    main -c uninstall <<< y > "$CHECK_TMP/profile-output"
    rg -q '# my settings' "$ZDOTDIR/.zprofile"
    PROFILE_TARGET="$HOME/foreign-profile"
    ln -s "$ZDOTDIR/.zprofile" "$PROFILE_TARGET"
    plan_zprofile < /dev/null
    [[ "$PROFILE_PLAN" == keep && -L "$PROFILE_TARGET" ]]
    PROFILE_TARGET="$HOME/racing-profile" PROFILE_PLAN=create
    printf 'user data\n' > "$PROFILE_TARGET"
    if create_zprofile; then echo 'Unexpected overwrite of new profile' >&2; exit 1; fi
    [[ "$(cat "$PROFILE_TARGET")" == 'user data' ]]
)

# Contents added while an earlier installation question is answered are kept.
(
    export XDG_STATE_HOME="$CHECK_TMP/planning-race-state"
    PLATFORM=arch
    begin_install_tracking
    first="$CHECK_TMP/race-first" second="$CHECK_TMP/race-second"
    mkdir -p "$first" "$second"
    printf 'original\n' > "$first/file"
    printf 'original\n' > "$second/file"
    track_tree tree "$first"
    track_tree tree "$second"
    printf 'changed\n' > "$first/file"
    ui_read_boolean() {
        printf 'late data\n' > "$second/late"
        printf -v "$1" '%s' true
    }
    plan_package_removal <<< $'all\n\ny'
    [[ "${UNINSTALL_PACKAGE_ACTIONS[1]}" == keep ]]
    remove_tracked_packages
    [[ -f "$second/late" ]]
)

# Shell setup asks about the profile before grouping links into one choice. All three policies
# defer mutations until confirmation, and invalid choices are retried.
(
    export HOME="$CHECK_TMP/link-policy-home" ZDOTDIR="$CHECK_TMP/link-policy-home/zsh"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    detect_platform() { PLATFORM=arch; }
    for policy in 1 2 3; do
        mkdir -p "$ZDOTDIR" "$XDG_CONFIG_HOME"
        for target in "$ZDOTDIR/.zshrc" "$ZDOTDIR/.zshenv" "$XDG_CONFIG_HOME/starship.toml"; do
            rm -f "$target"
            printf 'original\n' > "$target"
        done
        main --dry-run -c symlink_dotfiles <<< $'n\n'"$policy"$'\ny' > "$CHECK_TMP/policy-output"
        [[ "$(cat "$ZDOTDIR/.zshrc")" == original ]]
        rg -q 'Step 2 of 2' "$CHECK_TMP/policy-output"
        ! rg -q 'Step 3 of' "$CHECK_TMP/policy-output"
        main -c symlink_dotfiles <<< $'n\n'"$policy"$'\ny' > "$CHECK_TMP/policy-output"
        case "$policy" in
            1)
                [[ -L "$ZDOTDIR/.zshrc" && -L "$ZDOTDIR/.zshenv" && "$(cat "$XDG_CONFIG_HOME/starship.toml")" == original ]]
                backups=("$ZDOTDIR"/.zshrc.backup.*/original)
                [[ ${#backups[@]} == 1 && "$(cat "${backups[0]}")" == original ]] ;;
            2)
                [[ -L "$ZDOTDIR/.zshrc" && -L "$ZDOTDIR/.zshenv" && "$(cat "$XDG_CONFIG_HOME/starship.toml")" == original ]]
                backups=("$ZDOTDIR"/.zshrc.backup.*/original)
                [[ ${#backups[@]} == 1 ]]
                rg -q 'Overwrite without backup' "$CHECK_TMP/policy-output" ;;
            3) [[ "$(cat "$ZDOTDIR/.zshrc")" == original && "$(cat "$ZDOTDIR/.zshenv")" == original ]] ;;
        esac
        [[ ! -e "$ZDOTDIR/.zprofile" ]]
    done
    # Empty input selects backup; an invalid selection is not applied.
    collect_setup_choices symlink_dotfiles <<< $'n\ninvalid\n\n' > "$CHECK_TMP/policy-output"
    [[ "${LINK_PLAN_ACTIONS[0]}" == replace ]]
    rg -q 'Enter 1, 2 or 3' "$CHECK_TMP/policy-output"
    collect_setup_choices symlink_dotfiles </dev/null && exit 1
    [[ "$(cat "$ZDOTDIR/.zshrc")" == original ]]
)

# Existing Git values appear before consent, with config paths listed once;
# secret-bearing
# keys remain absent, including values loaded through an include.
(
    export GIT_CONFIG_GLOBAL="$CHECK_TMP/preview.gitconfig"
    printf '[user]\n name = Included User\n email = included@example.invalid\n' > "$CHECK_TMP/included.gitconfig"
    git config --global include.path "$CHECK_TMP/included.gitconfig"
    git config --global pull.rebase true
    git config --global http.extraHeader 'Authorization: fixture-secret'
    git config --global credential.helper 'fixture-helper-secret'
    plan_git_configuration <<< n > "$CHECK_TMP/git-preview"
    rg -q 'Included User' "$CHECK_TMP/git-preview"
    rg -q 'included@example.invalid' "$CHECK_TMP/git-preview"
    [[ "$(rg -Fc "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/git-preview")" -eq 1 ]]
    ! rg -q 'file:' "$CHECK_TMP/git-preview"
    ! rg -q 'fixture-secret|fixture-helper-secret' "$CHECK_TMP/git-preview"
    preview="$(cat "$CHECK_TMP/git-preview")"
    [[ "${preview%%Configure Git identity*}" == *'Included User'* ]]
    ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/git-preview"
)

# Review and confirmation share a section without counters or system updates. Download wrappers preserve failures and plain logs.
(
    export HOME="$CHECK_TMP/order-home" ZDOTDIR="$CHECK_TMP/order-home"
    export XDG_CONFIG_HOME="$HOME/.config" GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    detect_platform() { PLATFORM=arch; }
    mkdir -p "$HOME"
    main --dry-run <<< $'\nn\nn\ny' > "$CHECK_TMP/order-output"
    output="$(cat "$CHECK_TMP/order-output")"
    [[ "$output" == *'Shell configuration'*'Review & confirm'* ]]
    review="${output#*Review & confirm}"
    [[ "$review" != *'Step '* && "$review" != *'Final confirmation'* && "$output" != *'3 / 3'* ]]
    fail_download() { printf 'download diagnostic\n'; return 17; }
    if ui_download 'Fixture' fail_download > "$CHECK_TMP/download-output"; then exit 1
    else [[ "$?" -eq 17 ]]; fi
    rg -q 'download diagnostic' "$CHECK_TMP/download-output"
    ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/download-output"
)

# Multi-select accepts multiple toggles atomically, keeps prerequisites, and
# routes only selected optional packages on each supported platform.
(
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/selected-packages"; }
    brew() { printf 'brew %s\n' "$*" >> "$CHECK_TMP/selected-packages"; }
    install_xcode_command_line_tools() { :; }
    install_homebrew() { :; }
    install_github_cli() { echo gh >> "$CHECK_TMP/selected-packages"; }
    install_linux_starship() { echo starship >> "$CHECK_TMP/selected-packages"; }
    install_linux_eza() { echo eza >> "$CHECK_TMP/selected-packages"; }
    install_linux_hack_nerd_font() { echo font >> "$CHECK_TMP/selected-packages"; }
    install_linux_plugins() { echo plugins >> "$CHECK_TMP/selected-packages"; }
    for PLATFORM in arch fedora debian macos; do
        plan_tools <<< $'none\n999999999999999999999999\n9,10\n' > "$CHECK_TMP/multiselect-output"
        tool_selected go && tool_selected python
        ! tool_selected node && ! tool_selected gh && ! tool_selected docker
        rg -q 'Enter listed numbers' "$CHECK_TMP/multiselect-output"
        : > "$CHECK_TMP/selected-packages"
        install_dependencies
        case "$PLATFORM" in
            arch) rg -q '^pacman -S --needed go python python-pip$' "$CHECK_TMP/selected-packages" ;;
            fedora) rg -q '^dnf install golang python3 python3-pip$' "$CHECK_TMP/selected-packages" ;;
            debian) rg -q '^apt-get install golang-go python3 python3-pip python3-venv$' "$CHECK_TMP/selected-packages" ;;
            macos) rg -q '^brew install go python$' "$CHECK_TMP/selected-packages" ;;
        esac
        ! rg -q 'gh|docker|starship|eza|font|plugins' "$CHECK_TMP/selected-packages"
        plan_tools <<< $'none\n6,99\n' > "$CHECK_TMP/multiselect-output"
        ! tool_selected go
        plan_tools <<< $'none\nall\n' > "$CHECK_TMP/multiselect-output"
        tool_selected node && tool_selected gh
    done
    PLATFORM=arch
    plan_tools <<< $'none\n9\n' > "$CHECK_TMP/multiselect-output"
    export XDG_STATE_HOME="$CHECK_TMP/multiselect-state"
    package_installed() { return 1; }
    begin_install_tracking
    [[ "${TRACK_MISSING_PACKAGES[*]}" == 'zsh git curl ca-certificates go' ]]
)

# A minimal full setup leaves Node alone; previews and cancellation are inert.
(
    export HOME="$CHECK_TMP/minimal-home" ZDOTDIR="$CHECK_TMP/minimal-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    mkdir -p "$HOME"
    detect_platform() { PLATFORM=arch; }
    package_installed() { return 1; }
    begin_install_tracking() { :; }
    finish_install_tracking() { :; }
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/minimal-packages"; }
    install_nvm() { echo 'Deselected Node was installed' >&2; exit 1; }
    cp -a "$HOME" "$CHECK_TMP/minimal-original"
    choices=$'none\n\nn\nn\ny'
    main --dry-run <<< "$choices" > "$CHECK_TMP/minimal-output"
    diff -r "$CHECK_TMP/minimal-original" "$HOME"
    [[ ! -e "$CHECK_TMP/minimal-packages" ]]
    output="$(cat "$CHECK_TMP/minimal-output")"
    [[ "$output" == *'Tools to install'*'Git settings'*'Shell configuration'* ]]
    main <<< "${choices%y}n" > "$CHECK_TMP/minimal-output"
    diff -r "$CHECK_TMP/minimal-original" "$HOME"
    [[ ! -e "$CHECK_TMP/minimal-packages" ]]
    main <<< "$choices" > "$CHECK_TMP/minimal-output"
    [[ "$(cat "$CHECK_TMP/minimal-packages")" == 'pacman -S --needed zsh git curl ca-certificates' ]]
    rg -q 'Skipped.*Node, Corepack, Yarn and pnpm' "$CHECK_TMP/minimal-output"
)

# Status checks use native cached metadata, handle failed checks honestly, and
# never invoke Yarn/pnpm shims to discover a version.
(
    source "$CHECK_DIR/tools.sh"
    sudo() { echo 'A status probe requested sudo' >&2; exit 1; }
    PLATFORM=debian
    dpkg-query() { printf 'installed 1.0.0'; }
    apt-cache() { printf 'Candidate: 2.0.0\n'; }
    dpkg() { [[ "$*" == '--compare-versions 2.0.0 gt 1.0.0' ]]; }
    probe_tool_status gh
    [[ "$TOOL_STATE" == update && "$TOOL_VERSION" == 1.0.0 && "$TOOL_CACHED" == true ]]
    apt-cache() { return 1; }
    probe_tool_status gh
    [[ "$TOOL_STATE" == unknown ]]
    PLATFORM=arch
    pacman() {
        if [[ "$1" == -Q ]]; then printf 'github-cli 2.0.0\n';
        else printf 'Version : 2.0.0\n'; fi
    }
    vercmp() { printf '0\n'; }
    probe_tool_status gh
    [[ "$TOOL_STATE" == current ]]
    PLATFORM=fedora
    rpm() { printf '1.0.0-1'; }
    dnf() { return 1; }
    probe_tool_status gh
    [[ "$TOOL_STATE" == unknown ]]
    PLATFORM=macos
    brew() {
        if [[ "$1" == list ]]; then printf 'gh 1.0.0\n'; else printf 'gh\n'; fi
    }
    probe_tool_status gh
    [[ "$TOOL_STATE" == update && "$TOOL_CACHED" == true ]]
    # No native probe for the Node managers; registry responses are mocked.
    corepack() { printf '0.31.0\n'; }
    curl() { printf '{"version":"0.32.0"}\n'; }
    type() { [[ "$1" == -P ]] && printf '%s\n' "$CHECK_TMP/bin/$2"; }
    probe_tool_status corepack
    [[ "$TOOL_STATE" == update ]]
    curl() { return 1; }
    probe_tool_status corepack
    [[ "$TOOL_STATE" == unknown ]]
    yarn() { echo 'A status probe invoked a download-capable Yarn shim' >&2; exit 1; }
    pnpm() { echo 'A status probe invoked a download-capable pnpm shim' >&2; exit 1; }
    mkdir -p "$XDG_CACHE_HOME/node/corepack" "$CHECK_TMP/bin"
    ln -s ../corepack/yarn.js "$CHECK_TMP/bin/yarn"
    ln -s ../corepack/pnpm.js "$CHECK_TMP/bin/pnpm"
    printf '{"yarn":"4.0.0+sha224.test","pnpm":"9.0.0"}\n' > "$XDG_CACHE_HOME/node/corepack/lastKnownGood.json"
    curl() { printf '{"version":"10.0.0"}\n'; }
    probe_tool_status yarn
    [[ "$TOOL_STATE" == update && "$TOOL_VERSION" == 4.0.0 ]]
    probe_tool_status pnpm
    [[ "$TOOL_STATE" == update && "$TOOL_VERSION" == 9.0.0 ]]
    export NVM_DIR="$CHECK_TMP/hidden-nvm"
    mkdir -p "$NVM_DIR/versions/node/v24.0.0/bin"
    : > "$NVM_DIR/nvm.sh"
    printf '# fixture\n' > "$NVM_DIR/nvm.sh"
    printf '#!/bin/sh\n' > "$NVM_DIR/versions/node/v24.0.0/bin/node"
    chmod +x "$NVM_DIR/versions/node/v24.0.0/bin/node"
    cp "$NVM_DIR/versions/node/v24.0.0/bin/node" "$NVM_DIR/versions/node/v24.0.0/bin/corepack"
    type() { return 1; }
    probe_tool_status node
    [[ "$TOOL_STATE" == unknown ]]
    probe_tool_status corepack
    [[ "$TOOL_STATE" == unknown ]]

)

# Only missing tools are preselected. Dependencies are added and deselecting a
# prerequisite clears its dependents, with independent plugin choices.
(
    PLATFORM=arch
    probe_tool_status() {
        TOOL_VERSION=1.0.0 TOOL_CACHED=false
        case "$1" in yarn) TOOL_STATE=missing ;; gh) TOOL_STATE=update ;; pnpm) TOOL_STATE=unknown ;; *) TOOL_STATE=current ;; esac
    }
    plan_tools <<< '' > "$CHECK_TMP/dependency-output"
    tool_selected yarn && tool_selected corepack && tool_selected node
    ! tool_selected gh && ! tool_selected pnpm
    ! tool_requested corepack
    rg -q 'Yarn.*requires Corepack' "$CHECK_TMP/dependency-output"
    tool_index corepack; toggle_tool "$TOOL_INDEX"
    ! tool_selected yarn && ! tool_selected pnpm && ! tool_selected corepack
    tool_index pnpm; toggle_tool "$TOOL_INDEX"
    tool_selected pnpm && tool_selected corepack && tool_selected node
    tool_index node; toggle_tool "$TOOL_INDEX"
    ! tool_selected corepack && ! tool_selected pnpm
    tool_index autosuggestions; toggle_tool "$TOOL_INDEX"
    tool_selected autosuggestions && ! tool_selected highlighting && ! tool_selected z
)

# A plugin selection reaches only its own native package, without cloning z.
(
    source "$CHECK_DIR/linux.sh"
    TOOL_SELECTION_SET=true
    TOOL_IDS=(autosuggestions highlighting z)
    TOOL_STATES=(missing missing missing)
    TOOL_CHOICES=(true false false)
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/plugin-selection"; }
    git() { echo 'Deselected z was fetched' >&2; exit 1; }
    for PLATFORM in arch fedora debian; do install_linux_plugins; done
    ! rg -q 'syntax-highlighting' "$CHECK_TMP/plugin-selection"
    rg -q '^pacman -S --needed zsh-autosuggestions$' "$CHECK_TMP/plugin-selection"
    rg -q '^dnf install zsh-autosuggestions$' "$CHECK_TMP/plugin-selection"
    rg -q '^apt-get install zsh-autosuggestions$' "$CHECK_TMP/plugin-selection"
)

# Required prerequisites that are already installed are reused without upgrades.
(
    PLATFORM=arch TOOL_SELECTION_SET=true
    TOOL_IDS=(gh starship eza font autosuggestions highlighting z go python node corepack yarn pnpm docker)
    TOOL_CHOICES=(false false false false false false false false false false false false false false)
    TOOL_STATES=(current current current current current current current current current current current current current current)
    package_installed() { return 0; }
    run_with_sudo() { echo 'Unexpected prerequisite reinstall' >&2; exit 1; }
    install_dependencies
)

# Bun is independent, checks upstream versions, and stages installs without
# touching profiles. Only newly owned, unchanged binaries remain removable.
(
    source "$CHECK_DIR/linux.sh"
    source "$CHECK_DIR/tools.sh"
    export HOME="$CHECK_TMP/bun-home" XDG_STATE_HOME="$CHECK_TMP/bun-state"
    mkdir -p "$HOME/.bun/bin"
    printf '#!/bin/sh\nprintf "1.0.0\\n"\n' > "$HOME/.bun/bin/bun"
    chmod +x "$HOME/.bun/bin/bun"
    native_tool_status() { return 1; }
    type() { return 1; }
    curl() { printf '{"tag_name":"bun-v2.0.0"}\n'; }
    probe_tool_status bun
    [[ "$TOOL_STATE" == update && "$TOOL_VERSION" == 1.0.0 && "$TOOL_CACHED" == false ]]
    curl() { return 1; }
    probe_tool_status bun
    [[ "$TOOL_STATE" == unknown && "$TOOL_VERSION" == 1.0.0 ]]
    curl() { printf '{"tag_name":"bun-v1.0.0"}\n'; }
    probe_tool_status bun
    [[ "$TOOL_STATE" == current ]]
    unset -f type
    TOOL_SELECTION_SET=true
    TOOL_IDS=(node corepack yarn pnpm bun)
    TOOL_CHOICES=(false false false false false)
    TOOL_STATES=(missing missing missing missing missing)
    toggle_tool 4
    tool_selected bun && ! tool_selected node && ! tool_selected corepack
    PLATFORM=arch
    package_installed() { return 1; }
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/bun-prerequisites"; }
    install_bun() { echo bun >> "$CHECK_TMP/bun-prerequisites"; }
    install_dependencies
    rg -q '^bun$' "$CHECK_TMP/bun-prerequisites"
    ! rg -q 'go|python|docker|corepack|pnpm' "$CHECK_TMP/bun-prerequisites"
    printf 'original profile\n' > "$HOME/.zshrc"
    curl() {
        [[ "$2" == https://bun.com/install && "$3" == -o ]]
        cat > "$4" <<'BUN_INSTALL_FIXTURE'
set -eu
[[ "$SHELL" == /bin/false ]]
mkdir -p "$BUN_INSTALL/bin"
printf '#!/bin/sh\nprintf "%s\\n"\n' "${BUN_FIXTURE_VERSION:-2.0.0}" > "$BUN_INSTALL/bin/bun"
chmod +x "$BUN_INSTALL/bin/bun"
printf 'installer profile write\n' > "$HOME/.zshrc"
BUN_INSTALL_FIXTURE
    }
    setup_state_file
    TRACK_INSTALLS=true
    install_bun_binary > "$CHECK_TMP/bun-install-output"
    [[ "$(cat "$HOME/.zshrc")" == 'original profile' ]]
    [[ "$("$HOME/.local/bin/bun" --version)" == 2.0.0 ]]
    rg -Fq "$(printf 'owned_file\t%s' "$HOME/.local/bin/bun")" "$SETUP_STATE_FILE"
    configuration_owned "$HOME/.local/bin/bun" ''
    install_bun_binary > "$CHECK_TMP/bun-install-output"
    configuration_owned "$HOME/.local/bin/bun" ''
    printf '# changed\n' >> "$HOME/.local/bin/bun"
    export BUN_FIXTURE_VERSION=2.1.0
    install_bun_binary > "$CHECK_TMP/bun-install-output"
    # An update cannot reclaim ownership of a binary changed by the user.
    ! configuration_owned "$HOME/.local/bin/bun" ''
    export HOME="$CHECK_TMP/bun-foreign-home" XDG_STATE_HOME="$CHECK_TMP/bun-foreign-state"
    mkdir -p "$HOME/.local/bin"
    printf 'foreign binary\n' > "$HOME/.local/bin/bun"
    setup_state_file
    install_bun_binary > "$CHECK_TMP/bun-install-output"
    [[ ! -e "$SETUP_STATE_FILE" ]]
)

# Bun uses Homebrew on macOS and respects Linux package ownership. Missing
# Linux installs add unzip only when needed, then use the staged installer.
(
    source "$CHECK_DIR/linux.sh"
    package_installed() { return 0; }
    brew() { printf 'brew %s\n' "$*" >> "$CHECK_TMP/bun-routing"; }
    run_with_sudo() { printf '%s\n' "$*" >> "$CHECK_TMP/bun-routing"; }
    install_bun_binary() { echo staged-bun >> "$CHECK_TMP/bun-routing"; }
    for PLATFORM in macos arch fedora debian; do install_bun; done
    rg -q '^brew upgrade bun$' "$CHECK_TMP/bun-routing"
    rg -q '^pacman -S --needed bun$' "$CHECK_TMP/bun-routing"
    rg -q '^dnf install bun$' "$CHECK_TMP/bun-routing"
    rg -q '^apt-get install bun$' "$CHECK_TMP/bun-routing"
    ! rg -q '^staged-bun$' "$CHECK_TMP/bun-routing"
    package_installed() { return 1; }
    PLATFORM=macos
    install_bun
    rg -q '^brew install oven-sh/bun/bun$' "$CHECK_TMP/bun-routing"
    command() {
        if [[ "$*" == '-v unzip' ]]; then return 1; fi
        builtin command "$@"
    }
    for PLATFORM in arch fedora debian; do install_bun; done
    rg -q '^pacman -S --needed unzip$' "$CHECK_TMP/bun-routing"
    rg -q '^dnf install unzip$' "$CHECK_TMP/bun-routing"
    rg -q '^apt-get install unzip$' "$CHECK_TMP/bun-routing"
    [[ "$(rg -c '^staged-bun$' "$CHECK_TMP/bun-routing")" == 3 ]]
    TOOL_SELECTION_SET=true TOOL_IDS=(bun) TOOL_CHOICES=(true)
    PLATFORM=debian
    begin_install_tracking
    [[ "${TRACK_MISSING_PACKAGES[*]}" == 'zsh git curl ca-certificates unzip' ]]
    PLATFORM=macos
    begin_install_tracking
    [[ "${TRACK_MISSING_PACKAGES[*]}" == bun ]]
)

# Run Zsh from another working directory through the installed symlink.
cd "$CHECK_TMP"
EXPECT_DOTFILES_DIR="$DOTFILES_DIR" ZDOTDIR="$HOME" zsh -d -i -c '[[ "$DOTFILES_DIR" == "$EXPECT_DOTFILES_DIR" ]] &&
    [[ "$STARSHIP_CONFIG" == "$EXPECT_DOTFILES_DIR/.config/starship.toml" ]] &&
    (( $+aliases[l] )) && (( ! $+functions[load-nvmrc] ))' > "$CHECK_TMP/zsh-output" 2>&1 || {
    cat "$CHECK_TMP/zsh-output"; exit 1;
}
[[ ! -s "$CHECK_TMP/zsh-output" ]] || { cat "$CHECK_TMP/zsh-output"; exit 1; }
(
    curl() { [[ "${1:-}" == -fsSI ]]; }
    export -f curl
    bash "$CHECK_DIR/setup.sh" --dry-run
)
if bash "$CHECK_DIR/setup.sh" -c not_a_command >/dev/null 2>&1; then
    echo 'Unexpected arbitrary command execution' >&2; exit 1
fi
# GUI installation commands must no longer be accepted, including on macOS.
for removed in install_warp install_raycast uninstall_nvm; do
    if DOTFILES_KERNEL=Darwin bash "$CHECK_DIR/setup.sh" -c "$removed" >/dev/null 2>&1; then
        echo "Unexpected GUI installer: $removed" >&2; exit 1
    fi
done
PLATFORM=macos
symlink_dotfiles
[[ ! -e "$HOME/.warp" && ! -L "$HOME/.warp" ]]
if rg -qi 'warp|raycast|visual-studio-code|code --wait' "$CHECK_DIR/setup.sh" "$CHECK_DIR/linux.sh" "$CHECK_DIR/helpers.sh"; then
    echo 'GUI setup references remain' >&2; exit 1
fi
echo 'Passed: environment isolation, distro detection, package routing, eza fallback, font installation, backups, repeat linking, XDG paths, Zsh startup, command validation, final confirmation, uninstall choices, package tracking.'
