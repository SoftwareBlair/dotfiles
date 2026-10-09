#!/bin/bash

# Keep prompts usable in plain terminals and captured logs, without dependencies.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.zsh/colors.zsh"

ui_init() {
    UI_RESET='' UI_BOLD='' UI_ACCENT='' UI_MUTED='' UI_SUCCESS=''
    UI_HEADING='' UI_PROGRESS=''
    UI_STEP=0 UI_TOTAL=0
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" ]]; then
        UI_RESET="$Off"
        UI_BOLD="$Bold"
        # Explicit RGB colors keep the UI independent of the ANSI theme palette.
        UI_ACCENT="$Teal"
        UI_MUTED="$Gray"
        UI_SUCCESS="$Mint"
        UI_HEADING="$Purple"
        UI_PROGRESS="$Yellow"
    fi
}

ui_title() {
    printf '\n%b%b%s%b\n' "$UI_BOLD" "$UI_HEADING" "$1" "$UI_RESET"
    printf '%b%s%b\n\n' "$UI_MUTED" '----------------------------------------' "$UI_RESET"
}

ui_section() {
    UI_STEP=0 UI_TOTAL="${2:-0}"
    printf '\n%b%s%b\n' "$UI_HEADING" "$1" "$UI_RESET"
}

ui_step() {
    printf '\n  %bStep %s of %s%b' "$UI_PROGRESS" "$1" "$2" "$UI_RESET"
    if [[ -n "${3:-}" ]]; then printf '  %s' "$3"; fi
    printf '\n'
}

ui_item() {
    printf '  %b%s%b  %s\n' "$UI_BOLD" "$1" "$UI_RESET" "$2"
}

ui_value() {
    printf '  %b%s%b  %b%s%b\n' "$UI_BOLD" "$1" "$UI_RESET" "${3:-$UI_ACCENT}" "$2" "$UI_RESET"
}

ui_symlink() {
    printf '  %b%s%b -> %b%s%b\n' "$UI_ACCENT" "${1##*/}" "$UI_RESET" "$UI_SUCCESS" "$2" "$UI_RESET"
}

# Only print the question. Callers retain their existing input/default handling.
ui_ask() {
    if (( UI_TOTAL > 0 )); then
        UI_STEP=$((UI_STEP + 1))
        ui_step "$UI_STEP" "$UI_TOTAL"
    fi
    printf '\n  %b%s%b %b%s%b\n' "$UI_BOLD" "$1" "$UI_RESET" "$UI_MUTED" "${2:-}" "$UI_RESET"
    if [[ -n "${3:-}" ]]; then ui_item 'Yes' "$3"; fi
    if [[ -n "${4:-}" ]]; then ui_item 'No' "$4"; fi
    printf '  > '
}

ui_done() {
    printf '\n%b%s%b\n' "$UI_SUCCESS" "$1" "$UI_RESET"
}

ui_summary() {
    printf '\n  %b%b%s summary%b\n' "$UI_BOLD" "$UI_HEADING" "$1" "$UI_RESET"
}

# A numbered choice is shared by the wizard and standalone link helper.
ui_link_choice() {
    local choice
    if (( UI_TOTAL > 0 )); then
        UI_STEP=$((UI_STEP + 1))
        ui_step "$UI_STEP" "$UI_TOTAL"
    fi
    printf '\n  %bHow should existing configuration be handled?%b %b[1/2/3] default: 1%b\n' "$UI_BOLD" "$UI_RESET" "$UI_MUTED" "$UI_RESET"
    ui_item '1)' 'Save a backup, then link this configuration'
    ui_item '2)' 'Skip a backup and overwrite current configuration'
    ui_item '3)' 'Keep existing configuration'
    printf '  > '
    while read -r choice; do
        case "$choice" in
            ''|1) LINK_CHOICE=replace; return 0 ;;
            2) LINK_CHOICE=overwrite; return 0 ;;
            3) LINK_CHOICE=keep; return 0 ;;
            *) printf '  Enter 1, 2 or 3: ' ;;
        esac
    done
    return 1
}

ui_link_action() {
    local label
    case "$1" in
        replace) label='Backup then link' ;;
        overwrite) label='Overwrite without backup' ;;
        keep)
            if [[ ! -L "$2" || "$(readlink "$2")" != "$3" ]]; then
                ui_value 'Keep unchanged' "$2"
                return
            fi
            label='Keep link' ;;
        create) label='Create link' ;;
    esac
    printf '  %b%s%b' "$UI_BOLD" "$label" "$UI_RESET"
    ui_symlink "$2" "$3"
}

# Animate only noninteractive downloads. Sudo and package-manager prompts stay
# in the foreground. Captured logs never contain animation control characters.
ui_download() (
    local label="$1" status=0 log spinner
    shift
    if [[ ! -t 1 || "${TERM:-dumb}" == dumb || -n "${NO_COLOR:-}" ]]; then
        ui_item 'Installing' "$label"
        "$@"
        return
    fi
    log="$(mktemp)"
    spinner=''
    trap 'if [[ -n "$spinner" ]]; then kill "$spinner" 2>/dev/null || :; wait "$spinner" 2>/dev/null || :; fi; rm -f "$log"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    (
        while :; do
            for frame in '|' '/' '-' '\'; do
                printf '\r  %b%s%b %s' "$UI_ACCENT" "$frame" "$UI_RESET" "$label"
                sleep 0.15
            done
        done
    ) &
    spinner=$!
    "$@" > "$log" 2>&1 || status=$?
    kill "$spinner" 2>/dev/null || :
    wait "$spinner" 2>/dev/null || :
    spinner=''
    printf '\r\033[2K'
    if (( status == 0 )); then ui_item 'Downloaded / installed' "$label"
    else ui_item 'Failed' "$label"; fi
    cat "$log"
    return "$status"
)

ui_init
