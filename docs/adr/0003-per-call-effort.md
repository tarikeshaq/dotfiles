# 0003. Per-call effort, with role defaults

- Status: Accepted
- Date: 2026-12-08

## Context
[ADR 0001](0001-orchestrator-with-role-subagents.md) assumed effort could only be set in a subagent's frontmatter, so each role pinned one effort level and the orchestrator could change effort only by switching roles. Claude Code's Agent tool now takes a per-call `effort` argument. Its description says to set it only when the user or instructions such as CLAUDE.md explicitly ask, and AGENTS.md said effort couldn't be overridden, so the orchestrator never used it. That left mechanical edits running at `implementer`'s medium effort, and borderline tasks escalating straight to an Opus role.

## Decision
We will keep each role's frontmatter effort as its default and explicitly authorize the orchestrator to set `effort` per call:
- `low` for mechanical work (renames, copy and config edits, applying review nits, running known commands).
- One level up for a borderline task, before switching to a stronger role.
- Writers stay at `medium` or above for real coding.

The rule lives in AGENTS.md under Orchestration.

## Alternatives considered
- **Default every agent to the lowest effort.** Rejected. Anthropic's guidance for agentic coding on Sonnet 5.5 is to start at `medium`. Low effort on code tends to add retries and review rounds that cost more than they save.
- **Add more role files per effort level (`implementer-low`, ...).** Rejected: the per-call argument does the same thing without multiplying roles.
- **Keep pinned effort.** Rejected: it wastes effort on mechanical work and forces early escalation to Opus.

## Consequences
The orchestrator makes one more choice per launch, guided by the rule. Role files remain the source of model choice, tool restrictions and default effort. If the per-call argument disappears, the defaults still work as before.
