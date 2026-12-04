#!/bin/zsh
# Interactive helpers run against stubs; no process is signalled and files stay in a temp directory.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${(%):-%x}")" && pwd)"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT

# lsof runs inside a command substitution, so stubs log to a file rather than an array.
eza_args=()
calls="$CHECK_TMP/calls"
lsof() {
    print -r -- "lsof $*" >> "$calls"
    case "$*" in
        *tcp:3000*) print -l 101 102 ;;
        *tcp:4000*) print 201 ;;
        *) return 1 ;;
    esac
}
kill() { print -r -- "kill $*" >> "$calls"; [[ -z "${KILL_FAILS:-}" ]]; }
# Interactive shells run without errexit, where lsof finding nothing is normal.
run_killport() { setopt local_options no_err_exit; : > "$calls"; killport "$@"; }
eza() { eza_args=("$@"); }
source "$SCRIPT_DIR/../.zsh/aliases.zsh"

# Every port is queried for listeners only, each PID list is stopped once, and no match is fine.
run_killport 3000 4000 5000
expected=(
    'lsof -nP -ti tcp:3000 -sTCP:LISTEN' 'kill -- 101 102'
    'lsof -nP -ti tcp:4000 -sTCP:LISTEN' 'kill -- 201'
    'lsof -nP -ti tcp:5000 -sTCP:LISTEN'
)
[[ "$(< "$calls")" == "${(F)expected}" ]]

# A failed kill is reported even when a later port has no listener.
if KILL_FAILS=1 run_killport 3000 5000; then exit 1; fi

# One invalid port stops the whole call before any lookup.
for bad in abc 0 65536 '' '3000 4000' -9; do
    if run_killport 3000 "$bad" 2> /dev/null; then exit 1; fi
    [[ ! -s "$calls" ]]
done

# Arguments with spaces stay single arguments; defaults stay local to the function.
tree 3 "$CHECK_TMP/dir with spaces"
(( ${eza_args[(Ie)--level=3]} && ${eza_args[(Ie)$CHECK_TMP/dir with spaces]} ))
(( ${eza_args[(Ie)--ignore-glob=.git|node_modules|dist|build|coverage|*.log|.nyc_output|*.zip]} ))
(( ! ${+default_level} && ! ${+default_path} && ! ${+default_ignore} && ! ${+port} && ! ${+pids} && ! ${+rc} ))

take "$CHECK_TMP/new dir"
[[ "$PWD" == "${CHECK_TMP:A}/new dir" || "$PWD" == "$CHECK_TMP/new dir" ]]

# A failed mkdir leaves the working directory unchanged.
cd "$CHECK_TMP"
mkdir -p "$CHECK_TMP/existing"
mkdir() { return 1; }
if take "$CHECK_TMP/existing"; then exit 1; fi
unfunction mkdir
[[ "$PWD" == "$(cd "$CHECK_TMP" && pwd)" ]]

# .zshrc reuses a valid HOMEBREW_PREFIX and asks brew when that prefix has no executable bin/brew.
for name in env path; do
    mkdir -p "$CHECK_TMP/brew-$name/bin" "$CHECK_TMP/brew-$name/share/zsh-autosuggestions"
    print -r -- "loaded_prefix=$name" > "$CHECK_TMP/brew-$name/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
done
print -r -- '#!/bin/sh' > "$CHECK_TMP/brew-env/bin/brew"
cat > "$CHECK_TMP/brew-path/bin/brew" <<BREW
#!/bin/sh
printf '%s\n' "\$*" >> "$CHECK_TMP/brew-calls"
[ "\$*" = --prefix ] && printf '%s\n' "$CHECK_TMP/brew-path"
exit 0
BREW
chmod +x "$CHECK_TMP"/brew-*/bin/brew
for prefix expected asked in "$CHECK_TMP/brew-env" env no "$CHECK_TMP/missing" path yes '' path yes; do
    : > "$CHECK_TMP/brew-calls"
    loaded="$(HOME="$CHECK_TMP/home" HOMEBREW_PREFIX="$prefix" PATH="$CHECK_TMP/brew-path/bin:/usr/bin:/bin" \
        zsh -f -c 'source "$1/.zshrc"; print -r -- "$loaded_prefix"' zsh "$SCRIPT_DIR/..")"
    [[ "$loaded" == "$expected" ]]
    if grep -qx -- --prefix "$CHECK_TMP/brew-calls"; then [[ "$asked" == yes ]]; else [[ "$asked" == no ]]; fi
done

# Starship is skipped in dumb terminals, where it would print an error at every prompt.
print -l '#!/bin/sh' 'echo starship_loaded=1' > "$CHECK_TMP/brew-path/bin/starship"
chmod +x "$CHECK_TMP/brew-path/bin/starship"
for term expected in dumb '' '' 1 xterm-256color 1; do
    loaded="$(HOME="$CHECK_TMP/home" HOMEBREW_PREFIX= TERM="$term" PATH="$CHECK_TMP/brew-path/bin:/usr/bin:/bin" \
        zsh -f -c 'source "$1/.zshrc"; print -r -- "${starship_loaded:-}"' zsh "$SCRIPT_DIR/..")"
    [[ "$loaded" == "$expected" ]]
done

printf 'Passed: killport, tree and take helpers, Homebrew prefix reuse, Starship gating (zsh %s).\n' "$ZSH_VERSION"
