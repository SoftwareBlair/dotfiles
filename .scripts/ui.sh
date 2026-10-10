#!/bin/bash

# Keep prompts usable in plain terminals and captured logs, without dependencies.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.zsh/colors.zsh"

ui_init() {
    UI_RESET='' UI_BOLD='' UI_ACCENT='' UI_MUTED='' UI_SUCCESS=''
    UI_HEADING='' UI_PROGRESS='' UI_MISSING=''
    UI_STEP=0 UI_TOTAL=0
    UI_SCAN_BAR_ACTIVE=false
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" ]]; then
        UI_RESET="$Off"
        UI_BOLD="$Bold"
        # Explicit RGB colors keep the UI independent of the ANSI theme palette.
        UI_ACCENT="$Teal"
        UI_MUTED="$Gray"
        UI_SUCCESS="$Mint"
        UI_HEADING="$Purple"
        UI_PROGRESS="$Yellow"
        UI_MISSING="$Red"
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
    printf '  %b%-*s%b  %s\n' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$1" "$UI_RESET" "$2"
}

ui_value() {
    printf '  %b%-*s%b  %b%s%b\n' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$1" "$UI_RESET" "${3:-$UI_ACCENT}" "$2" "$UI_RESET"
}

ui_columns() {
    local label
    for label in "$@"; do
        if (( ${#label} > ${UI_LABEL_WIDTH:-0} )); then UI_LABEL_WIDTH="${#label}"; fi
    done
}

ui_symlink_columns() {
    local path name
    for path in "$@"; do
        name="${path##*/}"
        if (( ${#name} > ${UI_LINK_NAME_WIDTH:-0} )); then UI_LINK_NAME_WIDTH="${#name}"; fi
    done
}

ui_scan_clear() {
    if [[ "${UI_SCAN_BAR_ACTIVE:-false}" == true ]]; then
        printf '\r\033[2K'
        UI_SCAN_BAR_ACTIVE=false
    fi
}

# Update one bar while collecting results; logs get only the completed bar.
ui_scan_progress() {
    local completed="$1" total="$2" filled index trail='' remaining='' marker='' interactive=false cells=60 terminal_size columns
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" ]]; then interactive=true; fi
    if [[ "$interactive" != true && "$completed" -lt "$total" ]]; then return 0; fi
    if [[ "$interactive" == true ]]; then
        terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
        columns="${terminal_size##* }"
        [[ "$columns" =~ ^[0-9]+$ && "$columns" -gt 0 ]] || columns="${COLUMNS:-80}"
        if [[ "$columns" =~ ^[0-9]+$ ]] && (( columns > 10 && columns < cells+10 )); then cells=$((columns-10)); fi
    fi
    filled=$((completed*cells/total))
    for ((index=0; index<cells; index++)); do
        if (( index < filled )); then trail+='='
        elif (( index == filled )); then
            # A tiny ASCII chomper follows the dotted trail, opening and closing.
            if (( completed % 2 == 0 )); then marker=C; else marker=c; fi
        else remaining+='.'; fi
    done
    ui_scan_clear
    printf '  %b[%s%b%s%b%s%b] %3s%%%b' "$UI_PROGRESS" "$trail" "$UI_SUCCESS" "$marker" "$UI_MUTED" "$remaining" "$UI_PROGRESS" "$((completed*100/total))" "$UI_RESET"
    if (( completed == total )); then printf '\n'
    else UI_SCAN_BAR_ACTIVE=true; fi
}

ui_tool_result() {
    ui_scan_clear
    printf '  %b%-*s%b  ' "$UI_ACCENT" "${UI_TOOL_NAME_WIDTH:-0}" "$1" "$UI_RESET"
    if (( ${UI_TOOL_VERSION_WIDTH:-0} > 0 )); then
        printf '%b%-*s%b  ' "$UI_MUTED" "$UI_TOOL_VERSION_WIDTH" "${4:-}" "$UI_RESET"
    fi
    printf '%b%s%b\n' "$3" "$2" "$UI_RESET"
}

ui_installation_color() {
    case "$1" in
        current) printf '%s' "$UI_SUCCESS" ;;
        update) printf '%s' "$UI_PROGRESS" ;;
        missing) printf '%s' "$UI_MISSING" ;;
        *) printf '%s' "$UI_MUTED" ;;
    esac
}

ui_tool_columns() {
    local index label
    UI_TOOL_NAME_WIDTH=0 UI_TOOL_VERSION_WIDTH=0
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        [[ "${TOOL_STATES[$index]}" != current ]] || continue
        label="${TOOL_LABELS[$index]}"
        # Reserve dependency-marker space so toggling does not shift columns.
        case "${TOOL_IDS[$index]}" in node|corepack) label="$label [dependency]" ;; esac
        if (( ${#label} > UI_TOOL_NAME_WIDTH )); then UI_TOOL_NAME_WIDTH="${#label}"; fi
        if (( ${#TOOL_VERSIONS[$index]} > UI_TOOL_VERSION_WIDTH )); then UI_TOOL_VERSION_WIDTH="${#TOOL_VERSIONS[$index]}"; fi
    done
}

# Both selection modes use the same columns; plain rendering measures wrapped rows.
ui_tool_body() {
    local index="$1" label="${TOOL_LABELS[$1]}" style='' reset='' muted='' state_style=''
    if [[ "${2:-}" != plain ]]; then
        style="$UI_ACCENT" reset="$UI_RESET" muted="$UI_MUTED"
        state_style="$(ui_installation_color "${TOOL_STATES[$index]}")"
    fi
    if tool_dependency "${TOOL_IDS[$index]}"; then
        label="$label [dependency]"
        [[ "${2:-}" == plain ]] || style="$UI_SUCCESS"
    fi
    printf '%b%-*s%b  ' "$style" "$UI_TOOL_NAME_WIDTH" "$label" "$reset"
    if (( UI_TOOL_VERSION_WIDTH > 0 )); then
        printf '%b%-*s%b  ' "$muted" "$UI_TOOL_VERSION_WIDTH" "${TOOL_VERSIONS[$index]}" "$reset"
    fi
    printf '%b%s%b' "$state_style" "$(tool_status_text "$index")" "$reset"
}

ui_tool_option() {
    local number_width="${#TOOL_SELECTABLE_INDICES[@]}"
    printf '  %b%*s) [%s]%b  ' "$UI_BOLD" "${#number_width}" "$3" "$2" "$UI_RESET"
    ui_tool_body "$1"
    printf '\n'
}

ui_symlink() {
    printf '  %b%-*s%b -> %b%s%b\n' "$UI_ACCENT" "${UI_LINK_NAME_WIDTH:-0}" "${1##*/}" "$UI_RESET" "$UI_SUCCESS" "$2" "$UI_RESET"
}

# Read single keys without changing terminal settings outside each read call.
ui_tool_selector() {
    [[ -t 0 && -t 1 && "${TERM:-dumb}" != dumb ]] || return 1
    local cursor=0 index option key prefix direction mark pointer rendered=false start=0 visible rows=0 width terminal_size line footer
    local TOOL_SELECTABLE_INDICES=()
    tool_selection_indices
    local UI_TOOL_NAME_WIDTH=0 UI_TOOL_VERSION_WIDTH=0
    ui_tool_columns
    terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
    width="${terminal_size##* }"
    [[ -n "$width" && "$width" != 0 ]] || width="${COLUMNS:-80}"
    [[ "$width" =~ ^[0-9]+$ ]] && (( width > 16 )) || width=80
    local count="${#TOOL_SELECTABLE_INDICES[@]}"
    (( count > 0 )) || return 0
    printf '\n'
    ui_item 'Navigate' 'Up/Down: move | Space: select/deselect | Enter: continue'
    ui_item 'Shortcuts' 'a: select all | n: clear optional tools | q: cancel'
    printf '\n'
    visible="$count"
    (( visible <= 5 )) || visible=5
    while :; do
        if (( cursor < start )); then start="$cursor"; fi
        if (( cursor >= start+visible )); then start=$((cursor-visible+1)); fi
        if [[ "$rendered" == true ]]; then printf '\033[%sA\r\033[J' "$rows"; fi
        rows=0
        for ((option=start; option<start+visible; option++)); do
            index="${TOOL_SELECTABLE_INDICES[$option]}"
            mark=' ' pointer=' '
            [[ "${TOOL_CHOICES[$index]}" != true ]] || mark=x
            [[ "$option" != "$cursor" ]] || pointer='>'
            line="  $pointer [$mark] $(ui_tool_body "$index" plain)"
            printf '  %b%s%b [%s] ' "$UI_PROGRESS" "$pointer" "$UI_RESET" "$mark"
            ui_tool_body "$index"
            printf '\n'
            # Count terminal rows, including wrapping, so redraws clear the whole list.
            rows=$((rows+(${#line}+width-1)/width))
        done
        footer="  Tool $((cursor+1)) of $count (Up/Down scrolls)"
        printf '%s\n' "$footer"
        rows=$((rows+(${#footer}+width-1)/width))
        rendered=true
        IFS= read -r -s -n 1 key || return 1
        case "$key" in
            '') return 0 ;;
            ' ')
                toggle_tool "${TOOL_SELECTABLE_INDICES[$cursor]}" ;;
            a|n)
                if [[ "$key" == a ]]; then select_all_tools all; else select_all_tools none; fi ;;
            q) return 1 ;;
            $'\033')
                IFS= read -r -s -n 1 -t 0.1 prefix || continue
                [[ "$prefix" == '[' || "$prefix" == O ]] || continue
                IFS= read -r -s -n 1 -t 0.1 direction || continue
                case "$direction" in
                    A) cursor=$(((cursor+count-1)%count)) ;;
                    B) cursor=$(((cursor+1)%count)) ;;
                esac ;;
        esac
    done
}

# Shared checkbox controls for configuration choices. Callers own the arrays.
ui_multiselect() {
    local count="${#UI_SELECT_LABELS[@]}" cursor=0 index label_width=0 mark pointer key prefix direction
    local rows=0 rendered=false interactive=false terminal_size width line answer token valid
    local tokens=()
    for line in "${UI_SELECT_LABELS[@]}"; do
        if (( ${#line} > label_width )); then label_width="${#line}"; fi
    done
    if [[ -t 0 && -t 1 && "${TERM:-dumb}" != dumb ]]; then interactive=true; fi
    terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
    width="${terminal_size##* }"
    [[ "$width" =~ ^[0-9]+$ && "$width" -gt 16 ]] || width=80
    if [[ "$interactive" == true ]]; then
        ui_item 'Navigate' 'Up/Down: move | Space: select/deselect | Enter: continue'
        ui_item 'Shortcuts' 'a: select all | n: clear selections | q: cancel'
    else
        ui_item 'Navigate' 'Numbers toggle settings; all selects all; none clears; Enter continues; q cancels.'
    fi
    printf '\n'
    while :; do
        if [[ "$rendered" == true ]]; then printf '\033[%sA\r\033[J' "$rows"; fi
        rows=0
        for ((index=0; index<count; index++)); do
            mark=' ' pointer=' '
            [[ "${UI_SELECT_CHOICES[$index]}" != true ]] || mark=x
            if [[ "$interactive" == true ]]; then
                [[ "$cursor" != "$index" ]] || pointer='>'
                printf -v prefix '  %s [%s] ' "$pointer" "$mark"
            else
                printf -v prefix '  %s) [%s] ' "$((index+1))" "$mark"
            fi
            printf -v line '%s%-*s  %s' "$prefix" "$label_width" "${UI_SELECT_LABELS[$index]}" "${UI_SELECT_DETAILS[$index]}"
            printf '%b%s%b%b%-*s%b  %b%s%b\n' "$UI_PROGRESS" "$prefix" "$UI_RESET" "$UI_ACCENT" "$label_width" "${UI_SELECT_LABELS[$index]}" "$UI_RESET" "$UI_MUTED" "${UI_SELECT_DETAILS[$index]}" "$UI_RESET"
            rows=$((rows+(${#line}+width-1)/width))
        done
        if [[ "$interactive" == true ]]; then
            rendered=true
            IFS= read -r -s -n 1 key || return 1
            case "$key" in
                '') return 0 ;;
                ' ') if [[ "${UI_SELECT_CHOICES[$cursor]}" == true ]]; then UI_SELECT_CHOICES[$cursor]=false; else UI_SELECT_CHOICES[$cursor]=true; fi ;;
                a|n) for ((index=0; index<count; index++)); do
                    if [[ "$key" == a ]]; then UI_SELECT_CHOICES[$index]=true; else UI_SELECT_CHOICES[$index]=false; fi
                done ;;
                q) return 1 ;;
                $'\033')
                    IFS= read -r -s -n 1 -t 0.1 prefix || continue
                    [[ "$prefix" == '[' || "$prefix" == O ]] || continue
                    IFS= read -r -s -n 1 -t 0.1 direction || continue
                    case "$direction" in A) cursor=$(((cursor+count-1)%count)) ;; B) cursor=$(((cursor+1)%count)) ;; esac ;;
            esac
        else
            printf '  > '
            read -r answer || return 1
            case "$answer" in
                '') return 0 ;;
                q) return 1 ;;
                all|none) for ((index=0; index<count; index++)); do
                    if [[ "$answer" == all ]]; then UI_SELECT_CHOICES[$index]=true; else UI_SELECT_CHOICES[$index]=false; fi
                done ;;
                *)
                    answer="${answer//,/ }"
                    read -r -a tokens <<< "$answer"
                    valid=true
                    [[ "${#tokens[@]}" -gt 0 ]] || valid=false
                    for token in "${tokens[@]}"; do
                        if [[ ! "$token" =~ ^[1-9][0-9]*$ || "${#token}" -gt 2 ]] || (( token > count )); then valid=false; fi
                    done
                    if [[ "$valid" != true ]]; then printf '  Enter listed numbers, all, none, or Enter.\n'; continue; fi
                    for token in "${tokens[@]}"; do
                        index=$((token-1))
                        if [[ "${UI_SELECT_CHOICES[$index]}" == true ]]; then UI_SELECT_CHOICES[$index]=false; else UI_SELECT_CHOICES[$index]=true; fi
                    done ;;
            esac
        fi
    done
}

# Only print the question. Callers retain their existing input/default handling.
ui_ask() {
    local UI_LABEL_WIDTH=3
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


# A numbered choice is shared by the wizard and standalone link helper.
ui_link_choice() {
    local UI_LABEL_WIDTH=2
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
    printf '  %b%-*s%b' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$label" "$UI_RESET"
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
