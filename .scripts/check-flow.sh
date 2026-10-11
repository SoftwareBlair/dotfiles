#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
export HOME="$CHECK_TMP/home" XDG_CONFIG_HOME="$CHECK_TMP/home/.config" XDG_STATE_HOME="$CHECK_TMP/home/.state"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GNUPGHOME="$HOME/.gnupg"
unset ZDOTDIR NVM_DIR
mkdir -p "$HOME"
source "$SCRIPT_DIR/setup.sh"
detect_platform() { PLATFORM=arch; }
network_check() { NETWORK_STATE=online; }
check_prerequisites() { :; }
probe_tool_status() { TOOL_STATE=missing; }
sudo() { echo 'Unexpected sudo' >&2; exit 1; }
main --plain --dry-run <<< $'none\n\ny\nDeveloper\ndev@example.invalid\nvim\n\nn\ny\n\n' > "$CHECK_TMP/review"
[[ "$GIT_PLAN_NAME" == Developer && "$GIT_PLAN_EMAIL" == dev@example.invalid ]]
[[ "$GIT_PLAN_EDITOR" == vim && "$GIT_PLAN_RECOMMENDED" == true && "$GIT_PLAN_SIGN" == false && "$PROFILE_PLAN" == create ]]
[[ ! -e "$HOME/.zprofile" && ! -e "$HOME/.zshrc" && ! -e "$GIT_CONFIG_GLOBAL" ]]
for group in Terminal Languages 'JavaScript tooling' Containers; do grep -q "$group" "$CHECK_TMP/review"; done
! grep -q 'Presets\|Edit choices\|Completed stages' "$CHECK_TMP/review"
! grep -q $'\033' "$CHECK_TMP/review"
# Final review separates missing prerequisites from reused tools.
(
    PREREQUISITE_LABELS=('Zsh' 'Git' 'curl' 'CA certificates')
    PREREQUISITE_STATES=(installed missing installed installed)
    TOOL_IDS=() TOOL_CHOICES=()
    show_tool_choices > "$CHECK_TMP/prerequisites"
    grep -q 'Reuse prerequisites.*Zsh, curl, CA certificates' "$CHECK_TMP/prerequisites"
    grep -q 'Install prerequisites.*Git$' "$CHECK_TMP/prerequisites"
    PREREQUISITE_STATES=(installed installed installed installed)
    show_tool_choices > "$CHECK_TMP/prerequisites"
    ! grep -q 'Install prerequisites' "$CHECK_TMP/prerequisites"
)
# One configuration choice restores a backup automatically, otherwise removes a link.
ln -s "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
main --plain --dry-run -c uninstall <<< $'\n\n' > "$CHECK_TMP/uninstall"
[[ "${UNINSTALL_ACTIONS[0]}" == keep && -L "$HOME/.zshrc" ]]
grep -q '0 of 1 selected' "$CHECK_TMP/uninstall"
mkdir -p "$HOME/.zshrc.backup.old" "$HOME/.zshrc.backup.new"
printf 'old\n' > "$HOME/.zshrc.backup.old/original"
printf 'new\n' > "$HOME/.zshrc.backup.new/original"
touch -t 202001010000 "$HOME/.zshrc.backup.old"
touch -t 202101010000 "$HOME/.zshrc.backup.new"
plan_uninstall <<< $'1\n\n2' > /dev/null
[[ "${UNINSTALL_ACTIONS[0]}" == restore && "${UNINSTALL_BACKUPS[0]}" == "$HOME/.zshrc.backup.old/original" ]]
# Package rows for the same tool follow one selection, with retained records untouched.
setup_state_file
mkdir -p "${SETUP_STATE_FILE%/*}"
printf 'arch\tpython\narch\tpython-pip\narch\tgo\n' > "$SETUP_STATE_FILE"
plan_package_removal <<< $'1\n\n' > "$CHECK_TMP/grouped"
[[ "${UNINSTALL_PACKAGE_ACTIONS[*]}" == 'remove remove keep' ]]
grep -q '1 of 2 selected' "$CHECK_TMP/grouped"
# The final review maps friendly tool groups to every concrete package action.
GIT_PLAN_ENABLED=false ZED_PLAN_ENABLED=false
show_setup_choices uninstall > "$CHECK_TMP/grouped-review"
grep -q '^Python + pip$' "$CHECK_TMP/grouped-review"
grep -q 'Uninstall package.*python$' "$CHECK_TMP/grouped-review"
grep -q 'Uninstall package.*python-pip$' "$CHECK_TMP/grouped-review"
grep -q '^Go$' "$CHECK_TMP/grouped-review"
grep -q 'Keep unchanged.*go$' "$CHECK_TMP/grouped-review"
! grep -q 'Step 1 of 1' "$CHECK_TMP/review"
grep -q '^Tool actions$' "$CHECK_TMP/review"
grep -q '^Git settings$' "$CHECK_TMP/review"
grep -q '^Configuration files$' "$CHECK_TMP/review"
# Installed checks neither fetch updates nor execute package-manager shims.
(
    source "$SCRIPT_DIR/tools.sh"
    package_installed() { [[ "$1" == github-cli ]]; }
    curl() { echo 'Availability check contacted the network' >&2; exit 1; }
    yarn() { echo 'Availability check executed Yarn' >&2; exit 1; }
    pnpm() { echo 'Availability check executed pnpm' >&2; exit 1; }
    type() { return 1; }
    export NVM_DIR="$HOME/.nvm"
    mkdir -p "$NVM_DIR/versions/node/v24.0.0/bin"
    printf 'nvm() { printf "v24.0.0\\n"; }\n' > "$NVM_DIR/nvm.sh"
    for binary in node corepack yarn pnpm; do
        printf '#!/bin/sh\nexit 99\n' > "$NVM_DIR/versions/node/v24.0.0/bin/$binary"
        chmod +x "$NVM_DIR/versions/node/v24.0.0/bin/$binary"
        probe_tool_status "$binary"
        [[ "$TOOL_STATE" == installed ]]
    done
    probe_tool_status gh
    [[ "$TOOL_STATE" == installed ]]
    probe_tool_status go
    [[ "$TOOL_STATE" == missing ]]
    # Installing a missing dependency must leave installed native packages alone.
    run_with_sudo() { [[ "$*" == 'pacman -S --needed go' ]]; }
    install_native_packages github-cli go
)
# A failed task reports what failed and preserves its exit status.
(
    collect_setup_choices() { UNINSTALL_PACKAGES=true; UNINSTALL_VALUES=(fixture); }
    show_setup_choices() { :; }
    revert_setup() { :; }
    remove_tracked_packages() { return 27; }
    if main -c uninstall <<< y > "$CHECK_TMP/failure" 2>&1; then exit 1; else [[ "$?" == 27 ]]; fi
)
grep -q 'Failed.*Remove selected packages and runtimes' "$CHECK_TMP/failure"
grep -q 'preview a revert' "$CHECK_TMP/failure"
echo "Passed: simple Git choices, grouped tools, conservative revert, plain interaction and task failures (Bash $BASH_VERSION)."
