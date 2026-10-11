#!/usr/bin/env bash
# No real network requests or installation commands are used.
set -euo pipefail
CHECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
export HOME="$CHECK_TMP/home" ZDOTDIR="$CHECK_TMP/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
export XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"
export NVM_DIR="$HOME/.nvm"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
source "$CHECK_DIR/setup.sh"
ui_init

# Try a second HTTPS site when the first is unavailable. Both use bounded timeouts.
(
    calls=0
    curl() {
        [[ "$1" == -fsSI && "$2" == --connect-timeout && "$3" == 2 && "$4" == --max-time && "$5" == 4 ]]
        calls=$((calls+1))
        [[ "$6" == https://registry.npmjs.org ]]
    }
    network_probe
    [[ "$NETWORK_STATE" == online && "$calls" == 2 ]]
    curl() { return 1; }
    network_probe
    [[ "$NETWORK_STATE" == offline ]]
    command() { [[ "$*" != '-v curl' ]] && builtin command "$@"; }
    network_probe
    [[ "$NETWORK_STATE" == unavailable ]]
)

(
    calls=0
    network_probe() {
        calls=$((calls+1))
        NETWORK_STATE=offline
        if (( calls == 2 )); then NETWORK_STATE=online; fi
    }
    network_check <<< 1 > "$CHECK_TMP/retry"
    [[ "$NETWORK_STATE" == online && "$calls" == 2 ]]
    network_probe() { NETWORK_STATE=offline; }
    network_check <<< $'invalid\n2' > "$CHECK_TMP/offline"
    [[ "$NETWORK_STATE" == offline ]]
    grep -q 'Choose a listed number' "$CHECK_TMP/offline"
    if network_check <<< 3 > /dev/null; then exit 1; fi
    if network_check < /dev/null > /dev/null; then exit 1; fi
    ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/offline"
)

# Full offline setup skips selection and every installation, but can link configuration.
(
    detect_platform() { PLATFORM=arch; }
    calls=0
    network_probe() { calls=$((calls+1)); NETWORK_STATE=offline; }
    package_installed() { return 0; }
    probe_tool_status() {
        TOOL_STATE=missing TOOL_VERSION='' TOOL_CACHED=false
        if [[ "$1" == gh ]]; then TOOL_STATE=installed TOOL_VERSION=1.0.0 TOOL_CACHED=true; fi
    }
    ui_tool_selector() { echo 'Unexpected offline tool selection' >&2; exit 1; }
    install_dependencies() { echo 'Unexpected installation' >&2; exit 1; }
    install_nvm() { echo 'Unexpected Node installation' >&2; exit 1; }
    begin_install_tracking() { echo 'Unexpected installation ledger' >&2; exit 1; }
    main --dry-run <<< $'2\nn\nn\ny' > "$CHECK_TMP/dry-output"
    [[ "$calls" == 1 && ! -e "$HOME/.zshrc" ]]
    grep -q 'Dry run complete' "$CHECK_TMP/dry-output"
    grep -q 'Installed' "$CHECK_TMP/dry-output"
    grep -q 'Not installed' "$CHECK_TMP/dry-output"
    ! grep -Eq 'Installed: (up to date|out of date)|\(cached\)|Select tools' "$CHECK_TMP/dry-output"
    grep -q 'Skipped: offline mode' "$CHECK_TMP/dry-output"
    main <<< $'2\nn\nn\ny' > "$CHECK_TMP/applied-output"
    [[ "$calls" == 2 && -L "$HOME/.zshrc" && -L "$HOME/.zshenv" ]]
    grep -q 'Step 1 of 2.*Apply Git settings' "$CHECK_TMP/applied-output"
    grep -q 'Step 2 of 2.*Link shell configuration' "$CHECK_TMP/applied-output"
    ! grep -q 'Install terminal tools\|Set up selected Node tools' "$CHECK_TMP/applied-output"
    for helper in install_starship install_dependencies install_nvm; do
        main -c "$helper" <<< 2 > "$CHECK_TMP/skipped-output"
        grep -q 'No changes made' "$CHECK_TMP/skipped-output"
    done
    [[ "$calls" == 5 ]]
)

# Offline Git configuration is skipped when Git is unavailable.
(
    NETWORK_STATE=offline
    command() { [[ "$*" != '-v git' ]] && builtin command "$@"; }
    plan_git_configuration < /dev/null > "$CHECK_TMP/git-skipped"
    [[ "$GIT_PLAN_ENABLED" == false ]]
    grep -q 'Git is not installed' "$CHECK_TMP/git-skipped"
)

# Configuration-only helpers and revert never perform a network check.
(
    detect_platform() { PLATFORM=macos; }
    network_probe() { echo 'Unexpected connection check' >&2; exit 1; }
    collect_setup_choices() { :; }
    show_setup_choices() { :; }
    for helper in configure_git symlink_dotfiles symlink_warp uninstall revert_setup; do
        main --dry-run -c "$helper" <<< y > /dev/null
    done
)
echo "Passed: network preflight, retry, cancellation, offline statuses and configuration-only setup (Bash $BASH_VERSION)."
