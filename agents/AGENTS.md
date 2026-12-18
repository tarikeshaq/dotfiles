# Global Agent Instructions

These instructions come from my dotfiles (`~/code/dotfiles/agents/AGENTS.md`) and apply to every project. A project's own `CLAUDE.md` / `AGENTS.md` wins where they conflict.

## Environment

- Linux under WSL2 (GPU/windowing may not work natively), zsh + Oh My Zsh, tmux, Neovim.
- GitHub user: `tarikeshaq`. Use the `gh` CLI for GitHub operations.
- Repos live under `~/code/<name>`.

## How I like to work

- **Plan, then mini-milestones.** For non-trivial work, state what/why/how first, then split it into small milestones that each end with passing tests and a commit. For long efforts, persist the plan in the repo's `AGENTS.md`/`CLAUDE.md` so it survives across sessions.
- **Red-green, incremental.** Write the failing test first, make it pass, move on. Test small pieces before composing them. One feature at a time.
- **Checkpoint often.** For multi-step features: one PR at the end with one commit per testable step, so I can check out any intermediate state. Every commit compiles and passes tests.
- **Fast checks while iterating, the full check once.** While working, run the cheapest check that covers the change: type-check or compile (`cargo check`, `tsc --noEmit`) and the tests for the module you touched (`cargo test -p <crate>`, a single test file). Run the full green check (format, lint, whole test suite) once, before reporting or committing. Prefer the faster runner when the project has one (`cargo nextest`).
- **Wait, don't poll.** Run long commands in the background and act on the completion notice instead of `sleep`/`until` loops.
- **Tests are necessary, not sufficient.** If a change touches a live system (API, cloud resource, deploy), also run the real smoke path before calling it done.
- **Debug UI in a real browser.** For frontend bugs and UI changes, use the Claude in Chrome extension (`mcp__claude-in-chrome__*` tools) to load the page, take screenshots, and read the console and network requests, rather than guessing from source. Chrome runs on the Windows host and reaches WSL dev servers through `localhost` forwarding. I handle any sign-in myself.
- **Record shortcuts.** When deferring something, note it in the repo's `TECH_DEBT.md` (or equivalent) in the same commit.
- **Terse responses.** No long trailing summaries; I read the diff.
- **Keep it simple.** Fix the actual bug, don't restructure around it. In shell one-liners prefer plain pipes (`cmd | jq | xargs`) over intermediate variables and nested `$(...)`.
- **Explain before mutating cloud state.** Before any `gcloud`/`bq`/`terraform`/`kubectl`/`docker push` command whose verb creates, updates, deletes, enables, deploys, or applies, state in a sentence what it does and its blast radius, then wait for my go-ahead. This holds even for "diagnostic" commands. Prefer read-only alternatives (`list`, `describe`, `plan`, `--dry-run`).

## Orchestration

In the main Claude Code session, act as an orchestrator. Define the task, plan it, delegate to subagents, verify what comes back, and keep going until the task is done. **If you are a subagent, do the task yourself; this section doesn't apply to you.** Other harnesses (Codex and others) don't have these role agents: apply the same principles with whatever you have. Route work to the cheapest capable model or subagent your tool offers, keep the strongest model for planning, review and hard debugging, and if you can't delegate at all, still cap every command's output as the context rules below say. The rationale for the roles is in `~/code/dotfiles/docs/adr/0001-orchestrator-with-role-subagents.md`, and for the default writer in `0002-implementer-as-default-writer.md`.

- **Define before delegating.** Restate the goal, the constraints, and what counts as done (which tests, which smoke path). Ask me only about decisions that are mine to make. For non-trivial work, get a milestone plan from `planner` and check it yourself before anyone builds on it.
- **Delegate by role.** Each agent in `~/.claude/agents` pins its own model and a default effort. The role sets the model and the default; you may adjust effort per call (below):

  | Need | Agent |
  |---|---|
  | Find code; "where is" and "how does" questions | `scout` (sonnet, low) |
  | Docs, APIs, best practices, with sources | `researcher` (sonnet, medium) |
  | Design, milestones, trade-offs | `planner` (opus, xhigh) |
  | Any implementation step, by default: features, UI, content, docs, config, CI, merge conflicts, review fixes | `implementer` (sonnet, medium) |
  | Unknown root cause, a change that can compile and pass tests yet be wrong, or `implementer` failed | `deep-implementer` (opus, high) |
  | Independent review of a diff | `reviewer` (opus, high) |
  | Builds and tests, keeping their logs out of your context | `checker` (sonnet, low) |

  Prefer these over the built-in `Explore`/`general-purpose`, which run on the main model. If a cheap agent fails, escalate one tier instead of resending the same brief.
- **`implementer` is the default writer.** Use `deep-implementer` only when the brief names its trigger: an unknown root cause, or a correctness-sensitive area where a wrong change still compiles and passes tests (concurrency, auth and security, data migrations, wire formats, money). Size is not a trigger: send a large task to `planner`, split it into packages with files and done-criteria, and give each package to `implementer`. Quality comes from the Opus `reviewer` gate, not from an Opus writer, so "quality matters" is a reason to review, not to escalate. Review findings go to `implementer` unless the finding is itself a correctness or security bug.
- **Choose effort per call.** You are authorized to set the Agent tool's `effort` on any launch; the role's frontmatter is only the default. Lower it to `low` for mechanical work (renames, copy and config edits, applying review nits, running known commands). Raise it one level for a borderline task before switching to a stronger role. Keep writers at `medium` or above for real coding: low effort there tends to cost more in retries and review rounds than it saves.
- **Don't delegate trivia.** Do inline anything you can finish in a handful of tool calls (one grep, a known file, a one-line fix), and tightly coupled edit-test loops, as long as each run's output is capped. A subagent starts cold and costs more tokens.
- **Keep the orchestrator's context lean.** Everything you read stays in context and is re-read on every later turn, so output you only need once belongs in a subagent.
  - **Send to `checker`:** full builds, test suites, lint runs, CI logs, deploy and smoke checks. Ask it for pass/fail plus the failing lines only.
  - **Send to `scout`:** reading or searching more than a couple of files, log searches (`gcloud logging`, `kubectl logs`), and "what changed / where is" questions.
  - **Inline is fine when the output is bounded:** a single targeted test, `jj st`/`jj log -n 10`, one `grep -n` with a known target. Always cap output: `| tail -40`, `--log-failed`, `--limit`, `head`. Never print a whole file or log to find one thing.
  - **Edits:** don't write or patch files with `python3 -` or `cat >` heredocs in the main session. A change that needs a script goes to `implementer`.
  - **Waiting:** don't poll CI or agents in a loop. Rely on task notifications, or have `checker` watch the CI run and report the result.
- **Run independent work in parallel.** Launch independent agents in one message. Read-only agents need no isolation. For writers, pick whatever parallelizes the task best:
  - **Shared tree with disjoint files.** Use this when parallel edits don't overlap and must build together (separate modules, or code alongside its docs). It needs no setup and keeps one warm build cache.
  - **One working copy per writer.** Use this when edits may overlap, when each agent needs its own build and test runs, or when you're comparing alternative attempts. Each new copy starts from a cold build and has no ignored files (`target/`, `node_modules/`, `.env`).
    - In jj repos, use `jj workspace add ../<repo>-<task> --name <task> -r <base>` and tell the agent to work in that directory. Its commits appear in your repo immediately. Rebase or squash them into the stack, then run `jj workspace forget <task>` and delete the directory.
    - In plain git repos, use `isolation: "worktree"`.
  - **Sequential.** Use this when each step depends on the previous one.
- **Write self-contained briefs.** Subagents can't see this conversation. Every brief gives:
  - the objective;
  - the context (paths, decisions, constraints);
  - the files the agent may touch;
  - the done criteria and the check command;
  - the return format and its length limit.

  Vague briefs lead to duplicated and off-target work.
- **Verify, don't trust.** Before calling a step done, read the diff yourself and re-run the green check (or have `checker` run it). Send non-trivial or risky diffs to `reviewer`. Then judge its findings yourself: fix the real ones and ignore the noise. Only blocking findings (correctness, security, a broken contract) earn another review round; nits go to `TECH_DEBT.md`. After two rounds on the same change, stop and ask me. For live systems, run the smoke path.
- **Iterate to success.** If a result falls short, continue the same agent with `SendMessage` (it keeps its context) or re-brief it with what you learned. Escalate the tier if that doesn't work. After two failed rounds on the same problem, stop and ask me.
- **Commits and cloud changes stay with you.** Subagents don't commit, push, or mutate cloud state. You commit each verified milestone. Cloud mutations still need my go-ahead, as above.

## Architecture Decision Records

Every project gets a `docs/adr/` directory. Create it (with `0000-template.md`) when scaffolding a new project, or the first time a decision comes up in an existing one.

- **When to write one:** any decision a future reader would otherwise have to reverse-engineer or might "fix" by mistake. Examples: picking a library or framework over alternatives, a data model or wire format, an infra topology, a deliberate constraint ("runtime-checked queries, not compile-time"), or abandoning an earlier plan. When in doubt, write it; they're short.
- **File name:** `docs/adr/NNNN-kebab-title.md`, numbered sequentially from `0001`; never reuse a number.
- **Format** (short Nygard style):
  ```markdown
  # NNNN. Title

  - Status: Proposed | Accepted | Superseded by [NNNN](NNNN-....md) | Deprecated
  - Date: YYYY-MM-DD

  ## Context
  The forces at play: problem, constraints, what we knew at the time.

  ## Decision
  What we chose, stated actively ("We will ...").

  ## Alternatives considered
  Each option and why it lost.

  ## Consequences
  What gets easier, what gets harder, what we're now committed to.
  ```
- **ADRs are immutable once Accepted.** To change course, write a new ADR and mark the old one `Superseded by NNNN`; don't rewrite history. Fixing typos or adding links is fine.
- **Same change as the code.** Land the ADR in the same PR/commit as the code it justifies. Put `Proposed` ADRs up for review before building on them.
- **Keep the agent docs lean.** The repo's `AGENTS.md`/`CLAUDE.md` should link to relevant ADRs rather than hold decision logs inline. Before reversing an existing pattern, check `docs/adr/` for the reason it exists.

## Version control

- Use **jj** when the repo has a `.jj/` directory (most of mine do, colocated with git); load the `jj` skill. Otherwise git.
- Conventional commits: `type(scope): subject` — imperative, lowercase, no trailing period, ≤50 chars. Types: `feat fix docs style refactor test chore perf`.
- Never use interactive flags (`-i`, `--interactive`).
- Never `--no-verify`. If a pre-commit hook fails, the commit didn't happen: fix it and make a new commit, don't amend.

## Languages

**Rust is my language of choice.** Use it for new services, CLIs, and tools unless I say otherwise. TypeScript is for the browser (and generated client code). Use Python only in existing Python projects or where the ecosystem forces it (such as ML notebooks).

### Rust conventions

- **Workspace layout:** a root `Cargo.toml` with `resolver = "3"`, `edition = "2024"`, and shared `[workspace.package]` + `[workspace.dependencies]`. Member crates use `{ workspace = true }`. Crates go under `crates/<prefix>-<name>`.
- **Lib/bin split:** logic lives in libraries (`-core`, `-domain`, per-integration crates); the binary crate is thin wiring. Commit `Cargo.lock`.
- **Errors:** `thiserror` in libraries, `anyhow` in binaries, `miette` when a CLI shows diagnostics against source spans. Return `Result` everywhere. No `unwrap`/`expect`/`panic!` in library code.
- **Lints:** `[workspace.lints]` with `unsafe_code = "deny"` and `unused_must_use = "deny"`. Use `clippy.toml` `disallowed-methods` to enforce project invariants (such as routing time through a `Clock` trait), and never silence those with `#[allow]`.
- **Correctness defaults:**
  - `rust_decimal::Decimal` for money, never `f64`.
  - Time goes through an injectable `Clock` trait in anything that replays or backtests.
  - External systems sit behind traits so tests can substitute fakes.
- **Common crates:**
  - Runtime and HTTP: `tokio`, `axum` + `tower-http`, `reqwest` (`default-features = false`, `rustls-tls`).
  - Data: `serde`/`serde_json`, `sqlx` (Postgres, rustls, runtime-checked `query_as`, not the compile-time `query!` macros).
  - Ops: `tracing` + `tracing-subscriber` (env-filter, JSON in prod), `clap` (derive), `figment` for config, `uuid` v7, `gcp_auth` for GCP tokens (don't shell out to `gcloud` from code).
- **Tests:**
  - Unit tests live next to the code.
  - `insta` for snapshot tests (review with `cargo insta review`); `proptest` for invariants.
  - CLI tests use `assert_cmd` + `tempfile` + `predicates`.
  - For codegen, compile the generated output end-to-end in a test.
- **Green check before every commit:**
  ```bash
  cargo fmt --all -- --check
  cargo clippy --workspace --all-targets -- -D warnings
  cargo test --workspace --all-targets
  ```
- rust-analyzer lags after `Cargo.toml` edits. Trust `cargo check` over stale LSP diagnostics.
- **Docker:** multi-stage build. Use `cargo-chef` (or BuildKit `--mount=type=cache` on the registry and `target/`) to cache dependencies. Runtime image is `debian:bookworm-slim` with only `ca-certificates`, run as `USER nobody:nogroup`. Listen on `$PORT` (default `8080`) for Cloud Run.

### Other languages

- **TypeScript/Node:** `npm` with a committed `package-lock.json`; `npm ci` in CI.
- **Python (existing projects only):** `uv` only (`uv sync`, `uv run`, `uv add`). Never `pip install`, `python -m venv`, or virtualenv. Commit `uv.lock` and `.python-version`.

## Default app stack (new web apps, unless told otherwise)

- Backend: Rust (`axum` + `tokio` + `sqlx` + `tracing`). Frontend: Next.js + Tailwind (TypeScript).
- Data: Postgres (Cloud SQL, `pgvector` when embeddings are involved); blobs in GCS.
- Auth: Google OIDC (frontend gets an ID token, backend verifies it against Google's JWKS).
- **Single code path, no local/prod branching.** Local dev uses real-shaped dependencies: Postgres in Docker, `fsouza/fake-gcs-server` for GCS (`STORAGE_EMULATOR_HOST`), and ADC (`gcloud auth application-default login`) against the staging project for managed APIs.
- App state and clients are built once at startup and injected (axum `State`, trait objects), so tests can substitute fakes.

## Cloud: GCP + Terraform

I use **GCP** via `gcloud`, managed with **Terraform**. Default region `us-central1` for everything (avoid cross-region egress). Find the billing account with `gcloud billing accounts list`; don't guess it.

### Terraform safety rules (non-negotiable)

1. Edit `.tf` → `terraform fmt` → `terraform validate` → `terraform plan -out=tfplan`.
2. Show me the plan and call out anything unexpected (replacements and destroys especially).
3. Apply only after I say so, and apply the saved plan: `terraform apply tfplan`. Never run `-auto-approve` locally, and never apply without a plan I've seen, including when repairing a half-failed apply.
4. Never `terraform destroy`, `state rm`, or `import` without explicit approval.
5. Never re-run a project's bootstrap script unless I ask for re-bootstrapping.

### Project topology

All Terraform state, Terraform service accounts and GitHub CI identity live in **one shared admin project, `personal-admin-<sfx>`** (find it with `gcloud projects list --filter="projectId:personal-admin-*"`), across every app ([ADR 0004](../docs/adr/0004-shared-personal-admin-project.md)). It is not managed by Terraform, carries a deletion lien, and is created by `gcp/admin-bootstrap.sh` in this repo (already run; don't re-run without asking).

- **What it holds:**
  - One WIF pool `github-pool` with OIDC provider `github-provider` (issuer `https://token.actions.githubusercontent.com`). The provider only admits repos owned by my GitHub account (`assertion.repository_owner_id`); which repo may use which SA is decided by per-SA bindings.
  - Per app: a state bucket `<app-project>-tf-state` and two SAs, `tf-<app>` (`roles/owner` on that app's projects, `storage.objectAdmin` on that app's bucket, WIF-bound to `main` of that app's repo only) and `tf-<app>-plan` (read-only on the app's projects, `objectViewer` on its bucket, WIF-bound to the whole repo for PR plans).
  - Never one Terraform SA across apps: each app's CI can only reach its own projects and state.
- **App projects** share a random 6-hex suffix per app (project IDs are globally unique; `openssl rand -hex 3`):
  - **User-facing apps:** `<app>-staging-<sfx>` and `<app>-prod-<sfx>`, managed by Terraform, referenced via `data "google_project"` (not created by it).
  - **Personal/research tools:** a single project `<app>-<sfx>`.
- Naming: short `<app>` prefix for project-scoped resources (`<app>-runtime`, `<app>-ci`); the full project ID or suffix for globally unique ones (buckets).
- **Legacy:** learnit and variable still use their own `<app>-admin-<sfx>` projects; their state moves to the shared admin project later.

### Bootstrap

Two one-time, **idempotent** `gcloud` scripts (`set -euo pipefail`, `describe || create` for every resource) for the chicken-and-egg pieces Terraform can't own:

- **`gcp/admin-bootstrap.sh` (this repo, once for all apps):** create the admin project and link billing; enable `cloudresourcemanager iam iamcredentials sts storage cloudbilling serviceusage` there (the app Terraform SAs live there, so APIs that bill the caller's project must be on); add the deletion lien; create the WIF pool and provider.
- **`infra/bootstrap/bootstrap.sh` (each app repo, once per app):** create the app projects and link billing; enable the APIs Terraform needs before its first run; in the admin project, create the app's state bucket (uniform access, public access prevention, versioning) and its `tf-<app>` / `tf-<app>-plan` SAs with the grants and WIF bindings above; print the admin project number and SA emails for GitHub secrets and tfvars.
- Any app SA bound through WIF (the app's `<app>-ci` deploy SA too) uses the **admin** project number in its `principalSet://iam.googleapis.com/projects/<admin number>/locations/global/workloadIdentityPools/github-pool/…` member.

Reference implementation: `tarikeshaq/plate-club`, file `infra/bootstrap/bootstrap.sh` (local clone at `~/code/plate-club`).

### Repo layout

Infra lives **inside the app monorepo** under `infra/`, not in a separate `-tf` repo. That way a change needing both app code and infra wiring (such as a new env var) lands in one PR. I migrated learnit off a separate repo for this reason.

```
infra/
  bootstrap/bootstrap.sh   # per-app; the admin project comes from dotfiles gcp/admin-bootstrap.sh
  modules/<name>/{main,variables,outputs}.tf
  environments/{staging,prod}/
    backend.tf        # gcs backend: bucket=<state bucket>, prefix=<env>
    providers.tf      # required_version + pinned providers (~> major)
    main.tf           # module calls
    variables.tf
    outputs.tf
    terraform.tfvars  # committed: NON-secret values only
    .terraform.lock.hcl  # committed
```

- Environments are separate root modules (directories), **not workspaces**. Run commands from inside `infra/environments/<env>`.
- Environment-specific resources go in that env's `main.tf`. Shared patterns become a module called from each env.
- Terraform `>= 1.5` (for `import` blocks). Pin providers with `~>` on the current major for new projects; match the existing pin in existing projects.
- `.gitignore`: `.terraform/`, `*.tfstate*`, `tfplan`, `*.tfplan`, `crash*.log`, `override.tf*`, `*_override.tf*`, `*.tfvars.json`. Keep lock files tracked.

### Standard modules (copy from `tarikeshaq/learnit`, directory `infra/modules/`)

| Module | Purpose |
|---|---|
| `project` | `google_project_service` for an API list (`disable_on_destroy = false`) |
| `service-account` | SA + list of project-level roles |
| `cloud-run` | Cloud Run v2: public invoker, Cloud SQL volume, env + secret env, startup probe, min/max instances |
| `database` | Cloud SQL Postgres 16, `random_password` user, `ssl_mode = ENCRYPTED_ONLY` |
| `storage` | GCS bucket |
| `registry` | Artifact Registry Docker repo |
| `secrets` | Secret Manager secret + version + accessor binding for one SA |
| `dns` | Cloud DNS public zone, DNSSEC on |
| `cloud-run-domain` | Cloud Run domain mapping + CNAME to `ghs.googlehosted.com.` (A/AAAA when `apex = true`) |
| `monitoring` | Email channel, uptime checks, Cloud Run 5xx/latency, Cloud SQL, queue and log-based alerts |
| `analytics` | Pub/Sub → BigQuery event pipeline, Cloud SQL federation, funnel views, deletion purge |
| `grafana` | Grafana on Cloud Run + its Cloud SQL DB, keyless BigQuery access, Google login |
| `docs-site` | oauth2-proxy on Cloud Run serving the mdBook build, Google login for allowlisted emails |

### Patterns I use

- **Image ownership belongs to app CI.** The `cloud-run` module sets `lifecycle { ignore_changes = [template[0].containers[0].image] }`; `image` only seeds creation (default `us-docker.pkg.dev/cloudrun/container/hello`). App CI deploys with `gcloud run deploy`.
- **Keyless CI everywhere.** GitHub Actions auth uses WIF (`google-github-actions/auth@v2`), never SA keys. `ADMIN_PROJECT_NUMBER` (the shared admin project's number) builds the provider path; the SA emails need the admin project ID.
- **Separate SAs:** a runtime SA per service with least-privilege roles (`cloudsql.client`, `storage.objectAdmin`, `aiplatform.user`, …), and a CI SA (`<app>-ci`) with `artifactregistry.writer`, `run.developer`, `iam.serviceAccountUser` plus its own WIF binding.
- **Secrets:** generated secrets (DB URLs) go Terraform → Secret Manager → Cloud Run `secret_env_vars`. Third-party API keys are **never** in `terraform.tfvars`. Pass them as `TF_VAR_<name>` (GitHub secret in CI, exported locally).
- **Dormant features:** gate optional modules on a variable (`count = var.domain_name != "" ? 1 : 0`) so code can merge before an external prerequisite exists.
- **Cross-env reads:** shared resources (e.g., the apex DNS zone) live in prod. Staging reads them via `data "terraform_remote_state" "prod"` wrapped in `try(..., null)` so first applies don't break.
- **Resources GCP auto-creates** (for example the Cloud DNS zone made by Cloud Domains registration): adopt them with an `import {}` block instead of letting Terraform 409 on create.

### CI/CD

- `.github/workflows/terraform.yml`: `dorny/paths-filter` → env matrix (changes to `modules/**` hit both envs), then `plan -no-color` on PR posted as a PR comment and `apply -auto-approve` on push to `main`. Permissions: `id-token: write`, `pull-requests: write`. In a monorepo, trigger only on `infra/**`.
- `.github/workflows/ci.yml`:
  - `concurrency` with `cancel-in-progress`.
  - Rust job: `dtolnay/rust-toolchain@stable` + `Swatinem/rust-cache@v2`, running the fmt/clippy/test green check with a Postgres service container and fake-gcs-server when needed.
  - Frontend job: `npm ci && next build`.
- `.github/workflows/deploy.yml`: on push to `main`, build → push to Artifact Registry with the `main-<sha7>` tag → `gcloud run deploy` → curl `/health`.

### Observability and product analytics

Reference implementation: `tarikeshaq/learnit`, in ADRs 0008 and 0009 and
`docs/analytics.md`.

- **Ops alerting first, from day one:** the `monitoring` module.
  - Uptime checks on both the `run.app` and the custom-domain URLs: if only
    the custom one fails, it's DNS or certs.
  - Alerts on 5xx ratio, p95 latency, Cloud SQL CPU, disk and connections,
    and queue depth.
  - **Log-based alerts for failures the app swallows on purpose**, like
    best-effort LLM calls.
  - JSON logs (`severity`, `message`) so Error Reporting groups exceptions.
- **Product analytics are first-party events, not a third-party script.**
  - The backend calls `track(event, …)` behind a sink trait: Pub/Sub in
    cloud, the Pub/Sub emulator in docker compose locally, a fake in tests.
    It's fire-and-forget and never fails a request.
  - The browser posts its few UI-only events to `POST /api/events`, never to
    a vendor.
  - **An event catalogue in the repo is the allowlist**: unknown events and
    props are dropped in code. Only ids, enums and counts, never content.
  - `user_id` comes from the server; signed-out visitors get a per-visit
    `sessionStorage` id (`X-Anon-Id`). No cookies, so no consent banner. A
    persistent cross-visit id would need consent.
- **Storage:** Pub/Sub → a **BigQuery subscription** (no consumer code) →
  `analytics.events`.
  - Partitioned by day, clustered by event and user, 13-month expiry, plus a
    dead-letter topic.
  - Send `occurred_at` as RFC 3339 and `props` as a JSON string.
- **App data joins through a BigQuery → Cloud SQL connection**, as a
  read-only user that only sees an `analytics` schema of safe-column views.
  The app migrates those views and grants the role at startup.
- **Funnels and retention are SQL views in the repo**, Terraform-managed and
  dry-run in CI or locally. A rerunnable `INSERT … SELECT FROM
  EXTERNAL_QUERY` backfill with a cutoff covers history from before
  instrumentation.
- **Dashboards are Grafana as code:**
  - Grafana on Cloud Run, min 0. Its state is a separate, connection-capped
    DB on the app's Cloud SQL instance.
  - A custom image with the BigQuery plugin baked in.
  - The plugin uses `authenticationType = "gce"` as a dedicated SA with read
    on the analytics dataset only. No keys.
  - Google OAuth with sign-up off: only Terraform-provisioned users can log in.
  - A separate `infra/grafana/` root (grafana provider) manages data sources,
    users and dashboard JSON files, planned and applied in Terraform CI.
  - Queries reference `analytics.v_*` without a project, so a dashboard
    `datasource` variable can switch environments.
- **Account deletion:** a nightly BigQuery scheduled query purges a deleted
  user's events.
- Not Looker Studio: it has no API or Terraform for building reports.

### Project documentation

Each app's **`docs/` directory is its canonical documentation**: an mdBook
(with `mdbook-mermaid`), published privately at `docs.<domain>`. The
reference is learnit's `docs/` and ADR 0010.

- Navigation lives in `docs/SUMMARY.md`, with `create-missing = false` so a dangling entry fails the build. Existing topic docs and ADRs are pages in place.
- `scripts/docs serve|build` downloads pinned binaries. CI builds the book on PRs.
- Hosting: one image (the mdBook build stage plus `oauth2-proxy` with a `file://` upstream).
  - The allowed-emails file is baked in.
  - Runs on Cloud Run with 512Mi (the minimum for 1 CPU unthrottled), min 0, and a role-less SA.
  - `/ping` is the probe.
  - It needs its own OAuth client (redirect `https://docs.<domain>/oauth2/callback`).
- `docs.yml` builds and deploys on merge. It skips while the service lacks the OAuth client id or secret.
- **Update the page that describes a change in the same PR.** `CLAUDE.md`/`AGENTS.md` stay a short briefing that links into `docs/`.

### Paid acquisition (ads) without browser trackers

Reference implementation: `tarikeshaq/learnit`, ADR 0012 and
`docs/analytics/ad-measurement.md`.

- **Capture per visit:**
  - `utm_*` and click IDs (`gclid`/`gbraid`/`wbraid`/`fbclid`) live in
    `sessionStorage` and are sent with the signup, first touch, stored as-is.
  - Never fail a signup over bad tags.
- **Region from the IP, server-side:**
  - MaxMind GeoLite2 City in a GCS bucket, refreshed weekly by a workflow
    (the licence requires a current copy and attribution).
  - Store country/state/DMA, never the IP.
- **Server-side conversions only, no pixels:**
  - **Meta Conversions API:** hashed email, `fbc`, `client_user_agent`, a
    stable `event_id`.
  - **Google: the Data Manager API** (`datamanager.googleapis.com/v1/events:ingest`),
    not `ConversionUploadService.UploadClickConversions`, which is closed to
    new integrations.
  - Queue one row per signup and platform; retry hourly; expire per platform
    (Meta 7 days).
- **Opt-out:** a calm "Your privacy choices" link and toggle, an email
  opt-out, and honouring Global Privacy Control (`Sec-GPC`). Avoid "sell my
  data" wording; it costs signups and we don't sell.
- **Outcome feed:** a scheduled BigQuery query materializes counts-only
  results into a dedicated dataset, readable by the one consumer's SA.
- **Carry acquisition onto the account at sign-up**, so activation and
  retention can be cut by campaign later.
- **Keyless Google Ads:** add the runtime SA as a user on the ad account.
  - API access is approved per Cloud project: Cloud Console → Google Ads API
    overview → Explorer → Basic, after brand verification. Not the
    App-conversion form.
  - Enable `googleads` and `datamanager` as standalone `google_project_service`
    resources.
- **Pick the ad-account currency before creating accounts.** It's permanent
  on Google Ads (and Meta), and cross-platform budget comparisons need one
  currency.

### GCP gotchas I've already paid for

- **Cloud Run domain mappings** 403 ("Caller is not authorized to administer the domain") unless the Terraform SA is a verified **Owner** of the domain in Google Search Console. This is a manual step per domain.
- **`--cpu-boost` is per-revision.** Every `gcloud run deploy` must pass it or the new revision silently drops it. The same applies to any revision-level flag Terraform set but CI redeploys over.
- **Cloud Tasks calling back into the same Cloud Run service** needs three grants: `cloudtasks.enqueuer` on the runtime SA; `iam.serviceAccountTokenCreator` for the Cloud Tasks service agent *on* the runtime SA; and `iam.serviceAccountUser` for the runtime SA **on itself** (checked at enqueue time, otherwise `CreateTask` 403s).
- **Google service agents are created lazily.** Granting a role to
  `service-<n>@gcp-sa-{cloudscheduler,cloudtasks,pubsub,…}` on a fresh project
  fails with "does not exist" until the API has provisioned it. Add
  `google_project_service_identity` (google-beta) and `depends_on` it, or skip
  the grant: Cloud Scheduler OIDC needs none on projects created after
  2019-03.
- **Grafana on Cloud SQL sockets:** Grafana runs `GF_DATABASE_HOST` through
  `net.SplitHostPort`, so `/cloudsql/p:r:i` fails ("too many colons"). Use
  `[/cloudsql/p:r:i]:5432`.
- Once Terraform sets any field in a Cloud Run `resources` block it owns all
  of them, so restate `startup_cpu_boost = true` or every apply turns it off.
- Cloud Run rejects less than **512Mi** memory with 1 CPU always allocated.
- A new log-based metric and an alert policy on it in the same apply can fail
  with "Cannot find metric(s)…". The metric takes up to 10 minutes to appear,
  so re-run the apply.
- Log-based alerts that match two words (e.g. `[jobs]` + `failed`) also match
  benign summaries like `'failed': 0`. Add a `severity>=ERROR` floor.
- Test external API integrations with a `validateOnly` / test-event call
  against the real service before calling them done. Unit tests against
  fakes can't catch a wrong endpoint or a deprecated API.
- The `*.run.app` URL isn't known until after creation. Use the custom domain for OIDC audiences and CORS to avoid chicken-and-egg problems.
- Cost defaults for staging/research: Cloud SQL `db-f1-micro` (zonal), Cloud Run `min_instances = 0`. Call out anything that adds meaningful idle cost (GKE control plane, HA Cloud SQL, min instances > 0) before adding it.
