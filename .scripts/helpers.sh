#!/bin/bash

export DOTFILES_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." >/dev/null 2>&1 && pwd )"
source "$DOTFILES_DIR/.scripts/ui.sh"

# Foreground sudo owns authentication and resumes the command after success.
run_with_sudo() {
    local status
    if [[ "${SUDO_NOTICE_SHOWN:-false}" != true ]]; then
        echo 'Administrator access is required. If prompted, enter your password in this terminal; input is hidden. Setup continues after authentication.' >&2
        SUDO_NOTICE_SHOWN=true
    fi
    if sudo "$@"; then
        return 0
    else
        status=$?
        echo 'The administrator command failed or was canceled. Stopping this step.' >&2
        return "$status"
    fi
}

# All configuration planners use the same file-state classification.
link_action() {
    local target="$1" source="$2" policy="${3:-replace}"
    if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then LINK_ACTION=keep
    elif [[ -e "$target" || -L "$target" ]]; then LINK_ACTION="$policy"
    else LINK_ACTION=create; fi
}

plan_link_actions() {
    local index policy="${1:-replace}"
    LINK_PLAN_ACTIONS=()
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        link_action "${LINK_PLAN_TARGETS[$index]}" "${LINK_PLAN_SOURCES[$index]}" "$policy"
        LINK_PLAN_ACTIONS+=("$LINK_ACTION")
    done
}

# Validate the entire reviewed plan before changing its first destination.
apply_link_plan() {
    local index target source action
    [[ "${#LINK_PLAN_TARGETS[@]}" == "${#LINK_PLAN_SOURCES[@]}" ]] || return 1
    if [[ "${SETUP_PLANNED:-false}" == true ]]; then
        [[ "${#LINK_PLAN_TARGETS[@]}" == "${#LINK_PLAN_ACTIONS[@]}" ]] || return 1
    fi
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        target="${LINK_PLAN_TARGETS[$index]}" source="${LINK_PLAN_SOURCES[$index]}"
        action="${LINK_PLAN_ACTIONS[$index]:-replace}"
        [[ "$action" != keep ]] || continue
        if [[ "$source" != "$DOTFILES_DIR/"* || ! -f "$source" ]]; then
            echo "Configuration source is missing or outside this checkout; rerun setup: $source" >&2
            return 1
        fi
        if [[ "${SETUP_PLANNED:-false}" == true && "$action" == create && ( -e "$target" || -L "$target" ) ]]; then
            echo "Configuration appeared after planning; rerun setup: $target" >&2
            return 1
        fi
        if [[ "$action" == overwrite && -d "$target" && ! -L "$target" ]]; then
            echo "Cannot overwrite a directory as a configuration file: $target" >&2
            return 1
        fi
    done
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        source="${LINK_PLAN_SOURCES[$index]}"
        symlink_dotfile "${source#"$DOTFILES_DIR/"}" "${LINK_PLAN_TARGETS[$index]}" || return $?
    done
}

shell_configuration_files() {
    SHELL_TARGETS=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv")
    SHELL_SOURCES=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv")
}

zed_configuration_files() {
    local directory="${XDG_CONFIG_HOME:-$HOME/.config}/zed"
    ZED_TARGETS=("$directory/settings.json" "$directory/themes/houston.json")
    ZED_SOURCES=("$DOTFILES_DIR/.config/zed/settings.json" "$DOTFILES_DIR/.config/zed/themes/houston.json")
}

symlink_dotfile() {
    local relative="$1" target="${2:-$HOME/$1}" backup action=replace
    local source="$DOTFILES_DIR/$relative"
    if [[ "${SETUP_PLANNED:-false}" == true ]]; then
        local index
        action=''
        for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
            if [[ "${LINK_PLAN_TARGETS[$index]}" == "$target" ]]; then
                action="${LINK_PLAN_ACTIONS[$index]}"
                break
            fi
        done
        [[ -n "$action" ]] || { echo "Unplanned configuration target: $target" >&2; return 1; }
        if [[ "$action" == keep ]]; then
            printf 'Kept configuration: %s\n' "$target"
            return
        fi
        if [[ "$action" == create && ( -e "$target" || -L "$target" ) ]]; then
            echo "Configuration appeared after planning; rerun setup: $target" >&2
            return 1
        fi
    fi
    if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then
        printf 'Already linked: %s\n' "$target"
        return
    fi
    mkdir -p "$(dirname "$target")" || return $?
    if [[ -e "$target" || -L "$target" ]]; then
        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_item 'Existing configuration' "$target"
            if ! ui_link_choice; then
                printf 'Kept existing configuration: %s\n' "$target"
                return
            fi
            action="$LINK_CHOICE"
        fi
        case "$action" in
            keep) printf 'Kept existing configuration: %s\n' "$target"; return ;;
            overwrite)
                if [[ -d "$target" && ! -L "$target" ]]; then
                    echo "Cannot overwrite a directory as a configuration file: $target" >&2
                    return 1
                fi
                rm -f "$target" || return $?
                printf 'Overwritten without backup: %s\n' "$target" ;;
            replace)
                backup="$(mktemp -d "${target}.backup.XXXXXX")" || return $?
                mv "$target" "$backup/original" || return $?
                printf 'Backup: %s/original\n' "$backup" ;;
            *) echo "Unknown link action: $action" >&2; return 1 ;;
        esac
    fi
    ln -s "$source" "$target"
}

# Warp Stable keeps settings and portable data in separate XDG directories on Linux.
# Share this mapping between setup and revert; link files, never the whole directory.
warp_configuration_files() {
    local config_directory data_directory relative
    if [[ "$PLATFORM" == macos ]]; then
        config_directory="$HOME/.warp" data_directory="$HOME/.warp"
    else
        config_directory="${XDG_CONFIG_HOME:-$HOME/.config}/warp-terminal"
        data_directory="${XDG_DATA_HOME:-$HOME/.local/share}/warp-terminal"
    fi
    WARP_TARGETS=() WARP_SOURCES=()
    if [[ -f "$DOTFILES_DIR/.warp/settings.toml" ]]; then
        WARP_TARGETS+=("$config_directory/settings.toml")
        WARP_SOURCES+=("$DOTFILES_DIR/.warp/settings.toml")
    fi
    for relative in "$DOTFILES_DIR/.warp/themes/"*.yaml "$DOTFILES_DIR/.warp/tab_configs/"*.toml; do
        [[ -f "$relative" ]] || continue
        WARP_TARGETS+=("$data_directory/${relative#"$DOTFILES_DIR/.warp/"}")
        WARP_SOURCES+=("$relative")
    done
}

# Uninstall only configuration owned by this checkout. Package removal is separate.
configuration_owned() {
    local target="$1" source="$2" kind="${3:-owned_file}"
    if [[ -n "$source" ]]; then
        [[ -L "$target" && "$(readlink "$target")" == "$source" ]]
    else
        if [[ "$kind" == git_config || "$kind" == nvm_alias ]]; then
            artifact_manifest "$kind" "$target"
            [[ -f "$target" && -f "$ARTIFACT_MANIFEST" ]] &&
                [[ "$(configuration_signature "$target")" == "$(cat "$ARTIFACT_MANIFEST")" ]]
            return
        fi
        artifact_manifest owned_file "$target"
        [[ -f "$target" && ! -L "$target" && -f "$ARTIFACT_MANIFEST" ]] &&
            [[ "$(cksum < "$target")" == "$(cat "$ARTIFACT_MANIFEST")" ]]
    fi
}

backup_signature() {
    if [[ -L "$1" ]]; then readlink "$1" | cksum
    elif [[ -f "$1" ]]; then cksum < "$1"
    elif [[ -d "$1" ]]; then tree_inventory tree "$1" | cksum
    else printf 'missing'; fi
}

uninstall_target_signature() {
    if [[ -f "$1" ]]; then configuration_signature "$1"
    else backup_signature "$1"; fi
}

uninstall_target_unchanged() {
    local index="$1" target="${UNINSTALL_TARGETS[$1]}"
    if [[ "${UNINSTALL_ACTIONS[$index]}" == restore && -n "${UNINSTALL_TARGET_SIGNATURES[$index]:-}" ]]; then
        [[ ! -d "$target" || -L "$target" ]] &&
            [[ "$(uninstall_target_signature "$target")" == "${UNINSTALL_TARGET_SIGNATURES[$index]}" ]]
    elif [[ "${UNINSTALL_ACTIONS[$index]}" == remove ]]; then
        { [[ -L "$target" ]] || configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}"; } &&
            [[ "$(uninstall_target_signature "$target")" == "${UNINSTALL_TARGET_SIGNATURES[$index]}" ]]
    elif [[ -e "$target" || -L "$target" ]]; then
        configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}"
    fi
}

uninstall_configuration_label() {
    local index
    warp_configuration_files
    for ((index=0; index<${#WARP_TARGETS[@]}; index++)); do
        if [[ "$1" == "${WARP_TARGETS[$index]}" ]]; then
            printf 'Warp %s' "${WARP_SOURCES[$index]#"$DOTFILES_DIR/.warp/"}"
            return 0
        fi
    done
    case "$1" in
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json") printf 'Zed settings' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes/houston.json") printf 'Zed theme' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes") printf 'Zed themes directory' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed") printf 'Zed configuration directory' ;;
        *) printf '%s' "${1##*/}" ;;
    esac
}

plan_uninstall() {
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    ui_columns 'Keep unchanged'  'Planned action'
    setup_state_file
    UNINSTALL_CONFIG_STATE_FILE="$SETUP_STATE_FILE"
    shell_configuration_files
    zed_configuration_files
    UNINSTALL_TARGETS=("${SHELL_TARGETS[@]}" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml" "${ZDOTDIR:-$HOME}/.zprofile" "${ZED_TARGETS[@]}")
    UNINSTALL_SOURCES=("${SHELL_SOURCES[@]}" "$DOTFILES_DIR/.config/starship.toml" "" "${ZED_SOURCES[@]}")
    UNINSTALL_CONFIG_KINDS=(owned_file owned_file owned_file owned_file owned_file owned_file)
    warp_configuration_files
    UNINSTALL_TARGETS+=(${WARP_TARGETS[@]+"${WARP_TARGETS[@]}"})
    UNINSTALL_SOURCES+=(${WARP_SOURCES[@]+"${WARP_SOURCES[@]}"})
    local warp_target
    for warp_target in ${WARP_TARGETS[@]+"${WARP_TARGETS[@]}"}; do UNINSTALL_CONFIG_KINDS+=(owned_file); done
    local zed_directory="${XDG_CONFIG_HOME:-$HOME/.config}/zed" directory_link
    for directory_link in "$zed_directory" "$zed_directory/themes"; do
        [[ -L "$directory_link" ]] || continue
        if [[ "$directory_link" == "$zed_directory/themes" && -L "$zed_directory" ]]; then continue; fi
        UNINSTALL_TARGETS+=("$directory_link")
        UNINSTALL_SOURCES+=("$DOTFILES_DIR/.config/zed${directory_link#"$zed_directory"}")
        UNINSTALL_CONFIG_KINDS+=(owned_file)
    done
    local kind value
    if [[ -f "$SETUP_STATE_FILE" ]]; then
        while IFS=$'\t' read -r kind value; do
            [[ ( "$kind" == git_config || "$kind" == nvm_alias ) && -n "$value" ]] || continue
            UNINSTALL_TARGETS+=("$value") UNINSTALL_SOURCES+=("") UNINSTALL_CONFIG_KINDS+=("$kind")
        done < "$SETUP_STATE_FILE"
    fi
    # Older setups may have backups without configuration ownership records.
    local candidates=() candidate_kinds=() candidate_index existing found has_backup
    if [[ -n "${GIT_CONFIG_GLOBAL:-}" ]]; then candidates=("$GIT_CONFIG_GLOBAL"); candidate_kinds=(git_config)
    else
        candidates=("$HOME/.gitconfig" "${XDG_CONFIG_HOME:-$HOME/.config}/git/config")
        candidate_kinds=(git_config git_config)
    fi
    candidates+=("${NVM_DIR:-$HOME/.nvm}/alias/default")
    candidate_kinds+=(nvm_alias)
    for ((candidate_index=0; candidate_index<${#candidates[@]}; candidate_index++)); do
        value="${candidates[$candidate_index]}" found=false has_backup=false
        for existing in ${UNINSTALL_TARGETS[@]+"${UNINSTALL_TARGETS[@]}"}; do
            if [[ "$existing" == "$value" ]]; then found=true; break; fi
        done
        [[ "$found" == false ]] || continue
        for existing in "$value".backup.*/original; do
            if [[ -e "$existing" || -L "$existing" ]]; then has_backup=true; break; fi
        done
        [[ "$has_backup" == true ]] || continue
        UNINSTALL_TARGETS+=("$value") UNINSTALL_SOURCES+=("")
        UNINSTALL_CONFIG_KINDS+=("${candidate_kinds[$candidate_index]}")
    done
    UNINSTALL_ACTIONS=() UNINSTALL_BACKUPS=() UNINSTALL_CONFIG_VISIBLE=()
    local index target backup label visible action option selected slot previous swap timestamp choice
    local UI_SELECT_LABELS=() UI_SELECT_DETAILS=() UI_SELECT_CHOICES=() selected_targets=() planned_actions=()
    local backups=() backup_times=()
    ui_section 'Configuration and backups'
    ui_value 'Read only' 'Nothing is restored, removed or changed during these checks.' "$UI_SUCCESS"
    ui_item 'Selected' 'Restore a backup when available; otherwise remove the managed file or link. Source files are kept.'
    ui_item 'Unselected' 'Keep the current configuration. Nothing starts selected.'
    ui_item 'Recovery' 'Restoration keeps the backup and saves the current file or link before replacing it.'
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        target="${UNINSTALL_TARGETS[$index]}" visible=false action=keep
        UNINSTALL_ACTIONS+=(keep) UNINSTALL_BACKUPS+=("")
        if [[ ( -L "$zed_directory" && "$target" == "$zed_directory/"* ) ||
              ( -L "$zed_directory/themes" && "$target" == "$zed_directory/themes/"* ) ]]; then
            UNINSTALL_CONFIG_VISIBLE+=(false); continue
        fi
        [[ ! -e "$target" && ! -L "$target" ]] || visible=true
        for backup in "$target".backup.*/original; do
            [[ -e "$backup" || -L "$backup" ]] || continue
            visible=true
            if [[ ! -d "$target" || -L "$target" ]]; then action=restore; fi
        done
        UNINSTALL_CONFIG_VISIBLE+=("$visible")
        if [[ "$action" == keep ]] && { [[ -L "$target" ]] || configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]}"; }; then action=remove; fi
        [[ "$action" != keep ]] || continue
        label="$(uninstall_configuration_label "$target")"
        selected_targets+=("$index") planned_actions+=("$action")
        if [[ "$action" == restore ]]; then UI_SELECT_LABELS+=("Restore $label"); UI_SELECT_DETAILS+=("$target; choose a backup if several exist")
        elif [[ -L "$target" ]]; then UI_SELECT_LABELS+=("Remove link $label"); UI_SELECT_DETAILS+=("$target -> $(readlink "$target")")
        else UI_SELECT_LABELS+=("Remove file $label"); UI_SELECT_DETAILS+=("$target"); fi
        UI_SELECT_CHOICES+=(false)
    done
    if (( ${#selected_targets[@]} > 0 )); then ui_multiselect || return 1
    else ui_value 'Configuration' 'No restorable backups or removable configuration found.' "$UI_MUTED"; fi
    for ((option=0; option<${#selected_targets[@]}; option++)); do
        [[ "${UI_SELECT_CHOICES[$option]}" == true ]] || continue
        index="${selected_targets[$option]}" target="${UNINSTALL_TARGETS[${selected_targets[$option]}]}"
        UNINSTALL_ACTIONS[$index]="${planned_actions[$option]}"
        [[ "${planned_actions[$option]}" == restore ]] || continue
        backups=() backup_times=()
        for backup in "$target".backup.*/original; do
            [[ -e "$backup" || -L "$backup" ]] || continue
            # Probe the host's tools: tests simulate other platforms. GNU first, since BSD flags mean other things there.
            timestamp="$(stat -c %Y "${backup%/original}" 2>/dev/null || stat -f %m "${backup%/original}")"
            backups+=("$backup") backup_times+=("$timestamp")
            slot=$((${#backups[@]}-1))
            while (( slot > 0 )); do
                previous=$((slot-1))
                (( backup_times[slot] > backup_times[previous] )) || break
                swap="${backups[$previous]}"; backups[$previous]="${backups[$slot]}"; backups[$slot]="$swap"
                swap="${backup_times[$previous]}"; backup_times[$previous]="${backup_times[$slot]}"; backup_times[$slot]="$swap"
                slot=$previous
            done
        done
        selected=0
        if (( ${#backups[@]} > 1 )); then
            ui_section "Backup for ${target##*/}"
            local backup_date
            for ((slot=0; slot<${#backups[@]}; slot++)); do
                backup_date="$(date -d "@${backup_times[$slot]}" '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null ||
                    date -r "${backup_times[$slot]}" '+%Y-%m-%d %H:%M:%S %Z')"
                ui_value "$((slot+1))) $backup_date" "${backups[$slot]}"
            done
            while :; do
                ui_ask 'Which backup should be restored?' '[number] default: 1 (newest)'
                read -r choice || { UI_CANCELED=true; return 1; }
                choice="${choice:-1}" selected=''
                for ((slot=0; slot<${#backups[@]}; slot++)); do
                    if [[ "$choice" == "$((slot+1))" ]]; then selected="$slot"; break; fi
                done
                [[ -z "$selected" ]] || break
                printf '  Enter a listed backup number.\n'
            done
        fi
        UNINSTALL_BACKUPS[$index]="${backups[$selected]}"
    done
    UNINSTALL_BACKUP_SIGNATURES=() UNINSTALL_TARGET_SIGNATURES=()
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        UNINSTALL_BACKUP_SIGNATURES+=("$(backup_signature "${UNINSTALL_BACKUPS[$index]}")")
        UNINSTALL_TARGET_SIGNATURES+=("$(uninstall_target_signature "${UNINSTALL_TARGETS[$index]}")")
    done
}

apply_uninstall_configuration() {
    local index target backup recovery
    local SETUP_STATE_FILE="${UNINSTALL_CONFIG_STATE_FILE:-$SETUP_STATE_FILE}"
    # Validate all targets before removing the first one.
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        [[ "${UNINSTALL_ACTIONS[$index]}" != keep ]] || continue
        target="${UNINSTALL_TARGETS[$index]}"
        uninstall_target_unchanged "$index" || {
                echo "Configuration changed after planning; rerun uninstall: $target" >&2
                return 1
        }
        backup="${UNINSTALL_BACKUPS[$index]}"
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore && ! ( -e "$backup" || -L "$backup" ) ]]; then
            echo "Backup disappeared: $backup" >&2
            return 1
        fi
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore && -n "${UNINSTALL_BACKUP_SIGNATURES[$index]:-}" &&
            "$(backup_signature "$backup")" != "${UNINSTALL_BACKUP_SIGNATURES[$index]}" ]]; then
            echo "Backup changed after planning; rerun uninstall: $backup" >&2
            return 1
        fi
    done
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        target="${UNINSTALL_TARGETS[$index]}"
        [[ "${UNINSTALL_ACTIONS[$index]}" != keep ]] || {
            continue
        }
        uninstall_target_unchanged "$index" || {
                echo "Configuration changed after planning; rerun uninstall: $target" >&2
                return 1
        }
        backup="${UNINSTALL_BACKUPS[$index]}"
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            [[ -e "$backup" || -L "$backup" ]] || { echo "Backup disappeared: $backup" >&2; return 1; }
        fi
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore && ( -e "$target" || -L "$target" ) ]]; then
            recovery="$(mktemp -d "${target}.recovery.XXXXXX")" || return $?
            # Preserve the current link itself, rather than copying its source.
            if [[ "${UNINSTALL_CONFIG_KINDS[$index]}" == git_config || "${UNINSTALL_CONFIG_KINDS[$index]}" == nvm_alias ]]; then
                cp -p "$target" "$recovery/original" || return $?
                if [[ -L "$target" ]]; then readlink "$target" > "$recovery/link-target" || return $?; fi
            else
                cp -a "$target" "$recovery/original" || return $?
            fi
            ui_value 'Recovery copy' "$recovery/original" "$UI_SUCCESS"
        fi
        if [[ ( "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" == git_config || "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" == nvm_alias ) && "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            # Preserve an existing personal symlink and restore its file contents.
            mkdir -p "$(dirname "$target")"
            cp -p "$backup" "$target" || return $?
            forget_install "${UNINSTALL_CONFIG_KINDS[$index]}" "$target" || return $?
            ui_value 'Restored file' "$target" "$UI_SUCCESS"
            continue
        fi
        if [[ -L "$target" ]]; then unlink "$target" || return $?; fi
        if [[ -z "${UNINSTALL_SOURCES[$index]}" && -f "$target" ]]; then rm -- "$target" || return $?; fi
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            mkdir -p "$(dirname "$target")"
            cp -a "$backup" "$target" || return $?
            ui_value 'Restored file' "$target" "$UI_SUCCESS"
        else
            ui_value 'Removed configuration' "$target" "$UI_SUCCESS"
        fi
        if [[ -z "${UNINSTALL_SOURCES[$index]}" ]]; then forget_install "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" "$target" || return $?; fi
    done
}
