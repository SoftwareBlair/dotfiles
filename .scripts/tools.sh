#!/bin/bash

# Probes never install tools, refresh privileged caches, or invoke Yarn/pnpm
# shims (which could download a manager just to answer --version).
native_tool_status() {
    local package installed candidate result
    package="$(tool_package "$1")"
    case "$PLATFORM" in
        arch)
            installed="$(pacman -Q "$package" 2>/dev/null)" || return 1
            TOOL_VERSION="${installed#* }"
            if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then TOOL_STATE=unknown TOOL_CACHED=false; return 0; fi
            candidate="$(LC_ALL=C pacman -Si "$package" 2>/dev/null | awk '/^Version[[:space:]]*:/ {print $3; exit}')"
            TOOL_STATE=unknown
            if [[ -n "$candidate" ]] && command -v vercmp >/dev/null; then
                result="$(vercmp "$candidate" "$TOOL_VERSION")"
                TOOL_STATE=current
                if (( result > 0 )); then TOOL_STATE=update; fi
            fi ;;
        debian)
            installed="$(dpkg-query -W -f='${db:Status-Status} ${Version}' "$package" 2>/dev/null)" || return 1
            [[ "$installed" == installed\ * ]] || return 1
            TOOL_VERSION="${installed#* }"
            if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then TOOL_STATE=unknown TOOL_CACHED=false; return 0; fi
            candidate="$(LC_ALL=C apt-cache policy "$package" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
            TOOL_STATE=unknown
            if [[ -n "$candidate" && "$candidate" != '(none)' ]]; then
                TOOL_STATE=current
                if dpkg --compare-versions "$candidate" gt "$TOOL_VERSION"; then TOOL_STATE=update; fi
            fi ;;
        fedora)
            TOOL_VERSION="$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$package" 2>/dev/null)" || return 1
            if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then TOOL_STATE=unknown TOOL_CACHED=false; return 0; fi
            TOOL_STATE=unknown
            if candidate="$(dnf -C -q repoquery --upgrades --latest-limit=1 --queryformat '%{evr}' "$package" 2>/dev/null)"; then
                TOOL_STATE=current
                [[ -z "$candidate" ]] || TOOL_STATE=update
            fi ;;
        macos)
            installed="$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_FROM_API=1 brew list --versions "$package" 2>/dev/null)" || return 1
            [[ -n "$installed" ]] || return 1
            TOOL_VERSION="${installed#* }"
            if [[ "${NETWORK_STATE:-unchecked}" == offline ]]; then TOOL_STATE=unknown TOOL_CACHED=false; return 0; fi
            TOOL_STATE=unknown
            if candidate="$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_FROM_API=1 brew outdated --quiet "$package" 2>/dev/null)"; then
                TOOL_STATE=current
                [[ -z "$candidate" ]] || TOOL_STATE=update
            fi ;;
    esac
    TOOL_CACHED=true
    return 0
}

# Read-only upstream checks have a short timeout and do not write downloads.
upstream_version() {
    local response
    [[ "${NETWORK_STATE:-unchecked}" != offline ]] || return 0
    command -v curl >/dev/null || return 0
    response="$(curl -fsSL --connect-timeout 2 --max-time 4 "$1" 2>/dev/null)" || return 0
    printf '%s\n' "$response" | sed -nE 's/.*"(version|tag_name)"[[:space:]]*:[[:space:]]*"(bun-)?v?([0-9]+\.[0-9]+\.[0-9]+)".*/\3/p' | head -n 1
}

version_status() {
    local latest="$1" current="${TOOL_VERSION#v}" major minor patch other_major other_minor other_patch
    TOOL_STATE=unknown
    [[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$latest" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 0
    IFS=. read -r major minor patch <<< "$latest"
    IFS=. read -r other_major other_minor other_patch <<< "$current"
    TOOL_STATE=current
    if (( major > other_major || (major == other_major && minor > other_minor) || (major == other_major && minor == other_minor && patch > other_patch) )); then TOOL_STATE=update; fi
}

# NVM tools can be present even when this shell has not activated a version.
managed_tool_present() {
    local path
    for path in "${NVM_DIR:-$HOME/.nvm}"/versions/node/*/bin/"$1"; do
        if [[ -x "$path" || -L "$path" ]]; then return 0; fi
    done
    return 1
}

probe_tool_status() {
    local id="$1" command_name='' plugin_package directory="${NVM_DIR:-$HOME/.nvm}" latest='' path
    TOOL_STATE=missing TOOL_VERSION='' TOOL_CACHED=false
    case "$id" in node|corepack|yarn|pnpm) ;; *) if native_tool_status "$id"; then return 0; fi ;; esac
    case "$id" in
        gh|starship|eza|go|docker|corepack) command_name="$id" ;;
        python) command_name=python3 ;;
        lfs) command_name=git-lfs ;;
        bun)
            path="$(type -P bun || :)"
            if [[ -z "$path" && -x "$HOME/.local/bin/bun" ]]; then path="$HOME/.local/bin/bun"; fi
            if [[ -z "$path" && -x "${BUN_INSTALL:-$HOME/.bun}/bin/bun" ]]; then path="${BUN_INSTALL:-$HOME/.bun}/bin/bun"; fi
            [[ -n "$path" ]] || return 0
            TOOL_VERSION="$("$path" --version 2>/dev/null || :)"
            latest="$(upstream_version https://api.github.com/repos/oven-sh/bun/releases/latest)"
            version_status "$latest"
            return 0 ;;
        node)
            [[ -s "$directory/nvm.sh" ]] || return 0
            command_name=node ;;
        yarn|pnpm)
            local manager_path
            if ! manager_path="$(type -P "$id")"; then
                if managed_tool_present "$id"; then TOOL_STATE=unknown; fi
                return 0
            fi
            TOOL_STATE=unknown
            [[ -L "$manager_path" && "$(readlink "$manager_path")" == *corepack* ]] || return 0
            local cache="${COREPACK_HOME:-${XDG_CACHE_HOME:-$HOME/.cache}/node/corepack}/lastKnownGood.json"
            if [[ -f "$cache" ]]; then
                TOOL_VERSION="$(sed -nE 's/.*"'"$id"'"[[:space:]]*:[[:space:]]*"([0-9]+\.[0-9]+\.[0-9]+)[^"0-9]*[^" ]*".*/\1/p' "$cache" | head -n 1)"
            fi
            if [[ -n "$TOOL_VERSION" ]]; then
                if [[ "$id" == yarn ]]; then latest="$(upstream_version https://registry.npmjs.org/@yarnpkg/cli-dist/latest)"
                else latest="$(upstream_version https://registry.npmjs.org/pnpm/latest)"; fi
                version_status "$latest"
            fi
            return 0 ;;
        font)
            if command -v fc-list >/dev/null && fc-list : family 2>/dev/null | grep 'Hack Nerd Font' >/dev/null; then TOOL_STATE=unknown; fi
            return 0 ;;
        autosuggestions|highlighting)
            plugin_package="$(tool_package "$id")"
            for path in /usr/share/zsh/plugins /usr/share /opt/homebrew/share /usr/local/share; do
                path="$path/$plugin_package/$plugin_package.zsh"
                if [[ -f "$path" ]]; then TOOL_STATE=unknown; return 0; fi
            done
            return 0 ;;
        z)
            path="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z"
            if [[ -f "$path/z.sh" ]]; then
                TOOL_STATE=unknown
                if [[ "${NETWORK_STATE:-unchecked}" != offline && -d "$path/.git" ]] && command -v git >/dev/null && command -v curl >/dev/null; then
                    local current_commit response
                    current_commit="$(git -C "$path" rev-parse HEAD 2>/dev/null || :)"
                    response="$(curl -fsSL --connect-timeout 2 --max-time 4 https://api.github.com/repos/rupa/z/commits/master 2>/dev/null || :)"
                    latest="$(printf '%s\n' "$response" | sed -nE 's/.*"sha"[[:space:]]*:[[:space:]]*"([a-f0-9]{40})".*/\1/p' | head -n 1)"
                    if [[ "$current_commit" =~ ^[a-f0-9]{40}$ && "$latest" =~ ^[a-f0-9]{40}$ ]]; then
                        TOOL_STATE=current
                        [[ "$latest" == "$current_commit" ]] || TOOL_STATE=update
                    fi
                fi
            elif [[ -f /opt/homebrew/etc/profile.d/z.sh || -f /usr/local/etc/profile.d/z.sh ]]; then TOOL_STATE=unknown; fi
            return 0 ;;
    esac
    if ! type -P "$command_name" >/dev/null; then
        case "$id" in node|corepack) if managed_tool_present "$id"; then TOOL_STATE=unknown; fi ;; esac
        return 0
    fi
    TOOL_STATE=unknown
    # Only these version commands are needed for upstream update comparison.
    case "$id" in
        starship)
            TOOL_VERSION="$(starship --version 2>/dev/null | awk 'NR==1 {print $2}')"
            latest="$(upstream_version https://api.github.com/repos/starship/starship/releases/latest)"
            version_status "$latest" ;;
        corepack)
            TOOL_VERSION="$(corepack --version 2>/dev/null || :)"
            latest="$(upstream_version https://registry.npmjs.org/corepack/latest)"
            version_status "$latest" ;;
        node)
            TOOL_VERSION="$(node --version 2>/dev/null || :)"
            # The Node index's first LTS row is the current LTS release.
            if [[ "${NETWORK_STATE:-unchecked}" != offline ]] && command -v curl >/dev/null; then
                latest="$(curl -fsSL --connect-timeout 2 --max-time 4 https://nodejs.org/dist/index.tab 2>/dev/null | awk 'NR>1 && $10 != "-" {sub(/^v/, "", $1); print $1; exit}' || :)"
            fi
            version_status "$latest" ;;
    esac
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
    [[ "${TOOL_STATES[$TOOL_INDEX]}" != current ]]
}

tool_selection_indices() {
    local index
    TOOL_SELECTABLE_INDICES=()
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        [[ "${TOOL_STATES[$index]}" == current ]] || TOOL_SELECTABLE_INDICES+=("$index")
    done
}

select_tool_dependencies() {
    if tool_selected yarn || tool_selected pnpm; then tool_index corepack; TOOL_CHOICES[$TOOL_INDEX]=true; fi
    if tool_selected corepack; then tool_index node; TOOL_CHOICES[$TOOL_INDEX]=true; fi
}

tool_group() {
    case "$1" in
        go|python) printf 'Languages' ;;
        node|corepack|yarn|pnpm|bun) printf 'Node tooling' ;;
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

# Presets replace optional selections; dependency rules still apply.
select_tool_preset() {
    local index group
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        TOOL_CHOICES[$index]=false
        [[ "${TOOL_STATES[$index]}" != current ]] || continue
        group="$(tool_group "${TOOL_IDS[$index]}")"
        if [[ "$group" == Terminal || ( "$1" == developer && ( "$group" == Languages || "${TOOL_IDS[$index]}" == node ) ) ]]; then
            TOOL_CHOICES[$index]=true
        fi
    done
    select_tool_dependencies
}

select_all_tools() {
    local index
    for ((index=0; index<${#TOOL_IDS[@]}; index++)); do
        TOOL_CHOICES[$index]=false
        if [[ "$1" == all && "${TOOL_STATES[$index]}" != current ]]; then TOOL_CHOICES[$index]=true; fi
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
    case "$1" in
        missing) printf '%s' 'Not installed' ;;
        current) printf '%s' 'Installed: up to date' ;;
        update) printf '%s' 'Installed: out of date' ;;
        *) printf '%s' 'Installed: update status unavailable' ;;
    esac
}

tool_status_text() {
    local index="$1" status
    status="$(installation_status_text "${TOOL_STATES[$index]}")"
    [[ "${TOOL_CACHE_FLAGS[$index]}" != true ]] || status="$status (cached)"
    printf '%s' "$status"
}
