# 0002. Implementer as the default writer

- Status: Accepted
- Date: 2026-12-08

## Context
[ADR 0001](0001-orchestrator-with-role-subagents.md) introduced role subagents, with `implementer` (sonnet, medium) for well-specified steps and `deep-implementer` (opus, high) for hard ones. In practice the orchestrator chose `deep-implementer` for most writing:

- In a 4-day session on one project it ran 150 times against 43 for `implementer`. It took UI screens, exercise content, CI workflows, merge conflicts and routine review fixes.
- In a session on another project where a planner had first split the work into numbered packages, the split was 74 `implementer` to 43 `deep-implementer`. Opus went to the genuinely hard packages.

The routing text caused this:
- No tier was named as the default.
- `implementer` required that "files, interfaces, and done-criteria are already known", a bar large tasks never meet.
- `deep-implementer` accepted any "cross-cutting" change, which describes every wave of work.
- My prompts' emphasis on quality also read as "use Opus".

## Decision
We will treat `implementer` as the default writer. `deep-implementer` is used only when the brief names a trigger:
- an unknown root cause;
- a correctness-sensitive area where a wrong change can compile and pass tests (concurrency, auth and security, data migrations, wire formats, money);
- or a failed `implementer` attempt.

Size is not a trigger: large work goes to `planner` to be split into packages. Quality is enforced by the Opus `reviewer` gate rather than by an Opus writer.

## Alternatives considered
- **Keep the rules and rely on judgment.** Rejected: the transcripts show the judgment drifts to Opus.
- **Add a middle tier (sonnet, high effort).** Deferred. Worth revisiting if `implementer` fails often on packages that are not really hard.
- **Drop `deep-implementer`.** Rejected: some work (races, auth fixes, unexplained failures) does need it.

## Consequences
Most implementation tokens move to Sonnet. Large tasks need a planning or splitting step first, which adds a little latency up front. Some `implementer` runs will fail and escalate. That costs one extra cheap attempt and is the intended path.
