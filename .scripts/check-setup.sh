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
source "$CHECK_DIR/setup.sh"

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
        arch) rg -q '^pacman -Syu --needed zsh git curl ca-certificates github-cli .* docker go python python-pip$' "$CHECK_TMP/commands" ;;
        fedora) rg -q '^dnf install zsh git curl ca-certificates gh .* moby-engine docker-cli golang python3 python3-pip$' "$CHECK_TMP/commands" ;;
        debian) rg -q '^apt-get update$' "$CHECK_TMP/commands"
                rg -q '^apt-get install zsh git curl .* docker.io golang-go python3 python3-pip python3-venv$' "$CHECK_TMP/commands"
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
    rg -q '^apt-get install zsh .* docker.io ' "$CHECK_TMP/commands"
    if rg -q '^apt-get install docker-cli$' "$CHECK_TMP/commands"; then
        echo 'Attempted to install unavailable split Docker CLI' >&2; exit 1
    fi
)

# Check GitHub CLI's standalone routes and repeatable signed APT configuration.
(
    source "$CHECK_DIR/setup.sh"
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
            arch) rg -q '^pacman -Syu --needed github-cli$' "$CHECK_TMP/commands" ;;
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
    rg -q '^brew install go python$' "$CHECK_TMP/commands"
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
        rg -Fq "corepack enable --install-directory $NVM_BIN yarn pnpm" "$CHECK_TMP/node-commands"
        rg -q '^corepack install --global yarn@stable pnpm@latest$' "$CHECK_TMP/node-commands"
    done
    if rg -q '^nvm install' "$CHECK_TMP/node-commands"; then
        echo 'Reinstalled Node despite an existing default' >&2; exit 1
    fi
)

# Test eza's native and repository fallback paths without touching /etc.
(
    source "$CHECK_DIR/setup.sh"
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
    source "$CHECK_DIR/setup.sh"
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
symlink_dotfiles <<< 'y'
[[ -L "$HOME/.zshrc" && -L "$HOME/.zshenv" ]]
[[ ! -L "$HOME/.config" && -L "$HOME/.config/starship.toml" ]]
[[ "$(cat "$HOME/.config/desktop-settings")" == 'keep me' ]]
backups=("$HOME"/.zshrc.backup.*/original)
[[ ${#backups[@]} == 1 && "$(cat "${backups[0]}")" == 'original zshrc' ]]
symlink_dotfiles
backups=("$HOME"/.zshrc.backup.*/original)
[[ ${#backups[@]} == 1 ]]
export XDG_CONFIG_HOME="$HOME/custom-config"
symlink_dotfiles
[[ -L "$XDG_CONFIG_HOME/starship.toml" ]]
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
    # Explicitly approved replacement backs up all three targets.
    symlink_dotfiles <<'APPROVALS'
y
y
y
APPROVALS
    [[ -L "$ZDOTDIR/.zshrc" && -L "$ZDOTDIR/.zshenv" && -L "$XDG_CONFIG_HOME/starship.toml" ]]
    backups=("$ZDOTDIR"/.zshrc.backup.*/original)
    [[ "$(cat "${backups[0]}")" == 'existing zshrc' ]]
    backups=("$ZDOTDIR"/.zshenv.backup.*/original)
    [[ "$(readlink "${backups[0]}")" == "$CHECK_TMP/foreign-zshenv" ]]
    EXPECT_DOTFILES_DIR="$DOTFILES_DIR" zsh -d -i -c '
        [[ "$DOTFILES_DIR" == "$EXPECT_DOTFILES_DIR" ]] && (( $+aliases[gs] )) &&
        [[ "$STARSHIP_CONFIG" == "$XDG_CONFIG_HOME/starship.toml" ]]'
)

# Declining existing Git updates leaves bytes unchanged; consent preserves other keys.
(
    export GIT_CONFIG_GLOBAL="$CHECK_TMP/existing.gitconfig"
    export GIT_CONFIG_NOSYSTEM=1
    printf '[user]\n name = Existing User\n email = old@example.invalid\n[core]\n editor = vi\n' > "$GIT_CONFIG_GLOBAL"
    cp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/expected.gitconfig"
    configure_git <<'DECLINE'
y
n
DECLINE
    cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/expected.gitconfig"
    configure_git <<'UPDATE'
y
y
Updated User
new@example.invalid
n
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
y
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
    install_dependencies() { echo dependencies >> "$CHECK_TMP/wizard-applied"; }
    install_nvm() { echo node >> "$CHECK_TMP/wizard-applied"; }
    # Approve every choice but decline the final continuation.
    main <<'CANCEL' > "$CHECK_TMP/wizard-output"
y
y
Planned User
planned@example.invalid
n
y
y
y
n
CANCEL
    diff -r "$CHECK_TMP/wizard-original" "$HOME"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    # EOF at final confirmation must also leave all files untouched.
    main <<'END_INPUT' > "$CHECK_TMP/wizard-output"
y
y
Planned User
planned@example.invalid
n
y
y
y
END_INPUT
    diff -r "$CHECK_TMP/wizard-original" "$HOME"
    [[ ! -e "$CHECK_TMP/wizard-applied" ]]
    main <<'APPLY' > "$CHECK_TMP/wizard-output"
y
y
Planned User
planned@example.invalid
n
y
y
y
y
APPLY
    [[ "$(cat "$CHECK_TMP/wizard-applied")" == $'dependencies\nnode' ]]
    [[ "$(git config --global user.name)" == 'Planned User' ]]
    [[ -L "$HOME/.zshrc" && -L "$HOME/.zshenv" && -L "$XDG_CONFIG_HOME/starship.toml" ]]
    rg -q 'Continue with setup' "$CHECK_TMP/wizard-output"
    # Individual steps use the same final confirmation.
    main -c install_dependencies <<< n > "$CHECK_TMP/wizard-output"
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
    # Restore backup and remove packages selected, final answer no: no changes.
    main -c uninstall <<< $'y\ny\nn' > "$CHECK_TMP/uninstall-output"
    diff -r "$CHECK_TMP/uninstall-original" "$HOME"
    [[ ! -e "$CHECK_TMP/uninstall-packages" ]]
    # Config-only is the default empty answer; keeps packages and ledger.
    main -c uninstall <<< $'y\n\ny' > "$CHECK_TMP/uninstall-output"
    [[ "$(cat "$HOME/.zshrc")" == 'original shell' ]]
    [[ ! -e "$HOME/.zshenv" && ! -L "$HOME/.zshenv" ]]
    [[ "$(cat "$XDG_CONFIG_HOME/starship.toml")" == 'unrelated prompt' ]]
    [[ -f "$SETUP_STATE_FILE" && -d "$HOME/tool" ]]
    [[ ! -e "$CHECK_TMP/uninstall-packages" ]]
    # No managed files remain; explicitly select packages then confirm.
    main -c uninstall <<< $'y\ny' > "$CHECK_TMP/uninstall-output"
    [[ "$(cat "$CHECK_TMP/uninstall-packages")" == 'pacman -R -- go' ]]
    [[ ! -e "$SETUP_STATE_FILE" && ! -d "$HOME/tool" ]]
    [[ "$(cat "$HOME/.zshrc")" == 'original shell' ]]
    # Declining backup restoration removes only the repo link, keeps backup.
    ln -s "$DOTFILES_DIR/.zshenv" "$HOME/.zshenv"
    mkdir "$HOME/.zshenv.backup.fixture"
    printf 'old environment\n' > "$HOME/.zshenv.backup.fixture/original"
    main -c uninstall <<< $'n\nn\ny' > "$CHECK_TMP/uninstall-output"
    [[ ! -L "$HOME/.zshenv" && -f "$HOME/.zshenv.backup.fixture/original" ]]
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
    plan_package_removal <<< $'y\n'
    [[ "${UNINSTALL_PACKAGE_ACTIONS[0]}" == keep ]]
    remove_tracked_packages
    [[ -f "$NVM_DIR/versions/node/v-created/lib/node_modules/user-tool/index.js" && -f "$NVM_DIR/nvm.sh" ]]
    grep -Fq "$(printf 'node\t%s' "$NVM_DIR/versions/node/v-created")" "$SETUP_STATE_FILE"
    # Explicitly allow removing the changed version; unrelated versions remain.
    plan_package_removal <<< $'y\nn'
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
    plan_package_removal <<< y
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
    plan_package_removal <<< y
    remove_tracked_packages
    [[ -f "$CHECK_TMP/owned-font" && -f "$SETUP_STATE_FILE" ]]
    printf 'original\n' > "$CHECK_TMP/owned-font"
    plan_package_removal <<< y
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
    plan_package_removal <<< y
    if remove_tracked_packages; then echo 'Unexpected success from failed removal' >&2; exit 1
    else [[ "$?" == 9 ]]; fi
    [[ "$(cat "$SETUP_STATE_FILE")" == $'arch\tpython' ]]
    MOCK_FAILURE=false
    plan_package_removal <<< y
    remove_tracked_packages
    [[ ! -e "$SETUP_STATE_FILE" ]]
    plan_package_removal <<< y
    remove_tracked_packages
)

# Run Zsh from another working directory through the installed symlink.
cd "$CHECK_TMP"
EXPECT_DOTFILES_DIR="$DOTFILES_DIR" ZDOTDIR="$HOME" zsh -d -i -c '[[ "$DOTFILES_DIR" == "$EXPECT_DOTFILES_DIR" ]] &&
    [[ "$STARSHIP_CONFIG" == "$HOME/.config/starship.toml" ]] &&
    (( $+aliases[l] )) && (( ! $+functions[load-nvmrc] ))' > "$CHECK_TMP/zsh-output" 2>&1 || {
    cat "$CHECK_TMP/zsh-output"; exit 1;
}
[[ ! -s "$CHECK_TMP/zsh-output" ]] || { cat "$CHECK_TMP/zsh-output"; exit 1; }
bash "$CHECK_DIR/setup.sh" --dry-run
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
