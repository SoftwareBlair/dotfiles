#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
source "$SCRIPT_DIR/isolate.sh"
source "$SCRIPT_DIR/setup.sh"
ui_init

# Apply the exact Warp file list reviewed, even if the checkout changes afterward.
for scenario in missing_source added_source appeared_target; do
    (
        export HOME="$CHECK_TMP/$scenario/home" XDG_CONFIG_HOME="$CHECK_TMP/$scenario/config" XDG_DATA_HOME="$CHECK_TMP/$scenario/data"
        DOTFILES_DIR="$CHECK_TMP/$scenario/repo" PLATFORM=arch
        mkdir -p "$DOTFILES_DIR/.warp/themes" "$XDG_CONFIG_HOME/warp-terminal"
        printf 'settings\n' > "$DOTFILES_DIR/.warp/settings.toml"
        printf 'theme\n' > "$DOTFILES_DIR/.warp/themes/reviewed.yaml"
        settings="$XDG_CONFIG_HOME/warp-terminal/settings.toml"
        printf 'personal settings\n' > "$settings"
        plan_warp_configuration <<< 1 > "$CHECK_TMP/$scenario-preview"
        SETUP_PLANNED=true
        case "$scenario" in
            missing_source) rm "$DOTFILES_DIR/.warp/themes/reviewed.yaml" ;;
            added_source) printf 'new theme\n' > "$DOTFILES_DIR/.warp/themes/unreviewed.yaml" ;;
            appeared_target)
                mkdir -p "$XDG_DATA_HOME/warp-terminal/themes"
                printf 'new personal theme\n' > "$XDG_DATA_HOME/warp-terminal/themes/reviewed.yaml" ;;
        esac
        if [[ "$scenario" == added_source ]]; then
            symlink_warp > "$CHECK_TMP/$scenario-result"
            [[ -L "$settings" && -L "$XDG_DATA_HOME/warp-terminal/themes/reviewed.yaml" ]]
            [[ ! -e "$XDG_DATA_HOME/warp-terminal/themes/unreviewed.yaml" && ! -L "$XDG_DATA_HOME/warp-terminal/themes/unreviewed.yaml" ]]
        else
            if symlink_warp > "$CHECK_TMP/$scenario-result" 2>&1; then exit 1; fi
            [[ ! -L "$settings" && "$(cat "$settings")" == 'personal settings' ]]
            backups=("$settings".backup.*/original)
            [[ ! -e "${backups[0]}" ]]
            grep -q 'rerun setup' "$CHECK_TMP/$scenario-result"
        fi
    )
done

# One classifier preserves missing, correct, foreign and broken-link policies.
source_file="$CHECK_TMP/source"
printf 'repo file\n' > "$source_file"
link_action "$CHECK_TMP/missing" "$source_file" keep
[[ "$LINK_ACTION" == create ]]
ln -s "$source_file" "$CHECK_TMP/correct"
link_action "$CHECK_TMP/correct" "$source_file" overwrite
[[ "$LINK_ACTION" == keep ]]
ln -s "$CHECK_TMP/absent" "$CHECK_TMP/broken"
for policy in keep replace overwrite; do
    link_action "$CHECK_TMP/broken" "$source_file" "$policy"
    [[ "$LINK_ACTION" == "$policy" ]]
done

# Every registered command has valid implementations and appears in help once.
HELPER_TEST_COUNT=0
usage > "$CHECK_TMP/help"
check_helper_entry() {
    local command_name="$1" group="$2" mac_function="$3" linux_function="$4"
    declare -F "$mac_function" > /dev/null
    [[ -z "$linux_function" ]] || declare -F "$linux_function" > /dev/null
    [[ "$(awk -v name="$command_name" '$1 == name { count++ } END { print count+0 }' "$CHECK_TMP/help")" == 1 ]]
    HELPER_TEST_COUNT=$((HELPER_TEST_COUNT + 1))
    PLATFORM=macos
    lookup_helper_command "$command_name"
    [[ "$HELPER_FUNCTION" == "$mac_function" ]]
    PLATFORM=arch
    lookup_helper_command "$command_name"
    [[ "$HELPER_FUNCTION" == "$linux_function" ]]
}
helper_commands check_helper_entry
(( HELPER_TEST_COUNT > 0 ))
for removed_command in nonexistent revert_setup; do
    if lookup_helper_command "$removed_command"; then exit 1; fi
done
! grep -q 'revert_setup' "$CHECK_TMP/help"
(
    detect_platform() { PLATFORM=arch; }
    network_check() { echo 'Removed command reached network checks' >&2; exit 1; }
    collect_setup_choices() { echo 'Removed command reached planning' >&2; exit 1; }
    if main --dry-run -c revert_setup > "$CHECK_TMP/removed-alias" 2>&1; then exit 1; fi
    grep -q 'Unknown command: revert_setup' "$CHECK_TMP/removed-alias"
)

# macOS restrictions still reject commands before planning or network checks.
(
    detect_platform() { PLATFORM=arch; }
    network_check() { echo 'Unexpected network access' >&2; exit 1; }
    collect_setup_choices() { echo 'Unexpected planning' >&2; exit 1; }
    for helper in install_homebrew install_xcode_command_line_tools; do
        if main --dry-run -c "$helper" > "$CHECK_TMP/mac-only" 2>&1; then exit 1; fi
        grep -q 'macOS-only' "$CHECK_TMP/mac-only"
    done
)
# The dispatcher invokes the registry's platform implementation after confirmation.
for fixture_platform in macos arch; do
    (
        export HOME="$CHECK_TMP/dispatch-$fixture_platform" NVM_DIR="$CHECK_TMP/dispatch-$fixture_platform/.nvm"
        mkdir -p "$HOME"
        detect_platform() { PLATFORM="$fixture_platform"; }
        network_check() { NETWORK_STATE=online; }
        begin_install_tracking() { :; }
        finish_install_tracking() { :; }
        probe_tool_status() { TOOL_STATE=missing; }
        install_starship() { printf 'macos\n' > "$HOME/dispatched"; }
        install_linux_starship() { printf 'arch\n' > "$HOME/dispatched"; }
        main --plain -c install_starship <<< y > "$CHECK_TMP/dispatch-$fixture_platform-output"
        [[ "$(cat "$HOME/dispatched")" == "$fixture_platform" ]]
    )
done
echo "Passed: frozen link plans, preflight validation, shared classification and helper registry (Bash $BASH_VERSION)."
