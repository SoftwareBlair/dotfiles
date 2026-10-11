#!/usr/bin/env bash
# Exercise setup/revert against real files and Git, with no package installations.
set -euo pipefail
CHECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
export HOME="$CHECK_TMP/home" ZDOTDIR="$CHECK_TMP/home"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
export XDG_DATA_HOME="$HOME/.local/share" XDG_CACHE_HOME="$HOME/.cache"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
mkdir -p "$HOME"
source "$CHECK_DIR/setup.sh"
detect_platform() { PLATFORM=arch; }
sudo() { echo 'Unexpected sudo invocation' >&2; exit 1; }
ui_init
git_choices=$'y\nSetup User\nsetup@example.invalid\n\nnone\n\ny'

# Backed-up Git, shell files and a setup-created profile return to their originals.
printf '[user]\n name = Original User\n email = original@example.invalid\n[custom]\n value = keep-me\n' > "$GIT_CONFIG_GLOBAL"
cp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/original-git"
printf 'original shell\n' > "$HOME/.zshrc"
printf 'original environment\n' > "$CHECK_TMP/original-env"
ln -s "$CHECK_TMP/original-env" "$HOME/.zshenv"
main -c configure_git <<< "$git_choices" > "$CHECK_TMP/setup-git"
main -c symlink_dotfiles <<< $'y\n1\ny' > "$CHECK_TMP/setup-shell"
[[ -f "$HOME/.zprofile" && -L "$HOME/.zshrc" ]]
cp -a "$HOME" "$CHECK_TMP/before-revert"
main --dry-run -c uninstall <<< $'all\n\n' > "$CHECK_TMP/dry-revert"
diff -r "$HOME" "$CHECK_TMP/before-revert"
grep -q 'Press Enter to exit' "$CHECK_TMP/dry-revert"
! grep -q 'Finish dry run?' "$CHECK_TMP/dry-revert"
# Revert uses the setup UI and shows only existing configuration in its review.
grep -q 'Step 1 of 1  Select configuration actions' "$CHECK_TMP/dry-revert"
grep -q 'Restore file' "$CHECK_TMP/dry-revert"
grep -q 'From backup' "$CHECK_TMP/dry-revert"
grep -q 'Remove file' "$CHECK_TMP/dry-revert"
grep -q 'Review & confirm' "$CHECK_TMP/dry-revert"
! grep -q 'starship.toml' "$CHECK_TMP/dry-revert"
! grep -q 'Current Git settings' "$CHECK_TMP/dry-revert"
! grep -q $'\033' "$CHECK_TMP/dry-revert"
main --dry-run -c uninstall <<< $'2\n\n' > "$CHECK_TMP/dry-remove"
grep -q 'Remove link.*.zshrc.* -> ' "$CHECK_TMP/dry-remove"
diff -r "$HOME" "$CHECK_TMP/before-revert"
main -c uninstall <<< $'all\n\nn' > "$CHECK_TMP/cancel-revert"
diff -r "$HOME" "$CHECK_TMP/before-revert"
main -c uninstall <<< $'all\n\ny' > "$CHECK_TMP/revert"
grep -q 'Step 1 of 1  Restore backups and remove configuration' "$CHECK_TMP/revert"
! grep -q 'Step 2 of 2' "$CHECK_TMP/revert"
cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/original-git"
[[ "$(cat "$HOME/.zshrc")" == 'original shell' && ! -e "$HOME/.zprofile" ]]
[[ "$(readlink "$HOME/.zshenv")" == "$CHECK_TMP/original-env" ]]
[[ ! -e "$SETUP_STATE_FILE" ]]
# Isolate the next cases from historical backups retained by restoration.
rm -rf "$HOME"/.zshrc.backup.* "$HOME"/.zshenv.backup.* "$GIT_CONFIG_GLOBAL".backup.*

# Preserve a personal Git symlink while restoring the referenced file's contents.
mv "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/linked-git"
ln -s "$CHECK_TMP/linked-git" "$GIT_CONFIG_GLOBAL"
main -c configure_git <<< "$git_choices" > /dev/null
main -c uninstall <<< $'all\n\ny' > /dev/null
[[ "$(readlink "$GIT_CONFIG_GLOBAL")" == "$CHECK_TMP/linked-git" ]]
cmp "$CHECK_TMP/linked-git" "$CHECK_TMP/original-git"

# An edited Git file is kept, including its ownership record for a future retry.
main -c configure_git <<< "$git_choices" > /dev/null
git config --global custom.later 'personal addition'
main -c uninstall <<< $'\ny' > "$CHECK_TMP/edited-git"
[[ "$(git config --global custom.later)" == 'personal addition' && -f "$SETUP_STATE_FILE" ]]
grep -q 'Keep unchanged.*.gitconfig' "$CHECK_TMP/edited-git"
grep -q 'Select configuration actions' "$CHECK_TMP/edited-git"
# Explicit approval can restore an edited Git file too.
main -c uninstall <<< $'all\n\n\ny' > /dev/null
cmp "$CHECK_TMP/linked-git" "$CHECK_TMP/original-git"

# A newly created Git file can be removed without touching an unrelated Git file.
export GIT_CONFIG_GLOBAL="$HOME/new.gitconfig"
main -c configure_git <<< "$git_choices" > /dev/null
main -c uninstall <<< $'all\n\ny' > /dev/null
[[ ! -e "$GIT_CONFIG_GLOBAL" && -f "$CHECK_TMP/linked-git" ]]

# Partial Git writes are recorded and can be restored after setup fails.
export GIT_CONFIG_GLOBAL="$HOME/partial.gitconfig"
cp "$CHECK_TMP/original-git" "$GIT_CONFIG_GLOBAL"
(
    apply_git_setting() {
        if [[ "$1" == user.email ]]; then return 23; fi
        [[ -n "$2" ]] || return 0
        git config --global "$1" "$2"
    }
    if main -c configure_git <<< "$git_choices" > /dev/null; then exit 1; fi
)
[[ "$(git config --global user.name)" == 'Setup User' ]]
main -c uninstall <<< $'all\n\ny' > /dev/null
cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/original-git"

# Validate the entire plan first: a changed later target leaves earlier links alone.
ln -sf "$DOTFILES_DIR/.zshrc" "$HOME/.zshrc"
ln -sf "$DOTFILES_DIR/.zshenv" "$HOME/.zshenv"
PLATFORM=arch
plan_uninstall <<< $'all\n' > /dev/null
rm "$HOME/.zshenv"
printf 'new personal environment\n' > "$HOME/.zshenv"
if revert_setup > /dev/null 2>&1; then exit 1; fi
[[ -L "$HOME/.zshrc" ]]

# A changed backup is never silently restored over an approved target.
rm "$HOME/.zshenv"
ln -s "$DOTFILES_DIR/.zshenv" "$HOME/.zshenv"
mkdir -p "$HOME/.zshrc.backup.new"
printf 'backup before planning\n' > "$HOME/.zshrc.backup.new/original"
plan_uninstall <<< $'all\n' > /dev/null
printf 'backup after planning\n' > "$HOME/.zshrc.backup.new/original"
if revert_setup > /dev/null 2>&1; then exit 1; fi
[[ -L "$HOME/.zshrc" ]]

# Changed parent symlinks must not redirect NVM cleanup into another directory.
TRACK_INSTALLS=true
mkdir -p "$HOME/nvm/support" "$CHECK_TMP/external"
printf 'same bytes\n' > "$HOME/nvm/support/file"
track_tree nvm_files "$HOME/nvm"
mv "$HOME/nvm/support/file" "$CHECK_TMP/external/file"
rmdir "$HOME/nvm/support"
ln -s "$CHECK_TMP/external" "$HOME/nvm/support"
if remove_inventory_files nvm_files "$HOME/nvm"; then exit 1; fi
[[ -f "$CHECK_TMP/external/file" ]]

# Replacing an owned binary with a symlink keeps both the link and its target.
printf 'binary bytes\n' > "$HOME/tool"
track_owned_file "$HOME/tool"
mv "$HOME/tool" "$CHECK_TMP/external/tool"
ln -s "$CHECK_TMP/external/tool" "$HOME/tool"
plan_package_removal <<< $'all\n' > /dev/null
remove_tracked_packages > /dev/null
[[ -L "$HOME/tool" && -f "$CHECK_TMP/external/tool" ]]

# Updating Node must offer to restore an existing default alias, keeping old runtimes.
(
    export HOME="$CHECK_TMP/nvm-home" ZDOTDIR="$CHECK_TMP/nvm-home"
    export NVM_DIR="$HOME/.nvm" XDG_STATE_HOME="$HOME/.state" XDG_CONFIG_HOME="$HOME/.config"
    mkdir -p "$NVM_DIR/alias" "$NVM_DIR/versions/node/v20.0.0/bin"
    printf 'v20.0.0\n' > "$NVM_DIR/alias/default"
    cat > "$NVM_DIR/nvm.sh" <<'NVM'
nvm() {
    case "$*" in
        'version default') printf 'v20.0.0\n' ;;
        'install --lts')
            mkdir -p "$NVM_DIR/versions/node/v22.0.0/bin"
            printf 'new node\n' > "$NVM_DIR/versions/node/v22.0.0/bin/node" ;;
        'alias default lts/*') printf 'lts/*\n' > "$NVM_DIR/alias/default" ;;
        'use default') export NVM_BIN="$NVM_DIR/versions/node/v22.0.0/bin" ;;
        *) return 1 ;;
    esac
}
NVM
    PLATFORM=arch TRACK_INSTALLS=true SETUP_PLANNED=true NETWORK_STATE=online
    TOOL_SELECTION_SET=true TOOL_IDS=(node) TOOL_CHOICES=(true) TOOL_STATES=(update)
    setup_state_file
    install_nvm > /dev/null
    [[ "$(cat "$NVM_DIR/alias/default")" == 'lts/*' ]]
    main -c uninstall <<< $'all\n\n\ny' > /dev/null
    [[ "$(cat "$NVM_DIR/alias/default")" == v20.0.0 ]]
    [[ -d "$NVM_DIR/versions/node/v20.0.0" && -d "$NVM_DIR/versions/node/v22.0.0" ]]
    main -c uninstall <<< $'all\n\nall\n\ny' > /dev/null
    [[ -d "$NVM_DIR/versions/node/v20.0.0" && ! -e "$NVM_DIR/versions/node/v22.0.0" ]]
)

# Backups from another checkout can be selected without altering its source.
(
    export HOME="$CHECK_TMP/foreign-home" ZDOTDIR="$CHECK_TMP/foreign-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    mkdir -p "$HOME/.zshrc.backup.old" "$HOME/.zshrc.backup.new"
    printf 'older backup\n' > "$HOME/.zshrc.backup.old/original"
    printf 'newer backup\n' > "$HOME/.zshrc.backup.new/original"
    touch -t 202001010000 "$HOME/.zshrc.backup.old"
    touch -t 202101010000 "$HOME/.zshrc.backup.new"
    printf 'other checkout config\n' > "$CHECK_TMP/foreign-source"
    ln -s "$CHECK_TMP/foreign-source" "$HOME/.zshrc"
    main --dry-run -c uninstall <<< $'all\n\n2\ny' > "$CHECK_TMP/foreign-preview"
    grep -q 'Restore file' "$CHECK_TMP/foreign-preview"
    grep -q 'From backup.*.zshrc.backup.old/original' "$CHECK_TMP/foreign-preview"
    [[ -L "$HOME/.zshrc" && -f "$HOME/.zshrc.backup.old/original" ]]
    main -c uninstall <<< $'all\n\n2\nn' > /dev/null
    [[ -L "$HOME/.zshrc" && -f "$HOME/.zshrc.backup.old/original" ]]
    main -c uninstall <<< $'\ny' > /dev/null
    [[ -L "$HOME/.zshrc" ]]
    plan_uninstall <<< $'all\n\n2' > /dev/null
    rm "$HOME/.zshrc"
    printf 'edited after planning\n' > "$HOME/.zshrc"
    if revert_setup > /dev/null 2>&1; then exit 1; fi
    [[ "$(cat "$HOME/.zshrc")" == 'edited after planning' ]]
    # A regular personal file can also be explicitly replaced by a chosen backup.
    main -c uninstall <<< $'all\n\n2\ny' > /dev/null
    [[ ! -L "$HOME/.zshrc" && "$(cat "$HOME/.zshrc")" == 'older backup' ]]
    [[ "$(cat "$CHECK_TMP/foreign-source")" == 'other checkout config' ]]
    [[ -f "$HOME/.zshrc.backup.new/original" ]]
    mkdir -p "$HOME/.zshenv.backup.old"
    printf 'saved environment\n' > "$HOME/.zshenv.backup.old/original"
    ln -s "$CHECK_TMP/foreign-source" "$HOME/.zshenv"
    main -c uninstall <<< $'2\n\ny' > /dev/null
    [[ ! -L "$HOME/.zshenv" && "$(cat "$HOME/.zshenv")" == 'saved environment' ]]
    [[ "$(cat "$CHECK_TMP/foreign-source")" == 'other checkout config' ]]
    # Older Git backups remain available without an installation record.
    export HOME="$CHECK_TMP/legacy-git-home" ZDOTDIR="$CHECK_TMP/legacy-git-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    mkdir -p "$HOME"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    mkdir -p "$HOME/.gitconfig.backup.old"
    cp "$CHECK_TMP/original-git" "$HOME/.gitconfig.backup.old/original"
    printf '[user]\n name = Personal Edit\n' > "$GIT_CONFIG_GLOBAL"
    main -c uninstall <<< $'1\n\ny' > /dev/null
    cmp "$GIT_CONFIG_GLOBAL" "$CHECK_TMP/original-git"
)

# Individual selections remove only selected packages and files.
(
    export HOME="$CHECK_TMP/selective-home" ZDOTDIR="$CHECK_TMP/selective-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    mkdir -p "$HOME"
    PLATFORM=arch TRACK_INSTALLS=true
    MOCK_GO=true MOCK_PYTHON=true
    package_installed() {
        case "$1" in go) [[ ! -f "$CHECK_TMP/selective-go-removed" ]] ;; python) [[ "$MOCK_PYTHON" == true ]] ;; *) return 1 ;; esac
    }
    run_with_sudo() {
        [[ "$*" == 'pacman -R -- go' ]]
        touch "$CHECK_TMP/selective-go-removed"
    }
    setup_state_file
    track_install arch go
    track_install arch python
    printf 'installed binary\n' > "$HOME/tool"
    track_owned_file "$HOME/tool"
    cp -a "$HOME" "$CHECK_TMP/selective-original"
    main --dry-run -c uninstall <<< $'1 3\n\ny' > "$CHECK_TMP/selective-preview"
    diff -r "$HOME" "$CHECK_TMP/selective-original"
    [[ "$MOCK_GO" == true && "$MOCK_PYTHON" == true ]]
    main -c uninstall <<< $'1 3\n\nn' > /dev/null
    diff -r "$HOME" "$CHECK_TMP/selective-original"
    main -c uninstall <<< $'1 3\n\ny' > /dev/null
    [[ -f "$CHECK_TMP/selective-go-removed" && "$MOCK_PYTHON" == true && ! -e "$HOME/tool" ]]
    [[ "$(cat "$SETUP_STATE_FILE")" == $'arch\tpython' ]]
    main -c uninstall <<< $'\ny' > /dev/null
    [[ "$MOCK_PYTHON" == true && -f "$SETUP_STATE_FILE" ]]
)

# A linked checkout's record can be used explicitly, while unlinking keeps sources.
(
    export HOME="$CHECK_TMP/linked-record-home" ZDOTDIR="$CHECK_TMP/linked-record-home"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    checkout="$CHECK_TMP/other-checkout"
    mkdir -p "$HOME" "$checkout"
    printf 'source shell\n' > "$checkout/.zshrc"
    ln -s "$checkout/.zshrc" "$HOME/.zshrc"
    identity="$(printf %s "$checkout" | cksum)"
    ledger="$XDG_STATE_HOME/dotfiles/${identity%% *}/installed.tsv"
    mkdir -p "${ledger%/*}"
    printf 'arch\tgo\n' > "$ledger"
    package_installed() { [[ "$1" == go && ! -f "$CHECK_TMP/linked-go-removed" ]]; }
    run_with_sudo() { [[ "$*" == 'pacman -R -- go' ]]; touch "$CHECK_TMP/linked-go-removed"; }
    main --dry-run -c uninstall <<< $'1\n\ny\nall\n\ny' > "$CHECK_TMP/linked-record-preview"
    grep -q 'Remove link.*.zshrc' "$CHECK_TMP/linked-record-preview"
    grep -q 'Uninstall package.*go' "$CHECK_TMP/linked-record-preview"
    [[ -L "$HOME/.zshrc" && -f "$ledger" && ! -f "$CHECK_TMP/linked-go-removed" ]]
    main -c uninstall <<< $'1\n\nn\ny' > /dev/null
    [[ ! -L "$HOME/.zshrc" && -f "$ledger" ]]
    [[ "$(cat "$checkout/.zshrc")" == 'source shell' ]]
    ln -s "$checkout/.zshrc" "$HOME/.zshrc"
    main -c uninstall <<< $'1\n\ny\nall\n\ny' > /dev/null
    [[ ! -L "$HOME/.zshrc" && ! -f "$ledger" && -f "$CHECK_TMP/linked-go-removed" ]]
    [[ "$(cat "$checkout/.zshrc")" == 'source shell' ]]
)

# Selection happens before inventories; only selected trees are scanned once.
(
    export XDG_STATE_HOME="$CHECK_TMP/lazy-state"
    UNINSTALL_TARGETS=()
    PLATFORM=arch TRACK_INSTALLS=true
    setup_state_file
    mkdir -p "$CHECK_TMP/lazy-first" "$CHECK_TMP/lazy-second"
    printf first > "$CHECK_TMP/lazy-first/file"
    printf second > "$CHECK_TMP/lazy-second/file"
    track_tree tree "$CHECK_TMP/lazy-first"
    track_tree tree "$CHECK_TMP/lazy-second"
    inventory_function="$(declare -f tree_inventory)"
    eval "${inventory_function/tree_inventory/saved_tree_inventory}"
    tree_inventory() {
        printf '%s\n' "$2" >> "$CHECK_TMP/lazy-scans"
        saved_tree_inventory "$@"
    }
    ui_multiselect() {
        [[ ! -f "$CHECK_TMP/lazy-scans" ]]
        UI_SELECT_CHOICES=(false true)
    }
    plan_package_removal > "$CHECK_TMP/lazy-preview"
    [[ "$(cat "$CHECK_TMP/lazy-scans")" == "$CHECK_TMP/lazy-second" ]]
    [[ "${UNINSTALL_PACKAGE_ACTIONS[0]}" == keep && "${UNINSTALL_PACKAGE_ACTIONS[1]}" == remove ]]
    grep -q 'Inspecting selected installations' "$CHECK_TMP/lazy-preview"
    ! LC_ALL=C grep -q $'\033' "$CHECK_TMP/lazy-preview"
    printf 'late personal file\n' > "$CHECK_TMP/lazy-second/late"
    remove_tracked_packages > /dev/null
    [[ -f "$CHECK_TMP/lazy-first/file" && -f "$CHECK_TMP/lazy-second/late" ]]
)

# Zed files and directory links can be removed without changing their sources.
for zed_case in settings theme themes_directory configuration_directory; do
(
    export HOME="$CHECK_TMP/zed-$zed_case" ZDOTDIR="$CHECK_TMP/zed-$zed_case"
    export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
    source_directory="$CHECK_TMP/zed-source-$zed_case"
    mkdir -p "$source_directory/themes" "$XDG_CONFIG_HOME/zed"
    printf 'source settings\n' > "$source_directory/settings.json"
    printf 'source theme\n' > "$source_directory/themes/houston.json"
    case "$zed_case" in
        settings)
            target="$XDG_CONFIG_HOME/zed/settings.json" label='Zed settings'
            ln -s "$source_directory/settings.json" "$target" ;;
        theme)
            mkdir -p "$XDG_CONFIG_HOME/zed/themes"
            target="$XDG_CONFIG_HOME/zed/themes/houston.json" label='Zed theme'
            ln -s "$source_directory/themes/houston.json" "$target" ;;
        themes_directory)
            target="$XDG_CONFIG_HOME/zed/themes" label='Zed themes directory'
            ln -s "$source_directory/themes" "$target" ;;
        configuration_directory)
            rmdir "$XDG_CONFIG_HOME/zed"
            target="$XDG_CONFIG_HOME/zed" label='Zed configuration directory'
            ln -s "$source_directory" "$target" ;;
    esac
    main --dry-run -c uninstall <<< $'all\n\ny' > "$CHECK_TMP/zed-$zed_case-preview"
    grep -q "Remove link $label" "$CHECK_TMP/zed-$zed_case-preview"
    [[ -L "$target" ]]
    main -c uninstall <<< $'all\n\ny' > /dev/null
    [[ ! -L "$target" ]]
    [[ "$(cat "$source_directory/settings.json")" == 'source settings' ]]
    [[ "$(cat "$source_directory/themes/houston.json")" == 'source theme' ]]
)
done

# Package-removal failures must return failure and never claim revert completed.
(
    collect_setup_choices() { :; }
    show_setup_choices() { :; }
    revert_setup() { :; }
    remove_tracked_packages() { return 27; }
    if main -c uninstall <<< y > "$CHECK_TMP/failed-removal"; then exit 1
    else [[ "$?" == 27 ]]; fi
    ! grep -q 'Revert complete' "$CHECK_TMP/failed-removal"
)
echo "Passed: setup/revert round trip, Git rollback, partial writes, cancellation and ownership guards (Bash $BASH_VERSION)."
