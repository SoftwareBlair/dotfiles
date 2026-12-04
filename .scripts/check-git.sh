#!/usr/bin/env bash
# Exercise first-run Git choices and restore recovery without installing packages.
set -euo pipefail
CHECK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT
source "$CHECK_DIR/isolate.sh"
export HOME="$CHECK_TMP/home" ZDOTDIR="$CHECK_TMP/home" GNUPGHOME="$CHECK_TMP/home/.gnupg"
export XDG_CONFIG_HOME="$HOME/.config" XDG_STATE_HOME="$HOME/.state"
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_SYSTEM=/dev/null
unset GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
mkdir -p "$HOME"
source "$CHECK_DIR/setup.sh"
PLATFORM=arch
ui_init
# Invalid answers retry the same field, while unknown editors preserve commands.
plan_git_configuration <<< $'maybe\ny\n\n   \nDeveloper\n\ndev@example.invalid\nvim\nn\nn' > "$CHECK_TMP/vim"
[[ "$GIT_PLAN_NAME" == Developer && "$GIT_PLAN_EMAIL" == dev@example.invalid && "$GIT_PLAN_EDITOR" == vim ]]
grep -q 'Git name is required' "$CHECK_TMP/vim"
grep -q 'Git email is required' "$CHECK_TMP/vim"
grep -q 'Enter y or n' "$CHECK_TMP/vim"
! grep -q 'Append --wait' "$CHECK_TMP/vim"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\ncustom-editor\n\nn\nn' > /dev/null
[[ "$GIT_PLAN_EDITOR" == custom-editor ]]
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\nzed --wait\nn\nn\nn' > "$CHECK_TMP/zed"
[[ "$GIT_PLAN_EDITOR" == 'zed --wait' ]]
! grep -q 'Append --wait' "$CHECK_TMP/zed"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\nzed\n\nn\nn\nn' > /dev/null
[[ "$GIT_PLAN_EDITOR" == 'zed --wait' ]]
# No new filters without LFS; preserve existing personal LFS values.
GIT_PLAN_LFS=false SETUP_PLANNED=true
ZED_PLAN_ENABLED=false
git config --global filter.lfs.required false
configure_git > /dev/null
[[ "$(git config --global filter.lfs.required)" == false ]]
! git config --global --get filter.lfs.process
GIT_PLAN_LFS=true
(
    command() {
        if [[ "$*" == '-v git-lfs' ]]; then return 1; fi
        builtin command "$@"
    }
    before="$(cksum < "$GIT_CONFIG_GLOBAL")"
    if configure_git > "$CHECK_TMP/missing-lfs" 2>&1; then exit 1; fi
    [[ "$(cksum < "$GIT_CONFIG_GLOBAL")" == "$before" ]]
    grep -q 'Git LFS unavailable' "$CHECK_TMP/missing-lfs"
)
UI_GIT_SECTION=''
planned_git_settings preview_git_setting > "$CHECK_TMP/lfs"
grep -q 'git-lfs filter-process' "$CHECK_TMP/lfs"
for PLATFORM in macos arch fedora debian; do
    tool_package_map lfs
    [[ "${TOOL_NATIVE_PACKAGES[*]}" == git-lfs ]]
done
# Missing GPG remains an explicit choice; deferring signing writes false.
git config --global gpg.program "$CHECK_TMP/missing-gpg"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\n\n\nn' > "$CHECK_TMP/deferred"
[[ "$GIT_PLAN_SIGN" == false ]]
grep -q 'Signing program is missing' "$CHECK_TMP/deferred"
show_git_choices >> "$CHECK_TMP/deferred"
grep -q 'gpgsign.*false' "$CHECK_TMP/deferred"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\n\n\n\n' > /dev/null
[[ "$GIT_PLAN_SIGN" == false ]]
show_git_choices > "$CHECK_TMP/unsigned-review"
! grep -q 'Signing readiness' "$CHECK_TMP/unsigned-review"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\n\n\ny' > /dev/null
[[ "$GIT_PLAN_SIGN" == true ]]
# Signing inspects configuration only, never executing a configured program.
cat > "$CHECK_TMP/gpg" <<'GPG'
#!/bin/bash
printf 'called\n' > "$HOME/gpg-called"
GPG
chmod +x "$CHECK_TMP/gpg"
git config --global gpg.program "$CHECK_TMP/gpg"
git config --global user.signingkey EXAMPLE
check_git_signing
[[ ! -e "$GNUPGHOME" && ! -e "$HOME/gpg-called" ]]
grep -q 'Signing program and key setting found' <<< "$GIT_SIGNING_STATUS"
plan_git_configuration <<< $'y\nDeveloper\ndev@example.invalid\n\n\n\n' > /dev/null
[[ "$GIT_PLAN_SIGN" == true ]]
# Declining recommended settings preserves existing values while identity is updated.
git config --global pull.rebase false
git config --global rerere.enabled false
GIT_PLAN_RECOMMENDED=false GIT_PLAN_SIGN=false GIT_PLAN_LFS=false
configure_git > /dev/null
[[ "$(git config --global pull.rebase)" == false && "$(git config --global rerere.enabled)" == false ]]
GIT_PLAN_RECOMMENDED=true
configure_git > /dev/null
[[ "$(git config --global pull.rebase)" == true && "$(git config --global rerere.enabled)" == true ]]
# Enter reuses the effective global identity, including values from includes.
(
    printf '[user]\n name = Included Developer\n email = included@example.invalid\n' > "$CHECK_TMP/identity.gitconfig"
    git config --global --unset-all user.name
    git config --global --unset-all user.email
    git config --global include.path "$CHECK_TMP/identity.gitconfig"
    before="$(cksum < "$GIT_CONFIG_GLOBAL")"
    plan_git_configuration <<< $'y\n\n\n\nn\nn' > "$CHECK_TMP/default-identity"
    [[ "$GIT_PLAN_NAME" == 'Included Developer' && "$GIT_PLAN_EMAIL" == included@example.invalid ]]
    [[ "$(cksum < "$GIT_CONFIG_GLOBAL")" == "$before" ]]
    grep -q 'Enter keeps: Included Developer' "$CHECK_TMP/default-identity"
    ! grep -q 'Step 1 of 1' "$CHECK_TMP/default-identity"
    grep -q '^Git behavior$' "$CHECK_TMP/default-identity"
)
# Operational planning errors are not reported as cancellation/success.
(
    detect_platform() { PLATFORM=arch; }
    collect_setup_choices() { return 23; }
    if main --dry-run -c configure_git > "$CHECK_TMP/failure" 2>&1; then exit 1; else [[ "$?" == 23 ]]; fi
    grep -q 'Planning failed' "$CHECK_TMP/failure"
)
# Restoration retains historical backups and the replaced configuration.
for kind in owned_file git_config; do
    for linked in false true; do
        target="$HOME/restore-$kind-$linked"
        printf 'personal edits\n' > "$target"
        if [[ "$linked" == true ]]; then mv "$target" "$target-source"; ln -s "$target-source" "$target"; fi
        mkdir -p "$target.backup.fixture"
        printf 'historical config\n' > "$target.backup.fixture/original"
        setup_state_file
        UNINSTALL_CONFIG_STATE_FILE="$SETUP_STATE_FILE"
        UNINSTALL_TARGETS=("$target") UNINSTALL_SOURCES=('') UNINSTALL_CONFIG_KINDS=("$kind")
        UNINSTALL_ACTIONS=(restore) UNINSTALL_BACKUPS=("$target.backup.fixture/original")
        UNINSTALL_TARGET_SIGNATURES=("$(uninstall_target_signature "$target")")
        UNINSTALL_BACKUP_SIGNATURES=("$(backup_signature "$target.backup.fixture/original")")
        apply_uninstall_configuration > "$CHECK_TMP/recovery"
        [[ "$(cat "$target")" == 'historical config' && "$(cat "$target.backup.fixture/original")" == 'historical config' ]]
        copies=("$target".recovery.*/original)
        [[ "${#copies[@]}" == 1 ]]
        if [[ "$linked" == true && "$kind" == owned_file ]]; then
            [[ -L "${copies[0]}" && "$(readlink "${copies[0]}")" == "$target-source" ]]
        else [[ "$(cat "${copies[0]}")" == 'personal edits' ]]; fi
        if [[ "$kind" == git_config && "$linked" == true ]]; then
            [[ -L "$target" && "$(cat "${copies[0]%/original}/link-target")" == "$target-source" ]]
        fi
        grep -q 'Recovery copy' "$CHECK_TMP/recovery"
    done
done
printf 'Passed: editor compatibility, Git input recovery, LFS gating, signing readiness and retained restore backups (Bash %s).\n' "$BASH_VERSION"
