#!/bin/bash

# name, help group, macOS function, Linux function, description, preview tool IDs
helper_commands() {
    local emit="$1"
    "$emit" configure_git 'Configuration and revert helpers' configure_git configure_git 'Choose Git identity, editor and common settings.' '' || return $?
    "$emit" symlink_dotfiles 'Configuration and revert helpers' symlink_dotfiles symlink_dotfiles 'Link shell files and optionally create .zprofile.' '' || return $?
    "$emit" symlink_warp 'Configuration and revert helpers' symlink_warp symlink_warp 'Link Warp settings, themes and tab configs.' '' || return $?
    "$emit" uninstall 'Configuration and revert helpers' apply_uninstall_setup apply_uninstall_setup 'Choose backups to restore and optional package removal.' '' || return $?
    "$emit" revert_setup 'Configuration and revert helpers' apply_uninstall_setup apply_uninstall_setup 'Alias for uninstall.' '' || return $?
    "$emit" install_dependencies 'Tool helpers' apply_dependency_setup apply_dependency_setup 'Choose terminal tools and runtimes to install.' '' || return $?
    "$emit" install_nvm 'Tool helpers' install_nvm install_nvm 'Set up NVM and default Node; provision Corepack, Yarn and pnpm.' 'node corepack yarn pnpm' || return $?
    "$emit" install_github_cli 'Tool helpers' install_github_cli install_github_cli 'Install GitHub CLI.' gh || return $?
    "$emit" install_starship 'Tool helpers' install_starship install_linux_starship 'Install the Starship prompt.' starship || return $?
    "$emit" install_eza 'Tool helpers' install_eza install_linux_eza 'Install eza for directory listings.' eza || return $?
    "$emit" install_zsh_plugins 'Tool helpers' install_zsh_plugins install_linux_plugins 'Install autosuggestions, syntax highlighting and z.' 'autosuggestions highlighting z' || return $?
    "$emit" install_hack_nerd_font 'Tool helpers' install_hack_nerd_font install_linux_hack_nerd_font 'Install Hack Nerd Font.' font || return $?
    "$emit" install_homebrew 'macOS helpers' install_homebrew '' 'Install Homebrew if missing; reuse an existing installation.' '' || return $?
    "$emit" install_xcode_command_line_tools 'macOS helpers' install_xcode_command_line_tools '' 'Install Apple command-line tools.' ''
}

helper_command_entry() {
    [[ "$1" == "$helper_requested" ]] || return 0
    HELPER_FOUND=true HELPER_DESCRIPTION="$5" HELPER_TOOLS="$6"
    if [[ "$PLATFORM" == macos ]]; then HELPER_FUNCTION="$3"; else HELPER_FUNCTION="$4"; fi
}

lookup_helper_command() {
    local helper_requested="$1"
    HELPER_FOUND=false HELPER_FUNCTION='' HELPER_DESCRIPTION='' HELPER_TOOLS=''
    helper_commands helper_command_entry || return $?
    [[ "$HELPER_FOUND" == true ]]
}

helper_help_columns() {
    [[ "$2" != "$helper_help_group" ]] || ui_columns "$1"
    return 0
}

helper_help_entry() {
    if [[ "$2" != "$helper_help_group" ]]; then
        helper_help_group="$2"
        UI_LABEL_WIDTH=0
        ui_section "$helper_help_group"
        helper_commands helper_help_columns || return $?
    fi
    ui_item "$1" "$5"
}

show_helper_help() {
    local helper_help_group=''
    helper_commands helper_help_entry
}

apply_dependency_setup() {
    install_dependencies || return $?
    if tool_selected node; then install_nvm || return $?; fi
}

apply_uninstall_setup() {
    local revert_steps=1
    if [[ "$UNINSTALL_PACKAGES" == true ]] && (( ${#UNINSTALL_VALUES[@]} > 0 )); then revert_steps=2; fi
    APPLY_TASK='Restore backups and remove configuration'
    ui_step 1 "$revert_steps" "$APPLY_TASK"
    revert_setup || return $?
    if (( revert_steps == 2 )); then
        APPLY_TASK='Remove selected packages and runtimes'
        ui_step 2 2 "$APPLY_TASK"
    fi
    remove_tracked_packages
}
