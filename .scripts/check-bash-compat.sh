#!/usr/bin/env bash
# Run with bash or /path/to/bash-3.2; no downloads, installs or real-home writes.
set -euo pipefail
CHECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
export HOME="$CHECK_TMP/home" ZDOTDIR="$CHECK_TMP/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.local/state"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
source "$CHECK_DIR/setup.sh"
ui_init

# Exercise the complete Mac planning path, including its empty package map.
PLATFORM=macos
xcode-select() { return 1; }
probe_tool_status() { TOOL_STATE=missing TOOL_VERSION='' TOOL_CACHED=false; }
collect_setup_choices full > "$CHECK_TMP/preview" <<'ANSWERS'
none

n
n
ANSWERS
[[ "$GIT_PLAN_ENABLED" == false && "$PROFILE_PLAN" == skip ]]
for choice in "${TOOL_CHOICES[@]}"; do [[ "$choice" == false ]]; done
begin_install_tracking
[[ "${#TRACK_MISSING_PACKAGES[@]}" == 0 ]]
finish_install_tracking
[[ ! -e "$SETUP_STATE_FILE" && ! -e "$HOME/.zshrc" ]]

# A separator-only selector input must be rejected without expanding empty tokens.
UI_SELECT_LABELS=('Setting') UI_SELECT_DETAILS=('Description') UI_SELECT_CHOICES=(true)
ui_multiselect > "$CHECK_TMP/selector" <<'ANSWERS'
,

ANSWERS
[[ "${UI_SELECT_CHOICES[0]}" == true ]]
grep -q 'Enter listed numbers' "$CHECK_TMP/selector"

# Empty Linux plugin selections must not invoke the package manager.
run_with_sudo() { echo 'Unexpected package installation' >&2; return 1; }
for PLATFORM in arch fedora debian; do install_linux_plugins > /dev/null; done

# Formula installation must pass only the command and package, with no cask argument.
PLATFORM=macos SETUP_PLANNED=true fixture_update=n
homebrew_tool_present() { return 1; }
brew() { [[ "$#" == 2 && "$1" == install && "$2" == starship ]]; }
install_homebrew_tool starship Starship fixture_update > /dev/null
echo "Passed: Bash $BASH_VERSION empty-array compatibility."
