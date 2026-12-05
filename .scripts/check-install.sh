#!/bin/bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
source "$SCRIPT_DIR/isolate.sh"
export NVM_DIR="$HOME/.nvm"
source "$SCRIPT_DIR/setup.sh"
PLATFORM=arch
ui_init
# A failed Bun download leaves no partial binary on PATH.
(
    ui_download() { return 43; }
    if install_bun_binary; then exit 1; else [[ "$?" == 43 ]]; fi
    [[ ! -e "$HOME/.local/bin/bun" ]]
)
# The real dispatcher must report failure rather than announce completion.
(
    detect_platform() { PLATFORM=arch; }
    network_check() { NETWORK_STATE=online; }
    plan_tools() { TOOL_SELECTION_SET=true; TOOL_IDS=(go); TOOL_LABELS=(Go); TOOL_STATES=(missing); TOOL_CHOICES=(true); }
    begin_install_tracking() { :; }
    finish_install_tracking() { :; }
    package_installed() { return 0; }
    install_native_packages() { return 42; }
    if main --plain -c install_dependencies <<< y > "$CHECK_TMP/failed-main" 2>&1; then exit 1; else [[ "$?" == 42 ]]; fi
    grep -q 'Failed' "$CHECK_TMP/failed-main"
    ! grep -q 'Setup complete' "$CHECK_TMP/failed-main"
)
# A failed Xcode tools install stops before Homebrew's installer runs.
(
    TOOL_SELECTION_SET=false PLATFORM=macos
    install_xcode_command_line_tools() { return 46; }
    install_homebrew() { touch "$CHECK_TMP/bootstrap-continued"; }
    if install_dependencies; then exit 1; else [[ "$?" == 46 ]]; fi
    [[ ! -e "$CHECK_TMP/bootstrap-continued" ]]
)
# Resolving the default must not run Node or package-manager shims.
mkdir -p "$NVM_DIR/versions/node/v20.0.0/bin" "$NVM_DIR/versions/node/v24.0.0/bin"
printf 'nvm() { printf "v24.0.0\\n"; }\n' > "$NVM_DIR/nvm.sh"
for binary in node corepack yarn pnpm; do
    printf '#!/bin/sh\nexit 99\n' > "$NVM_DIR/versions/node/v20.0.0/bin/$binary"
    chmod +x "$NVM_DIR/versions/node/v20.0.0/bin/$binary"
    probe_tool_status "$binary"
    [[ "$TOOL_STATE" == missing ]]
    cp "$NVM_DIR/versions/node/v20.0.0/bin/$binary" "$NVM_DIR/versions/node/v24.0.0/bin/$binary"
    probe_tool_status "$binary"
    [[ "$TOOL_STATE" == installed ]]
done
# Every standalone installer names its actions in the shared final preview.
(
    detect_platform() { PLATFORM=arch; }
    network_check() { NETWORK_STATE=online; }
    probe_tool_status() { TOOL_STATE=missing; }
    for helper in install_nvm install_github_cli install_starship install_eza install_zsh_plugins install_hack_nerd_font; do
        main --plain --dry-run -c "$helper" <<< '' > "$CHECK_TMP/$helper"
        grep -q '^Tool actions$' "$CHECK_TMP/$helper"
        grep -Eq '^[[:space:]]*(Install|Enable / provision)' "$CHECK_TMP/$helper"
        ! grep -q 'Current Git settings' "$CHECK_TMP/$helper"
    done
    grep -q 'Node LTS' "$CHECK_TMP/install_nvm"
    grep -q 'Yarn stable and pnpm latest' "$CHECK_TMP/install_nvm"
)
echo "Passed: dispatcher failure, download cleanup, default-runtime availability and standalone previews (Bash $BASH_VERSION)."
