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
probe_tool_status() { TOOL_STATE=missing TOOL_VERSION='' TOOL_CACHED=false; }
sudo() { echo 'Unexpected sudo' >&2; exit 1; }
# Edit tools and Git without resetting shell or identity choices, then leave the preview.
main --plain --dry-run <<< $'none\n\ny\nDeveloper\ndev@example.invalid\nvim\nnone\n\ny\ntools\nb\n\ngit\n\n\n\n\n\n\n' > "$CHECK_TMP/review"
[[ "$GIT_PLAN_NAME" == Developer && "$GIT_PLAN_EMAIL" == dev@example.invalid ]]
[[ "$GIT_PLAN_EDITOR" == vim && "$GIT_PLAN_REBASE" == false && "$PROFILE_PLAN" == create ]]
tool_selected gh && tool_selected starship
! tool_selected docker
! tool_selected python
[[ ! -e "$HOME/.zprofile" && ! -e "$HOME/.zshrc" && ! -e "$GIT_CONFIG_GLOBAL" ]]
grep -q 'Terminal' "$CHECK_TMP/review"
grep -q 'Languages' "$CHECK_TMP/review"
grep -q 'Node tooling' "$CHECK_TMP/review"
grep -q 'Containers' "$CHECK_TMP/review"
! grep -q $'\033' "$CHECK_TMP/review"
# A developer preset includes the base runtimes while leaving containers optional.
select_tool_preset developer
tool_selected go && tool_selected python && tool_selected node
! tool_selected docker
# Uninstall defaults keep owned links, and kept files have no intermediate review.
ln -s "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
main --plain --dry-run -c uninstall <<< $'\n\n' > "$CHECK_TMP/uninstall"
[[ "${UNINSTALL_ACTIONS[0]}" == keep && -L "$HOME/.zshrc" ]]
! grep -q '^Review .zshrc$' "$CHECK_TMP/uninstall"
grep -q '0 of 1 selected' "$CHECK_TMP/uninstall"
[[ "$(uninstall_tool_label arch github-cli)" == 'GitHub CLI' ]]
[[ "$(uninstall_tool_label tree "$HOME/plugins/z")" == 'z directory jumping' ]]
# Revisiting configuration keeps the selected older backup and the restore action.
mkdir -p "$HOME/.zshrc.backup.old" "$HOME/.zshrc.backup.new"
printf 'old\n' > "$HOME/.zshrc.backup.old/original"
printf 'new\n' > "$HOME/.zshrc.backup.new/original"
touch -t 202001010000 "$HOME/.zshrc.backup.old"
touch -t 202101010000 "$HOME/.zshrc.backup.new"
REVIEW_EDITING=false
plan_uninstall <<< $'r\n\n2' > /dev/null
[[ "${UNINSTALL_BACKUPS[0]}" == "$HOME/.zshrc.backup.old/original" ]]
REVIEW_EDITING=true
plan_uninstall <<< $'\n\n' > /dev/null
[[ "${UNINSTALL_ACTIONS[0]}" == restore && "${UNINSTALL_BACKUPS[0]}" == "$HOME/.zshrc.backup.old/original" ]]
REVIEW_EDITING=false
# A failed second stage reports the first completed stage and preserves the exit code.
(
    collect_setup_choices() { UNINSTALL_PACKAGES=true; UNINSTALL_VALUES=(fixture); }
    show_setup_choices() { :; }
    revert_setup() { :; }
    remove_tracked_packages() { return 27; }
    if main -c uninstall <<< y > "$CHECK_TMP/failure" 2>&1; then exit 1; else [[ "$?" == 27 ]]; fi
)
grep -q 'Completed.*Restore backups and remove configuration' "$CHECK_TMP/failure"
grep -q 'Failed stage.*Remove selected packages and runtimes' "$CHECK_TMP/failure"
grep -q 'Revert preview' "$CHECK_TMP/failure"
echo "Passed: review edits, presets, conservative uninstall, plain interaction and failure outcomes (Bash $BASH_VERSION)."
