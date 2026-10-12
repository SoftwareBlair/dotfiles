# Keep this file free of external commands: Zsh reads it for every invocation.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# Resolve the repo config through this file, including symlinked checkouts.
export STARSHIP_CONFIG="${${(%):-%x}:A:h}/.config/starship.toml"
typeset -U path
path=("$HOME/.local/bin" $path)

# Vite+ bin (https://viteplus.dev)
. "/home/brandonblair/.config/vite-plus/env"
