#!/usr/bin/env bash

# ID_LIKE lets derivatives use their parent distribution's package manager.
detect_platform() {
    local kernel="${DOTFILES_KERNEL:-$(uname -s)}" ID='' ID_LIKE='' family
    case "$kernel" in
        Darwin) PLATFORM=macos; return ;;
        Linux)
            local release="${DOTFILES_OS_RELEASE:-/etc/os-release}"
            [[ -r "$release" ]] || { echo "Cannot read $release" >&2; return 1; }
            source "$release"
            for family in "$ID" $ID_LIKE; do
                case "$family" in
                    arch|cachyos|manjaro|endeavouros) PLATFORM=arch; return ;;
                    fedora) PLATFORM=fedora; return ;;
                    ubuntu|debian) PLATFORM=debian; return ;;
                esac
            done
            echo "Unsupported Linux distribution: $ID ($ID_LIKE)" >&2 ;;
        *) echo "Unsupported OS: $kernel" >&2 ;;
    esac
    return 1
}

# Do not refresh Arch metadata without a complete, explicitly selected upgrade.
install_arch_packages() {
    run_with_sudo pacman -S --needed "$@"
}

apply_system_update() {
    [[ "${SYSTEM_UPDATE:-false}" == true ]] || return 0
    ui_section 'System update'
    ui_step 1 1 'Update installed system software'
    case "$PLATFORM" in
        arch) run_with_sudo pacman -Syu ;;
        fedora) run_with_sudo dnf upgrade --refresh ;;
        debian) run_with_sudo apt-get update
            run_with_sudo apt-get upgrade ;;
        macos) run_with_sudo softwareupdate -ia --verbose ;;
    esac
}

install_dependencies() {
    case "$PLATFORM" in
        macos)
            install_xcode_command_line_tools
            install_homebrew
            brew install go python
            install_github_cli
            install_hack_nerd_font
            install_starship
            install_eza
            install_zsh_plugins
            return ;;
        arch)
            install_arch_packages zsh git curl ca-certificates github-cli starship eza \
                zsh-autosuggestions zsh-syntax-highlighting ttf-hack-nerd \
                docker go python python-pip ;;
        fedora)
            run_with_sudo dnf install zsh git curl ca-certificates gh \
                zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip \
                moby-engine docker-cli golang python3 python3-pip
            install_linux_eza
            install_linux_hack_nerd_font ;;
        debian)
            run_with_sudo apt-get update
            run_with_sudo apt-get install zsh git curl ca-certificates \
                zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip \
                docker.io golang-go python3 python3-pip python3-venv
            # Newer Debian releases split the CLI out of docker.io. Older
            # Ubuntu/Debian packages already include it in docker.io.
            if apt-cache policy docker-cli | grep -E 'Candidate: [^ (]' >/dev/null; then
                run_with_sudo apt-get install docker-cli
            fi
            install_github_cli
            install_linux_eza
            install_linux_hack_nerd_font ;;
    esac
    export PATH="$HOME/.local/bin:$PATH"
    install_linux_starship
    install_linux_plugins
}

install_github_cli() {
    case "$PLATFORM" in
        macos) brew install gh ;;
        arch) install_arch_packages github-cli ;;
        fedora) run_with_sudo dnf install gh ;;
        debian)
            run_with_sudo apt-get update
            run_with_sudo apt-get install curl ca-certificates
            configure_github_cli_apt_repository
            run_with_sudo apt-get update
            run_with_sudo apt-get install gh ;;
    esac
}

# Use GitHub's packages rather than older distro builds with deprecated APIs.
configure_github_cli_apt_repository() (
    set -euo pipefail
    local staging architecture
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT
    architecture="$(dpkg --print-architecture)"
    ui_download 'GitHub CLI signing key' curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$staging/githubcli-archive-keyring.gpg"
    printf 'deb [arch=%s signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' "$architecture" > "$staging/github-cli.list"
    run_with_sudo install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d
    run_with_sudo install -m 644 "$staging/githubcli-archive-keyring.gpg" /etc/apt/keyrings/githubcli-archive-keyring.gpg
    run_with_sudo install -m 644 "$staging/github-cli.list" /etc/apt/sources.list.d/github-cli.list
)

install_linux_eza() {
    command -v eza >/dev/null 2>&1 && return
    case "$PLATFORM" in
        arch) install_arch_packages eza ;;
        fedora) run_with_sudo dnf install eza ;;
        debian)
            run_with_sudo apt-get update
            if ! apt-cache policy eza | grep -E 'Candidate: [^ (]' >/dev/null; then
                configure_eza_apt_repository
                run_with_sudo apt-get update
            fi
            run_with_sudo apt-get install eza ;;
    esac
}

# Follow eza's documented signed repository setup for older APT releases.
configure_eza_apt_repository() (
    set -euo pipefail
    local staging
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT
    run_with_sudo apt-get install gpg
    ui_download 'eza signing key' curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc -o "$staging/deb.asc"
    gpg --batch --yes --dearmor -o "$staging/gierens.gpg" "$staging/deb.asc"
    printf '%s\n' 'deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main' > "$staging/gierens.list"
    run_with_sudo install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d
    run_with_sudo install -m 644 "$staging/gierens.gpg" /etc/apt/keyrings/gierens.gpg
    run_with_sudo install -m 644 "$staging/gierens.list" /etc/apt/sources.list.d/gierens.list
)

install_linux_hack_nerd_font() (
    set -euo pipefail
    if [[ "$PLATFORM" == arch ]]; then
        install_arch_packages ttf-hack-nerd
        return
    fi
    if ! command -v fc-cache >/dev/null 2>&1 || ! command -v fc-list >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
        case "$PLATFORM" in
            fedora) run_with_sudo dnf install fontconfig unzip ;;
            debian) run_with_sudo apt-get update
                    run_with_sudo apt-get install fontconfig unzip ;;
        esac
    fi
    if fc-list : family | grep 'Hack Nerd Font' >/dev/null; then
        echo 'Hack Nerd Font is already installed.'
        return
    fi
    local staging directory font target
    directory="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/HackNerdFont"
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT
    ui_download 'Hack Nerd Font' curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/Hack.zip -o "$staging/Hack.zip"
    unzip -q "$staging/Hack.zip" -d "$staging/fonts"
    # Validate the archive before creating the installation directory.
    local fonts=("$staging/fonts/"*.ttf)
    [[ -f "${fonts[0]}" ]] || { echo 'Hack archive contains no TTF fonts.' >&2; return 1; }
    mkdir -p "$directory"
    for font in "${fonts[@]}"; do
        target="$directory/${font##*/}"
        [[ ! -e "$target" && ! -L "$target" ]] || continue
        install -m 644 "$font" "$target"
        track_owned_file "$target"
    done
    for font in "$staging/fonts/"*LICENSE* "$staging/fonts/"*license*; do
        [[ -f "$font" ]] || continue
        target="$directory/${font##*/}"
        [[ ! -e "$target" && ! -L "$target" ]] || continue
        install -m 644 "$font" "$target"
        track_owned_file "$target"
    done
    fc-cache -f "$directory"
    printf 'Installed Hack Nerd Font in %s\n' "$directory"
)

install_linux_starship() {
    [[ -e "$HOME/.local/bin/starship" || -L "$HOME/.local/bin/starship" ]] && return
    command -v starship >/dev/null 2>&1 && return
    local installer
    mkdir -p "$HOME/.local/bin"
    installer="$(mktemp)"
    ui_download 'Starship installer' curl -fsSL https://starship.rs/install.sh -o "$installer"
    sh "$installer" -y -b "$HOME/.local/bin"
    track_owned_file "$HOME/.local/bin/starship"
    rm -f "$installer"
}

install_linux_plugins() {
    local autosuggestions highlighting
    case "$PLATFORM" in
        arch)
            autosuggestions=/usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
            highlighting=/usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ;;
        *)
            autosuggestions=/usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
            highlighting=/usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ;;
    esac
    if [[ ! -f "$autosuggestions" || ! -f "$highlighting" ]]; then
        case "$PLATFORM" in
            arch) install_arch_packages zsh-autosuggestions zsh-syntax-highlighting ;;
            fedora) run_with_sudo dnf install zsh-autosuggestions zsh-syntax-highlighting ;;
            debian) run_with_sudo apt-get update
                    run_with_sudo apt-get install zsh-autosuggestions zsh-syntax-highlighting ;;
        esac
    fi
    # z is installed per user because its distro package availability varies.
    local directory="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z"
    if [[ ! -f "$directory/z.sh" ]]; then
        local new_directory=false
        [[ -d "$directory" ]] || new_directory=true
        mkdir -p "$(dirname "$directory")"
        git clone --depth 1 https://github.com/rupa/z.git "$directory"
        if [[ "$new_directory" == true ]]; then track_tree tree "$directory"; fi
    fi
}
