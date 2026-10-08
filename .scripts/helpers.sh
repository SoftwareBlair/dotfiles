#!/bin/bash

export DOTFILES_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." >/dev/null 2>&1 && pwd )"
source "$DOTFILES_DIR/.zsh/colors.zsh"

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
    local relative="$1" target="${2:-$HOME/$1}" backup replace=''
    local source="$DOTFILES_DIR/$relative"
    if [[ "${SETUP_PLANNED:-false}" == true ]]; then
        local index action=''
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
            printf 'Existing configuration: %s\nReplace it with the repo configuration after backing it up? [y/N]: ' "$target"
            if ! read -r replace || [[ ! "$replace" =~ ^[Yy]$ ]]; then
                printf 'Kept existing configuration: %s\n' "$target"
                return
            fi
        fi
        backup="$(mktemp -d "${target}.backup.XXXXXX")"
        mv "$target" "$backup/original"
        printf 'Backup: %s/original\n' "$backup"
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
plan_uninstall() {
    UNINSTALL_TARGETS=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml")
    UNINSTALL_SOURCES=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR/.config/starship.toml")
    UNINSTALL_ACTIONS=()
    UNINSTALL_BACKUPS=()
    local index target backup latest latest_time timestamp choice
    for index in 0 1 2; do
        target="${UNINSTALL_TARGETS[$index]}"
        latest=''
        latest_time=-1
        # Never replace configuration belonging to another setup.
        if [[ ( -e "$target" || -L "$target" ) &&
            ! ( -L "$target" && "$(readlink "$target")" == "${UNINSTALL_SOURCES[$index]}" ) ]]; then
            UNINSTALL_ACTIONS+=(keep)
            UNINSTALL_BACKUPS+=("")
            continue
        fi
        for backup in "$target".backup.*/original; do
            [[ -e "$backup" || -L "$backup" ]] || continue
            if [[ "$PLATFORM" == macos ]]; then
                timestamp="$(stat -f %m "${backup%/original}")"
            else
                timestamp="$(stat -c %Y "${backup%/original}")"
            fi
            if (( timestamp > latest_time )); then
                latest="$backup"
                latest_time="$timestamp"
            fi
        done
        if [[ -n "$latest" ]]; then
            printf 'Backup available for %s: %s\nRestore this backup? [y/N]: ' "$target" "$latest"
            read -r choice || return 1
            if [[ "$choice" =~ ^[Yy]$ ]]; then
                UNINSTALL_ACTIONS+=(restore)
                UNINSTALL_BACKUPS+=("$latest")
                continue
            fi
        fi
        UNINSTALL_ACTIONS+=(remove)
        UNINSTALL_BACKUPS+=("")
    done
}

revert_setup() {
    local index target backup
    for index in 0 1 2; do
        target="${UNINSTALL_TARGETS[$index]}"
        [[ "${UNINSTALL_ACTIONS[$index]}" != keep ]] || { printf 'Kept existing configuration: %s\n' "$target"; continue; }
        if [[ -e "$target" || -L "$target" ]]; then
            [[ -L "$target" && "$(readlink "$target")" == "${UNINSTALL_SOURCES[$index]}" ]] || {
                echo "Configuration changed after planning; rerun uninstall: $target" >&2
                return 1
            }
        fi
        backup="${UNINSTALL_BACKUPS[$index]}"
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            [[ -e "$backup" || -L "$backup" ]] || { echo "Backup disappeared: $backup" >&2; return 1; }
        fi
        [[ ! -L "$target" ]] || unlink "$target"
        if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
            mkdir -p "$(dirname "$target")"
            mv "$backup" "$target"
            printf 'Restored: %s\n' "$target"
        else
            printf 'Removed repo configuration: %s\n' "$target"
        fi
    done
}
