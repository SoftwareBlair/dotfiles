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
        install_xcode_command_line_tools || return $?
        install_homebrew || return $?
    else
        tool_package_map prerequisites
        for package in ${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"}; do
            if ! package_installed "$package"; then prerequisites+=("$package"); fi
        done
        if (( ${#prerequisites[@]} > 0 )); then
            if [[ "$PLATFORM" == debian ]]; then run_with_sudo apt-get update || return $?; fi
            install_native_packages ${prerequisites[@]+"${prerequisites[@]}"} || return $?
        fi
    fi
    local packages=() tool
    for tool in go python docker lfs; do
        tool_requested "$tool" || continue
        tool_package_map "$tool"
        packages+=(${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"})
    done
    install_native_packages ${packages[@]+"${packages[@]}"} || return $?
    if [[ "$PLATFORM" == debian ]] && tool_requested docker; then
        tool_package_map docker
        local docker_cli="${TOOL_SUPPORT_PACKAGES[0]}"
        if apt-cache policy "$docker_cli" | grep -E 'Candidate: [^ (]' >/dev/null; then
            install_native_packages "$docker_cli" || return $?
        fi
    fi
    if tool_requested gh; then install_github_cli || return $?; fi
    if tool_requested bun; then install_bun || return $?; fi
    export PATH="$HOME/.local/bin:$PATH"
    for tool in starship eza font; do
        tool_requested "$tool" || continue
        case "$tool" in
            starship) if [[ "$PLATFORM" == macos ]]; then install_starship || return $?; else install_linux_starship || return $?; fi ;;
            eza) if [[ "$PLATFORM" == macos ]]; then install_eza || return $?; else install_linux_eza || return $?; fi ;;
            font) if [[ "$PLATFORM" == macos ]]; then install_hack_nerd_font || return $?; else install_linux_hack_nerd_font || return $?; fi ;;
        esac
    done
    if tool_requested autosuggestions || tool_requested highlighting || tool_requested z; then
        if [[ "$PLATFORM" == macos ]]; then install_zsh_plugins || return $?; else install_linux_plugins || return $?; fi
    fi
}

install_bun() {
    if [[ "$PLATFORM" == macos ]]; then
        if ! package_installed bun; then brew install oven-sh/bun/bun || return $?; fi
        return
    fi
    if package_installed bun || command -v bun >/dev/null || [[ -x "$HOME/.local/bin/bun" || -x "${BUN_INSTALL:-$HOME/.bun}/bin/bun" ]]; then return 0; fi
    if ! command -v unzip >/dev/null; then
        if [[ "$PLATFORM" == debian ]]; then run_with_sudo apt-get update || return $?; fi
        tool_package_map bun
        install_native_packages ${TOOL_SUPPORT_PACKAGES[@]+"${TOOL_SUPPORT_PACKAGES[@]}"} || return $?
    fi
    install_bun_binary || return $?
}

# Isolate the upstream installer, including its completion and profile writes.
install_bun_binary() (
    local staging target="$HOME/.local/bin/bun" owned=false
    if [[ -d "$target" ]]; then ui_item 'Cannot install Bun' "$target is a directory" >&2; return 1; fi
    staging="$(mktemp -d)" || return $?
    trap 'rm -rf "$staging"' EXIT
    if [[ ! -e "$target" && ! -L "$target" ]] || configuration_owned "$target" ''; then owned=true; fi
    ui_download 'Bun installer' curl -fsSL https://bun.com/install -o "$staging/install.sh" || return $?
    ui_download 'Bun' env HOME="$staging" BUN_INSTALL="$staging/bun" SHELL=/bin/false bash "$staging/install.sh" || return $?
    "$staging/bun/bin/bun" --version >/dev/null || return $?
    mkdir -p "$HOME/.local/bin" || return $?
    mv -f "$staging/bun/bin/bun" "$target" || return $?
    if [[ "$owned" == true ]]; then track_owned_file "$target" || return $?; fi
    ui_value 'Bun binary' "$target"
)

install_github_cli() {
    if package_installed "$(tool_package gh)" || command -v gh >/dev/null; then return 0; fi
    if [[ "$PLATFORM" == debian ]]; then
        run_with_sudo apt-get update || return $?
        tool_package_map download
        install_native_packages ${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"} || return $?
        configure_github_cli_apt_repository || return $?
        run_with_sudo apt-get update || return $?
    fi
    install_native_packages "$(tool_package gh)" || return $?
}

# Use GitHub's packages rather than older distro builds with deprecated APIs.
configure_github_cli_apt_repository() (
    set -euo pipefail
    local staging architecture
    staging="$(mktemp -d)" || return $?
    trap 'rm -rf "$staging"' EXIT
    architecture="$(dpkg --print-architecture)" || return $?
    ui_download 'GitHub CLI signing key' curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$staging/githubcli-archive-keyring.gpg" || return $?
    printf 'deb [arch=%s signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main\n' "$architecture" > "$staging/github-cli.list" || return $?
    run_with_sudo install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d || return $?
    run_with_sudo install -m 644 "$staging/githubcli-archive-keyring.gpg" /etc/apt/keyrings/githubcli-archive-keyring.gpg || return $?
    run_with_sudo install -m 644 "$staging/github-cli.list" /etc/apt/sources.list.d/github-cli.list || return $?
)

install_linux_eza() {
    command -v eza >/dev/null 2>&1 && return 0
    if [[ "$PLATFORM" == debian ]]; then
        run_with_sudo apt-get update || return $?
        if ! apt-cache policy eza | grep -E 'Candidate: [^ (]' >/dev/null; then
            configure_eza_apt_repository || return $?
            run_with_sudo apt-get update || return $?
        fi
    fi
    install_native_packages "$(tool_package eza)" || return $?
}

# Follow eza's documented signed repository setup for older APT releases.
configure_eza_apt_repository() (
    set -euo pipefail
    local staging
    staging="$(mktemp -d)" || return $?
    trap 'rm -rf "$staging"' EXIT
    tool_package_map eza
    install_native_packages ${TOOL_SUPPORT_PACKAGES[@]+"${TOOL_SUPPORT_PACKAGES[@]}"} || return $?
    ui_download 'eza signing key' curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc -o "$staging/deb.asc" || return $?
    gpg --batch --yes --dearmor -o "$staging/gierens.gpg" "$staging/deb.asc" || return $?
    printf '%s\n' 'deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main' > "$staging/gierens.list" || return $?
    run_with_sudo install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d || return $?
    run_with_sudo install -m 644 "$staging/gierens.gpg" /etc/apt/keyrings/gierens.gpg || return $?
    run_with_sudo install -m 644 "$staging/gierens.list" /etc/apt/sources.list.d/gierens.list || return $?
)

install_linux_hack_nerd_font() (
    set -euo pipefail
    if [[ "$PLATFORM" == arch ]]; then
        install_native_packages "$(tool_package font)" || return $?
        return
    fi
    if ! command -v fc-cache >/dev/null 2>&1 || ! command -v fc-list >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
        if [[ "$PLATFORM" == debian ]]; then run_with_sudo apt-get update || return $?; fi
        tool_package_map font
        install_native_packages ${TOOL_SUPPORT_PACKAGES[@]+"${TOOL_SUPPORT_PACKAGES[@]}"} || return $?
    fi
    if fc-list : family | grep 'Hack Nerd Font' >/dev/null; then
        echo 'Hack Nerd Font is already installed.'
        return
    fi
    local staging directory font target
    directory="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/HackNerdFont"
    staging="$(mktemp -d)" || return $?
    trap 'rm -rf "$staging"' EXIT
    ui_download 'Hack Nerd Font' curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/Hack.zip -o "$staging/Hack.zip" || return $?
    unzip -q "$staging/Hack.zip" -d "$staging/fonts" || return $?
    # Validate the archive before creating the installation directory.
    local fonts=("$staging/fonts/"*.ttf)
    [[ -f "${fonts[0]}" ]] || { echo 'Hack archive contains no TTF fonts.' >&2; return 1; }
    mkdir -p "$directory" || return $?
    for font in ${fonts[@]+"${fonts[@]}"}; do
        target="$directory/${font##*/}"
        [[ ! -e "$target" && ! -L "$target" ]] || continue
        install -m 644 "$font" "$target" || return $?
        track_owned_file "$target" || return $?
    done
    for font in "$staging/fonts/"*LICENSE* "$staging/fonts/"*license*; do
        [[ -f "$font" ]] || continue
        target="$directory/${font##*/}"
        [[ ! -e "$target" && ! -L "$target" ]] || continue
        install -m 644 "$font" "$target" || return $?
        track_owned_file "$target" || return $?
    done
    fc-cache -f "$directory" || return $?
    printf 'Installed Hack Nerd Font in %s\n' "$directory"
)

install_linux_starship() (
    [[ -e "$HOME/.local/bin/starship" || -L "$HOME/.local/bin/starship" ]] && return 0
    command -v starship >/dev/null 2>&1 && return 0
    local target="$HOME/.local/bin/starship" owned=false
    if [[ ! -e "$target" && ! -L "$target" ]] || configuration_owned "$target" ''; then owned=true; fi
    local installer
    mkdir -p "$HOME/.local/bin" || return $?
    installer="$(mktemp)" || return $?
    trap 'rm -f "$installer"' EXIT
    ui_download 'Starship installer' curl -fsSL https://starship.rs/install.sh -o "$installer" || return $?
    sh "$installer" -y -b "$HOME/.local/bin" || return $?
    if [[ "$owned" == true ]]; then track_owned_file "$HOME/.local/bin/starship" || return $?; fi
    rm -f "$installer"
)

install_linux_plugins() {
    local packages=() tool
    for tool in autosuggestions highlighting; do
        tool_requested "$tool" || continue
        tool_package_map "$tool"
        packages+=(${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"})
    done
    if (( ${#packages[@]} > 0 )); then
        if [[ "$PLATFORM" == debian ]]; then run_with_sudo apt-get update || return $?; fi
        install_native_packages ${packages[@]+"${packages[@]}"} || return $?
    fi
    tool_requested z || return 0
    # z is installed per user because its distro package availability varies.
    local directory="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z"
    if [[ ! -f "$directory/z.sh" ]]; then
        local new_directory=false
        [[ -d "$directory" ]] || new_directory=true
        mkdir -p "$(dirname "$directory")" || return $?
        git clone --depth 1 https://github.com/rupa/z.git "$directory" || return $?
        if [[ "$new_directory" == true ]]; then track_tree tree "$directory" || return $?; fi
    elif [[ "${TOOL_SELECTION_SET:-false}" == true && -d "$directory/.git" ]]; then
        if [[ "$(git -C "$directory" remote get-url origin)" != https://github.com/rupa/z.git || -n "$(git -C "$directory" status --porcelain)" ]]; then
            ui_item 'Keep' 'z has a different origin or local edits; update it manually.'
            return 0
        fi
        local owned=false
        if ! tree_changed tree "$directory"; then owned=true; fi
        git -C "$directory" fetch origin || return $?
        git -C "$directory" merge --ff-only origin/master || return $?
        if [[ "$owned" == true ]]; then track_tree tree "$directory" || return $?; fi
    fi
}
