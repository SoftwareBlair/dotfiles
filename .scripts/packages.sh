#!/usr/bin/env bash

# Primary packages come first for version probes. Support packages may be
# installed conditionally; the ledger records only what actually appeared.
tool_package_map() {
    TOOL_NATIVE_PACKAGES=() TOOL_SUPPORT_PACKAGES=()
    TOOL_TRACK_NATIVE=true
    case "$1" in
        prerequisites)
            if [[ "$PLATFORM" != macos ]]; then
                tool_package_map download
                TOOL_NATIVE_PACKAGES=(zsh git ${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"})
            fi ;;
        download) TOOL_NATIVE_PACKAGES=(curl ca-certificates) ;;
        gh)
            if [[ "$PLATFORM" == arch ]]; then TOOL_NATIVE_PACKAGES=(github-cli); else TOOL_NATIVE_PACKAGES=(gh); fi ;;
        lfs) TOOL_NATIVE_PACKAGES=(git-lfs) ;;
        go)
            case "$PLATFORM" in fedora) TOOL_NATIVE_PACKAGES=(golang) ;; debian) TOOL_NATIVE_PACKAGES=(golang-go) ;; *) TOOL_NATIVE_PACKAGES=(go) ;; esac ;;
        python)
            case "$PLATFORM" in
                macos) TOOL_NATIVE_PACKAGES=(python) ;;
                arch) TOOL_NATIVE_PACKAGES=(python python-pip) ;;
                fedora) TOOL_NATIVE_PACKAGES=(python3 python3-pip) ;;
                debian) TOOL_NATIVE_PACKAGES=(python3 python3-pip python3-venv) ;;
            esac ;;
        docker)
            case "$PLATFORM" in
                arch) TOOL_NATIVE_PACKAGES=(docker) ;;
                fedora) TOOL_NATIVE_PACKAGES=(moby-engine docker-cli) ;;
                debian) TOOL_NATIVE_PACKAGES=(docker.io); TOOL_SUPPORT_PACKAGES=(docker-cli) ;;
            esac ;;
        font)
            case "$PLATFORM" in
                macos) TOOL_NATIVE_PACKAGES=(font-hack-nerd-font) ;;
                arch) TOOL_NATIVE_PACKAGES=(ttf-hack-nerd); TOOL_SUPPORT_PACKAGES=(unzip) ;;
                *) TOOL_SUPPORT_PACKAGES=(fontconfig unzip) ;;
            esac ;;
        autosuggestions) TOOL_NATIVE_PACKAGES=(zsh-autosuggestions) ;;
        highlighting) TOOL_NATIVE_PACKAGES=(zsh-syntax-highlighting) ;;
        z) if [[ "$PLATFORM" == macos ]]; then TOOL_NATIVE_PACKAGES=(z); fi ;;
        starship)
            TOOL_NATIVE_PACKAGES=(starship)
            if [[ "$PLATFORM" == fedora || "$PLATFORM" == debian ]]; then TOOL_TRACK_NATIVE=false; fi ;;
        eza)
            TOOL_NATIVE_PACKAGES=(eza)
            if [[ "$PLATFORM" == debian ]]; then TOOL_SUPPORT_PACKAGES=(gpg); fi ;;
        bun)
            TOOL_NATIVE_PACKAGES=(bun)
            if [[ "$PLATFORM" != macos ]]; then TOOL_SUPPORT_PACKAGES=(unzip); TOOL_TRACK_NATIVE=false; fi ;;
    esac
}

tool_package() {
    tool_package_map "$1"
    printf '%s' "${TOOL_NATIVE_PACKAGES[0]:-$1}"
}

# Callers control metadata refreshes and conditional support packages.
install_native_packages() {
    local package missing=()
    for package in "$@"; do
        if ! package_installed "$package"; then missing+=("$package"); fi
    done
    (( ${#missing[@]} > 0 )) || return 0
    set -- "${missing[@]}"
    case "$PLATFORM" in
        macos) brew install "$@" ;;
        arch) install_arch_packages "$@" ;;
        fedora) run_with_sudo dnf install "$@" ;;
        debian) run_with_sudo apt-get install "$@" ;;
    esac
}
