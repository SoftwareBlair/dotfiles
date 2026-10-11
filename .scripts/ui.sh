#!/bin/bash

# Keep prompts usable in plain terminals and captured logs, without dependencies.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.zsh/colors.zsh"

ui_init() {
    UI_RESET='' UI_BOLD='' UI_ACCENT='' UI_MUTED='' UI_SUCCESS=''
    UI_HEADING='' UI_PROGRESS='' UI_MISSING=''
    UI_STEP=0 UI_TOTAL=0
    UI_CANCELED=false
    UI_SCAN_BAR_ACTIVE=false
    UI_SCAN_SECTION=false UI_SCAN_SECTION_ACTIVE=false UI_SCAN_ROWS=0
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" && "${UI_PLAIN:-false}" != true ]]; then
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

# Measure prompt content and wrapped rows to align the bar without erasing text.
ui_scan_track() {
    [[ "${UI_SCAN_SECTION_ACTIVE:-false}" == true ]] || return 0
    local text="$1" line
    while :; do
        line="${text%%$'\n'*}"
        if (( ${#line} > UI_SCAN_CONTENT_WIDTH )); then UI_SCAN_CONTENT_WIDTH="${#line}"; fi
        (( UI_SCAN_CONTENT_WIDTH < UI_SCAN_COLUMNS )) || UI_SCAN_CONTENT_WIDTH=$((UI_SCAN_COLUMNS-1))
        UI_SCAN_ROWS=$((UI_SCAN_ROWS+(${#line}+UI_SCAN_COLUMNS-1)/UI_SCAN_COLUMNS))
        [[ -n "$line" ]] || UI_SCAN_ROWS=$((UI_SCAN_ROWS+1))
        [[ "$text" == *$'\n'* ]] || break
        text="${text#*$'\n'}"
    done
    ui_scan_progress "$UI_SCAN_COMPLETED" "$UI_SCAN_TOTAL"
}

ui_scan_blank() {
    printf '\n'
    ui_scan_track ''
}

ui_item() {
    printf '  %b%-*s%b  %s\n' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$1" "$UI_RESET" "$2"
    local line
    printf -v line '  %-*s  %s' "${UI_LABEL_WIDTH:-0}" "$1" "$2"
    ui_scan_track "$line"
}

ui_value() {
    printf '  %b%-*s%b  %b%s%b\n' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$1" "$UI_RESET" "${3:-$UI_ACCENT}" "$2" "$UI_RESET"
    local line
    printf -v line '  %-*s  %s' "${UI_LABEL_WIDTH:-0}" "$1" "$2"
    ui_scan_track "$line"
}

# Git-style configuration previews use the shared palette and escaped strings.
ui_config_section() { printf '  %b[%s]%b\n' "$UI_HEADING" "$1" "$UI_RESET"; }
ui_config_comment() { printf '    %b# %s%b\n' "$UI_MUTED" "$1" "$UI_RESET"; }
ui_config_setting() {
    local value="$2"
    case "$value" in
        true|false) ;;
        *)
            value="${value//\\/\\\\}"
            value="${value//\"/\\\"}"
            value="${value//$'\n'/\\n}"
            value="${value//$'\t'/\\t}"
            value="\"$value\"" ;;
    esac
    printf '    %b%-*s%b = %b%s%b\n' "$UI_BOLD" "${UI_CONFIG_KEY_WIDTH:-0}" "$1" "$UI_RESET" "$UI_ACCENT" "$value" "$UI_RESET"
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

# Section bars stay on their title line; plain output uses static headings.
ui_scan_section() {
    local terminal_size
    UI_SCAN_TITLE="$1" UI_SCAN_ROWS=0 UI_SCAN_SECTION_ACTIVE=false
    UI_SCAN_COMPLETED=0 UI_SCAN_TOTAL="$2"
    UI_STEP=0 UI_TOTAL=0
    UI_SCAN_SECTION=true
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" && "${UI_PLAIN:-false}" != true ]]; then
        terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
        UI_SCAN_COLUMNS="${terminal_size##* }"
        [[ "$UI_SCAN_COLUMNS" =~ ^[0-9]+$ && "$UI_SCAN_COLUMNS" -gt 16 ]] || UI_SCAN_COLUMNS=80
        # Leave room for the bar and percentage, even on a small terminal.
        UI_SCAN_TITLE="${UI_SCAN_TITLE:0:$((UI_SCAN_COLUMNS-13))}"
        UI_SCAN_CONTENT_WIDTH=$(( ${#UI_SCAN_TITLE}+12 ))
        printf '\n'
        UI_SCAN_SECTION_ACTIVE=true
        ui_scan_bar 0 "$2" "$UI_SCAN_TITLE" "$((UI_SCAN_CONTENT_WIDTH+1))"
        printf '\n'
    else
        ui_section "$1"
    fi
}

ui_scan_bar() {
    local completed="$1" total="$2" title="${3:-}" columns="${4:-80}"
    local filled index gap trail='' remaining='' marker='' cells=60
    if [[ -n "$title" ]]; then
        cells=$((columns-${#title}-10))
    else
        cells=$((columns-10))
    fi
    (( cells <= 60 )) || cells=60
    (( cells > 0 )) || cells=1
    if [[ -n "$title" ]]; then
        gap=$((columns-${#title}-cells-8))
        printf '%b%s%b%*s' "$UI_HEADING" "$title" "$UI_RESET" "$gap" ''
    else
        printf '  '
    fi
    filled=$((completed*cells/total))
    for ((index=0; index<cells; index++)); do
        if (( index < filled )); then trail+='='
        elif (( index == filled )); then
            if (( completed % 2 == 0 )); then marker=C; else marker=c; fi
        else remaining+='.'; fi
    done
    printf '%b[%s%b%s%b%s%b] %3s%%%b' "$UI_PROGRESS" "$trail" "$UI_SUCCESS" "$marker" "$UI_MUTED" "$remaining" "$UI_PROGRESS" "$((completed*100/total))" "$UI_RESET"
}

ui_scan_progress() {
    local completed="$1" total="$2" terminal_size columns=80
    if [[ "${UI_SCAN_SECTION:-false}" == true ]]; then
        if [[ "${UI_SCAN_SECTION_ACTIVE:-false}" == true ]]; then
            printf '\033[%sA\r\033[2K' "$((UI_SCAN_ROWS+1))"
            UI_SCAN_COMPLETED="$completed"
            ui_scan_bar "$completed" "$total" "$UI_SCAN_TITLE" "$((UI_SCAN_CONTENT_WIDTH+1))"
            printf '\n'
            if (( UI_SCAN_ROWS > 0 )); then printf '\033[%sB' "$UI_SCAN_ROWS"; fi
        fi
        if (( completed == total )); then
            UI_SCAN_SECTION_ACTIVE=false UI_SCAN_SECTION=false
        fi
        return 0
    fi
    # Standalone bars are also usable by callers without a section heading.
    if [[ -t 1 && "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" && "${UI_PLAIN:-false}" != true ]]; then
        terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
        columns="${terminal_size##* }"
        [[ "$columns" =~ ^[0-9]+$ && "$columns" -gt 10 ]] || columns=80
    elif (( completed < total )); then return 0; fi
    ui_scan_clear
    ui_scan_bar "$completed" "$total" '' "$columns"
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

ui_symlink() {
    printf '  %b%-*s%b -> %b%s%b\n' "$UI_ACCENT" "${UI_LINK_NAME_WIDTH:-0}" "${1##*/}" "$UI_RESET" "$UI_SUCCESS" "$2" "$UI_RESET"
}

# Rendering and selection policy stay with each caller; input is shared.
ui_tool_selection_group() { tool_group "${TOOL_IDS[${TOOL_SELECTABLE_INDICES[$1]}]}"; }
ui_tool_selection_body() { ui_tool_body "${TOOL_SELECTABLE_INDICES[$1]}" "${2:-}"; }
ui_tool_selection_selected() { [[ "${TOOL_CHOICES[${TOOL_SELECTABLE_INDICES[$1]}]}" == true ]]; }
ui_tool_selection_toggle() { toggle_tool "${TOOL_SELECTABLE_INDICES[$1]}"; }

ui_tool_selector() {
    local TOOL_SELECTABLE_INDICES=()
    local UI_TOOL_NAME_WIDTH=0 UI_TOOL_VERSION_WIDTH=0
    local UI_SELECT_GROUP_CALLBACK=ui_tool_selection_group UI_SELECT_PRESETS=true
    tool_selection_indices
    ui_tool_columns
    ui_item 'Presets' 'b: terminal tools | d: terminal tools + Go, Python and Node. Individual choices remain editable.'
    ui_select_engine "${#TOOL_SELECTABLE_INDICES[@]}" ui_tool_selection_body \
        ui_tool_selection_selected ui_tool_selection_toggle select_all_tools Tool true
}

ui_config_selection_body() {
    local accent='' muted='' reset=''
    if [[ "${2:-}" != plain ]]; then accent="$UI_ACCENT" muted="$UI_MUTED" reset="$UI_RESET"; fi
    printf '%b%-*s%b  %b%s%b' "$accent" "$UI_SELECT_LABEL_WIDTH" "${UI_SELECT_LABELS[$1]}" "$reset" "$muted" "${UI_SELECT_DETAILS[$1]}" "$reset"
}
ui_config_selection_selected() { [[ "${UI_SELECT_CHOICES[$1]}" == true ]]; }
ui_config_selection_toggle() {
    if ui_config_selection_selected "$1"; then UI_SELECT_CHOICES[$1]=false; else UI_SELECT_CHOICES[$1]=true; fi
}
ui_config_selection_all() {
    local index
    for ((index=0; index<${#UI_SELECT_CHOICES[@]}; index++)); do
        if [[ "$1" == all ]]; then UI_SELECT_CHOICES[$index]=true; else UI_SELECT_CHOICES[$index]=false; fi
    done
}
ui_multiselect() {
    local UI_SELECT_LABEL_WIDTH=0 label
    for label in ${UI_SELECT_LABELS[@]+"${UI_SELECT_LABELS[@]}"}; do
        if (( ${#label} > UI_SELECT_LABEL_WIDTH )); then UI_SELECT_LABEL_WIDTH="${#label}"; fi
    done
    ui_select_engine "${#UI_SELECT_LABELS[@]}" ui_config_selection_body \
        ui_config_selection_selected ui_config_selection_toggle ui_config_selection_all Setting false
}

# Callback names are internal functions, never commands taken from user input.
ui_select_engine() {
    local count="$1" body="$2" selected="$3" toggle="$4" select_all="$5" noun="$6" footer_enabled="$7"
    local cursor=0 index option key prefix direction mark pointer start=0 visible rows=0 width terminal_size line footer selection_count
    local rendered=false interactive=false answer token valid number_width="${#1}" group previous_group
    local tokens=()
    local key_timeout=0.1
    # Bash 3.2 accepts only whole seconds for read's timeout.
    if (( BASH_VERSINFO[0] < 4 )); then key_timeout=1; fi
    (( count > 0 )) || return 0
    if [[ -t 0 && -t 1 && "${TERM:-dumb}" != dumb && "${UI_PLAIN:-false}" != true ]]; then interactive=true; fi
    terminal_size="$(stty size 2>/dev/null)" || terminal_size=''
    width="${terminal_size##* }"
    [[ "$width" =~ ^[0-9]+$ && "$width" -gt 16 ]] || width="${COLUMNS:-80}"
    [[ "$width" =~ ^[0-9]+$ && "$width" -gt 16 ]] || width=80
    if [[ "$interactive" == true ]]; then
        ui_item 'Navigate' 'Up/Down: move | Space: select/deselect | Enter: continue'
        ui_item 'Shortcuts' 'a: select all | n: clear selections | q: cancel'
    else
        ui_item 'Navigate' 'Numbers toggle selections; all selects all; none clears; Enter continues; q cancels.'
    fi
    printf '\n'
    visible="$count"
    if [[ "$interactive" == true ]] && (( visible > 5 )); then visible=5; fi
    while :; do
        if (( cursor < start )); then start="$cursor"; fi
        if (( cursor >= start+visible )); then start=$((cursor-visible+1)); fi
        if [[ "$rendered" == true ]]; then printf '\033[%sA\r\033[J' "$rows"; fi
        rows=0
        previous_group=''
        for ((option=start; option<start+visible; option++)); do
            if [[ -n "${UI_SELECT_GROUP_CALLBACK:-}" ]]; then
                group="$("$UI_SELECT_GROUP_CALLBACK" "$option")"
                if [[ "$group" != "$previous_group" ]]; then
                    printf '  %b%s%b\n' "$UI_HEADING" "$group" "$UI_RESET"
                    rows=$((rows+(${#group}+2+width-1)/width))
                    previous_group="$group"
                fi
            fi
            mark=' ' pointer=' '
            if "$selected" "$option"; then mark=x; fi
            if [[ "$interactive" == true ]]; then
                [[ "$cursor" != "$option" ]] || pointer='>'
                printf -v prefix '  %s [%s] ' "$pointer" "$mark"
            else
                printf -v prefix '  %*s) [%s] ' "$number_width" "$((option+1))" "$mark"
            fi
            line="$prefix$("$body" "$option" plain)"
            printf '%b%s%b' "$UI_PROGRESS" "$prefix" "$UI_RESET"
            "$body" "$option"
            printf '\n'
            rows=$((rows+(${#line}+width-1)/width))
        done
        selection_count=0
        for ((option=0; option<count; option++)); do
            if "$selected" "$option"; then selection_count=$((selection_count+1)); fi
        done
        footer="  $selection_count of $count selected"
        printf '%b%s%b\n' "$UI_ACCENT" "$footer" "$UI_RESET"
        rows=$((rows+(${#footer}+width-1)/width))
        if [[ "$interactive" == true ]]; then
            if [[ "$footer_enabled" == true ]]; then
                footer="  $noun $((cursor+1)) of $count (Up/Down scrolls)"
                printf '%s\n' "$footer"
                rows=$((rows+(${#footer}+width-1)/width))
            fi
            rendered=true
            IFS= read -r -s -n 1 key || { UI_CANCELED=true; return 1; }
            case "$key" in
                '') return 0 ;;
                ' ') "$toggle" "$cursor" ;;
                b|d) if [[ "${UI_SELECT_PRESETS:-false}" == true ]]; then
                    if [[ "$key" == b ]]; then select_tool_preset terminal; else select_tool_preset developer; fi
                fi ;;
                r|l) if [[ "${UI_SELECT_ACTION_PRESETS:-false}" == true ]]; then
                    if [[ "$key" == r ]]; then "$select_all" restore; else "$select_all" remove; fi
                fi ;;
                a|n) if [[ "$key" == a ]]; then "$select_all" all; else "$select_all" none; fi ;;
                q) UI_CANCELED=true; return 1 ;;
                $'\033')
                    IFS= read -r -s -n 1 -t "$key_timeout" prefix || continue
                    [[ "$prefix" == '[' || "$prefix" == O ]] || continue
                    IFS= read -r -s -n 1 -t "$key_timeout" direction || continue
                    case "$direction" in A) cursor=$(((cursor+count-1)%count)) ;; B) cursor=$(((cursor+1)%count)) ;; esac ;;
            esac
        else
            printf '  > '
            read -r answer || { UI_CANCELED=true; return 1; }
            case "$answer" in
                '') return 0 ;;
                q) UI_CANCELED=true; return 1 ;;
                all|none) "$select_all" "$answer" ;;
                r|l)
                    if [[ "${UI_SELECT_ACTION_PRESETS:-false}" == true ]]; then
                        if [[ "$answer" == r ]]; then "$select_all" restore; else "$select_all" remove; fi
                    else printf '  Enter listed numbers, all, none, or Enter.\n'; fi ;;
                b|d)
                    if [[ "${UI_SELECT_PRESETS:-false}" == true ]]; then
                        if [[ "$answer" == b ]]; then select_tool_preset terminal; else select_tool_preset developer; fi
                    else printf '  Enter listed numbers, all, none, or Enter.\n'; fi ;;
                *)
                    answer="${answer//,/ }"
                    read -r -a tokens <<< "$answer"
                    valid=true
                    [[ "${#tokens[@]}" -gt 0 ]] || valid=false
                    for token in ${tokens[@]+"${tokens[@]}"}; do
                        if [[ ! "$token" =~ ^[1-9][0-9]*$ || "${#token}" -gt 2 ]] || (( token > count )); then valid=false; fi
                    done
                    if [[ "$valid" != true ]]; then printf '  Enter listed numbers, all, none, or Enter.\n'; continue; fi
                    for token in ${tokens[@]+"${tokens[@]}"}; do "$toggle" "$((token-1))"; done ;;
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

# Input helpers preserve answers while retrying; EOF is an explicit cancellation.
ui_read_plan_value() {
    local variable="$1" label="$2" answer=''
    if [[ "${REVIEW_EDITING:-false}" != true || -z "${!variable:-}" ]]; then
        ui_read_required "$variable" "$label"
        return $?
    fi
    ui_value 'Current value' "${!variable}"
    printf '  Enter a replacement, or press Enter to keep it.\n  > '
    read -r answer || { UI_CANCELED=true; return 1; }
    [[ -n "$answer" ]] || return 0
    if [[ "$answer" != *[![:space:]]* ]]; then
        printf '  %s cannot be blank.\n' "$label"
        ui_read_required "$variable" "$label"
    else printf -v "$variable" '%s' "$answer"; fi
}

ui_read_boolean() {
    local variable="$1" default="$2" answer
    while IFS= read -r answer; do
        case "$answer" in
            '') printf -v "$variable" '%s' "$default"; return 0 ;;
            y|Y) printf -v "$variable" '%s' true; return 0 ;;
            n|N) printf -v "$variable" '%s' false; return 0 ;;
            *) printf '  Enter y or n: ' ;;
        esac
    done
    UI_CANCELED=true
    return 1
}

ui_read_required() {
    local variable="$1" label="$2" answer
    while IFS= read -r answer; do
        if [[ "$answer" == *[![:space:]]* ]]; then
            printf -v "$variable" '%s' "$answer"
            return 0
        fi
        printf '  %s is required. Try again: ' "$label"
    done
    UI_CANCELED=true
    return 1
}

ui_done() {
    printf '\n%b%s%b\n' "$UI_SUCCESS" "$1" "$UI_RESET"
}


# A numbered choice is shared by the wizard and standalone link helper.
ui_link_choice() {
    local UI_LABEL_WIDTH=2
    local choice default=1
    if [[ "${REVIEW_EDITING:-false}" == true ]]; then
        case "${LINK_CHOICE:-replace}" in overwrite) default=2 ;; keep) default=3 ;; esac
    fi
    if (( UI_TOTAL > 0 )); then
        UI_STEP=$((UI_STEP + 1))
        ui_step "$UI_STEP" "$UI_TOTAL"
    fi
    printf '\n  %bHow should existing configuration be handled?%b %b[1/2/3] default: %s%b\n' "$UI_BOLD" "$UI_RESET" "$UI_MUTED" "$default" "$UI_RESET"
    ui_item '1)' 'Save a backup, then link this configuration'
    ui_item '2)' 'Skip a backup and overwrite current configuration'
    ui_item '3)' 'Keep existing configuration'
    printf '  > '
    while read -r choice; do
        choice="${choice:-$default}"
        case "$choice" in
            1) LINK_CHOICE=replace; return 0 ;;
            2) LINK_CHOICE=overwrite; return 0 ;;
            3) LINK_CHOICE=keep; return 0 ;;
            *) printf '  Enter 1, 2 or 3: ' ;;
        esac
    done
    UI_CANCELED=true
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
        remove) label='Remove link' ;;
    esac
    printf '  %b%-*s%b' "$UI_BOLD" "${UI_LABEL_WIDTH:-0}" "$label" "$UI_RESET"
    ui_symlink "$2" "$3"
}

# Animate only noninteractive downloads. Sudo and package-manager prompts stay
# in the foreground. Captured logs never contain animation control characters.
ui_download() (
    local label="$1" status=0 log spinner
    shift
    if [[ ! -t 1 || "${TERM:-dumb}" == dumb || -n "${NO_COLOR:-}" || "${UI_PLAIN:-false}" == true ]]; then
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
