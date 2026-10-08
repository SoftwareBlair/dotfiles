# Keep this file free of external commands: Zsh reads it for every invocation.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
export STARSHIP_CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml"
typeset -U path
path=("$HOME/.local/bin" $path)
