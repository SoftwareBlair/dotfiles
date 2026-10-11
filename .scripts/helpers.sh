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

move_dotfiles() {
    echo -e "${BackCyan}Moving dotfiles to root...${Off}"

    if [[ $DOTFILES_DIR != $HOME/dotfiles ]]; then
        mv $DOTFILES_DIR $HOME
        DOTFILES_DIR=$HOME/dotfiles
    else
        echo -e "${Yellow}Dotfiles are already in home directory.${Off}"
    fi
}

remove_git_origin_remote() {
    echo -e "\n"
    echo -e "${BackCyan}Git Origin Remote${Off}"
    echo -e "${Red}Removing the git origin remote is recommended so that you can use this repo as a template for your own dotfiles.${Off}"

    echo -e "${Purple}Do you want to remove the git origin remote? (y/n): ${Off}"
    read remove_git_origin
    if [[ $remove_git_origin = [Yy]* ]]; then
        echo -e "${Blue}Removing the git origin remote...${Off}"
        git remote remove origin

        echo -e "${Green}Do you want to add a new git origin remote? (y/n): ${Off}"
        read add_git_origin
        if [[ $add_git_origin = [Yy]* ]]; then
            echo -e "${Blue}Adding a new git origin remote...${Off}"
            read git_origin_url
            git remote add origin $git_origin_url
        else
            echo -e "${Yellow}Skipping git origin remote addition and deleting the .git directory...${Off}"
            rm -rf .git
        fi
    else
        echo -e "${Yellow}Skipping git origin remote removal.${Off}"
    fi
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

unlink_dotfile() {
    local target="${2:-$HOME/$1}"
    if [[ -L "$target" && "$(readlink "$target")" == "$DOTFILES_DIR/$1" ]]; then
        unlink "$target"
    fi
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
    elif [[ "${UNINSTALL_ACTIONS[$index]}" == remove && "${UNINSTALL_REMOVE_SELECTED[$index]:-false}" == true ]]; then
        { [[ -L "$target" ]] || configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}"; } &&
            [[ "$(uninstall_target_signature "$target")" == "${UNINSTALL_TARGET_SIGNATURES[$index]}" ]]
    elif [[ -e "$target" || -L "$target" ]]; then
        configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}"
    fi
}

uninstall_configuration_label() {
    case "$1" in
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json") printf 'Zed settings' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes/houston.json") printf 'Zed theme' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes") printf 'Zed themes directory' ;;
        "${XDG_CONFIG_HOME:-$HOME/.config}/zed") printf 'Zed configuration directory' ;;
        *) printf '%s' "${1##*/}" ;;
    esac
}

# Restoration and removal are alternatives for the same configuration target.
uninstall_selection_toggle() {
    local option="$1" other
    ui_config_selection_toggle "$option"
    if [[ "${UI_SELECT_CHOICES[$option]}" == true ]]; then
        for ((other=0; other<${#uninstall_selection_targets[@]}; other++)); do
            if [[ "$other" != "$option" && "${uninstall_selection_targets[$other]}" == "${uninstall_selection_targets[$option]}" ]]; then
                UI_SELECT_CHOICES[$other]=false
            fi
        done
    fi
}

uninstall_selection_all() {
    local option index
    for ((option=0; option<${#uninstall_selection_targets[@]}; option++)); do
        UI_SELECT_CHOICES[$option]=false
        [[ "$1" != none ]] || continue
        if [[ "$1" == restore || "$1" == remove ]]; then
            if [[ "${uninstall_selection_actions[$option]}" == "$1" ]]; then UI_SELECT_CHOICES[$option]=true; fi
            continue
        fi
        index="${uninstall_selection_targets[$option]}"
        if [[ "${uninstall_selection_actions[$option]}" == restore || "${uninstall_has_backup[$index]}" == false ]]; then
            UI_SELECT_CHOICES[$option]=true
        fi
    done
}

plan_uninstall() {
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    local previous_targets=(${UNINSTALL_TARGETS[@]+"${UNINSTALL_TARGETS[@]}"})
    local previous_actions=(${UNINSTALL_ACTIONS[@]+"${UNINSTALL_ACTIONS[@]}"})
    local previous_backups=(${UNINSTALL_BACKUPS[@]+"${UNINSTALL_BACKUPS[@]}"})
    ui_columns 'Keep unchanged'  'Planned action'
    setup_state_file
    UNINSTALL_CONFIG_STATE_FILE="$SETUP_STATE_FILE"
    UNINSTALL_TARGETS=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml" "${ZDOTDIR:-$HOME}/.zprofile" "${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json" "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes/houston.json")
    UNINSTALL_SOURCES=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR/.config/starship.toml" "" "$DOTFILES_DIR/.config/zed/settings.json" "$DOTFILES_DIR/.config/zed/themes/houston.json")
    UNINSTALL_CONFIG_KINDS=(owned_file owned_file owned_file owned_file owned_file owned_file)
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
    UNINSTALL_ACTIONS=()
    UNINSTALL_BACKUPS=()
    UNINSTALL_CONFIG_VISIBLE=()
    ui_symlink_columns ${UNINSTALL_TARGETS[@]+"${UNINSTALL_TARGETS[@]}"}
    local index target backup timestamp choice slot previous swap selected backup_date label visible owned review_count=0
    local backups=() backup_times=() backup_labels=()
    local UI_SELECT_LABELS=() UI_SELECT_DETAILS=() UI_SELECT_CHOICES=()
    local restore_indices=() restore_choices=() remove_choices=() backup_count
    local uninstall_selection_targets=() uninstall_selection_actions=() uninstall_has_backup=()
    UNINSTALL_REMOVE_SELECTED=()
    ui_scan_section 'Configuration and backups' "${#UNINSTALL_TARGETS[@]}"
    ui_value 'Read only' 'Nothing is restored, removed or changed during these checks.' "$UI_SUCCESS"
    ui_item 'Scope' 'Choose backups to restore, then review configuration removals. Changes wait for confirmation.'
    ui_item 'Recovery' 'Restoration keeps historical backups and saves the current file or link before replacing it.'
    ui_scan_blank
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        target="${UNINSTALL_TARGETS[$index]}" visible=false backup_count=0
        restore_choices+=(false) remove_choices+=(false)
        uninstall_has_backup+=(false)
        # Operate on a linked directory itself, never on files reached through it.
        if [[ ( -L "$zed_directory" && "$target" == "$zed_directory/"* ) ||
            ( -L "$zed_directory/themes" && "$target" == "$zed_directory/themes/"* ) ]]; then
            UNINSTALL_CONFIG_VISIBLE+=(false)
            ui_scan_progress "$((index+1))" "${#UNINSTALL_TARGETS[@]}"
            continue
        fi
        label="$(uninstall_configuration_label "$target")"
        if [[ -e "$target" || -L "$target" ]]; then visible=true; fi
        for backup in "$target".backup.*/original; do
            if [[ -e "$backup" || -L "$backup" ]]; then visible=true; backup_count=$((backup_count+1)); fi
        done
        UNINSTALL_CONFIG_VISIBLE+=("$visible")
        if (( backup_count > 0 )) && [[ ! -d "$target" || -L "$target" ]]; then
            restore_indices+=("$index")
            uninstall_has_backup[$index]=true
            uninstall_selection_targets+=("$index") uninstall_selection_actions+=(restore)
            UI_SELECT_LABELS+=("Restore $label")
            UI_SELECT_DETAILS+=("$backup_count backup(s); replace $target")
            UI_SELECT_CHOICES+=(false)
        fi
        if [[ -L "$target" ]] || { [[ -f "$target" ]] && configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]}"; }; then
            uninstall_selection_targets+=("$index") uninstall_selection_actions+=(remove)
            if [[ -L "$target" ]]; then
                UI_SELECT_LABELS+=("Remove link $label")
                UI_SELECT_DETAILS+=("$target -> $(readlink "$target"); source file is kept")
            else
                UI_SELECT_LABELS+=("Remove file $label") UI_SELECT_DETAILS+=("$target")
            fi
            choice=false
            UI_SELECT_CHOICES+=("$choice")
        fi
        if [[ "$visible" == true ]]; then review_count=$((review_count+1)); fi
        ui_scan_progress "$((index+1))" "${#UNINSTALL_TARGETS[@]}"
    done
    if [[ "${REVIEW_EDITING:-false}" == true ]]; then
        local prior
        for ((slot=0; slot<${#uninstall_selection_targets[@]}; slot++)); do
            index="${uninstall_selection_targets[$slot]}"
            for ((prior=0; prior<${#previous_targets[@]}; prior++)); do
                if [[ "${previous_targets[$prior]}" == "${UNINSTALL_TARGETS[$index]}" &&
                      "${previous_actions[$prior]}" == "${uninstall_selection_actions[$slot]}" ]]; then
                    UI_SELECT_CHOICES[$slot]=true
                fi
            done
        done
    fi
    ui_step 1 1 'Select configuration actions'
    ui_item 'Restore' 'Replace a file or link with a backup. Choose a backup next if several exist.'
    ui_item 'Remove link' 'Remove the selected symlink; leave its source file and backups untouched.'
    ui_item 'Keep' 'Deselect both actions to keep the current configuration.'
    ui_item 'Selection' 'Restore and remove are alternatives. Selecting one deselects the other.'
    ui_value 'Defaults' 'Nothing starts selected on first review. Unselected configuration is kept.' "$UI_PROGRESS"
    if (( ${#uninstall_selection_targets[@]} > 0 )); then
        local UI_SELECT_LABEL_WIDTH=0 UI_SELECT_ACTION_PRESETS=true
        ui_item 'Shortcuts' 'r: restore available backups | l: remove links/files. Each shortcut replaces selections.'
        for label in ${UI_SELECT_LABELS[@]+"${UI_SELECT_LABELS[@]}"}; do
            if (( ${#label} > UI_SELECT_LABEL_WIDTH )); then UI_SELECT_LABEL_WIDTH="${#label}"; fi
        done
        ui_select_engine "${#UI_SELECT_LABELS[@]}" ui_config_selection_body ui_config_selection_selected \
            uninstall_selection_toggle uninstall_selection_all Action false || return 1
        for ((slot=0; slot<${#uninstall_selection_targets[@]}; slot++)); do
            index="${uninstall_selection_targets[$slot]}"
            if [[ "${uninstall_selection_actions[$slot]}" == restore ]]; then restore_choices[$index]="${UI_SELECT_CHOICES[$slot]}"
            else remove_choices[$index]="${UI_SELECT_CHOICES[$slot]}"; fi
        done
    else
        ui_value 'Configuration' 'No removable files, symlinks or restorable backups found.' "$UI_MUTED"
    fi
    UNINSTALL_REMOVE_SELECTED=("${remove_choices[@]}")
    if (( review_count == 0 )); then ui_done 'No configuration files or backups to review.'; fi
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        UI_LABEL_WIDTH=14
        target="${UNINSTALL_TARGETS[$index]}"
        if [[ "${restore_choices[$index]}" != true ]]; then
            if [[ "${remove_choices[$index]}" == true ]]; then UNINSTALL_ACTIONS+=(remove); else UNINSTALL_ACTIONS+=(keep); fi
            UNINSTALL_BACKUPS+=("")
            continue
        fi
        if [[ "${UNINSTALL_CONFIG_VISIBLE[$index]}" == false ]]; then
            UNINSTALL_ACTIONS+=(keep) UNINSTALL_BACKUPS+=("")
            continue
        fi
        label="$(uninstall_configuration_label "$target")"
        if [[ "${UNINSTALL_CONFIG_KINDS[$index]}" == nvm_alias ]]; then label='NVM default alias'; fi
        ui_section "Review $label"
        ui_value 'File' "$target"
        if [[ -n "${UNINSTALL_SOURCES[$index]}" ]] && configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}"; then
            ui_symlink "$target" "${UNINSTALL_SOURCES[$index]}"
        fi
        backups=()
        backup_times=()
        owned=true
        # Unowned files can be restored only through an explicit backup choice.
        if [[ ( -e "$target" || -L "$target" ) ]] && ! configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" "${UNINSTALL_CONFIG_KINDS[$index]}"; then
            owned=false
            if [[ -n "${UNINSTALL_SOURCES[$index]}" && -L "$target" ]]; then
                ui_symlink "$target" "$(readlink "$target")"
                ui_value 'Current link' 'This link points outside the current checkout.' "$UI_PROGRESS"
                ui_value 'This checkout' "$DOTFILES_DIR"
                printf '  Selecting Remove link unlinks this file without changing its source.\n'
            else
                ui_value 'Current file' 'Existing or edited personal configuration; kept unless you choose a backup.' "$UI_MUTED"
            fi
        fi
        for backup in "$target".backup.*/original; do
            [[ -e "$backup" || -L "$backup" ]] || continue
            if [[ "$PLATFORM" == macos ]]; then
                timestamp="$(stat -f %m "${backup%/original}")"
            else
                timestamp="$(stat -c %Y "${backup%/original}")"
            fi
            backups+=("$backup")
            backup_times+=("$timestamp")
            # Sort newest first without serializing paths or requiring GNU sort.
            slot=$((${#backups[@]} - 1))
            while (( slot > 0 )); do
                previous=$((slot - 1))
                (( backup_times[slot] > backup_times[previous] )) || break
                swap="${backups[$previous]}"
                backups[$previous]="${backups[$slot]}"
                backups[$slot]="$swap"
                swap="${backup_times[$previous]}"
                backup_times[$previous]="${backup_times[$slot]}"
                backup_times[$slot]="$swap"
                slot=$previous
            done
        done
        if [[ "$owned" == false && "${remove_choices[$index]}" != true ]] && { (( ${#backups[@]} == 0 )) || [[ -d "$target" && ! -L "$target" ]]; }; then
            UNINSTALL_ACTIONS+=(keep) UNINSTALL_BACKUPS+=("")
            ui_value 'Keep unchanged' 'No restorable backup for this file; existing configuration is preserved.' "$UI_MUTED"
            continue
        fi
        if (( ${#backups[@]} > 0 )); then
            backup_labels=()
            for ((slot=0; slot<${#backups[@]}; slot++)); do
                if [[ "$PLATFORM" == macos ]]; then
                    backup_date="$(date -r "${backup_times[$slot]}" '+%Y-%m-%d %H:%M:%S %Z')"
                else
                    backup_date="$(date -d "@${backup_times[$slot]}" '+%Y-%m-%d %H:%M:%S %Z')"
                fi
                label="$((slot + 1))  $backup_date"
                if (( slot == 0 )); then label="$label (newest)"; fi
                backup_labels+=("$label")
                ui_columns "$label"
            done
            for ((slot=0; slot<${#backups[@]}; slot++)); do
                ui_value "${backup_labels[$slot]}" "${backups[$slot]}" "$UI_SUCCESS"
            done
            choice=n
            if [[ "${restore_choices[$index]}" == true ]]; then choice=y; fi
            if [[ "$choice" =~ ^[Yy]$ ]]; then
                selected=0
                if (( ${#backups[@]} > 1 )); then
                    local backup_default=1
                    if [[ "${REVIEW_EDITING:-false}" == true ]]; then
                        for ((prior=0; prior<${#previous_targets[@]}; prior++)); do
                            [[ "${previous_targets[$prior]}" == "$target" ]] || continue
                            for ((slot=0; slot<${#backups[@]}; slot++)); do
                                if [[ "${backups[$slot]}" == "${previous_backups[$prior]}" ]]; then backup_default=$((slot+1)); fi
                            done
                        done
                    fi
                    while :; do
                        ui_ask 'Which backup should be restored?' "[number] default: $backup_default"
                        read -r choice || { UI_CANCELED=true; return 1; }
                        choice="${choice:-$backup_default}"
                        selected=''
                        for ((slot=0; slot<${#backups[@]}; slot++)); do
                            if [[ "$choice" == "$((slot + 1))" ]]; then selected=$slot; break; fi
                        done
                        [[ -z "$selected" ]] || break
                        printf '  Enter a listed backup number from 1 to %s.\n' "${#backups[@]}"
                    done
                fi
                UNINSTALL_ACTIONS+=(restore)
                UNINSTALL_BACKUPS+=("${backups[$selected]}")
                continue
            fi
            if [[ "${remove_choices[$index]}" != true ]]; then
                UNINSTALL_ACTIONS+=(keep) UNINSTALL_BACKUPS+=("")
                continue
            fi
        fi
        if [[ "${remove_choices[$index]}" != true ]]; then
            UNINSTALL_ACTIONS+=(keep) UNINSTALL_BACKUPS+=("")
            continue
        fi
        UNINSTALL_ACTIONS+=(remove)
        UNINSTALL_BACKUPS+=("")
        if (( ${#backups[@]} == 0 )); then
            ui_value 'Planned action' 'Remove setup-owned configuration; no backup is available.' "$UI_PROGRESS"
        fi
    done
    UNINSTALL_BACKUP_SIGNATURES=()
    UNINSTALL_TARGET_SIGNATURES=()
    for ((index=0; index<${#UNINSTALL_BACKUPS[@]}; index++)); do
        UNINSTALL_BACKUP_SIGNATURES+=("$(backup_signature "${UNINSTALL_BACKUPS[$index]}")")
        UNINSTALL_TARGET_SIGNATURES+=("$(uninstall_target_signature "${UNINSTALL_TARGETS[$index]}")")
    done

}

revert_setup() {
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
            if [[ "${UNINSTALL_CONFIG_VISIBLE[$index]:-true}" == true ]]; then APPLY_KEPT=$((${APPLY_KEPT:-0}+1)); fi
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
            APPLY_RECOVERY_COPIES+=("$recovery/original")
            ui_value 'Recovery copy' "$recovery/original" "$UI_SUCCESS"
        fi
        if [[ ( "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" == git_config || "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" == nvm_alias ) && "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            # Preserve an existing personal symlink and restore its file contents.
            mkdir -p "$(dirname "$target")"
            cp -p "$backup" "$target" || return $?
            forget_install "${UNINSTALL_CONFIG_KINDS[$index]}" "$target" || return $?
            APPLY_RESTORED=$((${APPLY_RESTORED:-0}+1))
            ui_value 'Restored file' "$target" "$UI_SUCCESS"
            continue
        fi
        if [[ -L "$target" ]]; then unlink "$target" || return $?; fi
        if [[ -z "${UNINSTALL_SOURCES[$index]}" && -f "$target" ]]; then rm -- "$target" || return $?; fi
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            mkdir -p "$(dirname "$target")"
            cp -a "$backup" "$target" || return $?
            APPLY_RESTORED=$((${APPLY_RESTORED:-0}+1))
            ui_value 'Restored file' "$target" "$UI_SUCCESS"
        else
            APPLY_REMOVED=$((${APPLY_REMOVED:-0}+1))
            ui_value 'Removed configuration' "$target" "$UI_SUCCESS"
        fi
        if [[ -z "${UNINSTALL_SOURCES[$index]}" ]]; then forget_install "${UNINSTALL_CONFIG_KINDS[$index]:-owned_file}" "$target" || return $?; fi
    done
}
