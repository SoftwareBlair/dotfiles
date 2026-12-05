# Resolve the checkout from this file's symlink, including worktree checkouts.
typeset -g DOTFILES_DIR="${${(%):-%x}:A:h}"

# Homebrew supports both Apple Silicon and Intel installations.
if ! command -v brew >/dev/null 2>&1 && [[ "$OSTYPE" == darwin* ]]; then
    if [[ -x /opt/homebrew/bin/brew ]]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -x /usr/local/bin/brew ]]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
fi

source "$DOTFILES_DIR/.zsh/colors.zsh"
source "$DOTFILES_DIR/.zsh/aliases.zsh"
source "$DOTFILES_DIR/.zsh/nvm.zsh"

_dotfiles_source_first() {
    local candidate
    for candidate in "$@"; do
        if [[ -f "$candidate" ]]; then
            source "$candidate"
            return
        fi
    done
    return 0
}

_dotfiles_brew_prefix=''
# brew shellenv exports HOMEBREW_PREFIX; reuse it to skip a subprocess on every shell start.
if [[ -n "${HOMEBREW_PREFIX:-}" && -x "$HOMEBREW_PREFIX/bin/brew" ]]; then
    _dotfiles_brew_prefix="$HOMEBREW_PREFIX"
elif command -v brew >/dev/null 2>&1; then
    _dotfiles_brew_prefix="$(brew --prefix)"
fi

_dotfiles_source_first \
    "${_dotfiles_brew_prefix}/share/zsh-autosuggestions/zsh-autosuggestions.zsh" \
    /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh \
    /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh

_dotfiles_source_first \
    "${_dotfiles_brew_prefix}/etc/profile.d/z.sh" \
    "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/plugins/z/z.sh"

# Starship refuses dumb terminals and prints an error at every prompt there.
if [[ "${TERM:-}" != dumb ]] && command -v starship >/dev/null 2>&1; then
    eval "$(starship init zsh)"
fi

# Syntax highlighting must load after other plugins and widget definitions.
_dotfiles_source_first \
    "${_dotfiles_brew_prefix}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" \
    /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
    /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

unfunction _dotfiles_source_first
unset _dotfiles_brew_prefix

# Vite+ bin (https://viteplus.dev). .zshenv also loads it for non-interactive shells; login
# shells reorder PATH afterwards (path_helper, .zprofile), so this puts Vite+ first again.
# The env script removes duplicate entries.
case "$OSTYPE" in
    darwin*) vite_env="$HOME/.vite-plus/env" ;;
    linux*)  vite_env="$HOME/.config/vite-plus/env" ;;
    *)       vite_env="" ;;
esac

if [[ -f "$vite_env" ]]; then
    source "$vite_env"
fi

unset vite_env
