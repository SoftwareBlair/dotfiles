#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"
source "$SCRIPT_DIR/linux.sh"
source "$SCRIPT_DIR/state.sh"
source "$SCRIPT_DIR/tools.sh"

install_xcode_command_line_tools() {
    ui_section "Checking for Xcode Command Line Tools..."
    if xcode-select -p &>/dev/null; then
        printf '  %s\n' "Xcode Command Line Tools are already installed."
        

    else
        printf '  %s\n' "Xcode Command Line Tools are not installed. Installing now..."
        run_with_sudo xcode-select --install
    fi

    printf '\n'
}

# https://brew.sh
install_homebrew() {
    ui_section "Checking for Homebrew..."
    if command -v brew &>/dev/null; then
        printf '  %s\n' "Homebrew is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update Homebrew?" "[y/N] default: no" \
                'Refresh Homebrew package information.' \
                'Skip the Homebrew refresh.'
            read -r update_brew
        fi
        if [[ $update_brew = [Yy]* ]]; then
            printf '  %s\n' "Updating Homebrew..."
            brew update
        else
            printf '  %s\n' "Skipping Homebrew update."
        fi
    else
        printf '  %s\n' "Homebrew is not installed. Installing now..."
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

        local brew_bin
        if [[ -x /opt/homebrew/bin/brew ]]; then
            brew_bin=/opt/homebrew/bin/brew
        else
            brew_bin=/usr/local/bin/brew
        fi
        eval "$("$brew_bin" shellenv)"
    fi

    printf '\n'
}

plan_git_configuration() {
    GIT_PLAN_ENABLED=false
    GIT_PLAN_FILES=()
    ZED_PLAN_ENABLED=false
    ZED_PLAN_TARGETS=() ZED_PLAN_SOURCES=() ZED_PLAN_ACTIONS=()
    local consent='' file existing=false
    if [[ -n "${GIT_CONFIG_GLOBAL:-}" ]]; then
        GIT_PLAN_FILES=("$GIT_CONFIG_GLOBAL")
    else
        GIT_PLAN_FILES=("$HOME/.gitconfig" "${XDG_CONFIG_HOME:-$HOME/.config}/git/config")
    fi
    for file in "${GIT_PLAN_FILES[@]}"; do
        [[ ! -e "$file" ]] || existing=true
    done
    ui_section 'Git settings' 1
    if [[ "$existing" == true ]]; then show_existing_git_configuration; fi
    ui_ask 'Configure Git identity and common settings?' '[y/N] default: keep current settings' \
        'Ask for your name and email; configure Git defaults and back up existing config.' \
        'Skip Git configuration and keep your current settings.'
    read -r consent || return 1
    if [[ ! "$consent" =~ ^[Yy]$ ]]; then return 0; fi
    ui_section 'Git details' 4
    ui_ask 'Git name'
    read -r GIT_PLAN_NAME || return 1
    ui_ask 'Git email'
    read -r GIT_PLAN_EMAIL || return 1
    [[ -n "$GIT_PLAN_NAME" && -n "$GIT_PLAN_EMAIL" ]] || { echo 'Git name and email are required.' >&2; return 1; }
    GIT_PLAN_EDITOR=''
    GIT_PLAN_GPG_PROGRAM=''
    ui_ask 'Git editor command (optional)' '[no default; Enter keeps the current setting]'
    read -r GIT_PLAN_EDITOR || return 1
    if [[ -n "$GIT_PLAN_EDITOR" ]]; then
        UI_TOTAL=0
        plan_git_boolean GIT_PLAN_EDITOR_WAIT 'Append --wait to the editor command?' \
            'Add --wait so a compatible editor waits until the commit message is closed.' \
            'Use the entered command as written; it must wait for editing to finish.' || return 1
        if [[ "$GIT_PLAN_EDITOR_WAIT" == true ]]; then GIT_PLAN_EDITOR+=' --wait'; fi
        local editor_executable="${GIT_PLAN_EDITOR%% *}"
        editor_executable="${editor_executable##*/}"
        if [[ "$editor_executable" == zed ]]; then plan_zed_configuration || return 1; fi
    fi
    ui_step 4 4 'Select Git settings'
    UI_TOTAL=0
    ui_item 'Selection' 'Selected settings are enabled (true); deselected settings are disabled (false).'
    ui_item 'Defaults' 'All four settings start selected. Changes wait for final confirmation.'
    local UI_SELECT_LABELS=('Rebase on pull' 'Sign commits' 'Prune tags' 'Reuse conflict resolutions')
    local UI_SELECT_DETAILS=(
        'pull.rebase: replay local commits on incoming commits'
        'commit.gpgsign: requires a working signing key and program'
        'fetch.pruneTags: with pruning enabled, delete tags absent from the remote'
        'rerere.enabled: record and reuse matching conflict resolutions'
    )
    local UI_SELECT_CHOICES=(true true true true)
    ui_multiselect || return 1
    GIT_PLAN_REBASE="${UI_SELECT_CHOICES[0]}"
    GIT_PLAN_SIGN="${UI_SELECT_CHOICES[1]}"
    GIT_PLAN_PRUNE_TAGS="${UI_SELECT_CHOICES[2]}"
    GIT_PLAN_RERERE="${UI_SELECT_CHOICES[3]}"
    if [[ "$GIT_PLAN_SIGN" == true ]]; then
        local signing_format signing_program
        signing_format="$(command -v git >/dev/null && git config --global --includes --get gpg.format || :)"
        signing_program="$(command -v git >/dev/null && git config --global --includes --get gpg.program || :)"
        if [[ -z "$signing_program" && ( -z "$signing_format" || "$signing_format" == openpgp ) ]]; then
            GIT_PLAN_GPG_PROGRAM="$(type -P gpg || :)"
            if [[ -z "$GIT_PLAN_GPG_PROGRAM" ]]; then
                ui_item 'Signing setup needed' 'GPG was not found. Install GPG and configure a signing key before making signed commits.'
            fi
        fi
    fi
    GIT_PLAN_ENABLED=true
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
    local LINK_PLAN_TARGETS=("${ZED_PLAN_TARGETS[@]}")
    local LINK_PLAN_SOURCES=("${ZED_PLAN_SOURCES[@]}")
    local LINK_PLAN_ACTIONS=("${ZED_PLAN_ACTIONS[@]}")
    symlink_dotfile '.config/zed/settings.json' "${ZED_PLAN_TARGETS[0]}"
    symlink_dotfile '.config/zed/themes/houston.json' "${ZED_PLAN_TARGETS[1]}"
}

# Default-yes configuration choices reject invalid answers before applying.
plan_git_boolean() {
    local variable="$1" choice
    ui_ask "$2" '[Y/n] default: yes' "$3" "$4"
    while read -r choice; do
        case "$choice" in
            ''|y|Y) printf -v "$variable" '%s' true; return 0 ;;
            n|N) printf -v "$variable" '%s' false; return 0 ;;
            *) printf '  Enter y or n: ' ;;
        esac
    done
    return 1
}

show_existing_git_configuration() {
    local file key value
    local UI_LABEL_WIDTH=0
    ui_columns 'Existing Git configuration' 'init.defaultBranch' 'Preview unavailable'
    ui_item 'Existing Git configuration' 'Identity and common global settings'
    for file in "${GIT_PLAN_FILES[@]}"; do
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

show_git_choices() {
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}" UI_LINK_NAME_WIDTH="${UI_LINK_NAME_WIDTH:-0}"
    ui_columns 'fetch.pruneTags' 'Zed configuration' 'Overwrite without backup'
    ui_symlink_columns "${ZED_PLAN_TARGETS[@]}"
    ui_value 'Identity' "$GIT_PLAN_NAME <$GIT_PLAN_EMAIL>"
    if [[ "$GIT_PLAN_REBASE" == true ]]; then
        ui_value 'Pull behavior' 'Enable rebase'
    else
        ui_value 'Pull behavior' 'Use merge-based pulls'
    fi
    ui_value 'core.editor' "${GIT_PLAN_EDITOR:-not set}"
    ui_value 'commit.gpgsign' "$GIT_PLAN_SIGN"
    ui_value 'fetch.pruneTags' "$GIT_PLAN_PRUNE_TAGS"
    ui_value 'rerere.enabled' "$GIT_PLAN_RERERE"
    ui_value 'gpg.program' "${GIT_PLAN_GPG_PROGRAM:-Keep current setting (or Git default)}"
    ui_value 'Backup' 'Existing Git configuration, if present'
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
    local file backup
    for file in "${GIT_PLAN_FILES[@]}"; do
        if [[ -f "$file" ]]; then
            backup="$(mktemp -d "${file}.backup.XXXXXX")"
            cp -p "$file" "$backup/original"
            printf 'Backup: %s/original\n' "$backup"
        fi
    done
        echo "Setting git config values..."
        git config --global user.name "$GIT_PLAN_NAME"
        git config --global user.email "$GIT_PLAN_EMAIL"
        [[ -z "$GIT_PLAN_EDITOR" ]] || git config --global core.editor "$GIT_PLAN_EDITOR"
        git config --global commit.gpgsign "$GIT_PLAN_SIGN"
        git config --global fetch.pruneTags "$GIT_PLAN_PRUNE_TAGS"
        git config --global rerere.enabled "$GIT_PLAN_RERERE"
        [[ -z "$GIT_PLAN_GPG_PROGRAM" ]] || git config --global gpg.program "$GIT_PLAN_GPG_PROGRAM"
        git config --global init.defaultBranch main
        git config --global filter.lfs.clean "git-lfs clean -- %f"
        git config --global filter.lfs.smudge "git-lfs smudge -- %f"
        git config --global filter.lfs.process "git-lfs filter-process"
        git config --global filter.lfs.required true
        git config --global alias.hist "log --pretty=format:\"%h %ad | %s%d [%an]\" --graph --date=short"

        git config --global pull.rebase "$GIT_PLAN_REBASE"
        apply_zed_configuration

}

# https://www.nerdfonts.com
install_hack_nerd_font() {
    ui_section "Checking for Hack Nerd Font..."
    if brew list --cask font-hack-nerd-font >/dev/null 2>&1; then
        printf '  %s\n' "Hack Nerd Font is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update Hack Nerd Font?" "[y/N] default: no" \
                'Request an upgrade for the existing Hack Nerd Font installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_hack_nerd_font
        fi
        if [[ $update_hack_nerd_font = [Yy]* ]]; then
            printf '  %s\n' "Updating Hack Nerd Font..."
            brew upgrade font-hack-nerd-font
        else
            printf '  %s\n' "Skipping Hack Nerd Font update."
        fi
    else
        printf '  %s\n' "Hack Nerd Font is not installed. Installing now..."
        brew install --cask font-hack-nerd-font
    fi

    printf '\n'
}

# https://starship.rs
install_starship() {
    ui_section "Checking for Starship..."
    if command -v starship &>/dev/null; then
        printf '  %s\n' "Starship is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update Starship?" "[y/N] default: no" \
                'Request an upgrade for the existing Starship installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_starship
        fi
        if [[ $update_starship = [Yy]* ]]; then
            printf '  %s\n' "Updating Starship..."
            brew upgrade starship
        else
            printf '  %s\n' "Skipping Starship update."
        fi
    else
        printf '  %s\n' "Starship is not installed. Installing now..."
        brew install starship
    fi

    printf '\n'
}

# https://eza.rocks/
install_eza() {
    ui_section "Checking for Eza..."
    if command -v eza &>/dev/null; then
        printf '  %s\n' "Eza is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update Eza?" "[y/N] default: no" \
                'Request an upgrade for the existing Eza installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_eza
        fi
        if [[ $update_eza = [Yy]* ]]; then
            printf '  %s\n' "Updating Eza..."
            brew upgrade eza
        else
            printf '  %s\n' "Skipping Eza update."
        fi
    else
        printf '  %s\n' "Eza is not installed. Installing now..."
        brew install eza
    fi

    printf '\n'
}

show_link_choices() {
    local index
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}" UI_LINK_NAME_WIDTH="${UI_LINK_NAME_WIDTH:-0}"
    ui_columns 'Overwrite without backup' 'Keep unchanged'
    ui_symlink_columns "${LINK_PLAN_TARGETS[@]}"
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        ui_link_action "${LINK_PLAN_ACTIONS[$index]}" "${LINK_PLAN_TARGETS[$index]}" "${LINK_PLAN_SOURCES[$index]}"
    done
}

plan_zprofile() {
    if [[ -e "$PROFILE_TARGET" || -L "$PROFILE_TARGET" ]]; then
        ui_step 2 2 'Personal login profile'
        PROFILE_PLAN=keep
        ui_item 'Keep' "$PROFILE_TARGET already exists; setup will not edit or replace it."
    else
        ui_item 'File' "$PROFILE_TARGET"
        ui_ask 'Create a personal .zprofile file?' '[y/N] default: skip' \
            'Create .zprofile for login-shell settings (regular file, no symlink).' \
            'Do not create a .zprofile.'
        local choice
        read -r choice || return 1
        if [[ "$choice" =~ ^[Yy]$ ]]; then PROFILE_PLAN=create; else PROFILE_PLAN=skip; fi
    fi
}

create_zprofile() {
    [[ "${PROFILE_PLAN:-skip}" == create ]] || return 0
    [[ ! -e "$PROFILE_TARGET" && ! -L "$PROFILE_TARGET" ]] || {
        echo "Profile appeared after planning; rerun setup: $PROFILE_TARGET" >&2
        return 1
    }
    mkdir -p "$(dirname "$PROFILE_TARGET")"
    (
        set -o noclobber
        cat > "$PROFILE_TARGET" <<'PROFILE'
# Personal settings for login Zsh shells.
# This is a regular file, not a link to the dotfiles repository.
# Add login-only environment variables or commands below.
PROFILE
    )
    setup_state_file
    local TRACK_INSTALLS=true
    track_owned_file "$PROFILE_TARGET"
    ui_item 'Created regular file' "$PROFILE_TARGET"
}

symlink_dotfiles() {
    symlink_dotfile ".zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
    symlink_dotfile ".zshenv" "${ZDOTDIR:-$HOME}/.zshenv"
    create_zprofile
}

install_zsh_plugins() {
    local tool package path flag choice prefix
    prefix="$(brew --prefix)"
    for tool in autosuggestions highlighting z; do
        tool_requested "$tool" || continue
        case "$tool" in
            autosuggestions) package=zsh-autosuggestions; path="$prefix/share/$package"; flag=update_zsh_autosuggestions ;;
            highlighting) package=zsh-syntax-highlighting; path="$prefix/share/$package"; flag=update_zsh_syntax_highlighting ;;
            z) package=z; path="$prefix/etc/profile.d/z.sh"; flag=update_z ;;
        esac
        ui_section "Checking for $package..."
        if [[ -e "$path" ]]; then
            choice="${!flag}"
            if [[ "${SETUP_PLANNED:-false}" != true ]]; then
                ui_ask "Update $package?" '[y/N] default: no' \
                    'Request an upgrade of this plugin.' 'Keep the installed version.'
                read -r choice || return 1
            fi
            if [[ "$choice" =~ ^[Yy]$ ]]; then brew upgrade "$package"
            else ui_item 'Keep' "$package"; fi
        else
            brew install "$package"
        fi
    done
}

# https://github.com/nvm-sh/nvm
install_nvm() {
    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    local new_nvm=false new_corepack=false node_status=0 directory existing found new_default=false
    local before_versions=() new_versions=()
    if [[ ! -d "$NVM_DIR" || -z "$(ls -A "$NVM_DIR")" ]]; then new_nvm=true; fi
    if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
        mkdir -p "$NVM_DIR"
        # Pin the installer; do not let it edit shell startup files.
        local installer
        installer="$(mktemp)"
        ui_download 'NVM installer' curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.8/install.sh -o "$installer"
        if PROFILE=/dev/null bash "$installer"; then node_status=0; else node_status=$?; fi
        if [[ "$new_nvm" == true ]]; then track_tree nvm_files "$NVM_DIR"; fi
        [[ "$node_status" == 0 ]] || return "$node_status"
        rm -f "$installer"
    fi
    # NVM is not compatible with nounset in all versions.
    set +u
    source "$NVM_DIR/nvm.sh"
    for directory in "$NVM_DIR"/versions/node/*; do
        [[ ! -d "$directory" ]] || before_versions+=("$directory")
    done
    if [[ "$(nvm version default)" == N/A ]] || { [[ "${TOOL_SELECTION_SET:-false}" == true ]] && tool_index node && [[ "${TOOL_STATES[$TOOL_INDEX]}" == update ]] && tool_selected node; }; then
        if nvm install --lts; then node_status=0; else node_status=$?; fi
        for directory in "$NVM_DIR"/versions/node/*; do
            [[ -d "$directory" ]] || continue
            found=false
            for existing in "${before_versions[@]}"; do
                [[ "$directory" != "$existing" ]] || found=true
            done
            if [[ "$found" == false ]]; then
                new_versions+=("$directory")
                track_tree node "$directory"
            fi
        done
        [[ "$node_status" == 0 ]] || return "$node_status"
        [[ -e "$NVM_DIR/alias/default" || -L "$NVM_DIR/alias/default" ]] || new_default=true
        nvm alias default 'lts/*'
        if [[ "$new_default" == true && -f "$NVM_DIR/alias/default" ]]; then track_owned_file "$NVM_DIR/alias/default"; fi
    fi
    nvm use default
    set -u
    # Corepack is not bundled with every Node release. Install it into the
    # selected NVM version and provision both managers without editing a project.
    (
        cd "$HOME"
        if tool_selected corepack && ! npm list --global --depth=0 corepack >/dev/null 2>&1; then new_corepack=true; fi
        if tool_requested corepack || [[ "$new_corepack" == true ]]; then
            ui_download 'Corepack' npm install --global corepack@latest
            if [[ "$new_corepack" == true ]]; then track_install corepack "$NVM_BIN"; fi
        fi
        local manager
        for manager in yarn pnpm; do
            tool_selected "$manager" || continue
            corepack enable --install-directory "$NVM_BIN" "$manager"
            if tool_requested "$manager"; then
                if [[ "$manager" == yarn ]]; then ui_download 'Yarn stable' corepack install --global yarn@stable
                else ui_download 'pnpm latest' corepack install --global pnpm@latest; fi
            fi
        done
    )
    for directory in "${new_versions[@]}"; do track_tree node "$directory"; done
    if [[ "$new_nvm" == true ]]; then track_tree nvm_files "$NVM_DIR"; fi
}

usage() {
    cat <<'HELP'
Usage: bash .scripts/setup.sh [--dry-run] [-c COMMAND]
Supports macOS, Arch, Fedora and Debian.
Commands: install_dependencies, configure_git, symlink_dotfiles, install_nvm,
          install_starship, install_eza, install_github_cli, install_zsh_plugins,
          install_hack_nerd_font, uninstall,
          install_xcode_command_line_tools, install_homebrew
Run --dry-run to walk through the choices without modifying your machine.
HELP
}

tool_selected() {
    [[ "${TOOL_SELECTION_SET:-false}" != true ]] && return 0
    local index
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        if [[ "${TOOL_IDS[$index]}" == "$1" ]]; then [[ "${TOOL_CHOICES[$index]}" == true ]]; return; fi
    done
    return 1
}

show_tool_choices() {
    if [[ "$PLATFORM" == macos ]]; then
        ui_value 'Required' 'Xcode Command Line Tools, Homebrew' "$UI_SUCCESS"
    else
        ui_value 'Required' 'Zsh, Git, curl, CA certificates' "$UI_SUCCESS"
    fi
    local index selected=false
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        if [[ "${TOOL_CHOICES[$index]}" == true ]]; then
            local action='Install'
            case "${TOOL_STATES[$index]}" in current) action='Reuse' ;; update) action='Update' ;; unknown) action='Install / update if possible' ;; esac
            ui_value "$action" "${TOOL_LABELS[$index]}"
            selected=true
        fi
    done
    [[ "$selected" == true ]] || ui_value 'Optional tools' 'None selected'
}

check_prerequisites() {
    local ids=(zsh git curl ca-certificates)
    local labels=('Zsh' 'Git' 'curl' 'CA certificates')
    local index installed state
    local states=() UI_TOOL_NAME_WIDTH=0 UI_TOOL_VERSION_WIDTH=0
    if [[ "$PLATFORM" == macos ]]; then
        ids=(xcode homebrew)
        labels=('Xcode Command Line Tools' 'Homebrew')
    fi
    ui_section 'Prerequisites'
    ui_item 'Required' 'Missing prerequisites will be installed after final confirmation.'
    ui_value 'Read only' 'Nothing is installed or changed during these checks.' "$UI_SUCCESS"
    printf '\n'
    ui_scan_progress 0 "${#ids[@]}"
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
            state=unknown
            if [[ "$PLATFORM" != macos ]] && native_tool_status "${ids[$index]}"; then state="$TOOL_STATE"; fi
        fi
        states+=("$state")
        ui_scan_progress "$((index+1))" "${#ids[@]}"
    done
    for ((index=0; index<${#ids[@]}; index++)); do
        ui_tool_result "${labels[$index]}" "$(installation_status_text "${states[$index]}")" "$(ui_installation_color "${states[$index]}")"
    done
}

plan_tools() {
    TOOL_SELECTION_SET=true
    TOOL_IDS=(gh starship eza font autosuggestions highlighting z go python node corepack yarn pnpm bun)
    TOOL_LABELS=('GitHub CLI' 'Starship' 'eza' 'Hack Nerd Font' 'Zsh autosuggestions' \
        'Zsh syntax highlighting' 'z directory jumping' 'Go' 'Python + pip' \
        'Node LTS via NVM' 'Corepack (requires Node)' 'Yarn (requires Corepack + Node)' 'pnpm (requires Corepack + Node)' 'Bun')
    if [[ "$PLATFORM" != macos ]]; then TOOL_IDS+=(docker); TOOL_LABELS+=('Docker engine + CLI'); fi
    TOOL_CHOICES=() TOOL_STATES=() TOOL_VERSIONS=() TOOL_CACHE_FLAGS=()
    local index option answer token valid mark status
    local TOOL_SELECTABLE_INDICES=()
    local UI_TOOL_NAME_WIDTH=0 UI_TOOL_VERSION_WIDTH=0
    local tokens=()
    check_prerequisites
    ui_section 'Tool availability'
    ui_item 'Versions' 'Installed versions and available updates before you choose tools.'
    ui_value 'Read only' 'Nothing is installed or changed during these checks.' "$UI_SUCCESS"
    printf '\n'
    ui_scan_progress 0 "${#TOOL_IDS[@]}"
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        probe_tool_status "${TOOL_IDS[$index]}"
        TOOL_STATES+=("$TOOL_STATE") TOOL_VERSIONS+=("$TOOL_VERSION") TOOL_CACHE_FLAGS+=("$TOOL_CACHED")
        if (( ${#TOOL_LABELS[$index]} > UI_TOOL_NAME_WIDTH )); then UI_TOOL_NAME_WIDTH="${#TOOL_LABELS[$index]}"; fi
        if (( ${#TOOL_VERSION} > UI_TOOL_VERSION_WIDTH )); then UI_TOOL_VERSION_WIDTH="${#TOOL_VERSION}"; fi
        ui_scan_progress "$((index+1))" "${#TOOL_IDS[@]}"
        if [[ "$TOOL_STATE" == missing ]]; then TOOL_CHOICES+=(true); else TOOL_CHOICES+=(false); fi
    done
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        status="$(installation_status_text "${TOOL_STATES[$index]}")"
        [[ "${TOOL_CACHE_FLAGS[$index]}" != true ]] || status="$status (cached)"
        ui_tool_result "${TOOL_LABELS[$index]}" "$status" "$(ui_installation_color "${TOOL_STATES[$index]}")" "${TOOL_VERSIONS[$index]}"
    done
    ui_done 'Tool checks complete. Review the results and choose what to install below.'
    # A missing manager needs Node and Corepack even if those are already present.
    select_tool_dependencies
    tool_selection_indices
    ui_section 'Tools to install' 1
    ui_step 1 1 'Select tools'
    ui_value 'Required prerequisites' "$(if [[ "$PLATFORM" == macos ]]; then printf '%s' 'Xcode Command Line Tools, Homebrew'; else printf '%s' 'Zsh, Git, curl, CA certificates'; fi)" "$UI_SUCCESS"
    printf '    Always included: missing prerequisites are installed; existing ones are reused.\n\n'
    ui_item 'Selection' 'Missing tools start selected. Updates and unavailable update checks are optional.'
    printf '    Deselected tools are kept as they are.\n\n'
    ui_item 'Up to date' 'Hidden from this list; reused automatically when needed as dependencies.'
    printf '\n'
    ui_item 'Dependencies' 'Yarn/pnpm require Corepack; Corepack requires Node.'
    printf '    Dependencies are selected automatically. Deselecting one clears dependent tools.\n'
    if [[ "$PLATFORM" != macos ]]; then printf '    Bun is independent; its Linux installer needs unzip, installed if missing.\n'; fi
    printf '\n'
    ui_item 'Update checks' 'Use cached package metadata; unavailable checks are labelled.'
    printf '\n'
    ui_item 'Confirmation' 'Nothing is installed until you approve the final review.'
    if (( ${#TOOL_SELECTABLE_INDICES[@]} == 0 )); then
        ui_done 'All optional tools are up to date. No tool selections needed.'
        return 0
    fi
    if [[ -t 0 && -t 1 && "${TERM:-dumb}" != dumb ]]; then
        ui_tool_selector || return 1
        return
    fi
    printf '  Enter numbers separated by spaces or commas to toggle selections.\n'
    printf '  all selects listed tools; none clears optional tools; Enter accepts the list.\n'
    ui_tool_columns
    while :; do
        for ((option=0; option<${#TOOL_SELECTABLE_INDICES[@]}; option++)); do
            index="${TOOL_SELECTABLE_INDICES[$option]}"
            mark=' '
            [[ "${TOOL_CHOICES[$index]}" != true ]] || mark=x
            ui_tool_option "$index" "$mark" "$((option+1))"
        done
        printf '  > '
        read -r answer || return 1
        case "$answer" in
            '') break ;;
            all|none)
                select_all_tools "$answer" ;;
            *)
                answer="${answer//,/ }"
                read -r -a tokens <<< "$answer"
                valid=true
                [[ ${#tokens[@]} -gt 0 ]] || valid=false
                for token in "${tokens[@]}"; do
                    if [[ ! "$token" =~ ^[1-9][0-9]*$ || ${#token} -gt 2 ]] || (( token > ${#TOOL_SELECTABLE_INDICES[@]} )); then valid=false; fi
                done
                if [[ "$valid" != true ]]; then printf '  Enter listed numbers, all, none, or Enter to continue.\n'; continue; fi
                for token in "${tokens[@]}"; do
                    index="${TOOL_SELECTABLE_INDICES[$((token-1))]}"
                    toggle_tool "$index"
                done ;;
        esac
    done
}

print_setup_preview() {
    local UI_LABEL_WIDTH="${UI_LABEL_WIDTH:-0}"
    ui_columns 'Install / update if possible'
    ui_item 'Platform' "$PLATFORM"
    ui_item 'Repository' "$DOTFILES_DIR"
    ui_section 'Tools to install'
    show_tool_choices
}

collect_setup_choices() {
    local requested="$1" target source choice='' index tool_steps=0 config_steps=0
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    SETUP_PLANNED=false
    GIT_PLAN_ENABLED=false
    LINK_PLAN_TARGETS=()
    LINK_PLAN_ACTIONS=()
    LINK_PLAN_SOURCES=()
    PROFILE_PLAN=skip
    PROFILE_TARGET="${ZDOTDIR:-$HOME}/.zprofile"
    answer=n
    update_brew=n
    update_hack_nerd_font=n
    update_starship=n
    update_eza=n
    update_zsh_autosuggestions=n
    update_zsh_syntax_highlighting=n
    update_z=n
    TOOL_SELECTION_SET=false
    case "$requested" in full|install_dependencies) plan_tools || return 1 ;; esac
    if [[ "$TOOL_SELECTION_SET" == true && "$PLATFORM" == macos ]]; then
        tool_requested starship && update_starship=y
        tool_requested eza && update_eza=y
        tool_requested font && update_hack_nerd_font=y
        tool_requested autosuggestions && update_zsh_autosuggestions=y
        tool_requested highlighting && update_zsh_syntax_highlighting=y
        tool_requested z && update_z=y
    fi
    if [[ "$PLATFORM" == macos ]]; then
        case "$requested" in
            full|install_dependencies) tool_steps=0 ;;
            install_homebrew|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font) tool_steps=1 ;;
        esac
        if (( tool_steps > 0 )); then ui_section 'macOS options' "$tool_steps"; fi
        case "$requested" in
            install_homebrew|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font)
                ui_ask 'Update existing Homebrew tools used by this step?' '[y/N] default: no' \
                    'Refresh Homebrew and request upgrades for existing tools handled by this step.' \
                    'Skip optional Homebrew refresh and tool upgrades; missing tools are still installed.'
                read -r choice || return 1
                if [[ "$choice" =~ ^[Yy]$ ]]; then
                    update_brew=y
                    update_hack_nerd_font=y
                    update_starship=y
                    update_eza=y
                    update_zsh_autosuggestions=y
                    update_zsh_syntax_highlighting=y
                    update_z=y
                fi ;;
        esac
    fi
    case "$requested" in
        uninstall|revert_setup) ui_section 'Configuration and backups'
            plan_uninstall || return 1
            plan_package_removal || return 1 ;;
    esac
    case "$requested" in
        full|configure_git) plan_git_configuration || return 1 ;;
    esac
    case "$requested" in
        full|symlink_dotfiles)
            local targets=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv")
            local sources=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv")
            ui_columns 'Overwrite without backup' 'Personal profile'
            ui_symlink_columns "${targets[@]}"
            ui_section 'Shell configuration' 2
            ui_step 1 2 'Link configuration files'
            UI_STEP=1
            ui_item 'Zsh directory' "${ZDOTDIR:-$HOME}"
            for index in 0 1; do
                ui_symlink "${targets[$index]}" "${sources[$index]}"
                if [[ ( -e "${targets[$index]}" || -L "${targets[$index]}" ) &&
                    ! ( -L "${targets[$index]}" && "$(readlink "${targets[$index]}")" == "${sources[$index]}" ) ]]; then
                    config_steps=$((config_steps + 1))
                fi
            done
            local policy=replace
            if (( config_steps > 0 )); then
                ui_item 'Applies to' 'All existing configuration files listed above that are not already linked to this repo.'
                UI_TOTAL=0
                ui_link_choice || return 1
                policy="$LINK_CHOICE"
            else
                printf '  No choices needed. Missing links will be created; existing repo links will be kept.\n'
            fi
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
            UI_TOTAL=2 UI_STEP=1
            plan_zprofile || return 1
            ;;
    esac

}

show_setup_choices() {
    local requested="$1" index
    local UI_LABEL_WIDTH=0 UI_LINK_NAME_WIDTH=0
    ui_columns 'Update Homebrew tools' 'Overwrite without backup' 'Install / update if possible'
    ui_symlink_columns "${LINK_PLAN_TARGETS[@]}" "${ZED_PLAN_TARGETS[@]}"
    ui_section 'Review & confirm'
    if [[ "$requested" == full ]]; then
        print_setup_preview
    else
        ui_item 'Platform' "$PLATFORM"
        ui_item 'Task' "${requested//_/ }"
        if [[ "$requested" == install_dependencies ]]; then show_tool_choices; fi
    fi
    ui_section 'Selected actions'
    if [[ "$PLATFORM" == macos && "$requested" != uninstall && "$requested" != revert_setup ]]; then
        ui_item 'Update Homebrew tools' "$update_brew"

    fi
    if [[ "$GIT_PLAN_ENABLED" == true ]]; then
        show_git_choices
    else
        ui_item 'Keep' 'Current Git settings'
    fi
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        for ((index=0; index<${#UNINSTALL_TARGETS[@]}; index++)); do
            ui_item "${UNINSTALL_ACTIONS[$index]}" "${UNINSTALL_TARGETS[$index]}"
            if [[ "${UNINSTALL_ACTIONS[$index]}" == restore ]]; then
                ui_item 'From backup' "${UNINSTALL_BACKUPS[$index]}"
            fi
        done
        if [[ "$UNINSTALL_PACKAGES" == true ]]; then
            for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
                ui_item "${UNINSTALL_PACKAGE_ACTIONS[$index]}" "${UNINSTALL_VALUES[$index]} (${UNINSTALL_KINDS[$index]})"
            done
        else
            ui_item 'Keep' 'Installed packages and runtimes'
        fi
        ui_item 'Keep' 'Checkout, unrelated configuration and pre-existing packages'
    fi
    show_link_choices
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

main() {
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
            uninstall|revert_setup|configure_git|symlink_dotfiles|install_nvm|install_dependencies|install_github_cli|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font) ;;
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
    else
        ui_title 'Terminal setup'
    fi
    if [[ "$dry_run" == true ]]; then
        ui_item 'Mode' 'Dry run: no installation, configuration changes or removals'
        printf 'Choose your options and review the plan. Final confirmation only finishes the preview.\n'
    else
        printf 'Choose your options, review the plan, then confirm to apply.\n'
        printf 'Your answers build the plan. Changes start only after the final confirmation.\n'
    fi
    collect_setup_choices "$requested" || { ui_done 'Canceled. No changes made.'; return 0; }
    show_setup_choices "$requested"
    local proceed=''
    UI_TOTAL=0 UI_STEP=0
    if [[ "$dry_run" == true ]]; then
        ui_ask 'Finish dry run?' '[y/N] default: cancel' \
            'Finish the preview without applying any of the listed actions.' \
            'Cancel the preview without changing anything.'
    elif [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_ask 'Continue with reverting setup?' '[y/N] default: cancel' \
            'Apply the listed restore and removal actions.' \
            'Cancel without changing configuration or packages.'
    else
        ui_ask 'Continue with setup?' '[y/N] default: cancel' \
            'Apply the listed installation and configuration actions.' \
            'Cancel without installing or changing anything.'
    fi
    if ! read -r proceed || [[ ! "$proceed" =~ ^[Yy]$ ]]; then
        ui_done 'Canceled. No changes made.'
        return 0
    fi
    if [[ "$dry_run" == true ]]; then
        ui_section 'Dry run complete'
        ui_done 'No changes made. Run again without --dry-run to apply your choices.'
        return 0
    fi
    SETUP_PLANNED=true
    ui_section 'Applying changes'
    case "$requested" in
        full|uninstall|revert_setup) ;;
        *) ui_step 1 1 "${requested//_/ }" ;;
    esac
    (
    if [[ "$requested" != uninstall && "$requested" != revert_setup ]]; then
        trap 'result=$?; if (( result != 0 )); then show_setup_troubleshooting; fi' EXIT
    fi
    case "$requested" in
        full|install_*) begin_install_tracking
            trap 'result=$?; finish_install_tracking; if (( result != 0 )); then show_setup_troubleshooting; fi' EXIT ;;
    esac
    if [[ "${1:-}" == -c ]]; then
        [[ $# == 2 ]] || { usage; return 1; }
        case "$2" in
            uninstall|revert_setup) ui_step 1 2 'Revert configuration'
                revert_setup
                ui_step 2 2 'Apply package removal choices'
                remove_tracked_packages ;;
            configure_git|symlink_dotfiles|install_nvm|install_github_cli) "$2" ;;
            install_dependencies) install_dependencies
                if tool_selected node; then install_nvm; fi ;;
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
        ui_step 1 4 'Install terminal tools and runtimes'
        install_dependencies
        ui_step 2 4 'Apply Git settings'
        configure_git
        ui_step 3 4 'Link shell configuration'
        symlink_dotfiles
        ui_step 4 4 'Set up selected Node tools'
        if tool_selected node; then install_nvm; else ui_item 'Skipped' 'Node, Corepack, Yarn and pnpm'; fi
    else
        usage
        return 1
    fi
    )
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_done 'Revert complete. Open a new terminal.'
    else
        ui_done 'Setup complete. Open a new Zsh terminal to load the configuration.'
        show_setup_troubleshooting
    fi
}

# Allow checks to source functions without running the installer.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
