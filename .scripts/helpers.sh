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
    mkdir -p "$(dirname "$target")"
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
                rm -f "$target"
                printf 'Overwritten without backup: %s\n' "$target" ;;
            replace)
                backup="$(mktemp -d "${target}.backup.XXXXXX")"
                mv "$target" "$backup/original"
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
    local target="$1" source="$2"
    if [[ -n "$source" ]]; then
        [[ -L "$target" && "$(readlink "$target")" == "$source" ]]
    else
        artifact_manifest owned_file "$target"
        [[ -f "$target" && ! -L "$target" && -f "$ARTIFACT_MANIFEST" ]] &&
            [[ "$(cksum < "$target")" == "$(cat "$ARTIFACT_MANIFEST")" ]]
    fi
}

plan_uninstall() {
    local UI_LABEL_WIDTH=0
    ui_columns 'Configuration' 'From backup' 'Remove'
    setup_state_file
    UNINSTALL_TARGETS=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml" "${ZDOTDIR:-$HOME}/.zprofile" "${XDG_CONFIG_HOME:-$HOME/.config}/zed/settings.json" "${XDG_CONFIG_HOME:-$HOME/.config}/zed/themes/houston.json")
    UNINSTALL_SOURCES=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR/.config/starship.toml" "" "$DOTFILES_DIR/.config/zed/settings.json" "$DOTFILES_DIR/.config/zed/themes/houston.json")
    UNINSTALL_ACTIONS=()
    UNINSTALL_BACKUPS=()
    local index target backup timestamp choice slot previous swap selected backup_date label
    local backups=() backup_times=() backup_labels=()
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        UI_LABEL_WIDTH=13
        target="${UNINSTALL_TARGETS[$index]}"
        ui_step "$((index + 1))" "${#UNINSTALL_TARGETS[@]}" "Review $target"
        backups=()
        backup_times=()
        # Never replace configuration belonging to another setup.
        if [[ ( -e "$target" || -L "$target" ) ]] && ! configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}"; then
            UNINSTALL_ACTIONS+=(keep)
            UNINSTALL_BACKUPS+=("")
            ui_item 'Keep' 'Existing or edited personal configuration; no replacement or removal.'
            continue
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
            ui_item 'Configuration' "$target"
            for ((slot=0; slot<${#backups[@]}; slot++)); do
                ui_item "${backup_labels[$slot]}" "${backups[$slot]}"
            done
            ui_ask 'Restore a backup?' '[y/N] default: keep backups, remove repo link' \
                'Restore a backup in place of the repo configuration; choose one if several exist.' \
                'Remove only this repo link and keep all backups.'
            read -r choice || return 1
            if [[ "$choice" =~ ^[Yy]$ ]]; then
                selected=0
                if (( ${#backups[@]} > 1 )); then
                    while :; do
                        ui_ask 'Which backup should be restored?' '[number] default: 1 (newest)'
                        read -r choice || return 1
                        choice="${choice:-1}"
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
        fi
        UNINSTALL_ACTIONS+=(remove)
        UNINSTALL_BACKUPS+=("")
        if (( ${#backups[@]} == 0 )); then
            ui_item 'Remove' 'No backup available; remove repo configuration if present. Edited personal files are kept.'
        fi
    done

}

revert_setup() {
    local index target backup
    for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
        target="${UNINSTALL_TARGETS[$index]}"
        [[ "${UNINSTALL_ACTIONS[$index]}" != keep ]] || { printf 'Kept existing configuration: %s\n' "$target"; continue; }
        if [[ -e "$target" || -L "$target" ]]; then
            configuration_owned "$target" "${UNINSTALL_SOURCES[$index]}" || {
                echo "Configuration changed after planning; rerun uninstall: $target" >&2
                return 1
            }
        fi
        backup="${UNINSTALL_BACKUPS[$index]}"
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            [[ -e "$backup" || -L "$backup" ]] || { echo "Backup disappeared: $backup" >&2; return 1; }
        fi
        [[ ! -L "$target" ]] || unlink "$target"
        if [[ -z "${UNINSTALL_SOURCES[$index]}" && -f "$target" ]]; then rm -- "$target"; fi
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            mkdir -p "$(dirname "$target")"
            mv "$backup" "$target"
            printf 'Restored: %s\n' "$target"
        else
            printf 'Removed repo configuration: %s\n' "$target"
        fi
        if [[ -z "${UNINSTALL_SOURCES[$index]}" ]]; then forget_install owned_file "$target"; fi
    done
}
