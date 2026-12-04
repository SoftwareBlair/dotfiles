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

printf 'Passed: killport, tree and take helpers (zsh %s).\n' "$ZSH_VERSION"
