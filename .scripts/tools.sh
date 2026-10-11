#!/bin/bash

# Availability checks inspect local packages/files only; no downloads or version probes.
default_node_bin() (
    # Ask NVM to resolve aliases without activating Node or running manager shims.
    export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
    [[ -s "$NVM_DIR/nvm.sh" ]] || return 1
    set +u
    source "$NVM_DIR/nvm.sh" --no-use >/dev/null 2>&1 || return $?
    local version
    version="$(nvm version default 2>/dev/null)" || return $?
    [[ "$version" == v* && "$version" != */* && -d "$NVM_DIR/versions/node/$version/bin" ]] || return 1
    printf '%s' "$NVM_DIR/versions/node/$version/bin"
)

managed_tool_present() {
    local directory
    if [[ "${TOOL_NODE_BIN+x}" == x ]]; then directory="$TOOL_NODE_BIN"
    else directory="$(default_node_bin)" || return 1; fi
    [[ -n "$directory" && -x "$directory/$1" ]]
}

probe_tool_status() {
    local id="$1" executable='' path package all_installed=true
    TOOL_STATE=missing
    case "$id" in
        node|corepack|yarn|pnpm) ;;
        *)
            tool_package_map "$id"
            (( ${#TOOL_NATIVE_PACKAGES[@]} > 0 )) || all_installed=false
            for package in ${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"}; do
                if ! package_installed "$package"; then all_installed=false; fi
            done
            if [[ "$all_installed" == true ]]; then TOOL_STATE=installed; return 0; fi ;;
    esac
    case "$id" in
        gh|eza|go|docker) executable="$id" ;;
        corepack|yarn|pnpm)
            if managed_tool_present "$id"; then TOOL_STATE=installed; fi
            return 0 ;;
        starship)
            if type -P starship >/dev/null || [[ -x "$HOME/.local/bin/starship" ]]; then TOOL_STATE=installed; fi
            return 0 ;;
        lfs) executable=git-lfs ;;
        python)
            if type -P python3 >/dev/null && { type -P pip3 >/dev/null || type -P pip >/dev/null; }; then TOOL_STATE=installed; fi
            return 0 ;;
        bun)
            if type -P bun >/dev/null || [[ -x "$HOME/.local/bin/bun" || -x "${BUN_INSTALL:-$HOME/.bun}/bin/bun" ]]; then TOOL_STATE=installed; fi
            return 0 ;;
        node)
            [[ -s "${NVM_DIR:-$HOME/.nvm}/nvm.sh" ]] || return 0
            if managed_tool_present node; then TOOL_STATE=installed; fi
            return 0 ;;
        font)
            if command -v fc-list >/dev/null && fc-list : family 2>/dev/null | grep -q 'Hack Nerd Font'; then TOOL_STATE=installed; fi
            return 0 ;;
        autosuggestions|highlighting)
            package="$(tool_package "$id")"
            for path in /usr/share/zsh/plugins /usr/share /opt/homebrew/share /usr/local/share; do
                if [[ -f "$path/$package/$package.zsh" ]]; then TOOL_STATE=installed; return 0; fi
            done
            return 0 ;;
        z)
            if [[ -f "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z/z.sh" || -f /opt/homebrew/etc/profile.d/z.sh || -f /usr/local/etc/profile.d/z.sh ]]; then TOOL_STATE=installed; fi
            return 0 ;;
    esac
    if type -P "$executable" >/dev/null; then TOOL_STATE=installed; fi
}

tool_index() {
    local index
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        if [[ "${TOOL_IDS[$index]}" == "$1" ]]; then TOOL_INDEX="$index"; return 0; fi
    done
    return 1
}

tool_requested() {
    tool_selected "$1" || return 1
    [[ "${TOOL_SELECTION_SET:-false}" == true ]] || return 0
    tool_index "$1" || return 1
    [[ "${TOOL_STATES[$TOOL_INDEX]}" != installed ]]
}

tool_selection_indices() {
    local index
    TOOL_SELECTABLE_INDICES=()
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        [[ "${TOOL_STATES[$index]}" == installed ]] || TOOL_SELECTABLE_INDICES+=("$index")
    done
}

select_tool_dependencies() {
    if tool_selected yarn || tool_selected pnpm; then tool_index corepack; TOOL_CHOICES[$TOOL_INDEX]=true; fi
    if tool_selected corepack; then tool_index node; TOOL_CHOICES[$TOOL_INDEX]=true; fi
}

tool_group() {
    case "$1" in
        go|python) printf 'Languages' ;;
        node|corepack|yarn|pnpm|bun) printf 'JavaScript tooling' ;;
        docker) printf 'Containers' ;;
        *) printf 'Terminal' ;;
    esac
}

tool_label() {
    case "$1" in
        gh) printf 'GitHub CLI' ;; lfs) printf 'Git LFS' ;;
        starship) printf 'Starship' ;; eza) printf 'eza' ;; font) printf 'Hack Nerd Font' ;;
        autosuggestions) printf 'Zsh autosuggestions' ;; highlighting) printf 'Zsh syntax highlighting' ;;
        z) printf 'z directory jumping' ;; go) printf 'Go' ;; python) printf 'Python + pip' ;;
        node) printf 'Node LTS via NVM' ;; corepack) printf 'Corepack (requires Node)' ;;
        yarn) printf 'Yarn (requires Corepack + Node)' ;; pnpm) printf 'pnpm (requires Corepack + Node)' ;;
        bun) printf 'Bun' ;; docker) printf 'Docker engine + CLI' ;;
    esac
}

select_all_tools() {
    local index
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        TOOL_CHOICES[$index]=false
        if [[ "$1" == all && "${TOOL_STATES[$index]}" != installed ]]; then TOOL_CHOICES[$index]=true; fi
    done
    select_tool_dependencies
}

toggle_tool() {
    local index="$1" id="${TOOL_IDS[$1]}" dependency
    if [[ "${TOOL_CHOICES[$index]}" == true ]]; then
        TOOL_CHOICES[$index]=false
        case "$id" in
            node) for dependency in corepack yarn pnpm; do tool_index "$dependency"; TOOL_CHOICES[$TOOL_INDEX]=false; done ;;
            corepack) for dependency in yarn pnpm; do tool_index "$dependency"; TOOL_CHOICES[$TOOL_INDEX]=false; done ;;
        esac
    else
        TOOL_CHOICES[$index]=true
        case "$id" in
            yarn|pnpm) tool_index corepack; TOOL_CHOICES[$TOOL_INDEX]=true; tool_index node; TOOL_CHOICES[$TOOL_INDEX]=true ;;
            corepack) tool_index node; TOOL_CHOICES[$TOOL_INDEX]=true ;;
        esac
    fi
}

tool_dependency() {
    case "$1" in
        node) tool_selected corepack || tool_selected yarn || tool_selected pnpm ;;
        corepack) tool_selected yarn || tool_selected pnpm ;;
        *) return 1 ;;
    esac
}

installation_status_text() {
    if [[ "$1" == missing ]]; then printf 'Not installed'; else printf 'Installed'; fi
}

tool_status_text() { installation_status_text "${TOOL_STATES[$1]}"; }
