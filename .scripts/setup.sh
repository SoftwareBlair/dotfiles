#!/bin/bash

set -euo pipefail

# Bash 3.2 treats empty arrays as unset under nounset. Guard array expansions
# with ${array[@]+"${array[@]}"} to preserve both zero arguments and quoting.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"
source "$SCRIPT_DIR/packages.sh"
source "$SCRIPT_DIR/linux.sh"
source "$SCRIPT_DIR/state.sh"
source "$SCRIPT_DIR/tools.sh"
source "$SCRIPT_DIR/network.sh"
PREREQUISITE_LABELS=() PREREQUISITE_STATES=()

install_xcode_command_line_tools() {
    ui_section "Checking for Xcode Command Line Tools..."
    if xcode-select -p &>/dev/null; then
        printf '  %s\n' "Xcode Command Line Tools are already installed."
    else
        printf '  %s\n' "Xcode Command Line Tools are not installed. Installing now..."
        run_with_sudo xcode-select --install || return $?
    fi

    printf '\n'
}

# https://brew.sh
install_homebrew() {
    ui_section "Checking for Homebrew..."
    if command -v brew &>/dev/null; then
        printf '  %s\n' "Homebrew is already installed."

    else
        printf '  %s\n' "Homebrew is not installed. Installing now..."
        local bootstrap
        bootstrap="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || return $?
        /bin/bash -c "$bootstrap" || return $?

        local brew_bin
        if [[ -x /opt/homebrew/bin/brew ]]; then
            brew_bin=/opt/homebrew/bin/brew
        else
            brew_bin=/usr/local/bin/brew
        fi
        local brew_environment
        brew_environment="$("$brew_bin" shellenv)" || return $?
        eval "$brew_environment" || return $?
    fi

    printf '\n'
}

plan_git_configuration() {
    GIT_PLAN_ENABLED=false
    GIT_PLAN_LFS=false GIT_SIGNING_STATUS=''
    GIT_PLAN_FILES=()
    ZED_PLAN_ENABLED=false
    ZED_PLAN_TARGETS=() ZED_PLAN_SOURCES=() ZED_PLAN_ACTIONS=()
    local consent='' file existing=false
    if [[ -n "${GIT_CONFIG_GLOBAL:-}" ]]; then
        GIT_PLAN_FILES=("$GIT_CONFIG_GLOBAL")
    else
        GIT_PLAN_FILES=("$HOME/.gitconfig" "${XDG_CONFIG_HOME:-$HOME/.config}/git/config")
    fi
    for file in ${GIT_PLAN_FILES[@]+"${GIT_PLAN_FILES[@]}"}; do
        [[ ! -e "$file" ]] || existing=true
    done
    ui_section 'Git settings'
    if [[ "${NETWORK_STATE:-unchecked}" == offline ]] && ! command -v git >/dev/null; then
        ui_value 'Skipped' 'Git configuration: Git is not installed; offline mode cannot install it.' "$UI_PROGRESS"
        return 0
    fi
    if [[ "$existing" == true ]]; then show_existing_git_configuration; fi
    ui_ask 'Configure Git identity and common settings?' '[y/N] default: keep current settings' \
        'Set your name and email, choose an editor and back up existing config.' \
        'Keep your current Git configuration.'
    ui_read_boolean consent false || return 1
    if [[ "$consent" != true ]]; then return 0; fi
    ui_section 'Git details' 3
    local current_name current_email
    current_name="$(git config --global --includes --get user.name 2>/dev/null || :)"
    current_email="$(git config --global --includes --get user.email 2>/dev/null || :)"
    ui_ask 'Git name' "${current_name:+[Enter keeps: $current_name]}"
    ui_read_required GIT_PLAN_NAME 'Git name' "$current_name" || return 1
    ui_ask 'Git email' "${current_email:+[Enter keeps: $current_email]}"
    ui_read_required GIT_PLAN_EMAIL 'Git email' "$current_email" || return 1
    GIT_PLAN_EDITOR='' GIT_PLAN_GPG_PROGRAM=''
    ui_ask 'Git editor command (optional)' '[Enter keeps the current setting]'
    read -r GIT_PLAN_EDITOR || { UI_CANCELED=true; return 1; }
    if [[ -n "$GIT_PLAN_EDITOR" ]]; then
        UI_TOTAL=0
        local editor_executable="${GIT_PLAN_EDITOR%% *}"
        editor_executable="${editor_executable##*/}"
        case " $GIT_PLAN_EDITOR " in
            *' --wait '*) ;;
            *)
                case "$editor_executable" in
                    vim|vi|nvim|nano|emacs|emacsclient|hx|helix)
                        ui_value 'Editor' 'Terminal editor: the command already waits; no --wait flag is added.' ;;
                    zed|code|code-insiders|codium|subl)
                        plan_git_boolean GIT_PLAN_EDITOR_WAIT 'Append --wait to the editor command?' \
                            'Wait until the commit message is closed.' \
                            'Keep the editor command as entered.' || return 1
                        [[ "$GIT_PLAN_EDITOR_WAIT" != true ]] || GIT_PLAN_EDITOR+=' --wait' ;;
                    *)
                        ui_ask 'Does this editor support --wait, and should setup append it?' '[y/N] default: keep command' \
                            'Append --wait; choose Yes only if this editor supports it.' \
                            'Keep the command as entered; it must wait for editing to finish.'
                        ui_read_boolean GIT_PLAN_EDITOR_WAIT false || return 1
                        [[ "$GIT_PLAN_EDITOR_WAIT" != true ]] || GIT_PLAN_EDITOR+=' --wait' ;;
                esac ;;
        esac
        if [[ "$editor_executable" == zed ]]; then plan_zed_configuration || return 1; fi
    fi
    ui_section 'Git behavior'
    show_recommended_git_settings
    plan_git_boolean GIT_PLAN_RECOMMENDED 'Apply these recommended Git settings?' \
        'Apply the settings shown above.' 'Leave those settings unchanged.' || return 1
    GIT_PLAN_REBASE=true GIT_PLAN_PRUNE_TAGS=true GIT_PLAN_RERERE=true
    check_git_signing
    ui_value 'Signing' "$GIT_SIGNING_STATUS" "$UI_PROGRESS"
    local signing_default=false signing_hint='[y/N] default: no'
    if [[ "$GIT_SIGNING_CONFIGURED" == true ]]; then signing_default=true; signing_hint='[Y/n] default: yes'; fi
    ui_ask 'Enable commit signing?' "$signing_hint" \
        'Set commit.gpgsign=true. Verify your signing key and program before committing.' \
        'Set commit.gpgsign=false; commits will not require signing.'
    ui_read_boolean GIT_PLAN_SIGN "$signing_default" || return 1
    # Git LFS filters are managed only when the executable will be available.
    if command -v git-lfs >/dev/null 2>&1 ||
        { [[ "${TOOL_SELECTION_SET:-false}" == true && "${NETWORK_STATE:-unchecked}" != offline ]] && tool_selected lfs; }; then
        GIT_PLAN_LFS=true
    fi
    GIT_PLAN_ENABLED=true
}

show_recommended_git_settings() {
    local UI_LABEL_WIDTH=0
    ui_columns 'init.defaultBranch=main' 'fetch.pruneTags=true'
    ui_value 'pull.rebase=true' 'Rebase local commits when pulling.'
    ui_value 'fetch.pruneTags=true' 'Remove stale local tags when fetching with --prune.'
    ui_value 'rerere.enabled=true' 'Reuse recorded conflict resolutions.'
    ui_value 'init.defaultBranch=main' 'Use main for new repositories.'
    ui_value 'alias.hist' 'Add a compact commit graph with dates and authors.'
}

plan_zed_configuration() {
    local directory="${XDG_CONFIG_HOME:-$HOME/.config}/zed" index
    ZED_PLAN_TARGETS=("$directory/settings.json" "$directory/themes/houston.json")
    ZED_PLAN_SOURCES=("$DOTFILES_DIR/.config/zed/settings.json" "$DOTFILES_DIR/.config/zed/themes/houston.json")
    plan_git_boolean ZED_PLAN_ENABLED 'Link the repo Zed settings and Houston theme?' \
        'Back up existing settings and theme files, then link these repo files after final confirmation. Zed itself is not installed.' \
        'Keep existing Zed settings and themes unchanged.' || return 1
    if [[ "$ZED_PLAN_ENABLED" == true ]]; then
        for index in 0 1; do
            if [[ -L "${ZED_PLAN_TARGETS[$index]}" && "$(readlink "${ZED_PLAN_TARGETS[$index]}")" == "${ZED_PLAN_SOURCES[$index]}" ]]; then
                ZED_PLAN_ACTIONS+=(keep)
            elif [[ -e "${ZED_PLAN_TARGETS[$index]}" || -L "${ZED_PLAN_TARGETS[$index]}" ]]; then
                ZED_PLAN_ACTIONS+=(replace)
            else
                ZED_PLAN_ACTIONS+=(create)
            fi
        done
    fi
}

apply_zed_configuration() {
    [[ "$ZED_PLAN_ENABLED" == true ]] || return 0
    local SETUP_PLANNED=true
    local LINK_PLAN_TARGETS=(${ZED_PLAN_TARGETS[@]+"${ZED_PLAN_TARGETS[@]}"})
    local LINK_PLAN_SOURCES=(${ZED_PLAN_SOURCES[@]+"${ZED_PLAN_SOURCES[@]}"})
    local LINK_PLAN_ACTIONS=(${ZED_PLAN_ACTIONS[@]+"${ZED_PLAN_ACTIONS[@]}"})
    symlink_dotfile '.config/zed/settings.json' "${ZED_PLAN_TARGETS[0]}" || return $?
    symlink_dotfile '.config/zed/themes/houston.json' "${ZED_PLAN_TARGETS[1]}"
}

# Check existing signing configuration without unlocking keys or starting agents.
check_git_signing() {
    local format program key
    GIT_SIGNING_CONFIGURED=false
    format="$(git config --global --includes --get gpg.format 2>/dev/null || :)"
    format="${format:-openpgp}"
    key="$(git config --global --includes --get user.signingkey 2>/dev/null || :)"
    case "$format" in
        openpgp)
            program="$(git config --global --includes --get-regexp '^gpg\.(program|openpgp\.program)$' 2>/dev/null |
                sed -E 's/^[^[:space:]]+[[:space:]]//' | tail -n 1 || :)"
            if [[ -z "$program" ]]; then GIT_PLAN_GPG_PROGRAM="$(type -P gpg || :)"; program="$GIT_PLAN_GPG_PROGRAM"; fi ;;
        ssh|x509)
            program="$(git config --global --includes --get "gpg.$format.program" 2>/dev/null || :)"
            if [[ -z "$program" ]]; then
                if [[ "$format" == ssh ]]; then program=ssh-keygen; else program=gpgsm; fi
            fi ;;
    esac
    if [[ -z "$program" ]] || ! command -v "$program" >/dev/null 2>&1; then
        GIT_SIGNING_STATUS="Signing program is missing ($format). Configure signing before committing."
    elif [[ -z "$key" ]]; then
        GIT_SIGNING_STATUS="No signing key is configured ($format). Signing has not been tested."
    else
        GIT_SIGNING_CONFIGURED=true
        GIT_SIGNING_STATUS="Signing program and key setting found ($format). Signing has not been tested."
    fi
}

plan_git_boolean() {
    ui_ask "$2" '[Y/n] default: yes' "$3" "$4"
    ui_read_boolean "$1" true
}

show_existing_git_configuration() {
    local file key value
    local UI_LABEL_WIDTH=0
    ui_columns 'Existing Git configuration' 'init.defaultBranch' 'Preview unavailable'
    ui_item 'Existing Git configuration' 'Identity and common global settings'
    for file in ${GIT_PLAN_FILES[@]+"${GIT_PLAN_FILES[@]}"}; do
        [[ ! -e "$file" ]] || ui_item 'File' "$file"
    done
    if ! command -v git >/dev/null 2>&1; then
        ui_item 'Preview unavailable' 'Git will be installed with prerequisites after confirmation.'
        return
    fi
    # Never print the complete config: URLs, headers and custom keys may contain
    # credentials. Resolve includes without repeating paths beside each value.
    for key in user.name user.email init.defaultBranch pull.rebase pull.ff \
        core.editor commit.gpgsign fetch.pruneTags rerere.enabled gpg.format gpg.program; do
        if value="$(git config --global --includes --get "$key")"; then
            ui_value "$key" "$value"
        else
            ui_value "$key" '(not set)' "$UI_MUTED"
        fi
    done
    ui_item 'Other settings' 'Preserved; credential, URL and custom values are not displayed.'
}

# The preview and writer consume the same planned settings.
planned_git_settings() {
    local emit="$1"
    "$emit" user.name "$GIT_PLAN_NAME" || return $?
    "$emit" user.email "$GIT_PLAN_EMAIL" || return $?
    "$emit" core.editor "$GIT_PLAN_EDITOR" || return $?
    if [[ "${GIT_PLAN_RECOMMENDED:-true}" == true ]]; then
        "$emit" pull.rebase "$GIT_PLAN_REBASE" || return $?
        "$emit" fetch.pruneTags "$GIT_PLAN_PRUNE_TAGS" || return $?
        "$emit" rerere.enabled "$GIT_PLAN_RERERE" || return $?
        "$emit" init.defaultBranch main || return $?
        "$emit" alias.hist 'log --pretty=format:"%h %ad | %s%d [%an]" --graph --date=short' || return $?
    fi
    "$emit" commit.gpgsign "$GIT_PLAN_SIGN" || return $?
    "$emit" gpg.program "$GIT_PLAN_GPG_PROGRAM" || return $?
    if [[ "${GIT_PLAN_LFS:-false}" == true ]]; then
        "$emit" filter.lfs.clean 'git-lfs clean -- %f' || return $?
        "$emit" filter.lfs.smudge 'git-lfs smudge -- %f' || return $?
        "$emit" filter.lfs.process 'git-lfs filter-process' || return $?
        "$emit" filter.lfs.required true || return $?
    fi
}

preview_git_setting() {
    local section="${1%.*}" key="${1##*.}"
    if [[ "$section" != "$UI_GIT_SECTION" ]]; then
        if [[ "$section" == filter.lfs ]]; then ui_config_section 'filter "lfs"'; else ui_config_section "$section"; fi
        UI_GIT_SECTION="$section"
    fi
    if [[ -z "$2" ]]; then
        if [[ "$1" == core.editor ]]; then
            ui_config_comment 'editor: not set; keep current setting'
        else
            ui_config_comment 'program: keep current setting (or Git default)'
        fi
    else
        ui_config_setting "$key" "$2"
    fi
}

apply_git_setting() {
    # Empty optional values preserve the existing editor and signing program.
    [[ -n "$2" ]] || return 0
    git config --global "$1" "$2"
}

show_git_choices() {
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}" UI_LINK_NAME_WIDTH="${UI_LINK_NAME_WIDTH:-0}"
    ui_columns 'Signing readiness' 'Backup'
    local UI_GIT_SECTION='' UI_CONFIG_KEY_WIDTH=13
    planned_git_settings preview_git_setting
    printf '\n'
    ui_value 'Backup' 'Existing Git configuration, if present'
    if [[ "$GIT_PLAN_SIGN" == true && -n "${GIT_SIGNING_STATUS:-}" ]]; then ui_value 'Signing readiness' "$GIT_SIGNING_STATUS" "$UI_PROGRESS"; fi
    if [[ "${GIT_PLAN_LFS:-false}" != true ]]; then ui_value 'Git LFS' 'Filters kept unchanged; Git LFS is not selected or installed.' "$UI_MUTED"; fi

}

show_zed_choices() {
    if [[ "$ZED_PLAN_ENABLED" == true ]]; then
        local index
        ui_value 'Zed directory' "${ZED_PLAN_TARGETS[0]%/*}"
        for index in 0 1; do
            ui_link_action "${ZED_PLAN_ACTIONS[$index]}" "${ZED_PLAN_TARGETS[$index]}" "${ZED_PLAN_SOURCES[$index]}"
        done
    elif [[ ${#ZED_PLAN_TARGETS[@]} -gt 0 ]]; then
        ui_value 'Zed configuration' 'Keep unchanged'
    fi
}

configure_git() {
    if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        plan_git_configuration || return 0
    fi
    [[ "$GIT_PLAN_ENABLED" == true ]] || { echo 'Kept existing Git configuration.'; return 0; }
    if [[ "${GIT_PLAN_LFS:-false}" == true ]] && ! command -v git-lfs >/dev/null 2>&1; then
        ui_value 'Git LFS unavailable' 'Install Git LFS before applying its filters; rerun setup.' "$UI_MISSING" >&2
        return 1
    fi
    local file backup index
    local before=()
    for file in ${GIT_PLAN_FILES[@]+"${GIT_PLAN_FILES[@]}"}; do
        before+=("$(configuration_signature "$file")")
        if [[ -f "$file" ]]; then
            backup="$(mktemp -d "${file}.backup.XXXXXX")" || return $?
            cp -p "$file" "$backup/original" || return $?
            printf 'Backup: %s/original\n' "$backup"
        fi
    done
    echo "Setting git config values..."
    (
        # Record partial writes too, so an interrupted setup can be reverted.
        trap 'result=$?
            for ((index=0; index<${#GIT_PLAN_FILES[@]}; index++)); do
                file="${GIT_PLAN_FILES[$index]}"
                if [[ -f "$file" && "$(configuration_signature "$file")" != "${before[$index]}" ]]; then
                    track_configuration git_config "$file" || result=$?
                fi
            done
            exit "$result"' EXIT
        planned_git_settings apply_git_setting
    ) || return $?
    apply_zed_configuration

}

homebrew_tool_present() {
    local package
    package="$(tool_package "$1")"
    case "$1" in
        font) package_installed "$package" ;;
        autosuggestions|highlighting) [[ -e "$(brew --prefix)/share/$package" ]] ;;
        z) [[ -e "$(brew --prefix)/etc/profile.d/z.sh" ]] ;;
        *) command -v "$package" >/dev/null 2>&1 ;;
    esac
}

install_homebrew_tool() {
    local id="$1" label="$2" package
    local options=()
    package="$(tool_package "$id")"
    [[ "$id" != font ]] || options=(--cask)
    if homebrew_tool_present "$id"; then ui_item 'Keep installed' "$label"
    else ui_download "$label" brew install ${options[@]+"${options[@]}"} "$package"; fi
}

install_hack_nerd_font() { install_homebrew_tool font 'Hack Nerd Font'; }
install_starship() { install_homebrew_tool starship Starship; }
install_eza() { install_homebrew_tool eza eza; }

show_link_choices() {
    local index
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}" UI_LINK_NAME_WIDTH="${UI_LINK_NAME_WIDTH:-0}"
    ui_columns 'Overwrite without backup' 'Keep unchanged'
    ui_symlink_columns ${LINK_PLAN_TARGETS[@]+"${LINK_PLAN_TARGETS[@]}"}
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        ui_link_action "${LINK_PLAN_ACTIONS[$index]}" "${LINK_PLAN_TARGETS[$index]}" "${LINK_PLAN_SOURCES[$index]}"
    done
}

plan_zprofile() {
    if [[ -e "$PROFILE_TARGET" || -L "$PROFILE_TARGET" ]]; then
        PROFILE_PLAN=keep
        ui_item 'Keep' "$PROFILE_TARGET already exists; setup will not edit or replace it."
    else
        ui_item 'File' "$PROFILE_TARGET"
        local profile_hint='[y/N] default: skip'
        ui_ask 'Create a personal .zprofile file?' "$profile_hint" \
            'Create .zprofile for login-shell settings (regular file, no symlink).' \
            'Do not create a .zprofile.'
        local choice default=false
        ui_read_boolean choice "$default" || return 1
        if [[ "$choice" == true ]]; then PROFILE_PLAN=create; else PROFILE_PLAN=skip; fi
    fi
}

create_zprofile() {
    [[ "${PROFILE_PLAN:-skip}" == create ]] || return 0
    [[ ! -e "$PROFILE_TARGET" && ! -L "$PROFILE_TARGET" ]] || {
        echo "Profile appeared after planning; rerun setup: $PROFILE_TARGET" >&2
        return 1
    }
    mkdir -p "$(dirname "$PROFILE_TARGET")" || return $?
    (
        set -o noclobber
        cat > "$PROFILE_TARGET" <<'PROFILE'
# Personal settings for login Zsh shells.
# This is a regular file, not a link to the dotfiles repository.
# Add login-only environment variables or commands below.
PROFILE
    ) || return $?
    setup_state_file
    local TRACK_INSTALLS=true
    track_owned_file "$PROFILE_TARGET" || return $?
    ui_item 'Created regular file' "$PROFILE_TARGET"
}

symlink_dotfiles() {
    symlink_dotfile ".zshrc" "${ZDOTDIR:-$HOME}/.zshrc" || return $?
    symlink_dotfile ".zshenv" "${ZDOTDIR:-$HOME}/.zshenv" || return $?
    create_zprofile
}

symlink_warp() {
    local index relative
    warp_configuration_files
    for ((index=0; index<${#WARP_TARGETS[@]}; index++)); do
        relative="${WARP_SOURCES[$index]#"$DOTFILES_DIR/"}"
        symlink_dotfile "$relative" "${WARP_TARGETS[$index]}" || return $?
    done
}

plan_warp_configuration() {
    local index policy=replace existing=false
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    warp_configuration_files
    LINK_PLAN_TARGETS=(${WARP_TARGETS[@]+"${WARP_TARGETS[@]}"})
    LINK_PLAN_SOURCES=(${WARP_SOURCES[@]+"${WARP_SOURCES[@]}"})
    LINK_PLAN_ACTIONS=()
    (( ${#LINK_PLAN_TARGETS[@]} > 0 )) || { echo 'No Warp configuration files found in this checkout.' >&2; return 1; }
    ui_section 'Warp configuration'
    ui_item 'Scope' 'Link repo settings, themes and tab configs for Warp Stable. Warp itself is not installed.'
    if grep -q '/Users/' ${LINK_PLAN_SOURCES[@]+"${LINK_PLAN_SOURCES[@]}"}; then
        ui_value 'Review paths' 'Repo Warp files contain Mac-specific paths; adjust them for this computer.' "$UI_PROGRESS"
    fi
    ui_symlink_columns ${LINK_PLAN_TARGETS[@]+"${LINK_PLAN_TARGETS[@]}"}
    printf '\n'
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        ui_symlink "${LINK_PLAN_TARGETS[$index]}" "${LINK_PLAN_SOURCES[$index]}"
        if [[ ( -e "${LINK_PLAN_TARGETS[$index]}" || -L "${LINK_PLAN_TARGETS[$index]}" ) &&
            ! ( -L "${LINK_PLAN_TARGETS[$index]}" && "$(readlink "${LINK_PLAN_TARGETS[$index]}")" == "${LINK_PLAN_SOURCES[$index]}" ) ]]; then existing=true; fi
    done
    if [[ "$existing" == true ]]; then
        printf '\n  Your next choice applies to existing files that need replacement.\n'
        printf '  Missing links will be created; existing repo links will be kept.\n'
        ui_link_choice || return 1
        policy="$LINK_CHOICE"
    fi
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        if [[ -L "${LINK_PLAN_TARGETS[$index]}" && "$(readlink "${LINK_PLAN_TARGETS[$index]}")" == "${LINK_PLAN_SOURCES[$index]}" ]]; then LINK_PLAN_ACTIONS+=(keep)
        elif [[ -e "${LINK_PLAN_TARGETS[$index]}" || -L "${LINK_PLAN_TARGETS[$index]}" ]]; then LINK_PLAN_ACTIONS+=("$policy")
        else LINK_PLAN_ACTIONS+=(create); fi
    done
    ui_value 'Apply later' 'Links are created only after final confirmation.' "$UI_SUCCESS"
}

install_zsh_plugins() {
    local tool
    for tool in autosuggestions highlighting z; do
        tool_requested "$tool" || continue

        install_homebrew_tool "$tool" "$(tool_label "$tool")" || return $?
    done
}

# https://github.com/nvm-sh/nvm
install_nvm() {
    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    local new_nvm=false new_corepack=false node_status=0 directory existing found new_default=false
    local before_versions=() new_versions=()
    if [[ ! -d "$NVM_DIR" || -z "$(ls -A "$NVM_DIR")" ]]; then new_nvm=true; fi
    if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
        mkdir -p "$NVM_DIR" || return $?
        # Pin the installer; do not let it edit shell startup files.
        local installer
        installer="$(mktemp)" || return $?
        ui_download 'NVM installer' curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.8/install.sh -o "$installer" || { node_status=$?; rm -f "$installer"; return "$node_status"; }
        if PROFILE=/dev/null bash "$installer"; then node_status=0; else node_status=$?; fi
        if [[ "$new_nvm" == true ]]; then track_tree nvm_files "$NVM_DIR" || return $?; fi
        rm -f "$installer"
        [[ "$node_status" == 0 ]] || return "$node_status"
    fi
    # NVM is not compatible with nounset in all versions.
    set +u
    source "$NVM_DIR/nvm.sh" --no-use || { node_status=$?; set -u; return "$node_status"; }
    for directory in "$NVM_DIR"/versions/node/*; do
        [[ ! -d "$directory" ]] || before_versions+=("$directory")
    done
    if [[ "$(nvm version default)" == N/A ]]; then
        if nvm install --lts; then node_status=0; else node_status=$?; fi
        for directory in "$NVM_DIR"/versions/node/*; do
            [[ -d "$directory" ]] || continue
            found=false
            for existing in ${before_versions[@]+"${before_versions[@]}"}; do
                [[ "$directory" != "$existing" ]] || found=true
            done
            if [[ "$found" == false ]]; then
                new_versions+=("$directory")
                track_tree node "$directory" || { node_status=$?; set -u; return "$node_status"; }
            fi
        done
        [[ "$node_status" == 0 ]] || { set -u; return "$node_status"; }
        [[ -e "$NVM_DIR/alias/default" || -L "$NVM_DIR/alias/default" ]] || new_default=true
        local default_before default_backup alias_status
        default_before="$(configuration_signature "$NVM_DIR/alias/default")"
        if [[ "$new_default" == false ]]; then
            default_backup="$(mktemp -d "$NVM_DIR/alias/default.backup.XXXXXX")" || { node_status=$?; set -u; return "$node_status"; }
            cp -p "$NVM_DIR/alias/default" "$default_backup/original" || { node_status=$?; set -u; return "$node_status"; }
        fi
        if nvm alias default 'lts/*'; then alias_status=0; else alias_status=$?; fi
        if [[ "$new_default" == false && "$(configuration_signature "$NVM_DIR/alias/default")" != "$default_before" ]]; then
            track_configuration nvm_alias "$NVM_DIR/alias/default" || { node_status=$?; set -u; return "$node_status"; }
        fi
        [[ "$alias_status" == 0 ]] || { set -u; return "$alias_status"; }
        if [[ "$new_default" == true && -f "$NVM_DIR/alias/default" ]]; then track_owned_file "$NVM_DIR/alias/default" || { node_status=$?; set -u; return "$node_status"; }; fi
    fi
    nvm use default || { node_status=$?; set -u; return "$node_status"; }
    set -u
    # Corepack is not bundled with every Node release. Install it into the
    # selected NVM version and provision both managers without editing a project.
    if (
        cd "$HOME" || exit $?
        if tool_selected corepack && ! npm list --global --depth=0 corepack >/dev/null 2>&1; then new_corepack=true; fi
        if tool_requested corepack || [[ "$new_corepack" == true ]]; then
            ui_download 'Corepack' npm install --global corepack@latest || exit $?
            if [[ "$new_corepack" == true ]]; then track_install corepack "$NVM_BIN" || exit $?; fi
        fi
        local manager
        for manager in yarn pnpm; do
            tool_selected "$manager" || continue
            corepack enable --install-directory "$NVM_BIN" "$manager" || exit $?
            if tool_requested "$manager"; then
                if [[ "$manager" == yarn ]]; then ui_download 'Yarn stable' corepack install --global yarn@stable || exit $?
                else ui_download 'pnpm latest' corepack install --global pnpm@latest || exit $?; fi
            fi
        done
    ); then node_status=0; else node_status=$?; fi
    for directory in ${new_versions[@]+"${new_versions[@]}"}; do track_tree node "$directory" || return $?; done
    if [[ "$new_nvm" == true ]]; then track_tree nvm_files "$NVM_DIR" || return $?; fi
    return "$node_status"
}

usage() {
    ui_init
    local UI_LABEL_WIDTH=0
    ui_title 'Terminal setup'
    printf '  Interactive setup for macOS, Arch, Fedora and Debian.\n'
    printf '  Choose tools and configuration, then review and confirm your plan.\n'

    ui_section 'Usage'
    printf '  %bbash .scripts/setup.sh [--dry-run] [--plain] [-c COMMAND]%b\n' "$UI_ACCENT" "$UI_RESET"

    ui_section 'Options'
    ui_columns '--help, -h'
    ui_item '--help, -h' 'Show this help and exit.'
    ui_item '--dry-run' 'Walk through the prompts without making changes.'
    ui_item '--plain' 'Use numbered selections and static output, including in a terminal.'
    ui_item '-c COMMAND' 'Run one helper instead of the full setup.'

    UI_LABEL_WIDTH=0
    ui_columns 'symlink_dotfiles'
    ui_section 'Configuration and revert helpers'
    ui_item 'configure_git' 'Choose Git identity, editor and common settings.'
    ui_item 'symlink_dotfiles' 'Link shell files and optionally create .zprofile.'
    ui_item 'symlink_warp' 'Link Warp settings, themes and tab configs.'
    ui_item 'uninstall' 'Choose backups to restore and optional package removal.'
    ui_item 'revert_setup' 'Alias for uninstall.'

    UI_LABEL_WIDTH=0
    ui_columns 'install_hack_nerd_font'
    ui_section 'Tool helpers'
    ui_item 'install_dependencies' 'Choose terminal tools and runtimes to install.'
    ui_item 'install_nvm' 'Set up NVM and default Node; provision Corepack, Yarn and pnpm.'
    ui_item 'install_github_cli' 'Install GitHub CLI.'
    ui_item 'install_starship' 'Install the Starship prompt.'
    ui_item 'install_eza' 'Install eza for directory listings.'
    ui_item 'install_zsh_plugins' 'Install autosuggestions, syntax highlighting and z.'
    ui_item 'install_hack_nerd_font' 'Install Hack Nerd Font.'

    UI_LABEL_WIDTH=0
    ui_columns 'install_xcode_command_line_tools'
    ui_section 'macOS helpers'
    ui_item 'install_homebrew' 'Install Homebrew if missing; reuse an existing installation.'
    ui_item 'install_xcode_command_line_tools' 'Install Apple command-line tools.'

    ui_section 'Examples'
    UI_LABEL_WIDTH=0
    ui_columns 'Preview a helper'
    ui_value 'Full setup' 'bash .scripts/setup.sh'
    ui_value 'Preview setup' 'bash .scripts/setup.sh --dry-run'
    ui_value 'Git only' 'bash .scripts/setup.sh -c configure_git'
    ui_value 'Preview a helper' 'bash .scripts/setup.sh --dry-run -c symlink_dotfiles'
    ui_value 'Revert setup' 'bash .scripts/setup.sh -c uninstall'
    ui_value 'Preview revert' 'bash .scripts/setup.sh --dry-run -c uninstall'

    ui_section 'Before you start'
    printf '  Run as your normal user. System packages may require sudo.\n'
    printf '  Changes wait for final confirmation. Dry runs never apply changes.\n'
    printf '  Tool helpers check network access; configuration and revert helpers skip it.\n'
    printf '  If the check fails, choose Continue offline. There is no --offline flag.\n'
    printf '  install_nvm may update Node package managers; use install_dependencies to choose tools.\n\n'
}

tool_selected() {
    [[ "${NETWORK_STATE:-unchecked}" != offline ]] || return 1
    [[ "${TOOL_SELECTION_SET:-false}" != true ]] && return 0
    local index
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        if [[ "${TOOL_IDS[$index]}" == "$1" ]]; then [[ "${TOOL_CHOICES[$index]}" == true ]]; return; fi
    done
    return 1
}

show_tool_choices() {
    if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then
        ui_value 'Tool installation' 'Skipped: offline mode' "$UI_PROGRESS"
        return 0
    fi
    local index selected=false reused='' missing=''
    for ((index=0; index<${#PREREQUISITE_LABELS[@]}; index++)); do
        if [[ "${PREREQUISITE_STATES[$index]}" == installed ]]; then
            reused+="${reused:+, }${PREREQUISITE_LABELS[$index]}"
        else
            missing+="${missing:+, }${PREREQUISITE_LABELS[$index]}"
        fi
    done
    [[ -z "$reused" ]] || ui_value 'Reuse prerequisites' "$reused" "$UI_SUCCESS"
    if [[ -n "$missing" ]]; then ui_value 'Install prerequisites' "$missing"; selected=true; fi
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        if [[ "${TOOL_CHOICES[$index]}" == true ]]; then
            local action='Install'
            if [[ "${TOOL_STATES[$index]}" == installed ]]; then action=Reuse; fi
            ui_value "$action" "${TOOL_LABELS[$index]}"
            selected=true
        fi
    done
    [[ "$selected" == true ]] || ui_value 'Optional tools' 'None selected'
}

show_helper_tool_choices() {
    local ids=() id
    local TOOL_NODE_BIN
    TOOL_NODE_BIN="$(default_node_bin)" || TOOL_NODE_BIN=''
    case "$1" in
        install_nvm)
            if [[ -s "${NVM_DIR:-$HOME/.nvm}/nvm.sh" ]]; then ui_value 'Reuse' 'NVM'
            else ui_value 'Install' 'NVM'; fi
            probe_tool_status node
            if [[ "$TOOL_STATE" == installed ]]; then ui_value 'Reuse default Node' "$TOOL_NODE_BIN"
            else ui_value 'Install' 'Node LTS; set the NVM default'; fi
            ui_value 'Install / update' 'Corepack latest in the default Node runtime'
            ui_value 'Enable / provision' 'Yarn stable and pnpm latest via Corepack'
            return ;;
        install_github_cli) ids=(gh) ;;
        install_starship) ids=(starship) ;;
        install_eza) ids=(eza) ;;
        install_hack_nerd_font) ids=(font) ;;
        install_zsh_plugins) ids=(autosuggestions highlighting z) ;;
        install_homebrew) ui_value 'Ensure installed' 'Homebrew; reuse an existing installation'; return ;;
        install_xcode_command_line_tools) ui_value 'Ensure installed' 'Xcode Command Line Tools; reuse an existing installation'; return ;;
    esac
    for id in ${ids[@]+"${ids[@]}"}; do
        probe_tool_status "$id"
        if [[ "$TOOL_STATE" == installed ]]; then ui_value 'Reuse' "$(tool_label "$id")"
        else ui_value 'Install' "$(tool_label "$id")"; fi
    done
}

check_prerequisites() {
    tool_package_map prerequisites
    local ids=(${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"})
    local labels=('Zsh' 'Git' 'curl' 'CA certificates')
    local index installed state
    local states=() UI_TOOL_NAME_WIDTH=0
    PREREQUISITE_LABELS=() PREREQUISITE_STATES=()
    if [[ "$PLATFORM" == macos ]]; then
        ids=(xcode homebrew)
        labels=('Xcode Command Line Tools' 'Homebrew')
    fi
    ui_section 'Prerequisites' "${#ids[@]}"
    if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then
        ui_value 'Offline mode' 'Prerequisites are checked locally; missing tools will not be installed.' "$UI_PROGRESS"
    else
        ui_item 'Required' 'Missing prerequisites will be installed after final confirmation.'
    fi
    ui_value 'Read only' 'Nothing is installed or changed during these checks.' "$UI_SUCCESS"
    printf '\n'
    for ((index=0; index<${#ids[@]}; index++)); do
        if (( ${#labels[$index]} > UI_TOOL_NAME_WIDTH )); then UI_TOOL_NAME_WIDTH="${#labels[$index]}"; fi
        installed=false
        case "${ids[$index]}" in
            xcode) if xcode-select -p >/dev/null 2>&1; then installed=true; fi ;;
            homebrew) if command -v brew >/dev/null 2>&1; then installed=true; fi ;;
            *) if package_installed "${ids[$index]}"; then installed=true; fi ;;
        esac
        state=missing
        if [[ "$installed" == true ]]; then
            state=installed
        fi
        states+=("$state")

    done
    PREREQUISITE_LABELS=("${labels[@]}") PREREQUISITE_STATES=("${states[@]}")
    for ((index=0; index<${#ids[@]}; index++)); do
        ui_tool_result "${labels[$index]}" "$(installation_status_text "${states[$index]}")" "$(ui_installation_color "${states[$index]}")"
    done
}

plan_tools() {
    TOOL_SELECTION_SET=true
    TOOL_IDS=(gh lfs starship eza font autosuggestions highlighting z go python node corepack yarn pnpm bun)
    if [[ "$PLATFORM" != macos ]]; then TOOL_IDS+=(docker); fi
    TOOL_LABELS=()
    local tool_id
    for tool_id in "${TOOL_IDS[@]}"; do TOOL_LABELS+=("$(tool_label "$tool_id")"); done
    TOOL_CHOICES=() TOOL_STATES=()
    local index status
    local TOOL_SELECTABLE_INDICES=()
    local UI_TOOL_NAME_WIDTH=0
    local TOOL_NODE_BIN
    TOOL_NODE_BIN="$(default_node_bin)" || TOOL_NODE_BIN=''
    check_prerequisites
    ui_section 'Tool availability' "${#TOOL_IDS[@]}"
    ui_item 'Availability' 'Check local installations. Existing tools are reused; updates are left to you.'
    printf '\n'
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        probe_tool_status "${TOOL_IDS[$index]}"
        TOOL_STATES+=("$TOOL_STATE")
        if (( ${#TOOL_LABELS[$index]} > UI_TOOL_NAME_WIDTH )); then UI_TOOL_NAME_WIDTH="${#TOOL_LABELS[$index]}"; fi

        if [[ "${NETWORK_STATE:-unchecked}" != offline && "$TOOL_STATE" == missing ]]; then TOOL_CHOICES+=(true); else TOOL_CHOICES+=(false); fi
    done
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        status="$(installation_status_text "${TOOL_STATES[$index]}")"
        ui_tool_result "${TOOL_LABELS[$index]}" "$status" "$(ui_installation_color "${TOOL_STATES[$index]}")"
    done
    if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then
        ui_value 'Skipped' 'Tool selection and installation: offline mode.' "$UI_PROGRESS"
        return 0
    fi
    ui_done 'Tool checks complete. Review the results and choose what to install below.'
    # A missing manager needs Node and Corepack even if those are already present.
    select_tool_dependencies
    tool_selection_indices
    ui_section 'Tools to install'
    ui_item 'Selection' 'Missing tools start selected; installed tools are reused and hidden.'
    ui_value 'Apply later' 'Nothing is installed until you approve the final review.' "$UI_SUCCESS"
    local dependency_visible=false index
    for index in ${TOOL_SELECTABLE_INDICES[@]+"${TOOL_SELECTABLE_INDICES[@]}"}; do
        case "${TOOL_IDS[$index]}" in node|corepack|yarn|pnpm) dependency_visible=true ;; esac
    done
    if [[ "$dependency_visible" == true ]]; then
        ui_item 'Dependencies' 'Yarn/pnpm need Corepack and Node; dependencies are selected automatically.'
        printf '    Deselecting a dependency clears its dependent tools.\n'
    fi
    if [[ "$PLATFORM" != macos ]] && tool_requested bun; then ui_item 'Bun' 'Independent of Node; installs unzip if needed.'; fi
    if (( ${#TOOL_SELECTABLE_INDICES[@]} == 0 )); then
        ui_done 'All optional tools are installed. No tool selections needed.'
        return 0
    fi
    ui_tool_selector || return 1
}

print_setup_preview() {
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}"
    ui_columns 'Overwrite without backup' 'Install prerequisites'
    ui_item 'Platform' "$PLATFORM"
    ui_item 'Repository' "$DOTFILES_DIR"
    ui_section 'Tool actions'
    show_tool_choices
}

plan_shell_configuration() {
    local target source index config_steps=0
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    LINK_PLAN_TARGETS=() LINK_PLAN_SOURCES=() LINK_PLAN_ACTIONS=()
    local targets=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv")
    local sources=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv")
    local existing_files=''
    UI_LABEL_WIDTH=0
    ui_columns 'Zsh folder' 'Existing files'
    ui_symlink_columns ${targets[@]+"${targets[@]}"}
    ui_section 'Shell configuration' 2
    ui_step 1 2 'Personal login profile'
    UI_TOTAL=0 UI_STEP=1
    plan_zprofile || return 1
    ui_step 2 2 'Link configuration files'
    UI_STEP=2
    printf '  Zsh will load the repo configuration through these links.\n'
    ui_value 'Zsh folder' "${ZDOTDIR:-$HOME}"
    printf '  Each arrow points from a file in this folder to its repo source.\n\n'
    for index in 0 1; do
        ui_symlink "${targets[$index]}" "${sources[$index]}"
        if [[ ( -e "${targets[$index]}" || -L "${targets[$index]}" ) &&
            ! ( -L "${targets[$index]}" && "$(readlink "${targets[$index]}")" == "${sources[$index]}" ) ]]; then
            config_steps=$((config_steps + 1))
            existing_files+="${existing_files:+, }${targets[$index]##*/}"
        fi
    done
    local policy=replace
    if (( config_steps > 0 )); then
        printf '\n'
        ui_value 'Existing files' "$existing_files" "$UI_PROGRESS"
        printf '  Your next choice applies to these existing files.\n'
        printf '  Missing files will be linked; files already linked to this repo stay as they are.\n'
        UI_TOTAL=0
        ui_link_choice || return 1
        policy="$LINK_CHOICE"
    else
        printf '  No choices needed. Missing links will be created; existing repo links will be kept.\n'
    fi
    ui_value 'Apply later' 'Links are created only after final confirmation.' "$UI_SUCCESS"
    for index in 0 1; do
        target="${targets[$index]}"
        source="${sources[$index]}"
        LINK_PLAN_TARGETS+=("$target")
        LINK_PLAN_SOURCES+=("$source")
        if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then
            LINK_PLAN_ACTIONS+=(keep)
        elif [[ -e "$target" || -L "$target" ]]; then
            LINK_PLAN_ACTIONS+=("$policy")
        else
            LINK_PLAN_ACTIONS+=(create)
        fi
    done
}

collect_setup_choices() {
    local requested="$1" choice=''
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    SETUP_PLANNED=false
    GIT_PLAN_ENABLED=false
    ZED_PLAN_ENABLED=false
    ZED_PLAN_TARGETS=() ZED_PLAN_SOURCES=() ZED_PLAN_ACTIONS=()
    LINK_PLAN_TARGETS=()
    LINK_PLAN_ACTIONS=()
    LINK_PLAN_SOURCES=()
    PROFILE_PLAN=skip
    PROFILE_TARGET="${ZDOTDIR:-$HOME}/.zprofile"
    TOOL_SELECTION_SET=false
    case "$requested" in full|install_dependencies) plan_tools || return 1 ;; esac
    case "$requested" in symlink_warp) plan_warp_configuration || return 1 ;; esac
    case "$requested" in
        uninstall|revert_setup)
            plan_uninstall || return 1
            plan_package_removal || return 1 ;;
    esac
    case "$requested" in
        full|configure_git) plan_git_configuration || return 1 ;;
    esac
    case "$requested" in
        full|symlink_dotfiles)
            plan_shell_configuration || return 1
            ;;
    esac

}

show_setup_choices() {
    local requested="$1" index
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    ui_columns 'Overwrite without backup' 'Install prerequisites'
    ui_symlink_columns ${LINK_PLAN_TARGETS[@]+"${LINK_PLAN_TARGETS[@]}"} ${ZED_PLAN_TARGETS[@]+"${ZED_PLAN_TARGETS[@]}"}
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_symlink_columns ${UNINSTALL_TARGETS[@]+"${UNINSTALL_TARGETS[@]}"}
    fi
    ui_section 'Review & confirm'
    if [[ "$requested" == full ]]; then
        print_setup_preview
    else
        ui_value 'Platform' "$PLATFORM"
        ui_value 'Task' "${requested//_/ }"
        if [[ "$requested" == install_dependencies ]]; then
            ui_section 'Tool actions'
            show_tool_choices
        elif [[ "$requested" == install_* ]]; then
            ui_section 'Tool actions'
            show_helper_tool_choices "$requested"
        fi
    fi
    if [[ "$GIT_PLAN_ENABLED" == true ]]; then
        ui_section 'Git settings'
        show_git_choices
    elif [[ "$requested" == full || "$requested" == configure_git ]]; then
        ui_section 'Git settings'
        ui_item 'Keep' 'Current Git settings'
    fi
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_section 'Configuration files'
        for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
            [[ "${UNINSTALL_CONFIG_VISIBLE[$index]:-true}" == true ]] || continue
            case "${UNINSTALL_ACTIONS[$index]}" in
                restore)
                    ui_value 'Restore file' "${UNINSTALL_TARGETS[$index]}"
                    ui_value 'From backup' "${UNINSTALL_BACKUPS[$index]}" "$UI_SUCCESS" ;;
                remove)
                    if [[ -n "${UNINSTALL_SOURCES[$index]}" ]]; then
                        ui_link_action remove "${UNINSTALL_TARGETS[$index]}" "$(readlink "${UNINSTALL_TARGETS[$index]}" 2>/dev/null || printf %s "${UNINSTALL_SOURCES[$index]}")"
                    else
                        ui_value 'Remove file' "${UNINSTALL_TARGETS[$index]}"
                    fi ;;
                keep) ui_value 'Keep unchanged' "${UNINSTALL_TARGETS[$index]}" "$UI_MUTED" ;;
            esac
        done
        ui_section 'Tool actions'
        ui_value 'Keep unchanged' 'Checkout, unrelated configuration and pre-existing packages' "$UI_MUTED"
        show_package_removal_choices
    fi
    if [[ "$requested" == full || "$requested" == symlink_dotfiles || "$requested" == symlink_warp || "${ZED_PLAN_ENABLED:-false}" == true || ${#ZED_PLAN_TARGETS[@]} -gt 0 ]]; then
        ui_section 'Configuration files'
        show_zed_choices
        show_link_choices
    fi
    if [[ "$requested" == full || "$requested" == symlink_dotfiles ]]; then
        if [[ "$PROFILE_PLAN" == keep ]]; then
            ui_item 'Personal profile' "Keep $PROFILE_TARGET unchanged"
        else
            ui_item 'Personal profile' "$PROFILE_PLAN: $PROFILE_TARGET (regular file, no symlink)"
        fi
    fi
}

show_setup_troubleshooting() {
    local advice='If setup or installed tools have issues, update your system and retry setup.'
    if [[ "$PLATFORM" == arch ]]; then advice="$advice On Arch, run sudo pacman -Syu."; fi
    ui_value 'Troubleshooting' "$advice" "$UI_PROGRESS"
}

show_next_actions() {
    if [[ "$requested" == symlink_warp ]]; then
        ui_section 'Next steps'
        ui_value 'Warp' 'Review the theme path and startup directory in the linked files before using them.' "$UI_PROGRESS"
        return 0
    fi
    [[ "$requested" == full || "$requested" == symlink_dotfiles || "$requested" == configure_git || "$requested" == install_* ]] || return 0
    ui_section 'Next steps'
    if (( ${#LINK_PLAN_TARGETS[@]} > 0 )); then
        ui_value 'Shell' 'Open a new Zsh terminal. If needed, choose Zsh as your login shell with chsh.'
    fi
    if [[ "${TOOL_SELECTION_SET:-false}" == true ]] && tool_requested font; then
        ui_value 'Font' 'Select Hack Nerd Font in your terminal settings.'
    fi
    if [[ "${GIT_PLAN_ENABLED:-false}" == true && "${GIT_PLAN_SIGN:-false}" == true ]]; then
        ui_value 'Signing' 'Verify your signing key and program before your first commit.' "$UI_PROGRESS"
    fi
    if [[ "${TOOL_SELECTION_SET:-false}" == true ]] && tool_requested docker; then
        ui_value 'Docker' 'Start the Docker service when you are ready to use containers.'
    fi
}

main() {
    local filtered_args=() argument
    UI_PLAIN=false
    for argument in "$@"; do
        if [[ "$argument" == --plain ]]; then UI_PLAIN=true; else filtered_args+=("$argument"); fi
    done
    set -- ${filtered_args[@]+"${filtered_args[@]}"}
    if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
        usage
        return
    fi
    local dry_run=false requested=full
    if [[ "${1:-}" == --dry-run ]]; then
        dry_run=true
        shift
    fi
    detect_platform
    if [[ "${1:-}" == -c && $# == 2 ]]; then
        requested="$2"
        case "$requested" in
            uninstall|revert_setup|configure_git|symlink_dotfiles|symlink_warp|install_nvm|install_dependencies|install_github_cli|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font) ;;
            install_xcode_command_line_tools|install_homebrew)
                [[ "$PLATFORM" == macos ]] || { echo "$requested is macOS-only." >&2; return 1; } ;;
            *) echo "Unknown command: $requested" >&2; return 1 ;;
        esac
    elif [[ $# != 0 ]]; then
        usage
        return 1
    fi
    ui_init
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_title 'Revert dotfiles setup'
    elif [[ "$requested" == symlink_warp ]]; then
        ui_title 'Link Warp configuration'
    else
        ui_title 'Terminal setup'
    fi
    if [[ "$dry_run" == true ]]; then
        ui_item 'Mode' 'Dry run: no installation, configuration changes or removals'
        printf 'Choose your options and review the plan, then press Enter to exit the preview.\n'
    else
        printf 'Choose your options, review the plan, then confirm to apply.\n'
        printf 'Your answers build the plan. Changes start only after the final confirmation.\n'
    fi
    NETWORK_STATE=unchecked
    case "$requested" in
        full|install_*) network_check || { ui_done 'Canceled. No changes made.'; return 0; } ;;
    esac
    if [[ "$NETWORK_STATE" == offline && "$requested" == install_* ]]; then
        ui_value 'Tool installation' 'Skipped: offline mode' "$UI_PROGRESS"
        ui_done 'No changes made. Run again with network access to install tools.'
        return 0
    fi
    local planning_result=0
    collect_setup_choices "$requested" || planning_result=$?
    if (( planning_result != 0 )); then
        if [[ "$UI_CANCELED" == true ]]; then ui_done 'Canceled. No changes made.'; return 0; fi
        ui_value 'Planning failed' 'No changes made. Resolve the reported error and retry.' "$UI_MISSING" >&2
        return "$planning_result"
    fi
    show_setup_choices "$requested"
    local proceed=''
    UI_TOTAL=0 UI_STEP=0
    if [[ "$dry_run" == true ]]; then
        ui_section 'Dry run complete'
        ui_done 'No changes made. Press Enter to exit.'
        while read -r proceed; do [[ -n "$proceed" ]] || break; printf '  Press Enter to exit.\n'; done
        return 0
    fi
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_ask 'Continue with reverting setup?' '[y/N] default: cancel' \
            'Apply the listed restore and removal actions.' 'Cancel without changes.'
    elif [[ "$requested" == symlink_warp ]]; then
        ui_ask 'Continue with linking Warp configuration?' '[y/N] default: cancel' \
            'Apply the listed links and backup choices.' 'Cancel without changes.'
    else
        ui_ask 'Continue with setup?' '[y/N] default: cancel' \
            'Install missing tools and apply the listed configuration.' 'Cancel without changes.'
    fi
    if ! ui_read_boolean proceed false || [[ "$proceed" != true ]]; then
        ui_done 'Canceled. No changes made.'
        return 0
    fi
    SETUP_PLANNED=true
    ui_section 'Applying changes'
    case "$requested" in
        full|uninstall|revert_setup) ;;
        *) ui_step 1 1 "${requested//_/ }" ;;
    esac
    local apply_result=0
    (
    APPLY_TASK="${requested//_/ }"
    INSTALL_TRACKING_STARTED=false
    trap 'result=$?
        if [[ "$INSTALL_TRACKING_STARTED" == true ]]; then
            finish_install_tracking || {
                if (( result == 0 )); then result=1; APPLY_TASK="Save installation record"; fi
            }
        fi
        if (( result != 0 )); then
            ui_value "Failed" "$APPLY_TASK" "$UI_MISSING" >&2
            ui_value "Recovery" "Retry this command, or preview a revert: bash .scripts/setup.sh --dry-run -c uninstall"
            show_setup_troubleshooting
        fi
        exit "$result"' EXIT
    case "$requested" in
        full|install_*)
            if [[ "$NETWORK_STATE" != offline ]]; then
                begin_install_tracking
                INSTALL_TRACKING_STARTED=true
            fi ;;
    esac
    if [[ "${1:-}" == -c ]]; then
        [[ $# == 2 ]] || { usage; return 1; }
        case "$2" in
            uninstall|revert_setup)
                local revert_steps=1
                if [[ "$UNINSTALL_PACKAGES" == true ]] && (( ${#UNINSTALL_VALUES[@]} > 0 )); then revert_steps=2; fi
                APPLY_TASK='Restore backups and remove configuration'
                ui_step 1 "$revert_steps" "$APPLY_TASK"
                revert_setup || exit $?
                if (( revert_steps == 2 )); then APPLY_TASK='Remove selected packages and runtimes'; ui_step 2 2 "$APPLY_TASK"; fi
                remove_tracked_packages || exit $? ;;
            configure_git|symlink_dotfiles|symlink_warp) "$2" || exit $? ;;
            install_nvm|install_github_cli) "$2" ;;
            install_dependencies) install_dependencies || exit $?
                if tool_selected node; then install_nvm || exit $?; fi ;;
            install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font)
                if [[ "$PLATFORM" == macos ]]; then
                    "$2"
                else
                    case "$2" in
                        install_starship) install_linux_starship ;;
                        install_eza) install_linux_eza ;;
                        install_zsh_plugins) install_linux_plugins ;;
                        install_hack_nerd_font) install_linux_hack_nerd_font ;;
                    esac
                fi ;;
            install_xcode_command_line_tools|install_homebrew)
                [[ "$PLATFORM" == macos ]] || { echo "$2 is macOS-only." >&2; return 1; }
                "$2" ;;
            *) echo "Unknown command: $2" >&2; return 1 ;;
        esac
    elif [[ $# == 0 ]]; then
        local apply_steps=4 git_step=2 shell_step=3
        if [[ "$NETWORK_STATE" == offline ]]; then
            apply_steps=2 git_step=1 shell_step=2
        else
            APPLY_TASK='Install terminal tools and runtimes'
            ui_step 1 4 "$APPLY_TASK"
            install_dependencies || exit $?
        fi
        APPLY_TASK='Apply Git settings'
        ui_step "$git_step" "$apply_steps" "$APPLY_TASK"
        configure_git || exit $?
        APPLY_TASK='Link shell configuration'
        ui_step "$shell_step" "$apply_steps" "$APPLY_TASK"
        symlink_dotfiles || exit $?
        if [[ "$NETWORK_STATE" != offline ]]; then
            APPLY_TASK='Set up selected Node tools'
            ui_step 4 4 "$APPLY_TASK"
            if tool_selected node; then install_nvm || exit $?; else ui_item 'Skipped' 'Node, Corepack, Yarn and pnpm'; fi
        fi
    else
        usage
        return 1
    fi
    )
    apply_result=$?
    (( apply_result == 0 )) || return "$apply_result"
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_done 'Revert complete. Open a new terminal.'
    elif [[ "$requested" == symlink_warp ]]; then
        ui_done 'Warp configuration linked.'
    elif [[ "$NETWORK_STATE" == offline ]]; then
        ui_done 'Configuration complete. Tool installation skipped: offline mode.'
    else
        ui_done 'Setup complete. Open a new Zsh terminal to load the configuration.'
        show_setup_troubleshooting
    fi
    show_next_actions
    if [[ "${GIT_PLAN_ENABLED:-false}" == true && "${GIT_PLAN_SIGN:-false}" == true && -n "${GIT_SIGNING_STATUS:-}" ]]; then
        ui_value 'Signing readiness' "$GIT_SIGNING_STATUS" "$UI_PROGRESS"
    fi
}

# Allow checks to source functions without running the installer.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
