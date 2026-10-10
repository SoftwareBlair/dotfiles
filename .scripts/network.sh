#!/usr/bin/env bash

# HTTPS checks include DNS and TLS. Neither success nor failure proves that every
# package source is reachable; installers still report their own errors.
network_probe() {
    NETWORK_STATE=unavailable
    command -v curl >/dev/null || return 0
    NETWORK_STATE=offline
    local endpoint
    for endpoint in https://github.com https://registry.npmjs.org; do
        if curl -fsSI --connect-timeout 2 --max-time 4 "$endpoint" >/dev/null 2>&1; then
            NETWORK_STATE=online
            return 0
        fi
    done
}

network_check() {
    local choice
    ui_section 'Network connection'
    while :; do
        ui_value 'Check' 'Testing HTTPS access (DNS and TLS); no changes are made.' "$UI_PROGRESS"
        network_probe
        case "$NETWORK_STATE" in
            online) ui_value 'Connection' 'HTTPS access available.' "$UI_SUCCESS"; return 0 ;;
            unavailable)
                ui_value 'Connection' 'Network check unavailable: curl is not installed.' "$UI_PROGRESS"
                ui_item 'Continue' 'Package managers can install missing prerequisites; download errors will be reported.'
                return 0 ;;
            offline)
                ui_value 'Connection' 'Could not reach the HTTPS check sites.' "$UI_PROGRESS"
                ui_item 'Note' 'The connection, DNS, certificates, proxy or these sites may be unavailable.' ;;
        esac
        printf '\n  1) Retry\n  2) Continue offline (configuration only; no tool installation)\n  3) Cancel\n'
        printf '  > '
        read -r choice || return 1
        case "$choice" in
            1) ;;
            2)
                ui_value 'Offline mode' 'Tool selection, installation and online update checks are skipped.' "$UI_PROGRESS"
                return 0 ;;
            3|'') return 1 ;;
            *) printf '  Choose a listed number.\n' ;;
        esac
    done
}

