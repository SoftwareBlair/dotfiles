#!/usr/bin/env bash

setup_state_file() {
    local identity
    identity="$(printf '%s' "$DOTFILES_DIR" | cksum)"
    SETUP_STATE_FILE="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/${identity%% *}/installed.tsv"
}

track_install() {
    [[ "${TRACK_INSTALLS:-false}" == true ]] || return 0
    local kind="$1" value="$2" entry
    entry="$(printf '%s\t%s' "$kind" "$value")"
    mkdir -p "$(dirname "$SETUP_STATE_FILE")"
    if [[ ! -f "$SETUP_STATE_FILE" ]] || ! grep -Fxq -- "$entry" "$SETUP_STATE_FILE"; then
        printf '%s\n' "$entry" >> "$SETUP_STATE_FILE"
    fi
}

package_installed() {
    case "$PLATFORM" in
        macos)
            if [[ "$1" == font-hack-nerd-font ]]; then
                brew list --cask "$1" >/dev/null 2>&1
            else
                brew list --versions "$1" >/dev/null 2>&1
            fi ;;
        arch) pacman -Q "$1" >/dev/null 2>&1 ;;
        fedora) rpm -q "$1" >/dev/null 2>&1 ;;
        debian) [[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null)" == 'install ok installed' ]] ;;
    esac
}

begin_install_tracking() {
    setup_state_file
    TRACK_INSTALLS=true
    local packages=() package
    TRACK_MISSING_PACKAGES=()
    case "$PLATFORM" in
        macos) packages=(go python gh starship eza zsh-autosuggestions zsh-syntax-highlighting z font-hack-nerd-font bun) ;;
        arch) packages=(zsh git curl ca-certificates github-cli starship eza zsh-autosuggestions zsh-syntax-highlighting ttf-hack-nerd docker go python python-pip unzip) ;;
        fedora) packages=(zsh git curl ca-certificates gh zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip moby-engine docker-cli golang python3 python3-pip eza) ;;
        debian) packages=(zsh git curl ca-certificates zsh-autosuggestions zsh-syntax-highlighting fontconfig unzip docker.io docker-cli golang-go python3 python3-pip python3-venv gh eza gpg) ;;
    esac
    for package in "${packages[@]}"; do
        if [[ "${TOOL_SELECTION_SET:-false}" == true ]]; then
            case "$package" in
                gh|github-cli) tool_selected gh || continue ;;
                starship) tool_selected starship || continue ;;
                eza|gpg) tool_selected eza || continue ;;
                zsh-autosuggestions) tool_selected autosuggestions || continue ;;
                zsh-syntax-highlighting) tool_selected highlighting || continue ;;
                z) tool_selected z || continue ;;
                bun) tool_selected bun || continue ;;
                unzip) tool_selected font || tool_selected bun || continue ;;
                font-hack-nerd-font|ttf-hack-nerd|fontconfig) tool_selected font || continue ;;
                go|golang|golang-go) tool_selected go || continue ;;
                python|python3|python-pip|python3-pip|python3-venv) tool_selected python || continue ;;
                docker|docker.io|docker-cli|moby-engine) tool_selected docker || continue ;;
            esac
        fi
        if ! package_installed "$package"; then
            TRACK_MISSING_PACKAGES+=("$package")
        fi
    done
}

finish_install_tracking() {
    local package
    for package in "${TRACK_MISSING_PACKAGES[@]}"; do
        if package_installed "$package"; then
            track_install "$PLATFORM" "$package"
        fi
    done
}

# Store an inventory beside the ledger; only setup-created trees get inventories.
artifact_manifest() {
    local identity
    identity="$(printf '%s\t%s' "$1" "$2" | cksum)"
    ARTIFACT_MANIFEST="${SETUP_STATE_FILE%/*}/${identity%% *}.manifest"
}

tree_inventory() {
    local kind="$1" directory="$2" path relative digest
    [[ -d "$directory" ]] || return 0
    while IFS= read -r -d '' path; do
        relative="${path#"$directory"/}"
        if [[ "$kind" == nvm_files ]]; then
            case "$relative" in versions/*|.cache/*) continue ;; esac
        fi
        [[ "$relative" != *$'\t'* && "$relative" != *$'\n'* ]] || return 1
        if [[ -L "$path" ]]; then
            digest="$(readlink "$path" | cksum)"
        else
            digest="$(cksum < "$path")"
        fi
        printf '%s\t%s\n' "$relative" "$digest"
    done < <(find "$directory" \( -type f -o -type l \) -print0) | LC_ALL=C sort
}

track_tree() {
    [[ "${TRACK_INSTALLS:-false}" == true ]] || return 0
    local kind="$1" directory="$2"
    track_install "$kind" "$directory"
    artifact_manifest "$kind" "$directory"
    tree_inventory "$kind" "$directory" > "$ARTIFACT_MANIFEST"
}

track_owned_file() {
    [[ "${TRACK_INSTALLS:-false}" == true ]] || return 0
    track_install owned_file "$1"
    artifact_manifest owned_file "$1"
    cksum < "$1" > "$ARTIFACT_MANIFEST"
}

tree_changed() {
    artifact_manifest "$1" "$2"
    [[ -f "$ARTIFACT_MANIFEST" ]] || return 0
    ! tree_inventory "$1" "$2" | cmp -s "$ARTIFACT_MANIFEST" -
}

forget_install() {
    local entry temporary
    entry="$(printf '%s\t%s' "$1" "$2")"
    [[ -f "$SETUP_STATE_FILE" ]] || return 0
    temporary="$(mktemp "${SETUP_STATE_FILE}.XXXXXX")"
    # grep returns 1 when the resulting ledger is empty.
    grep -Fxv -- "$entry" "$SETUP_STATE_FILE" > "$temporary" || [[ $? == 1 ]]
    mv "$temporary" "$SETUP_STATE_FILE"
    artifact_manifest "$1" "$2"
    [[ ! -f "$ARTIFACT_MANIFEST" ]] || rm -- "$ARTIFACT_MANIFEST"
    [[ -s "$SETUP_STATE_FILE" ]] || rm -- "$SETUP_STATE_FILE"
}

plan_package_removal() {
    local UI_LABEL_WIDTH=0
    ui_columns 'Changed installation'
    setup_state_file
    UNINSTALL_PACKAGES=false
    UNINSTALL_KINDS=()
    UNINSTALL_VALUES=()
    UNINSTALL_PACKAGE_ACTIONS=()
    UNINSTALL_TREE_SNAPSHOTS=()
    local choice kind value action index other version retained changed_count=0
    local changed=()
    ui_section 'Packages and runtimes' 1
    ui_ask 'Also uninstall packages added by this setup?' '[y/N] default: revert configuration only' \
        'Include recorded packages and runtimes in the removal plan.' \
        'Revert configuration only; keep installed packages and runtimes.'
    read -r choice || return 1
    if [[ ! "$choice" =~ ^[Yy]$ ]]; then
        return 0
    fi
    UNINSTALL_PACKAGES=true
    if [[ ! -f "$SETUP_STATE_FILE" ]]; then
        echo 'No recorded installations found; pre-existing packages will be kept.'
        return 0
    fi
    while IFS=$'\t' read -r kind value; do
        [[ -n "$value" ]] || continue
        case "$kind" in
            "$PLATFORM"|file|directory|corepack|node|nvm_files|tree|owned_file)
                UNINSTALL_KINDS+=("$kind")
                UNINSTALL_VALUES+=("$value") ;;
        esac
    done < "$SETUP_STATE_FILE"
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        changed+=(false)
        case "$kind" in
            node|tree)
                UNINSTALL_TREE_SNAPSHOTS+=("$(tree_inventory "$kind" "$value")")
                artifact_manifest "$kind" "$value"
                if [[ -d "$value" ]] && { [[ ! -f "$ARTIFACT_MANIFEST" ]] ||
                    [[ "${UNINSTALL_TREE_SNAPSHOTS[$index]}" != "$(cat "$ARTIFACT_MANIFEST")" ]]; }; then
                    changed[$index]=true
                    changed_count=$((changed_count + 1))
                fi ;;
            *) UNINSTALL_TREE_SNAPSHOTS+=("") ;;
        esac
    done
    if (( changed_count > 0 )); then ui_section 'Changed installations' "$changed_count"; fi
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}" action=remove
        case "$kind" in
            owned_file)
                artifact_manifest "$kind" "$value"
                if [[ -f "$value" ]] && { [[ ! -f "$ARTIFACT_MANIFEST" ]] || [[ "$(cksum < "$value")" != "$(cat "$ARTIFACT_MANIFEST")" ]]; }; then
                    echo "Keeping changed file: $value"
                    action=keep
                fi ;;
            node|tree)
                if [[ "${changed[$index]}" == true ]]; then
                    ui_item 'Changed installation' "$value"
                    ui_ask 'Keep this installation?' '[Y/n] default: keep' \
                        'Preserve this installation, including its changed or added contents.' \
                        'Remove this installation, including its changed or added contents.'
                    read -r choice || return 1
                    [[ "$choice" =~ ^[Nn]$ ]] || action=keep
                fi ;;
            directory)
                # Legacy records provide no inventory; only empty dirs are safe.
                if [[ -d "$value" && -n "$(ls -A "$value")" ]]; then
                    echo "Keeping legacy directory without an inventory: $value"
                    action=keep
                fi ;;
        esac
        UNINSTALL_PACKAGE_ACTIONS+=("$action")
    done
    # Preserve the inventory seen before any interactive questions. New contents
    # arriving while another question is answered never become approved removals.
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        case "$kind" in
            node|tree)
                if [[ "$(tree_inventory "$kind" "$value")" != "${UNINSTALL_TREE_SNAPSHOTS[$index]}" ]]; then
                    UNINSTALL_PACKAGE_ACTIONS[$index]=keep
                    ui_item 'Keep' "$value changed during planning"
                fi ;;
        esac
    done
    # Keep Corepack and NVM usable when a Node version is retained.
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        if [[ "$kind" == corepack ]]; then
            for ((other=0; other<${#UNINSTALL_VALUES[@]}; other++)); do
                if [[ "${UNINSTALL_KINDS[$other]}" == node && "${UNINSTALL_PACKAGE_ACTIONS[$other]}" == keep && "$value" == "${UNINSTALL_VALUES[$other]}/bin" ]]; then
                    UNINSTALL_PACKAGE_ACTIONS[$index]=keep
                fi
            done
        elif [[ "$kind" == nvm_files ]]; then
            for version in "$value"/versions/node/*; do
                [[ -d "$version" ]] || continue
                retained=true
                for ((other=0; other<${#UNINSTALL_VALUES[@]}; other++)); do
                    if [[ "${UNINSTALL_KINDS[$other]}" == node && "${UNINSTALL_VALUES[$other]}" == "$version" && "${UNINSTALL_PACKAGE_ACTIONS[$other]}" == remove ]]; then retained=false; fi
                done
                [[ "$retained" != true ]] || UNINSTALL_PACKAGE_ACTIONS[$index]=keep
            done
        fi
    done
    # Default aliases created by setup remain useful to retained runtimes.
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        if [[ "${UNINSTALL_KINDS[$index]}" == owned_file && "${UNINSTALL_VALUES[$index]}" == */alias/default ]]; then
            value="${UNINSTALL_VALUES[$index]%/alias/default}"
            for ((other=0; other<${#UNINSTALL_VALUES[@]}; other++)); do
                if [[ "${UNINSTALL_KINDS[$other]}" == node && "${UNINSTALL_VALUES[$other]}" == "$value"/versions/node/* && "${UNINSTALL_PACKAGE_ACTIONS[$other]}" == keep ]]; then
                    UNINSTALL_PACKAGE_ACTIONS[$index]=keep
                fi
            done
        fi
    done

}

nvm_has_versions() {
    local directory
    for directory in "$1"/versions/node/*; do
        [[ ! -d "$directory" ]] || return 0
    done
    return 1
}

remove_inventory_files() {
    local kind="$1" directory="$2" relative expected path digest remaining=false
    artifact_manifest "$kind" "$directory"
    [[ -f "$ARTIFACT_MANIFEST" ]] || return 1
    while IFS=$'\t' read -r relative expected; do
        [[ "$relative" != /* && "/$relative/" != *'/../'* ]] || return 1
        path="$directory/$relative"
        [[ -e "$path" || -L "$path" ]] || continue
        if [[ -L "$path" ]]; then digest="$(readlink "$path" | cksum)"
        elif [[ -f "$path" ]]; then digest="$(cksum < "$path")"
        else remaining=true; continue; fi
        if [[ "$digest" == "$expected" ]]; then rm -- "$path"
        else remaining=true; fi
    done < "$ARTIFACT_MANIFEST"
    # Parent directories are removed only when empty.
    find "$directory" -depth -type d -empty -exec rmdir -- {} \; 2>/dev/null || true
    [[ "$remaining" == false ]]
}

remove_tracked_packages() {
    [[ "$UNINSTALL_PACKAGES" == true ]] || return 0
    local index kind value package status=0 other
    local native_packages=()
    for ((index=0; index<${#UNINSTALL_KINDS[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        if [[ "$kind" == "$PLATFORM" ]] && package_installed "$value"; then native_packages+=("$value"); fi
    done
    if (( ${#native_packages[@]} > 0 )); then
        case "$PLATFORM" in
            macos)
                for package in "${native_packages[@]}"; do
                    if [[ "$package" == font-hack-nerd-font ]]; then
                        brew uninstall --cask "$package" || status=$?
                    else brew uninstall "$package" || status=$?; fi
                done ;;
            arch) run_with_sudo pacman -R -- "${native_packages[@]}" || status=$? ;;
            fedora) run_with_sudo dnf --setopt=clean_requirements_on_remove=False remove -- "${native_packages[@]}" || status=$? ;;
            debian) run_with_sudo apt-get remove -- "${native_packages[@]}" || status=$? ;;
        esac
    fi
    for package in "${native_packages[@]}"; do
        if ! package_installed "$package"; then forget_install "$PLATFORM" "$package"; fi
    done
    [[ "$status" == 0 ]] || return "$status"
    # Remove Corepack before its Node runtime. Each success updates provenance.
    for kind in corepack node tree owned_file file directory nvm_files "$PLATFORM"; do
        for ((index=0; index<${#UNINSTALL_KINDS[@]}; index++)); do
            [[ "${UNINSTALL_KINDS[$index]}" == "$kind" ]] || continue
            [[ "${UNINSTALL_PACKAGE_ACTIONS[$index]:-remove}" != keep ]] || continue
            value="${UNINSTALL_VALUES[$index]}"
            case "$kind" in
                corepack)
                    # A removed version takes its Corepack with it, avoiding
                    # changes to the inventory before the version safety check.
                    local remove_with_node=false
                    for ((other=0; other<${#UNINSTALL_VALUES[@]}; other++)); do
                        if [[ "${UNINSTALL_KINDS[$other]}" == node && "${UNINSTALL_PACKAGE_ACTIONS[$other]:-remove}" == remove && "$value" == "${UNINSTALL_VALUES[$other]}/bin" ]]; then remove_with_node=true; fi
                    done
                    [[ "$remove_with_node" != true ]] || continue
                    if [[ -x "$value/corepack" ]]; then
                        PATH="$value:$PATH" "$value/corepack" disable --install-directory "$value" yarn pnpm || return $?
                    fi
                    if [[ -x "$value/npm" ]]; then PATH="$value:$PATH" "$value/npm" uninstall --global corepack || return $?; fi ;;
                node|tree)
                    [[ "$value" == /* && "$value" != / && "$value" != "$HOME" ]] || return 1
                    if [[ -d "$value" ]]; then
                        if [[ "$(tree_inventory "$kind" "$value")" != "${UNINSTALL_TREE_SNAPSHOTS[$index]}" ]]; then
                            echo "Installation changed after planning; keeping it: $value"
                            continue
                        fi
                        rm -rf -- "$value"
                    fi
                    # Entries nested in this version are now removed as well.
                    if [[ "$kind" == node ]]; then
                        for ((other=0; other<${#UNINSTALL_VALUES[@]}; other++)); do
                            if [[ "${UNINSTALL_KINDS[$other]}" == corepack && "${UNINSTALL_VALUES[$other]}" == "$value/bin" ]]; then forget_install corepack "$value/bin"; fi
                        done
                    fi ;;
                nvm_files)
                    if nvm_has_versions "$value"; then
                        echo "Kept NVM support for remaining Node versions: $value"
                        continue
                    fi
                    if [[ -d "$value" ]] && ! remove_inventory_files "$kind" "$value"; then
                        echo "Kept modified NVM files: $value"
                        continue
                    fi ;;
                owned_file)
                    if [[ "$value" == */alias/default ]] && nvm_has_versions "${value%/alias/default}"; then
                        echo "Kept default alias for remaining Node versions: $value"
                        continue
                    fi
                    artifact_manifest "$kind" "$value"
                    if [[ -f "$value" ]]; then
                        [[ -f "$ARTIFACT_MANIFEST" && "$(cksum < "$value")" == "$(cat "$ARTIFACT_MANIFEST")" ]] || { echo "Kept changed file: $value"; continue; }
                        rm -- "$value"
                    fi ;;
                file) echo "Keeping legacy file without an inventory: $value"; continue ;;
                directory) [[ ! -d "$value" ]] || rmdir -- "$value" ;;
                "$PLATFORM") if package_installed "$value"; then continue; fi ;;
            esac
            forget_install "$kind" "$value"
        done
    done
}
