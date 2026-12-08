# 0001. Orchestrator main session with role subagents

- Status: Accepted
- Date: 2026-10-08
- Amended by: [0003](0003-per-call-effort.md) (effort can now be set per call)

## Context
I want Claude Code's main session to act as an orchestrator: it defines the work, plans it, delegates to subagents, checks their output, and iterates until done. It should pick model and reasoning effort per task: cheap and fast for trivial work, strong and slow for hard work.

Constraints from the Claude Code docs (https://code.claude.com/docs/en/sub-agents):
- An Agent call can override `model`, but **effort can only be set in a subagent's frontmatter**. The session's effort otherwise applies.
- The built-in `Explore` and `Plan` agents inherit the main model (Opus here), so routine searches cost Opus tokens.
- Subagents load the user CLAUDE.md unless `omitClaudeMd: true`.

Anthropic's guidance (https://www.anthropic.com/engineering/multi-agent-research-system, https://code.claude.com/docs/en/best-practices, the Opus 5 prompting guide):
- Multi-agent runs cost several times the tokens of a single agent. They pay off on parallel, breadth-first, or context-heavy work and pay off poorly on tightly coupled edits.
- Briefs need an objective, an output format, boundaries, and done-criteria.
- Have a fresh-context reviewer check the work rather than the author.
- Recent Opus models tend to over-delegate.

## Decision
We will ship seven user-level role subagents in `claude/agents/`, symlinked to `~/.claude/agents`. Each pins a model and an effort level:

| Role | Model / effort | Tools |
|---|---|---|
| scout | sonnet / low | read-only, no CLAUDE.md |
| researcher | sonnet / medium | read-only + web, no CLAUDE.md |
| checker | sonnet / low | read + Bash |
| implementer | sonnet / medium | all but Agent |
| deep-implementer | opus / high | all but Agent |
| planner | opus / xhigh | read-only + web |
| reviewer | opus / high | read-only + Bash |

`agents/AGENTS.md` gets an Orchestration section. It tells the main session to delegate by role, run independent agents in parallel, verify results itself, and not delegate trivial work.

## Alternatives considered
- **Built-in agents with per-call `model` overrides only.** This cannot vary effort, and `Explore` stays on Opus.
- **One agent per model/effort combination (`sonnet-low`, `opus-high`, ...).** That gives more flexibility, but the names say nothing about when to use each one, and the tool restrictions that keep reviewers read-only are lost.
- **Experimental agent teams.** Teams have higher token cost, and teammates coordinate peer to peer. We don't need that for most single-repo tasks.
- **Orchestration rules only, with no custom agents.** The model choice would happen ad hoc on every call, and the effort level could never be controlled.

## Consequences
- Picking a role picks the effort level. To get a new combination, add a role, don't add instructions.
- Subagents cannot spawn subagents (`disallowedTools: Agent` or a tool allowlist), so there is no runaway nesting.
- A project's `.claude/agents/<name>.md` overrides a role of the same name.
- Delegation costs more tokens per task. The instructions limit it to work that benefits.
- Model aliases (`sonnet`, `opus`) follow new releases automatically. Revisit the grid when the model lineup changes.
