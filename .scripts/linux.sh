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

# Do not refresh Arch metadata without a complete system upgrade.
install_arch_packages() {
    run_with_sudo pacman -S --needed "$@"
}

# Partial selections install only mandatory prerequisites and selected groups.
install_dependencies() {
    local prerequisites=() package
    if [[ "$PLATFORM" == macos ]]; then
        install_xcode_command_line_tools
        install_homebrew
    else
        for package in zsh git curl ca-certificates; do
            if ! package_installed "$package"; then prerequisites+=("$package"); fi
        done
        if (( ${#prerequisites[@]} > 0 )); then
            case "$PLATFORM" in
                arch) install_arch_packages "${prerequisites[@]}" ;;
                fedora) run_with_sudo dnf install "${prerequisites[@]}" ;;
                debian) run_with_sudo apt-get update
                    run_with_sudo apt-get install "${prerequisites[@]}" ;;
            esac
        fi
    fi
    local packages=()
    if tool_requested go; then
        case "$PLATFORM" in macos|arch) packages+=(go) ;; fedora) packages+=(golang) ;; debian) packages+=(golang-go) ;; esac
    fi
    if tool_requested python; then
        case "$PLATFORM" in
            macos) packages+=(python) ;;
            arch) packages+=(python python-pip) ;;
            fedora) packages+=(python3 python3-pip) ;;
            debian) packages+=(python3 python3-pip python3-venv) ;;
        esac
    fi
    if tool_requested docker && [[ "$PLATFORM" != macos ]]; then
        case "$PLATFORM" in arch) packages+=(docker) ;; fedora) packages+=(moby-engine docker-cli) ;; debian) packages+=(docker.io) ;; esac
    fi
    if (( ${#packages[@]} > 0 )); then
        case "$PLATFORM" in
            macos) brew install "${packages[@]}" ;;
            arch) install_arch_packages "${packages[@]}" ;;
            fedora) run_with_sudo dnf install "${packages[@]}" ;;
            debian) run_with_sudo apt-get install "${packages[@]}" ;;
        esac
    fi
    if [[ "$PLATFORM" == debian ]] && tool_requested docker && apt-cache policy docker-cli | grep -E 'Candidate: [^ (]' >/dev/null; then
        run_with_sudo apt-get install docker-cli
    fi
    if tool_requested gh; then install_github_cli; fi
    if tool_requested bun; then install_bun; fi
    export PATH="$HOME/.local/bin:$PATH"
    local tool
    for tool in starship eza font; do
        tool_requested "$tool" || continue
        case "$tool" in
            starship) if [[ "$PLATFORM" == macos ]]; then install_starship; else install_linux_starship; fi ;;
            eza) if [[ "$PLATFORM" == macos ]]; then install_eza; else install_linux_eza; fi ;;
            font) if [[ "$PLATFORM" == macos ]]; then install_hack_nerd_font; else install_linux_hack_nerd_font; fi ;;
        esac
    done
    if tool_requested autosuggestions || tool_requested highlighting || tool_requested z; then
        if [[ "$PLATFORM" == macos ]]; then install_zsh_plugins; else install_linux_plugins; fi
    fi
}

install_bun() {
    if [[ "$PLATFORM" == macos ]]; then
        if package_installed bun; then brew upgrade bun
        else brew install oven-sh/bun/bun; fi
        return
    fi
    # Package-managed installations stay with their original manager.
    if package_installed bun; then
        case "$PLATFORM" in
            arch) install_arch_packages bun ;;
            fedora) run_with_sudo dnf install bun ;;
            debian) run_with_sudo apt-get update; run_with_sudo apt-get install bun ;;
        esac
        return
    fi
    if ! command -v unzip >/dev/null; then
        case "$PLATFORM" in
            arch) install_arch_packages unzip ;;
            fedora) run_with_sudo dnf install unzip ;;
            debian) run_with_sudo apt-get update; run_with_sudo apt-get install unzip ;;
        esac
    fi
    install_bun_binary
}

# Isolate the upstream installer, including its completion and profile writes.
install_bun_binary() (
    local staging target="$HOME/.local/bin/bun" owned=false
    if [[ -d "$target" ]]; then ui_item 'Cannot install Bun' "$target is a directory" >&2; return 1; fi
    staging="$(mktemp -d)"
    trap 'rm -rf "$staging"' EXIT
    if [[ ! -e "$target" && ! -L "$target" ]] || configuration_owned "$target" ''; then owned=true; fi
    ui_download 'Bun installer' curl -fsSL https://bun.com/install -o "$staging/install.sh"
    ui_download 'Bun' env HOME="$staging" BUN_INSTALL="$staging/bun" SHELL=/bin/false bash "$staging/install.sh"
    "$staging/bun/bin/bun" --version >/dev/null
    mkdir -p "$HOME/.local/bin"
    mv -f "$staging/bun/bin/bun" "$target"
    if [[ "$owned" == true ]]; then track_owned_file "$target"; fi
    ui_value 'Bun binary' "$target"
)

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
    if [[ "${TOOL_SELECTION_SET:-false}" != true ]]; then command -v eza >/dev/null 2>&1 && return; fi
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
    if [[ "${TOOL_SELECTION_SET:-false}" != true ]]; then
        [[ -e "$HOME/.local/bin/starship" || -L "$HOME/.local/bin/starship" ]] && return
        command -v starship >/dev/null 2>&1 && return
    elif package_installed starship; then
        case "$PLATFORM" in
            arch) install_arch_packages starship ;;
            fedora) run_with_sudo dnf install starship ;;
            debian) run_with_sudo apt-get update; run_with_sudo apt-get install starship ;;
        esac
        return
    fi
    local target="$HOME/.local/bin/starship" owned=false
    if [[ ! -e "$target" && ! -L "$target" ]] || configuration_owned "$target" ''; then owned=true; fi
    local installer
    mkdir -p "$HOME/.local/bin"
    installer="$(mktemp)"
    ui_download 'Starship installer' curl -fsSL https://starship.rs/install.sh -o "$installer"
    sh "$installer" -y -b "$HOME/.local/bin"
    if [[ "$owned" == true ]]; then track_owned_file "$HOME/.local/bin/starship"; fi
    rm -f "$installer"
}

install_linux_plugins() {
    local packages=()
    if tool_requested autosuggestions; then packages+=(zsh-autosuggestions); fi
    if tool_requested highlighting; then packages+=(zsh-syntax-highlighting); fi
    if (( ${#packages[@]} > 0 )); then
        case "$PLATFORM" in
            arch) install_arch_packages "${packages[@]}" ;;
            fedora) run_with_sudo dnf install "${packages[@]}" ;;
            debian) run_with_sudo apt-get update
                run_with_sudo apt-get install "${packages[@]}" ;;
        esac
    fi
    tool_requested z || return 0
    # z is installed per user because its distro package availability varies.
    local directory="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z"
    if [[ ! -f "$directory/z.sh" ]]; then
        local new_directory=false
        [[ -d "$directory" ]] || new_directory=true
        mkdir -p "$(dirname "$directory")"
        git clone --depth 1 https://github.com/rupa/z.git "$directory"
        if [[ "$new_directory" == true ]]; then track_tree tree "$directory"; fi
    elif [[ "${TOOL_SELECTION_SET:-false}" == true && -d "$directory/.git" ]]; then
        if [[ "$(git -C "$directory" remote get-url origin)" != https://github.com/rupa/z.git || -n "$(git -C "$directory" status --porcelain)" ]]; then
            ui_item 'Keep' 'z has a different origin or local edits; update it manually.'
            return 0
        fi
        local owned=false
        if ! tree_changed tree "$directory"; then owned=true; fi
        git -C "$directory" fetch origin
        git -C "$directory" merge --ff-only origin/master
        if [[ "$owned" == true ]]; then track_tree tree "$directory"; fi
    fi
}
