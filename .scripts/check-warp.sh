#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
source "$SCRIPT_DIR/isolate.sh"
source "$SCRIPT_DIR/setup.sh"
network_check() { echo 'Warp linking contacted the network' >&2; exit 1; }
# Backup sorting needs a timestamp; keep the path tests independent of BSD/GNU stat.
stat() { printf '1\n'; }
sudo() { echo 'Warp linking requested sudo' >&2; exit 1; }
for fixture_platform in macos arch; do
    (
        export HOME="$CHECK_TMP/$fixture_platform/home"
        export XDG_CONFIG_HOME="$HOME/custom-config" XDG_DATA_HOME="$HOME/custom-data" XDG_STATE_HOME="$HOME/custom-state"
        export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" ZDOTDIR="$HOME"
        mkdir -p "$HOME"
        detect_platform() { PLATFORM="$fixture_platform"; }
        PLATFORM="$fixture_platform"
        warp_configuration_files
        [[ "${#WARP_TARGETS[@]}" == 6 ]]
        if [[ "$PLATFORM" == macos ]]; then
            [[ "${WARP_TARGETS[0]}" == "$HOME/.warp/settings.toml" ]]
            [[ "${WARP_TARGETS[1]}" == "$HOME/.warp/themes/houston.yaml" ]]
        else
            [[ "${WARP_TARGETS[0]}" == "$XDG_CONFIG_HOME/warp-terminal/settings.toml" ]]
            [[ "${WARP_TARGETS[1]}" == "$XDG_DATA_HOME/warp-terminal/themes/houston.yaml" ]]
        fi
        settings="${WARP_TARGETS[0]}"
        unrelated="${WARP_TARGETS[1]%/*}/personal.yaml"
        mkdir -p "${settings%/*}" "${unrelated%/*}"
        printf 'personal settings\n' > "$settings"
        printf 'personal theme\n' > "$unrelated"
        cksum "${WARP_SOURCES[@]}" > "$CHECK_TMP/$fixture_platform-source-before"
        cp -a "$HOME" "$CHECK_TMP/$fixture_platform-before"
        main --plain --dry-run -c symlink_warp <<< $'1\n\n' > "$CHECK_TMP/$fixture_platform-preview"
        diff -r "$HOME" "$CHECK_TMP/$fixture_platform-before"
        grep -q 'Warp configuration' "$CHECK_TMP/$fixture_platform-preview"
        grep -q 'Backup then link.*settings.toml' "$CHECK_TMP/$fixture_platform-preview"
        ! grep -q 'Personal profile' "$CHECK_TMP/$fixture_platform-preview"
        main --plain -c symlink_warp <<< $'1\nn' > /dev/null
        diff -r "$HOME" "$CHECK_TMP/$fixture_platform-before"
        main --plain -c symlink_warp <<< $'1\ny' > /dev/null
        for ((index=0; index<${#WARP_TARGETS[@]}; index++)); do
            [[ -L "${WARP_TARGETS[$index]}" && "$(readlink "${WARP_TARGETS[$index]}")" == "${WARP_SOURCES[$index]}" ]]
        done
        backups=("$settings".backup.*/original)
        [[ "${#backups[@]}" == 1 && "$(cat "${backups[0]}")" == 'personal settings' ]]
        backup="${backups[0]}"
        main --plain -c symlink_warp <<< y > /dev/null
        backups=("$settings".backup.*/original)
        [[ "${#backups[@]}" == 1 ]]
        cp -a "$HOME" "$CHECK_TMP/$fixture_platform-linked"
        main --plain --dry-run -c uninstall <<< $'all\n\n' > "$CHECK_TMP/$fixture_platform-revert-preview"
        diff -r "$HOME" "$CHECK_TMP/$fixture_platform-linked"
        grep -q 'Restore Warp settings.toml' "$CHECK_TMP/$fixture_platform-revert-preview"
        grep -q 'Remove link Warp themes/houston.yaml' "$CHECK_TMP/$fixture_platform-revert-preview"
        main --plain -c uninstall <<< $'all\n\ny' > /dev/null
        [[ ! -L "$settings" && "$(cat "$settings")" == 'personal settings' ]]
        [[ -f "$backup" && "$(cat "$unrelated")" == 'personal theme' ]]
        for ((index=1; index<${#WARP_TARGETS[@]}; index++)); do [[ ! -e "${WARP_TARGETS[$index]}" && ! -L "${WARP_TARGETS[$index]}" ]]; done
        cksum "${WARP_SOURCES[@]}" > "$CHECK_TMP/$fixture_platform-source-after"
        cmp "$CHECK_TMP/$fixture_platform-source-before" "$CHECK_TMP/$fixture_platform-source-after"
    )
done
"${BASH}" "$SCRIPT_DIR/setup.sh" --help > "$CHECK_TMP/help"
grep -q 'symlink_warp' "$CHECK_TMP/help"
echo "Passed: Warp paths, XDG overrides, dry runs, cancellation, backups, repeat linking and revert (Bash $BASH_VERSION)."
