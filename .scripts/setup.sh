#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/helpers.sh"
source "$SCRIPT_DIR/linux.sh"
source "$SCRIPT_DIR/state.sh"

install_xcode_command_line_tools() {
    echo -e "${BackCyan}Checking for Xcode Command Line Tools...${Off}"
    if xcode-select -p &>/dev/null; then
        echo -e "${Cyan}Xcode Command Line Tools are already installed.${Off}"
        
        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to check for software updates? (y/n): ${Off}"
            read -r answer
        fi
        if [[ $answer = [Yy]* ]]; then
            softwareupdate -ia --verbose
        else
            echo -e "${Yellow}Skipping software updates.${Off}"
        fi
    else
        echo -e "${Blue}Xcode Command Line Tools are not installed. Installing now...${Off}"
        run_with_sudo xcode-select --install
    fi

    echo -e "\n"
}

# https://brew.sh
install_homebrew() {
    echo -e "${BackCyan}Checking for Homebrew...${Off}"
    if command -v brew &>/dev/null; then
        echo -e "${Cyan}Homebrew is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update Homebrew? (y/n): ${Off}"
            read -r update_brew
        fi
        if [[ $update_brew = [Yy]* ]]; then
            echo -e "${Blue}Updating Homebrew...${Off}"
            brew update
        else
            echo -e "${Yellow}Skipping Homebrew update.${Off}"
        fi
    else
        echo -e "${Blue}Homebrew is not installed. Installing now...${Off}"
        /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

        local brew_bin
        if [[ -x /opt/homebrew/bin/brew ]]; then
            brew_bin=/opt/homebrew/bin/brew
        else
            brew_bin=/usr/local/bin/brew
        fi
        printf '\neval "$(%s shellenv)"\n' "$brew_bin" >> "$HOME/.zprofile"
        eval "$("$brew_bin" shellenv)"
    fi

    echo -e "\n"
}

plan_git_configuration() {
    GIT_PLAN_ENABLED=false
    GIT_PLAN_FILES=()
    local consent='' file existing=false
    printf 'Configure Git identity and common settings? [y/N]: '
    read -r consent || return 1
    [[ "$consent" =~ ^[Yy]$ ]] || return 0
    if [[ -n "${GIT_CONFIG_GLOBAL:-}" ]]; then
        GIT_PLAN_FILES=("$GIT_CONFIG_GLOBAL")
    else
        GIT_PLAN_FILES=("$HOME/.gitconfig" "${XDG_CONFIG_HOME:-$HOME/.config}/git/config")
    fi
    for file in "${GIT_PLAN_FILES[@]}"; do
        [[ ! -e "$file" ]] || existing=true
    done
    if [[ "$existing" == true ]]; then
        printf 'Existing Git configuration found. Update setup-managed settings? [y/N]: '
        read -r consent || return 1
        [[ "$consent" =~ ^[Yy]$ ]] || return 0
    fi
    printf 'Git name: '
    read -r GIT_PLAN_NAME || return 1
    printf 'Git email: '
    read -r GIT_PLAN_EMAIL || return 1
    [[ -n "$GIT_PLAN_NAME" && -n "$GIT_PLAN_EMAIL" ]] || { echo 'Git name and email are required.' >&2; return 1; }
    printf 'Use rebase when pulling? [y/N]: '
    read -r GIT_PLAN_REBASE || return 1
    GIT_PLAN_ENABLED=true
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
        git config --global init.defaultBranch main
        git config --global filter.lfs.clean "git-lfs clean -- %f"
        git config --global filter.lfs.smudge "git-lfs smudge -- %f"
        git config --global filter.lfs.process "git-lfs filter-process"
        git config --global filter.lfs.required true
        git config --global alias.hist "log --pretty=format:\"%h %ad | %s%d [%an]\" --graph --date=short"

        if [[ $GIT_PLAN_REBASE = [Yy]* ]]; then
            git config --global pull.rebase true
        fi

}

# https://www.nerdfonts.com
install_hack_nerd_font() {
    echo -e "${BackCyan}Checking for Hack Nerd Font...${Off}"
    if brew list --cask font-hack-nerd-font >/dev/null 2>&1; then
        echo -e "${Cyan}Hack Nerd Font is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update Hack Nerd Font? (y/n): ${Off}"
            read -r update_hack_nerd_font
        fi
        if [[ $update_hack_nerd_font = [Yy]* ]]; then
            echo -e "${Blue}Updating Hack Nerd Font...${Off}"
            brew upgrade font-hack-nerd-font
        else
            echo -e "${Yellow}Skipping Hack Nerd Font update.${Off}"
        fi
    else
        echo -e "${Blue}Hack Nerd Font is not installed. Installing now...${Off}"
        brew install --cask font-hack-nerd-font
    fi

    echo -e "\n"
}

# https://starship.rs
install_starship() {
    echo -e "${BackCyan}Checking for Starship...${Off}"
    if command -v starship &>/dev/null; then
        echo -e "${Cyan}Starship is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update Starship? (y/n): ${Off}"
            read -r update_starship
        fi
        if [[ $update_starship = [Yy]* ]]; then
            echo -e "${Blue}Updating Starship...${Off}"
            brew upgrade starship
        else
            echo -e "${Yellow}Skipping Starship update.${Off}"
        fi
    else
        echo -e "${Blue}Starship is not installed. Installing now...${Off}"
        brew install starship
    fi

    echo -e "\n"
}

# https://eza.rocks/
install_eza() {
    echo -e "${BackCyan}Checking for Eza...${Off}"
    if command -v eza &>/dev/null; then
        echo -e "${Cyan}Eza is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update Eza? (y/n): ${Off}"
            read -r update_eza
        fi
        if [[ $update_eza = [Yy]* ]]; then
            echo -e "${Blue}Updating Eza...${Off}"
            brew upgrade eza
        else
            echo -e "${Yellow}Skipping Eza update.${Off}"
        fi
    else
        echo -e "${Blue}Eza is not installed. Installing now...${Off}"
        brew install eza
    fi

    echo -e "\n"
}

symlink_dotfiles() {
    symlink_dotfile ".zshrc" "${ZDOTDIR:-$HOME}/.zshrc"
    symlink_dotfile ".zshenv" "${ZDOTDIR:-$HOME}/.zshenv"
    symlink_dotfile ".config/starship.toml" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml"
}

install_zsh_plugins() {
    # https://github.com/zsh-users/zsh-autosuggestions
    echo -e "${BackCyan}Checking for zsh-autosuggestions...${Off}"
    if [ -d $(brew --prefix)/share/zsh-autosuggestions ]; then
        echo -e "${Cyan}zsh-autosuggestions is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update zsh-autosuggestions? (y/n): ${Off}"
            read -r update_zsh_autosuggestions
        fi
        if [[ $update_zsh_autosuggestions = [Yy]* ]]; then
            echo -e "${Blue}Updating zsh-autosuggestions...${Off}"
            brew upgrade zsh-autosuggestions
        else
            echo -e "${Yellow}Skipping zsh-autosuggestions update.${Off}"
        fi
    else
        echo -e "${Blue}zsh-autosuggestions is not installed. Installing now...${Off}"
        brew install zsh-autosuggestions
    fi

    # https://github.com/zsh-users/zsh-syntax-highlighting
    echo -e "${BackCyan}Checking for zsh-syntax-highlighting...${Off}"
    if [ -d $(brew --prefix)/share/zsh-syntax-highlighting ]; then
        echo -e "${Cyan}zsh-syntax-highlighting is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update zsh-syntax-highlighting? (y/n): ${Off}"
            read -r update_zsh_syntax_highlighting
        fi
        if [[ $update_zsh_syntax_highlighting = [Yy]* ]]; then
            echo -e "${Blue}Updating zsh-syntax-highlighting...${Off}"
            brew upgrade zsh-syntax-highlighting
        else
            echo -e "${Yellow}Skipping zsh-syntax-highlighting update.${Off}"
        fi
    else
        echo -e "${Blue}zsh-syntax-highlighting is not installed. Installing now...${Off}"
        brew install zsh-syntax-highlighting
    fi

    # https://github.com/rupa/z
    echo -e "${BackCyan}Checking for z...${Off}"
    if [ -f $(brew --prefix)/etc/profile.d/z.sh ]; then
        echo -e "${Cyan}z is already installed.${Off}"

        if [[ "${SETUP_PLANNED:-false}" != true ]]; then
        echo -e "${Purple}Do you want to update z? (y/n): ${Off}"
            read -r update_z
        fi
        if [[ $update_z = [Yy]* ]]; then
            echo -e "${Blue}Updating z...${Off}"
            brew upgrade z
        else
            echo -e "${Yellow}Skipping z update.${Off}"
        fi
    else
        echo -e "${Blue}z is not installed. Installing now...${Off}"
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
        curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.8/install.sh -o "$installer"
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
        npm install --global corepack@latest
        if [[ "$new_corepack" == true ]]; then track_install corepack "$NVM_BIN"; fi
        corepack enable --install-directory "$NVM_BIN" yarn pnpm
        corepack install --global yarn@stable pnpm@latest
    )
    for directory in "${new_versions[@]}"; do track_tree node "$directory"; done
    if [[ "$new_nvm" == true ]]; then track_tree nvm_files "$NVM_DIR"; fi
}

usage() {
    cat <<'HELP'
Usage: bash .scripts/setup.sh [--dry-run | -c COMMAND]
Supports macOS, Arch, Fedora and Debian.
Commands: install_dependencies, configure_git, symlink_dotfiles, install_nvm,
          install_starship, install_eza, install_github_cli, install_zsh_plugins,
          install_hack_nerd_font, uninstall,
          install_xcode_command_line_tools, install_homebrew
Run --dry-run to inspect the setup without modifying your machine.
HELP
}

print_setup_preview() {
        printf 'Platform: %s\nRepository: %s\n' "$PLATFORM" "$DOTFILES_DIR"
        case "$PLATFORM" in
            macos) echo 'Packages: Xcode CLI tools and Homebrew; GitHub CLI, Starship, eza, zsh plugins, z, Hack Nerd Font; go, python' ;;
            arch) echo 'Packages: pacman -Syu --needed zsh git curl ca-certificates github-cli starship eza zsh-autosuggestions zsh-syntax-highlighting ttf-hack-nerd docker go python python-pip' ;;
            fedora) echo 'Packages: dnf install zsh git curl ca-certificates gh zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip moby-engine docker-cli golang python3 python3-pip; eza' ;;
            debian) echo 'Packages: apt-get update; apt-get install zsh git curl ca-certificates zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip docker.io golang-go python3 python3-pip python3-venv; docker-cli where packaged separately; eza; gh from GitHub’s signed APT repository' ;;
        esac
        [[ "$PLATFORM" == macos ]] || echo 'Linux: upstream Starship if missing; upstream z plugin'
        if [[ "$PLATFORM" == debian ]]; then
            echo 'eza: native APT package, or the signed deb.gierens.de repository if unavailable'
        fi
        if [[ "$PLATFORM" == fedora || "$PLATFORM" == debian ]]; then
            echo 'Font: Hack Nerd Font v3.5.1 archive into the user fonts directory'
        fi
        echo 'All platforms: upstream NVM and default Node LTS; Corepack, Yarn stable and pnpm latest'
        if [[ "$PLATFORM" != macos ]]; then
            echo 'Docker runtime: start with sudo systemctl enable --now docker on systemd hosts'
        fi
        printf 'Shell links: %s/.zshrc, %s/.zshenv\n' "${ZDOTDIR:-$HOME}" "${ZDOTDIR:-$HOME}"
        echo 'Starship link: XDG config directory; existing configurations kept unless replacement is approved'
}

collect_setup_choices() {
    local requested="$1" target source choice='' index
    SETUP_PLANNED=false
    GIT_PLAN_ENABLED=false
    LINK_PLAN_TARGETS=()
    LINK_PLAN_ACTIONS=()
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
            full|install_dependencies|install_homebrew|install_starship|install_eza|install_zsh_plugins|install_hack_nerd_font)
                printf 'Update existing Homebrew tools used by this step? [y/N]: '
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
        case "$requested" in
            full|install_dependencies|install_xcode_command_line_tools)
                printf 'Install available macOS software updates if CLI tools already exist? [y/N]: '
                read -r answer || return 1 ;;
        esac
    fi
    case "$requested" in
        uninstall|revert_setup) plan_uninstall || return 1
            plan_package_removal || return 1 ;;
    esac
    case "$requested" in
        full|configure_git) plan_git_configuration || return 1 ;;
    esac
    case "$requested" in
        full|symlink_dotfiles)
            local targets=("${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv" "${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml")
            local sources=("$DOTFILES_DIR/.zshrc" "$DOTFILES_DIR/.zshenv" "$DOTFILES_DIR/.config/starship.toml")
            for index in 0 1 2; do
                target="${targets[$index]}"
                source="${sources[$index]}"
                LINK_PLAN_TARGETS+=("$target")
                if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then
                    LINK_PLAN_ACTIONS+=(keep)
                elif [[ -e "$target" || -L "$target" ]]; then
                    printf 'Existing configuration: %s\nReplace it after backing it up? [y/N]: ' "$target"
                    read -r choice || return 1
                    if [[ "$choice" =~ ^[Yy]$ ]]; then
                        LINK_PLAN_ACTIONS+=(replace)
                    else
                        LINK_PLAN_ACTIONS+=(keep)
                    fi
                else
                    LINK_PLAN_ACTIONS+=(create)
                fi
            done ;;
    esac
}

show_setup_choices() {
    local requested="$1" index
    printf '\nSetup summary\n'
    if [[ "$requested" == full ]]; then
        print_setup_preview
    else
        printf 'Platform: %s\nStep: %s\n' "$PLATFORM" "$requested"
    fi
    if [[ "$PLATFORM" == macos ]]; then
        printf 'Update existing Homebrew tools: %s\nmacOS software updates: %s\n' "$update_brew" "$answer"
    fi
    if [[ "$GIT_PLAN_ENABLED" == true ]]; then
        printf 'Git: %s <%s>; rebase choice: %s; back up existing configuration\n' "$GIT_PLAN_NAME" "$GIT_PLAN_EMAIL" "$GIT_PLAN_REBASE"
    else
        echo 'Git: keep current settings'
    fi
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        for index in 0 1 2; do
            printf '%s: %s\n' "${UNINSTALL_ACTIONS[$index]}" "${UNINSTALL_TARGETS[$index]}"
        done
        if [[ "$UNINSTALL_PACKAGES" == true ]]; then
            for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
                printf '%s recorded %s: %s\n' "${UNINSTALL_PACKAGE_ACTIONS[$index]}" "${UNINSTALL_KINDS[$index]}" "${UNINSTALL_VALUES[$index]}"
            done
        else
            echo 'Keep installed packages and runtimes.'
        fi
        echo 'Keep checkout, unrelated configuration and pre-existing packages.'
    fi
    for ((index=0; index<${#LINK_PLAN_TARGETS[@]}; index++)); do
        printf '%s: %s\n' "${LINK_PLAN_ACTIONS[$index]}" "${LINK_PLAN_TARGETS[$index]}"
    done
}

main() {
    if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
        usage
        return
    fi
    detect_platform
    if [[ "${1:-}" == --dry-run ]]; then
        print_setup_preview
        return
    fi
    local requested=full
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
    collect_setup_choices "$requested" || { echo 'Setup canceled. No changes made.'; return 0; }
    show_setup_choices "$requested"
    local proceed=''
    printf '\nContinue with setup? [y/N]: '
    if ! read -r proceed || [[ ! "$proceed" =~ ^[Yy]$ ]]; then
        echo 'Setup canceled. No changes made.'
        return 0
    fi
    SETUP_PLANNED=true
    (
    case "$requested" in
        full|install_*) begin_install_tracking
            trap finish_install_tracking EXIT ;;
    esac
    if [[ "${1:-}" == -c ]]; then
        [[ $# == 2 ]] || { usage; return 1; }
        case "$2" in
            uninstall|revert_setup) revert_setup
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
        install_dependencies
        configure_git
        symlink_dotfiles
        install_nvm
    else
        usage
        return 1
    fi
    )
    if [[ "$requested" == uninstall || "$requested" == revert_setup ]]; then
        echo 'Uninstall complete. Open a new terminal.'
    else
        echo 'Setup complete. Open a new Zsh terminal to load the configuration.'
    fi
}

# Allow checks to source functions without running the installer.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
