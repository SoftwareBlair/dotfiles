#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"
source "$SCRIPT_DIR/linux.sh"
source "$SCRIPT_DIR/state.sh"

install_xcode_command_line_tools() {
    ui_section "Checking for Xcode Command Line Tools..."
    if xcode-select -p &>/dev/null; then
        printf '  %s\n' "Xcode Command Line Tools are already installed."
        
        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to check for software updates?" "[y/N] default: no" \
                'Install available macOS software updates.' \
                'Skip macOS software updates.'
            read -r answer
            if [[ $answer = [Yy]* ]]; then
                run_with_sudo softwareupdate -ia --verbose
            else
                printf '  %s\n' "Skipping software updates."
            fi
        fi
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
    if [[ ! "$consent" =~ ^[Yy]$ ]]; then show_git_summary; return 0; fi
    ui_section 'Git details' 7
    ui_ask 'Git name'
    read -r GIT_PLAN_NAME || return 1
    ui_ask 'Git email'
    read -r GIT_PLAN_EMAIL || return 1
    [[ -n "$GIT_PLAN_NAME" && -n "$GIT_PLAN_EMAIL" ]] || { echo 'Git name and email are required.' >&2; return 1; }
    plan_git_boolean GIT_PLAN_REBASE 'Use rebase when pulling?' \
        'Set pull.rebase=true to replay your local commits on top of incoming commits.' \
        'Set pull.rebase=false to use merge-based pulls.' || return 1
    GIT_PLAN_EDITOR=''
    GIT_PLAN_GPG_PROGRAM=''
    ui_ask 'Git editor command (optional)' '[no default; Enter keeps the current setting]'
    read -r GIT_PLAN_EDITOR || return 1
    if [[ -n "$GIT_PLAN_EDITOR" ]]; then
        UI_TOTAL=$((UI_TOTAL + 1))
        plan_git_boolean GIT_PLAN_EDITOR_WAIT 'Append --wait to the editor command?' \
            'Add --wait so a compatible editor waits until the commit message is closed.' \
            'Use the entered command as written; it must wait for editing to finish.' || return 1
        if [[ "$GIT_PLAN_EDITOR_WAIT" == true ]]; then GIT_PLAN_EDITOR+=' --wait'; fi
        local editor_executable="${GIT_PLAN_EDITOR%% *}"
        editor_executable="${editor_executable##*/}"
        if [[ "$editor_executable" == zed ]]; then plan_zed_configuration || return 1; fi
    fi
    plan_git_boolean GIT_PLAN_SIGN 'Sign commits by default?' \
        'Set commit.gpgsign=true. A working signing key and signing program are required before committing.' \
        'Set commit.gpgsign=false.' || return 1
    if [[ "$GIT_PLAN_SIGN" == true ]]; then
        local signing_format signing_program
        signing_format="$(git config --global --includes --get gpg.format || :)"
        signing_program="$(git config --global --includes --get gpg.program || :)"
        if [[ -z "$signing_program" && ( -z "$signing_format" || "$signing_format" == openpgp ) ]]; then
            GIT_PLAN_GPG_PROGRAM="$(type -P gpg || :)"
            if [[ -z "$GIT_PLAN_GPG_PROGRAM" ]]; then
                ui_item 'Signing setup needed' 'GPG was not found. Install GPG and configure a signing key before making signed commits.'
            fi
        fi
    fi
    plan_git_boolean GIT_PLAN_PRUNE_TAGS 'Prune tags when fetching with pruning enabled?' \
        'Set fetch.pruneTags=true. With --prune or fetch.prune enabled, local tags absent from the remote can be deleted.' \
        'Set fetch.pruneTags=false. Existing fetch.prune settings are kept.' || return 1
    plan_git_boolean GIT_PLAN_RERERE 'Reuse recorded conflict resolutions?' \
        'Set rerere.enabled=true so Git records resolutions and reuses them for matching conflicts.' \
        'Set rerere.enabled=false.' || return 1
    GIT_PLAN_ENABLED=true
    show_git_summary
}

plan_zed_configuration() {
    local directory="${XDG_CONFIG_HOME:-$HOME/.config}/zed" index
    ZED_PLAN_TARGETS=("$directory/settings.json" "$directory/themes/houston.json")
    ZED_PLAN_SOURCES=("$DOTFILES_DIR/.config/zed/settings.json" "$DOTFILES_DIR/.config/zed/themes/houston.json")
    ui_item 'Zed directory' "$directory"
    for index in 0 1; do ui_symlink "${ZED_PLAN_TARGETS[$index]}" "${ZED_PLAN_SOURCES[$index]}"; done
    UI_TOTAL=$((UI_TOTAL + 1))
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
    ui_item 'Existing Git configuration' 'Identity and common global settings'
    for file in "${GIT_PLAN_FILES[@]}"; do
        [[ ! -e "$file" ]] || ui_item 'File' "$file"
    done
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
        for index in 0 1; do
            ui_link_action "${ZED_PLAN_ACTIONS[$index]}" "${ZED_PLAN_TARGETS[$index]}" "${ZED_PLAN_SOURCES[$index]}"
        done
    elif [[ ${#ZED_PLAN_TARGETS[@]} -gt 0 ]]; then
        ui_value 'Zed configuration' 'Keep unchanged'
    fi
}

show_git_summary() {
    ui_summary 'Git settings'
    if [[ "$GIT_PLAN_ENABLED" == true ]]; then
        show_git_choices
    else
        ui_value 'Keep' 'Current Git settings'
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

show_link_summary() {
    local index
    ui_summary 'Shell configuration'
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
    # https://github.com/zsh-users/zsh-autosuggestions
    ui_section "Checking for zsh-autosuggestions..."
    if [ -d $(brew --prefix)/share/zsh-autosuggestions ]; then
        printf '  %s\n' "zsh-autosuggestions is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update zsh-autosuggestions?" "[y/N] default: no" \
                'Request an upgrade for the existing zsh-autosuggestions installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_zsh_autosuggestions
        fi
        if [[ $update_zsh_autosuggestions = [Yy]* ]]; then
            printf '  %s\n' "Updating zsh-autosuggestions..."
            brew upgrade zsh-autosuggestions
        else
            printf '  %s\n' "Skipping zsh-autosuggestions update."
        fi
    else
        printf '  %s\n' "zsh-autosuggestions is not installed. Installing now..."
        brew install zsh-autosuggestions
    fi

    # https://github.com/zsh-users/zsh-syntax-highlighting
    ui_section "Checking for zsh-syntax-highlighting..."
    if [ -d $(brew --prefix)/share/zsh-syntax-highlighting ]; then
        printf '  %s\n' "zsh-syntax-highlighting is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update zsh-syntax-highlighting?" "[y/N] default: no" \
                'Request an upgrade for the existing zsh-syntax-highlighting installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_zsh_syntax_highlighting
        fi
        if [[ $update_zsh_syntax_highlighting = [Yy]* ]]; then
            printf '  %s\n' "Updating zsh-syntax-highlighting..."
            brew upgrade zsh-syntax-highlighting
        else
            printf '  %s\n' "Skipping zsh-syntax-highlighting update."
        fi
    else
        printf '  %s\n' "zsh-syntax-highlighting is not installed. Installing now..."
        brew install zsh-syntax-highlighting
    fi

    # https://github.com/rupa/z
    ui_section "Checking for z..."
    if [ -f $(brew --prefix)/etc/profile.d/z.sh ]; then
        printf '  %s\n' "z is already installed."

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
            ui_ask "Do you want to update z?" "[y/N] default: no" \
                'Request an upgrade for the existing z installation.' \
                'Skip this upgrade and keep the existing installation.'
            read -r update_z
        fi
        if [[ $update_z = [Yy]* ]]; then
            printf '  %s\n' "Updating z..."
            brew upgrade z
        else
            printf '  %s\n' "Skipping z update."
        fi
    else
        printf '  %s\n' "z is not installed. Installing now..."
        brew install z
    fi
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
    if [[ "$(nvm version default)" == N/A ]]; then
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
        if ! npm list --global --depth=0 corepack >/dev/null 2>&1; then new_corepack=true; fi
        ui_download 'Corepack' npm install --global corepack@latest
        if [[ "$new_corepack" == true ]]; then track_install corepack "$NVM_BIN"; fi
        corepack enable --install-directory "$NVM_BIN" yarn pnpm
        ui_download 'Yarn stable' corepack install --global yarn@stable
        ui_download 'pnpm latest' corepack install --global pnpm@latest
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

print_setup_preview() {
    ui_item 'Platform' "$PLATFORM"
    ui_item 'Repository' "$DOTFILES_DIR"
    ui_section 'Tools to install'
    if [[ "$PLATFORM" == macos ]]; then
        ui_value 'Prerequisites' 'Xcode Command Line Tools, Homebrew'
    else
        ui_value 'Prerequisites' 'Zsh, Git, curl, CA certificates'
        if [[ "$PLATFORM" == fedora || "$PLATFORM" == debian ]]; then
            ui_value 'Font utilities' 'fontconfig, unzip'
        fi
    fi
    ui_value 'Terminal' 'GitHub CLI, Starship, eza, Hack Nerd Font'
    ui_value 'Zsh plugins' 'Autosuggestions, syntax highlighting, z'
    ui_value 'Runtimes' 'Go, Python, NVM, default Node LTS'
    ui_value 'Node packages' 'Corepack, Yarn stable, pnpm latest'
    if [[ "$PLATFORM" != macos ]]; then
        ui_value 'Python tools' 'pip'
        [[ "$PLATFORM" != debian ]] || ui_value 'Python tools' 'venv'
        ui_value 'Containers' 'Docker engine and CLI'
        ui_value 'Docker service' 'Start separately after setup'
    fi
    ui_value 'System update' "${SYSTEM_UPDATE_LABEL:-Skip full system update}"
    if [[ "$PLATFORM" == debian ]]; then
        ui_value 'APT sources' 'GitHub CLI repository; eza repository if no native package is available'
    fi
    if [[ "$PLATFORM" == fedora || "$PLATFORM" == debian ]]; then
        ui_value 'Font download' 'Hack Nerd Font v3.5.1 in your user fonts directory'
    fi
    ui_section 'Configuration targets'
    ui_item 'Zsh directory' "${ZDOTDIR:-$HOME}"
    ui_symlink "${ZDOTDIR:-$HOME}/.zshrc" "$DOTFILES_DIR/.zshrc"
    ui_symlink "${ZDOTDIR:-$HOME}/.zshenv" "$DOTFILES_DIR/.zshenv"
}

collect_setup_choices() {
    local requested="$1" target source choice='' index tool_steps=0 config_steps=0
    SETUP_PLANNED=false
    GIT_PLAN_ENABLED=false
    LINK_PLAN_TARGETS=()
    LINK_PLAN_ACTIONS=()
    LINK_PLAN_SOURCES=()
    PROFILE_PLAN=skip
    PROFILE_TARGET="${ZDOTDIR:-$HOME}/.zprofile"
    SYSTEM_UPDATE=false
    SYSTEM_UPDATE_LABEL="Skip full system update"
    answer=n
    update_brew=n
    update_hack_nerd_font=n
    update_starship=n
    update_eza=n
    update_zsh_autosuggestions=n
    update_zsh_syntax_highlighting=n
    update_z=n
    if [[ "$PLATFORM" == macos ]]; then
        case "$requested" in
            full|install_dependencies) tool_steps=1 ;;
            install_homebrew|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font) tool_steps=1 ;;
        esac
        if (( tool_steps > 0 )); then ui_section 'macOS options' "$tool_steps"; fi
        case "$requested" in
            full|install_dependencies|install_homebrew|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font)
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
        if (( tool_steps > 0 )); then
            ui_summary 'macOS options'
            if [[ "$update_brew" == y ]]; then ui_item 'Homebrew' 'Refresh and request selected tool upgrades'
            else ui_item 'Homebrew' 'Skip optional refresh and tool upgrades'; fi
        fi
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
            show_link_summary
            if [[ "$PROFILE_PLAN" == keep ]]; then ui_item 'Personal profile' "Keep $PROFILE_TARGET unchanged"
            else ui_item 'Personal profile' "$PROFILE_PLAN: $PROFILE_TARGET (regular file, no symlink)"; fi ;;
    esac
    case "$requested" in
        full|install_dependencies|install_github_cli|install_eza|install_zsh_plugins|install_hack_nerd_font|install_xcode_command_line_tools)
            ui_section 'System update' 1
            ui_ask 'Update installed system software before setup?' '[y/N] default: skip' \
                'Run the platform system update before installing the selected tools.' \
                'Skip the full system update; required packages and dependencies may still be installed or updated.'
            read -r choice || return 1
            if [[ "$choice" =~ ^[Yy]$ ]]; then SYSTEM_UPDATE=true; SYSTEM_UPDATE_LABEL='Run system update before installation'; fi
            if [[ "$PLATFORM" == arch && "$SYSTEM_UPDATE" == false ]]; then
                ui_item 'Arch packages' 'Use existing repository metadata; retry with updates enabled if packages are unavailable.'
            fi
            ui_summary 'System update'
            ui_item 'Choice' "$SYSTEM_UPDATE_LABEL" ;;
    esac
}

show_setup_choices() {
    local requested="$1" index
    ui_section 'Review & confirm'
    if [[ "$requested" == full ]]; then
        print_setup_preview
    else
        ui_item 'Platform' "$PLATFORM"
        ui_item 'Task' "${requested//_/ }"
    fi
    ui_section 'Selected actions'
    ui_item 'System update' "$SYSTEM_UPDATE_LABEL"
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
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        ui_link_action "${LINK_PLAN_ACTIONS[$index]}" "${LINK_PLAN_TARGETS[$index]}" "${LINK_PLAN_SOURCES[$index]}"
    done
    if [[ "$requested" == full || "$requested" == symlink_dotfiles ]]; then
        if [[ "$PROFILE_PLAN" == keep ]]; then
            ui_item 'Personal profile' "Keep $PROFILE_TARGET unchanged"
        else
            ui_item 'Personal profile' "$PROFILE_PLAN: $PROFILE_TARGET (regular file, no symlink)"
        fi
    fi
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
    ui_section 'Choose options'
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
    apply_system_update
    case "$requested" in
        full|install_*) begin_install_tracking
            trap finish_install_tracking EXIT ;;
    esac
    if [[ "${1:-}" == -c ]]; then
        [[ $# == 2 ]] || { usage; return 1; }
        case "$2" in
            uninstall|revert_setup) ui_step 1 2 'Revert configuration'
                revert_setup
                ui_step 2 2 'Apply package removal choices'
                remove_tracked_packages ;;
            configure_git|symlink_dotfiles|install_nvm|install_dependencies|install_github_cli) "$2" ;;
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
        ui_step 4 4 'Set up Node, Yarn and pnpm'
        install_nvm
    else
        usage
        return 1
    fi
    )
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        ui_done 'Revert complete. Open a new terminal.'
    else
        ui_done 'Setup complete. Open a new Zsh terminal to load the configuration.'
    fi
}

# Allow checks to source functions without running the installer.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
