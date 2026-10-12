# Keep this file free of external commands: Zsh reads it for every invocation.
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# Resolve the repo config through this file, including symlinked checkouts.
export STARSHIP_CONFIG="${${(%):-%x}:A:h}/.config/starship.toml"
typeset -U path
path=("$HOME/.local/bin" $path)

# Vite+ bin (https://viteplus.dev)
case "$OSTYPE" in
    darwin*) vite_env="$HOME/.vite-plus/env" ;;
    linux*)  vite_env="$HOME/.config/vite-plus/env" ;;
    *)       vite_env="" ;;
esac

if [[ -f "$vite_env" ]]; then
    source "$vite_env"
fi

unset vite_env
