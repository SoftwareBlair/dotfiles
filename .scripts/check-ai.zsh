#!/bin/zsh
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${(%):-%x}")" && pwd)"
source "$SCRIPT_DIR/../ai/link.zsh"
CHECK_TMP="$(mktemp -d)"
trap 'rm -rf "$CHECK_TMP"' EXIT

repo="$CHECK_TMP/repo with spaces"
target_home="$CHECK_TMP/home with spaces"
mkdir -p "$repo/ai/skills/council/references"
printf 'shared instructions\n' > "$repo/ai/AGENTS.md"
printf 'council skill\n' > "$repo/ai/skills/council/SKILL.md"
printf 'supporting file\n' > "$repo/ai/skills/council/references/example.md"

link_ai_configuration "$target_home" "$repo" true > /dev/null
[[ ! -e "$target_home" ]]
link_ai_configuration "$target_home" "$repo" > /dev/null
[[ -L "$target_home/.codex/AGENTS.md" && "$target_home/.codex/AGENTS.md" -ef "$repo/ai/AGENTS.md" ]]
[[ -L "$target_home/.claude/CLAUDE.md" && "$target_home/.claude/CLAUDE.md" -ef "$repo/ai/AGENTS.md" ]]
[[ -L "$target_home/.agents/skills/council" && "$target_home/.agents/skills/council" -ef "$repo/ai/skills/council" ]]
[[ -L "$target_home/.claude/skills/council" && "$target_home/.claude/skills/council" -ef "$repo/ai/skills/council" ]]
[[ "$(cat "$target_home/.claude/skills/council/references/example.md")" == 'supporting file' ]]
link_ai_configuration "$target_home" "$repo" > /dev/null

# Equivalent indirect links work without installing another copy.
rm "$target_home/.claude/skills/council"
ln -s ../../.agents/skills/council "$target_home/.claude/skills/council"
link_ai_configuration "$target_home" "$repo" > /dev/null
[[ "$(readlink "$target_home/.claude/skills/council")" == ../../.agents/skills/council ]]

for conflict in directory broken_link; do
    target_home="$CHECK_TMP/$conflict"
    mkdir -p "$target_home/.claude/skills"
    if [[ "$conflict" == directory ]]; then
        mkdir "$target_home/.claude/skills/council"
        printf 'personal skill\n' > "$target_home/.claude/skills/council/SKILL.md"
    else
        ln -s "$CHECK_TMP/missing" "$target_home/.claude/skills/council"
    fi
    if link_ai_configuration "$target_home" "$repo" > /dev/null 2>&1; then exit 1; fi
    [[ ! -e "$target_home/.codex" && ! -e "$target_home/.agents" ]]
done
[[ "$(cat "$CHECK_TMP/directory/.claude/skills/council/SKILL.md")" == 'personal skill' ]]
[[ -L "$CHECK_TMP/broken_link/.claude/skills/council" ]]


# An empty skill collection is valid under zsh globbing rules.
mv "$repo/ai/skills" "$CHECK_TMP/saved-skills"
target_home="$CHECK_TMP/no-skills"
link_ai_configuration "$target_home" "$repo" > /dev/null
[[ -L "$target_home/.codex/AGENTS.md" && ! -e "$target_home/.agents" ]]

printf 'Passed: AI link preview, creation, repeat runs, indirect links, supporting files and conflict preservation (zsh %s).\n' "$ZSH_VERSION"
