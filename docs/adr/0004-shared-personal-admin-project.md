# 0004. One shared admin project for all GCP apps

- Status: Accepted
- Date: 2026-12-18

## Context
Every app used to get its own `<app>-admin-<sfx>` project holding its Terraform state bucket, Terraform service account and GitHub Workload Identity Federation (WIF) pool. Each new app repeated the same bootstrap and spent one more project from a personal account's small project quota. There is no GCP organization above my projects (a personal Google account has none), so there are no folders or org policies to share setup through.

## Decision
We will keep all Terraform state, Terraform service accounts and GitHub CI identity in one project, `personal-admin-<sfx>`, created once by `gcp/admin-bootstrap.sh`:
- One WIF pool and provider, admitting only repos owned by my GitHub account, matched on the numeric `repository_owner_id` so a rename can't hand the pool to someone else.
- Per app, created by that app's `infra/bootstrap/bootstrap.sh`: its own state bucket and its own two SAs. `tf-<app>` is Owner on that app's projects only, `objectAdmin` on its bucket only, and bound to `main` of its repo only. `tf-<app>-plan` is read-only, for PR plans.
- A deletion lien on the admin project.
- Apps outside this pattern (learnit, variable) migrate their state in later.

## Alternatives considered
- **An admin project per app (the previous pattern).** Isolation is strong, but every app repeats the pool setup and uses up an extra project.
- **One Terraform SA, Owner on every project.** This is the simplest option, but any repo's CI or mistake could change every app.
- **One shared state bucket with a prefix per app.** Per-prefix access needs IAM conditions, which are harder to get right than one bucket per app.
- **A GCP organization through Cloud Identity Free.** It would add folders and org policies, but needs a domain and adds administration I don't need yet.

## Consequences
- A new app needs only its own bootstrap script, not a new admin project.
- The admin project is a single point of failure: losing it breaks CI and state for every app. The lien and bucket versioning guard against accidents.
- App SAs live outside their app's projects, so APIs that bill the caller's project (Resource Manager, Service Usage, Billing, IAM) must stay enabled on the admin project.
- Each app's deploy SA uses the admin project's number in its WIF member, and each app repo needs the `ADMIN_PROJECT_NUMBER` and `ADMIN_PROJECT_ID` secrets.
