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
    mkdir -p "$(dirname "$SETUP_STATE_FILE")" || return $?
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
    local packages=() candidates=() package id found existing
    TRACK_MISSING_PACKAGES=()
    for id in prerequisites go python gh lfs starship eza autosuggestions highlighting z font bun docker; do
        if [[ "$id" != prerequisites ]]; then tool_selected "$id" || continue; fi
        tool_package_map "$id"
        candidates=(${TOOL_SUPPORT_PACKAGES[@]+"${TOOL_SUPPORT_PACKAGES[@]}"})
        if [[ "$TOOL_TRACK_NATIVE" == true ]]; then candidates=(${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"} ${candidates[@]+"${candidates[@]}"}); fi
        for package in ${candidates[@]+"${candidates[@]}"}; do
            found=false
            for existing in ${packages[@]+"${packages[@]}"}; do [[ "$package" != "$existing" ]] || found=true; done
            if [[ "$found" == false ]]; then packages+=("$package"); fi
        done
    done
    for package in ${packages[@]+"${packages[@]}"}; do
        if ! package_installed "$package"; then TRACK_MISSING_PACKAGES+=("$package"); fi
    done
}

finish_install_tracking() {
    local package
    for package in ${TRACK_MISSING_PACKAGES[@]+"${TRACK_MISSING_PACKAGES[@]}"}; do
        if package_installed "$package"; then
            track_install "$PLATFORM" "$package" || return $?
        fi
    done
}

# Store an inventory beside the ledger; only setup-created trees get inventories.
artifact_manifest() {
    local identity
    identity="$(printf '%s\t%s' "$1" "$2" | cksum)"
    ARTIFACT_MANIFEST="${SETUP_STATE_FILE%/*}/${identity%% *}.manifest"
}

# POSIX cksum accepts multiple files. Keep the existing manifest format while
# amortizing process startup across a batch; names are taken from our arguments.
inventory_checksum_batch() {
    local root="$1" line digest bytes ignored path relative
    shift
    cksum "$@" | while IFS= read -r line; do
        path="$1"; shift
        line="${line#\\}"
        read -r digest bytes ignored <<< "$line"
        [[ "$digest" =~ ^[0-9]+$ && "$bytes" =~ ^[0-9]+$ ]] || return 1
        relative="${path#"$root"/}"
        printf '%s\t%s %s\n' "$relative" "$digest" "$bytes"
    done
}

inventory_paths() {
    if [[ "$1" == nvm_files ]]; then
        find "$2" \( -path "$2/versions" -o -path "$2/.cache" \) -prune -o \( -type f -o -type l \) -print0
    else find "$2" \( -type f -o -type l \) -print0; fi
}

tree_inventory() {
    local kind="$1" directory="$2" path relative digest
    local files=()
    [[ -d "$directory" ]] || return 0
    {
    while IFS= read -r -d '' path; do
        relative="${path#"$directory"/}"
        if [[ "$kind" == nvm_files ]]; then
            case "$relative" in versions/*|.cache/*) continue ;; esac
        fi
        [[ "$relative" != *$'\t'* && "$relative" != *$'\n'* ]] || return 1
        if [[ -L "$path" ]]; then
            digest="$(readlink "$path" | cksum)"
            printf '%s\t%s\n' "$relative" "$digest"
        else
            files+=("$path")
            if (( ${#files[@]} >= 128 )); then
                inventory_checksum_batch "$directory" "${files[@]}" || return $?
                files=()
            fi
        fi
    done < <(inventory_paths "$kind" "$directory")
    if (( ${#files[@]} > 0 )); then inventory_checksum_batch "$directory" "${files[@]}" || return $?; fi
    } | LC_ALL=C sort
}

track_tree() {
    [[ "${TRACK_INSTALLS:-false}" == true ]] || return 0
    local kind="$1" directory="$2"
    track_install "$kind" "$directory" || return $?
    artifact_manifest "$kind" "$directory" || return $?
    tree_inventory "$kind" "$directory" > "$ARTIFACT_MANIFEST"
}

track_owned_file() {
    [[ "${TRACK_INSTALLS:-false}" == true ]] || return 0
    track_install owned_file "$1" || return $?
    artifact_manifest owned_file "$1" || return $?
    cksum < "$1" > "$ARTIFACT_MANIFEST"
}

# Include the link destination when a Git config is reached through a symlink.
configuration_signature() {
    [[ -f "$1" ]] || { printf 'missing'; return 0; }
    { cksum < "$1"; if [[ -L "$1" ]]; then readlink "$1"; fi; } | cksum
}

track_configuration() {
    local kind="$1" target="$2"
    setup_state_file
    local TRACK_INSTALLS=true
    track_install "$kind" "$target" || return $?
    artifact_manifest "$kind" "$target"
    configuration_signature "$target" > "$ARTIFACT_MANIFEST"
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
    temporary="$(mktemp "${SETUP_STATE_FILE}.XXXXXX")" || return $?
    # grep returns 1 when the resulting ledger is empty.
    grep -Fxv -- "$entry" "$SETUP_STATE_FILE" > "$temporary" || { [[ $? == 1 ]] || return 1; }
    mv "$temporary" "$SETUP_STATE_FILE" || return $?
    artifact_manifest "$1" "$2"
    [[ ! -f "$ARTIFACT_MANIFEST" ]] || rm -- "$ARTIFACT_MANIFEST" || return $?
    [[ -s "$SETUP_STATE_FILE" ]] || rm -- "$SETUP_STATE_FILE" || return $?
}

uninstall_tool_label() {
    local kind="$1" value="$2" id package
    case "$kind" in
        node) printf 'Node %s' "${value##*/}"; return ;;
        corepack) tool_label corepack; return ;;
        nvm_files) printf 'Node: NVM support files'; return ;;
    esac
    for id in gh lfs starship eza font autosuggestions highlighting z go python bun docker; do
        if [[ "$kind" == "$PLATFORM" ]]; then
            tool_package_map "$id"
            for package in ${TOOL_NATIVE_PACKAGES[@]+"${TOOL_NATIVE_PACKAGES[@]}"}; do
                if [[ "$package" == "$value" ]]; then tool_label "$id"; return; fi
            done
        else
            case "$id:${value##*/}" in
                starship:starship|bun:bun|z:z|autosuggestions:zsh-autosuggestions|highlighting:zsh-syntax-highlighting|font:*Hack*Nerd*) tool_label "$id"; return ;;
            esac
        fi
    done
    case "$kind" in
        "$PLATFORM") printf 'Support package: %s' "$value" ;;
        *) printf 'Support files: %s' "${value##*/}" ;;
    esac
}

# Use the same tool names in the selector and the final removal review.
uninstall_selection_label() {
    local label
    case "$1:$2" in
        node:*|corepack:*|nvm_files:*|owned_file:*/alias/default) label='Node tooling' ;;
        *) label="$(uninstall_tool_label "$1" "$2")" ;;
    esac
    case "$label" in 'Support package:'*) label='Installation support files/packages' ;; esac
    printf '%s' "$label"
}

show_package_removal_choices() {
    local index group label removal_label
    local groups=()
    if (( ${#UNINSTALL_VALUES[@]} == 0 )); then
        ui_value 'Keep unchanged' 'Installed packages and runtimes' "$UI_MUTED"
        return
    fi
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        label="$(uninstall_selection_label "${UNINSTALL_KINDS[$index]}" "${UNINSTALL_VALUES[$index]}")"
        local found=false
        for group in ${groups[@]+"${groups[@]}"}; do [[ "$group" != "$label" ]] || found=true; done
        [[ "$found" == true ]] || groups+=("$label")
    done
    for group in "${groups[@]}"; do
        ui_section "$group"
        for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
            label="$(uninstall_selection_label "${UNINSTALL_KINDS[$index]}" "${UNINSTALL_VALUES[$index]}")"
            [[ "$label" == "$group" ]] || continue
            if [[ "${UNINSTALL_PACKAGE_ACTIONS[$index]}" == keep ]]; then
                ui_value 'Keep unchanged' "${UNINSTALL_VALUES[$index]}" "$UI_MUTED"
                continue
            fi
            removal_label='Remove file'
            case "${UNINSTALL_KINDS[$index]}" in
                "$PLATFORM") removal_label='Uninstall package' ;;
                node) removal_label='Remove Node runtime' ;;
                corepack) removal_label='Remove Corepack' ;;
                nvm_files) removal_label='Remove NVM support' ;;
                tree|directory) removal_label='Remove directory' ;;
            esac
            ui_value "$removal_label" "${UNINSTALL_VALUES[$index]}"
        done
    done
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
    local choice kind value action index other version retained existing configuration_file current_inventory changed_count=0
    local changed=()
    ui_section 'Packages and runtimes'
    ui_value 'Scope' 'Only recorded setup installations can be removed.'
    ui_value 'Read only' 'Your choices build the plan. Removal waits for final confirmation.' "$UI_SUCCESS"
    if [[ ! -f "$SETUP_STATE_FILE" ]]; then
        local linked source_checkout record identity
        for existing in "${ZDOTDIR:-$HOME}/.zshrc" "${ZDOTDIR:-$HOME}/.zshenv"; do
            [[ -L "$existing" ]] || continue
            linked="$(readlink "$existing")"
            [[ "$linked" == /* && "${linked##*/}" == "${existing##*/}" ]] || continue
            source_checkout="${linked%/*}"
            identity="$(printf %s "$source_checkout" | cksum)"
            record="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/${identity%% *}/installed.tsv"
            [[ -f "$record" ]] || continue
            ui_value 'Setup checkout' "$source_checkout"
            ui_ask 'List tools installed by setup in this checkout?' '[y/N] default: keep its tools' \
                'List its recorded tools for individual uninstall selection.' \
                'Keep its tools; continue without using this record.'
            ui_read_boolean choice false || return 1
            if [[ "$choice" == true ]]; then SETUP_STATE_FILE="$record"; fi
            break
        done
    fi
    if [[ ! -f "$SETUP_STATE_FILE" ]]; then
        ui_value 'Keep unchanged' 'No installation record for this checkout; package ownership cannot be determined.' "$UI_PROGRESS"
        ui_value 'Record location' "$SETUP_STATE_FILE" "$UI_MUTED"
        printf '  If setup ran from another checkout, run uninstall there to use its installation record.\n'
        return 0
    fi
    while IFS=$'\t' read -r kind value; do
        [[ -n "$value" ]] || continue
        if [[ "$kind" == owned_file ]]; then
            configuration_file=false
            for existing in ${UNINSTALL_TARGETS[@]+"${UNINSTALL_TARGETS[@]}"}; do
                if [[ "$value" == "$existing" ]]; then configuration_file=true; break; fi
            done
            [[ "$configuration_file" == false ]] || continue
        fi
        case "$kind" in
            "$PLATFORM"|file|directory|corepack|node|nvm_files|tree|owned_file)
                UNINSTALL_KINDS+=("$kind")
                UNINSTALL_VALUES+=("$value") ;;
        esac
    done < "$SETUP_STATE_FILE"
    if (( ${#UNINSTALL_VALUES[@]} == 0 )); then
        ui_value 'Keep unchanged' 'No recorded packages or runtimes to remove.' "$UI_MUTED"
        return 0
    fi
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        changed+=(false) UNINSTALL_TREE_SNAPSHOTS+=("")
    done
    # Present tools once; their recorded packages and support files follow the choice.
    local UI_SELECT_LABELS=() UI_SELECT_DETAILS=() UI_SELECT_CHOICES=() label group found
    local record_groups=() group_choices=()
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        label="$(uninstall_selection_label "$kind" "$value")"
        found=false
        for ((group=0; group<${#UI_SELECT_LABELS[@]}; group++)); do
            if [[ "${UI_SELECT_LABELS[$group]}" == "$label" ]]; then found=true; break; fi
        done
        if [[ "$found" == false ]]; then
            UI_SELECT_LABELS+=("$label") UI_SELECT_DETAILS+=('') UI_SELECT_CHOICES+=(false)
        fi
        record_groups+=("$group")
    done
    ui_item 'Selection' 'Nothing starts selected. Existing or changed installations are kept.'
    ui_item 'Dependencies' 'Support files needed by retained Node versions are kept.'
    ui_multiselect || return 1
    group_choices=("${UI_SELECT_CHOICES[@]}")
    UI_SELECT_CHOICES=()
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        UI_SELECT_CHOICES+=("${group_choices[${record_groups[$index]}]}")
    done
    changed_count=0
    local selected_count=0
    for choice in ${UI_SELECT_CHOICES[@]+"${UI_SELECT_CHOICES[@]}"}; do
        if [[ "$choice" == true ]]; then selected_count=$((selected_count+1)); fi
    done
    if (( selected_count > 0 )); then
        ui_section 'Inspecting selected installations' "$selected_count"
        ui_value 'Read only' 'Checking for changes before building the removal plan.' "$UI_SUCCESS"
    fi
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        [[ "${UI_SELECT_CHOICES[$index]}" == true ]] || continue
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        case "$kind" in
            node|tree)
                UNINSTALL_TREE_SNAPSHOTS[$index]="$(tree_inventory "$kind" "$value")" || return $?
                artifact_manifest "$kind" "$value"
                if [[ -d "$value" ]] && { [[ ! -f "$ARTIFACT_MANIFEST" ]] ||
                    [[ "${UNINSTALL_TREE_SNAPSHOTS[$index]}" != "$(cat "$ARTIFACT_MANIFEST")" ]]; }; then
                    changed[$index]=true
                    changed_count=$((changed_count+1))
                fi ;;
        esac

    done
    if (( changed_count > 0 )); then ui_section 'Changed installations' "$changed_count"; fi
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}" action=remove
        if [[ "${UI_SELECT_CHOICES[$index]}" != true ]]; then
            UNINSTALL_PACKAGE_ACTIONS+=(keep)
            continue
        fi
        case "$kind" in
            owned_file)
                artifact_manifest "$kind" "$value"
                if [[ -L "$value" ]] || { [[ -f "$value" ]] && { [[ ! -f "$ARTIFACT_MANIFEST" ]] || [[ "$(cksum < "$value")" != "$(cat "$ARTIFACT_MANIFEST")" ]]; }; }; then
                    ui_value 'Keep changed file' "$value" "$UI_PROGRESS"
                    action=keep
                fi ;;
            node|tree)
                if [[ "${changed[$index]}" == true ]]; then
                    ui_value 'Changed installation' "$value" "$UI_PROGRESS"
                    ui_ask 'Keep this installation?' '[Y/n] default: keep' \
                        'Preserve this installation, including its changed or added contents.' \
                        'Remove this installation, including its changed or added contents.'
                    ui_read_boolean choice true || return 1
                    [[ "$choice" == false ]] || action=keep
                fi ;;
            directory)
                # Legacy records provide no inventory; only empty dirs are safe.
                if [[ -d "$value" && -n "$(ls -A "$value")" ]]; then
                    ui_value 'Keep untracked contents' "$value" "$UI_MUTED"
                    action=keep
                fi ;;
        esac
        UNINSTALL_PACKAGE_ACTIONS+=("$action")
    done
    # Recheck selected removals only if changed-installation questions introduced
    # a pause. The apply phase independently verifies the approved snapshots.
    if (( changed_count > 0 )); then
    for ((index=0; index<${#UNINSTALL_VALUES[@]}; index++)); do
        [[ "${UNINSTALL_PACKAGE_ACTIONS[$index]}" == remove ]] || continue
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        case "$kind" in
            node|tree)
                ui_value 'Rechecking' "$value"
                if ! current_inventory="$(tree_inventory "$kind" "$value")"; then
                    UNINSTALL_PACKAGE_ACTIONS[$index]=keep
                    ui_value 'Keep unchanged' "$value could not be verified" "$UI_PROGRESS"
                    continue
                fi
                if [[ "$current_inventory" != "${UNINSTALL_TREE_SNAPSHOTS[$index]}" ]]; then
                    UNINSTALL_PACKAGE_ACTIONS[$index]=keep
                    ui_item 'Keep' "$value changed during planning"
                fi ;;
        esac
    done
    fi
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

    for action in ${UNINSTALL_PACKAGE_ACTIONS[@]+"${UNINSTALL_PACKAGE_ACTIONS[@]}"}; do
        if [[ "$action" == remove ]]; then UNINSTALL_PACKAGES=true; break; fi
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
        local parent="$directory" rest="$relative" safe=true
        [[ ! -L "$parent" ]] || safe=false
        while [[ "$rest" == */* ]]; do
            parent="$parent/${rest%%/*}"
            rest="${rest#*/}"
            [[ ! -L "$parent" ]] || safe=false
        done
        if [[ "$safe" != true ]]; then remaining=true; continue; fi
        [[ -e "$path" || -L "$path" ]] || continue
        if [[ -L "$path" ]]; then digest="$(readlink "$path" | cksum)"
        elif [[ -f "$path" ]]; then digest="$(cksum < "$path")"
        else remaining=true; continue; fi
        if [[ "$digest" == "$expected" ]]; then rm -- "$path" || return $?
        else remaining=true; fi
    done < "$ARTIFACT_MANIFEST"
    # Parent directories are removed only when empty.
    find "$directory" -depth -type d -empty -exec rmdir -- {} \; 2>/dev/null || true
    [[ "$remaining" == false ]]
}

remove_tracked_packages() {
    [[ "$UNINSTALL_PACKAGES" == true ]] || return 0
    local index kind value package status=0 other current_inventory
    local native_packages=()
    for ((index=0; index<${#UNINSTALL_KINDS[@]}; index++)); do
        kind="${UNINSTALL_KINDS[$index]}" value="${UNINSTALL_VALUES[$index]}"
        if [[ "${UNINSTALL_PACKAGE_ACTIONS[$index]:-remove}" != keep && "$kind" == "$PLATFORM" ]] && package_installed "$value"; then native_packages+=("$value"); fi
    done
    if (( ${#native_packages[@]} > 0 )); then
        case "$PLATFORM" in
            macos)
                for package in ${native_packages[@]+"${native_packages[@]}"}; do
                    if [[ "$package" == font-hack-nerd-font ]]; then
                        brew uninstall --cask "$package" || status=$?
                    else brew uninstall "$package" || status=$?; fi
                done ;;
            arch) run_with_sudo pacman -R -- ${native_packages[@]+"${native_packages[@]}"} || status=$? ;;
            fedora) run_with_sudo dnf --setopt=clean_requirements_on_remove=False remove -- ${native_packages[@]+"${native_packages[@]}"} || status=$? ;;
            debian) run_with_sudo apt-get remove -- ${native_packages[@]+"${native_packages[@]}"} || status=$? ;;
        esac
    fi
    for package in ${native_packages[@]+"${native_packages[@]}"}; do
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
                        if ! current_inventory="$(tree_inventory "$kind" "$value")"; then
                            ui_value 'Keep unchanged' "$value could not be verified" "$UI_PROGRESS"
                            continue
                        fi
                        if [[ "$current_inventory" != "${UNINSTALL_TREE_SNAPSHOTS[$index]}" ]]; then
                            echo "Installation changed after planning; keeping it: $value"
                            continue
                        fi
                        rm -rf -- "$value" || return $?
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
                    if [[ -L "$value" ]]; then echo "Kept replacement symlink: $value"; continue; fi
                    if [[ "$value" == */alias/default ]] && nvm_has_versions "${value%/alias/default}"; then
                        echo "Kept default alias for remaining Node versions: $value"
                        continue
                    fi
                    artifact_manifest "$kind" "$value"
                    if [[ -f "$value" ]]; then
                        [[ -f "$ARTIFACT_MANIFEST" && "$(cksum < "$value")" == "$(cat "$ARTIFACT_MANIFEST")" ]] || { echo "Kept changed file: $value"; continue; }
                        rm -- "$value" || return $?
                    fi ;;
                file) echo "Keeping legacy file without an inventory: $value"; continue ;;
                directory) [[ ! -d "$value" ]] || rmdir -- "$value" || return $? ;;
                "$PLATFORM") if package_installed "$value"; then continue; fi ;;
            esac
            forget_install "$kind" "$value" || return $?
        done
    done
}
