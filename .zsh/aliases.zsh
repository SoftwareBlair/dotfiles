# eza is optional on distributions that do not package it.
if command -v eza >/dev/null 2>&1; then
  alias l='eza --all --binary --long --group --header --git --group-directories-first --icons=always'
  alias grid='eza --grid --all --binary --long --group --header --git --group-directories-first --icons=always'
else
  alias l='ls -al'
  alias grid='ls -a'
fi

# git aliases
alias g='git'
alias gs='git status'
alias gf='git fetch'
alias gfa='git fetch --all'
alias gfp='git fetch --prune --all'
alias gp='git pull'
alias gpo='git pull origin $(git rev-parse --abbrev-ref HEAD)'
alias ga='git add'
alias gaa='git add --all'
alias gc='git commit'
alias gcm='git commit -m'
alias gca='git commit --amend'
alias gco='git checkout'
alias gcb='git checkout -b'
alias gbd='git branch -D'

tree() {
  local default_level=2 default_path=. default_ignore='.git|node_modules|dist|build|coverage|*.log|.nyc_output|*.zip'

  command -v eza >/dev/null 2>&1 || { print -u2 'This tree helper requires eza.'; return 1; }
  eza --tree --level="${1:-$default_level}" --all --binary --long --header --group-directories-first --ignore-glob="${3:-$default_ignore}" "${2:-$default_path}" --icons=always
}

take() {
  mkdir -p -- "$1" && cd -- "$1"
}

# Stops processes listening on each TCP port; validates every port before stopping any.
killport() {
  local port pids rc=0
  for port in "$@"; do
    [[ "$port" == <1-65535> ]] || { print -u2 "killport: invalid port: $port"; return 1; }
  done
  for port in "$@"; do
    pids=(${(f)"$(lsof -nP -ti tcp:"$port" -sTCP:LISTEN)"})
    if (( ${#pids} )); then kill -- $pids || rc=$?; fi
  done
  return rc
}
