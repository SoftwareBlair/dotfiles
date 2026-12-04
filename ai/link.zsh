#!/bin/zsh
set -euo pipefail

link_ai_configuration() {
    local target_home="$1" repo="$2" dry_run="${3:-false}"
    local skill index source target
    local sources=("$repo/ai/AGENTS.md" "$repo/ai/AGENTS.md")
    local targets=("$target_home/.codex/AGENTS.md" "$target_home/.claude/CLAUDE.md")

    for skill in "$repo"/ai/skills/*(N); do
        [[ -f "$skill/SKILL.md" ]] || continue
        sources+=("$skill" "$skill")
        targets+=("$target_home/.agents/skills/${skill##*/}" "$target_home/.claude/skills/${skill##*/}")
    done

    # Check every destination before creating links; existing personal files stay intact.
    for ((index=1; index<=${#targets[@]}; index++)); do
        source="${sources[$index]}" target="${targets[$index]}"
        if [[ ! -e "$source" ]]; then
            printf 'Missing source: %s\n' "$source" >&2
            return 1
        fi
        if [[ -e "$target" || -L "$target" ]]; then
            if [[ ! -L "$target" || ! "$target" -ef "$source" ]]; then
                printf 'Existing configuration conflicts with link: %s\nMove it aside or merge it, then rerun.\n' "$target" >&2
                return 1
            fi
        fi
    done

    for ((index=1; index<=${#targets[@]}; index++)); do
        source="${sources[$index]}" target="${targets[$index]}"
        if [[ -L "$target" && "$target" -ef "$source" ]]; then
            printf 'Already linked: %s\n' "$target"
        elif [[ "$dry_run" == true ]]; then
            printf 'Would link: %s -> %s\n' "$target" "$source"
        else
            mkdir -p "$(dirname "$target")"
            ln -s "$source" "$target"
            printf 'Linked: %s -> %s\n' "$target" "$source"
        fi
    done
}

if [[ "$ZSH_EVAL_CONTEXT" == toplevel ]]; then
    dry_run=false
    case "$*" in
        '') ;;
        --dry-run) dry_run=true ;;
        --help) printf 'Usage: zsh ai/link.zsh [--dry-run]\n'; exit 0 ;;
        *) printf 'Usage: zsh ai/link.zsh [--dry-run]\n' >&2; exit 1 ;;
    esac
    repo="$(cd "$(dirname "${(%):-%x}")/.." && pwd -P)"
    link_ai_configuration "$HOME" "$repo" "$dry_run"
fi
