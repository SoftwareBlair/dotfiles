# Sourced by every check-*.sh once CHECK_TMP exists. Setup falls back to ${VAR:-$HOME/...},
# so inherited configuration paths would otherwise reach the caller's real files.
export HOME="$CHECK_TMP/home"
unset ZDOTDIR XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME NVM_DIR BUN_INSTALL \
    STARSHIP_CONFIG GNUPGHOME GIT_CONFIG_GLOBAL GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS
export GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME"
