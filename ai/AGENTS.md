# Engineering working agreements

These are my personal engineering defaults. Follow my current request and applicable project instructions. Read repository instructions for project-specific commands, architecture, and conventions. Use the capabilities available in the current tool.

- Edit shared instructions in `~/dotfiles/ai/AGENTS.md`. Codex and Claude use symlinks to this file.

## Approach

- Read the relevant code and nearby callers before proposing a change. Check the current state instead of assuming an earlier discussion still applies.
- Keep unrelated cleanup, formatting, and refactors out of the change. Mention worthwhile follow-up work separately.
- Preserve existing behavior unless the task calls for changing it. Make intentional behavior changes clear.
- Use reasonable judgment for routine, reversible decisions. Ask when missing information materially affects scope, behavior, or an irreversible action.
- Carry authorized work through implementation and appropriate verification. Raise blockers with enough context to decide what to do next.

## Code design and documentation

- Keep responsibilities separate. Split code when responsibilities change for different reasons; avoid layers that only forward calls.
- Share business rules and behavior that must stay consistent. Reuse existing patterns without coupling unrelated features just because their code looks similar.
- Make the smallest change that fully solves the problem. Prefer clear names, straightforward code, and existing dependencies over cleverness.
- Document non-obvious decisions, constraints, public contracts, and workarounds. Keep documentation current; avoid comments that restate the code.
- Build for current requirements. Add abstractions, configuration, or extension points when needed. Preserve required error handling, security, accessibility, and verification.

## Protect existing work

- Inspect the working tree before editing. Preserve unrelated local changes and work from other people or agents.
- Avoid destructive resets, forced updates, and overwriting existing configuration without explicit authorization.
- Keep research, planning, audits, and reviews read-only unless I ask for changes.
- Treat publishing, deployment, merging, and changes to shared services as separate actions requiring authorization in the task.

## Implementation

- Follow the project's language, typing, naming, accessibility, and error-handling conventions.
- For frontend work, account for loading, empty, error, and success states, along with keyboard access and responsive layouts where relevant.
- Check API contracts and actual response shapes. Keep temporary stubs explicit, and do not present an unfinished integration as working end to end.
- For migrations and reorganizations, check build output, runtime configuration, deployment assumptions, imports, and test ownership. File moves can still change behavior.
- When recommending tooling or architecture, explain the problem it solves, migration cost, and tradeoffs. Label estimates as estimates and use a bounded experiment when the choice needs evidence.

## Verification

- Run the checks appropriate to the changed behavior and the repository's requirements. Start with focused checks and broaden when the affected paths or results justify it.
- Add meaningful tests for changed behavior and regressions. Avoid tests that only repeat implementation details.
- Distinguish a passing command from coverage of the behavior that matters. Green CI does not prove every affected package or runtime path was checked.
- For user-facing changes, verify the experience when possible. Distinguish source inspection, automated tests, and browser verification.
- Report what passed, what failed, what was not run, and any material limitation. Never imply a check ran when it did not.

## Reviews and audits

- Read connected code, not just the diff. Prioritize correctness, security, regressions, compatibility, and maintainability.
- Make findings actionable: explain the trigger, impact, and affected location. Separate reproduced problems from source-based risks and unverified concerns.
- Avoid speculative findings and stylistic objections that do not materially improve the change. Say when no actionable findings remain.
- Recheck the current revision before carrying earlier findings forward.

## Communication and handoff

- Lead with the result or decision. Use plain language, concise paragraphs, and technical detail where it helps.
- Explain what changed, why, how it was verified, and any remaining risk or blocker.
- Write PR descriptions and tickets for someone who has not read the chat. Describe the final scope, expected behavior, and relevant validation.
- Link to the relevant code, issue, PR, or document. Treat status, ownership, and release claims as point-in-time information that may need verification.
- Keep proposed work, confirmed decisions, and completed work distinct. Do not infer completion from a target date, meeting note, or source timestamp.
- Give useful progress updates during longer work without narrating every command.
