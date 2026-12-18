#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# One-time bootstrap for the shared personal admin project (ADR 0004).
#
# Creates personal-admin-<suffix>: the project that holds every app's
# Terraform state bucket and Terraform service accounts, plus one GitHub
# Workload Identity Federation pool for all of my repos. It is not managed by
# Terraform. Each app's own infra/bootstrap/bootstrap.sh adds that app's
# bucket, service accounts and repo bindings here.
#
# Idempotent: every resource is describe || create. It creates cloud
# resources: run it only on purpose.
#
#   ADMIN_SUFFIX=xxxxxx BILLING_ACCOUNT=XXXXXX-XXXXXX-XXXXXX gcp/admin-bootstrap.sh
# =============================================================================

# Choose once with `openssl rand -hex 3`.
ADMIN_SUFFIX="${ADMIN_SUFFIX:?set ADMIN_SUFFIX (6 hex chars, from: openssl rand -hex 3)}"
# Find it with `gcloud billing accounts list`; don't guess.
BILLING_ACCOUNT="${BILLING_ACCOUNT:?set BILLING_ACCOUNT (gcloud billing accounts list)}"

# Only repos owned by this GitHub account can use the pool at all. The numeric
# id (gh api users/<login> --jq .id) survives a rename, so a new account that
# takes the old login cannot match.
GITHUB_OWNER="tarikeshaq"
GITHUB_OWNER_ID="5303520"

ADMIN_PROJECT="personal-admin-${ADMIN_SUFFIX}"
WIF_POOL="github-pool"
WIF_PROVIDER="github-provider"

# repository_ref ("<owner>/<repo>/<git ref>") is what main-only bindings match;
# repository is what whole-repo (PR plan) bindings match.
WIF_ATTRIBUTE_MAPPING="google.subject=assertion.sub,attribute.actor=assertion.actor,attribute.repository=assertion.repository,attribute.repository_owner_id=assertion.repository_owner_id,attribute.ref=assertion.ref,attribute.repository_ref=assertion.repository + '/' + assertion.ref"
WIF_ATTRIBUTE_CONDITION="assertion.repository_owner_id=='${GITHUB_OWNER_ID}'"

log() { echo "==> $*"; }

if ! [[ "$ADMIN_SUFFIX" =~ ^[0-9a-f]{6}$ ]]; then
  echo "ERROR: ADMIN_SUFFIX must be 6 lowercase hex characters" >&2
  exit 1
fi

# --- Step 1: project and billing ---
if gcloud projects describe "$ADMIN_PROJECT" &>/dev/null; then
  log "Project $ADMIN_PROJECT already exists"
else
  log "Creating project $ADMIN_PROJECT"
  gcloud projects create "$ADMIN_PROJECT" --name="Personal admin" || {
    echo "ERROR: project ID '$ADMIN_PROJECT' may be taken globally; pick another suffix." >&2
    exit 1
  }
fi

log "Linking billing account to $ADMIN_PROJECT"
gcloud billing projects link "$ADMIN_PROJECT" --billing-account="$BILLING_ACCOUNT" >/dev/null

# --- Step 2: APIs ---
# The app Terraform SAs live here, so APIs that bill calls to the caller's
# project (Resource Manager, Service Usage, Billing, IAM) must be on here too.
log "Enabling APIs on $ADMIN_PROJECT..."
gcloud services enable \
  cloudresourcemanager.googleapis.com \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com \
  storage.googleapis.com \
  cloudbilling.googleapis.com \
  serviceusage.googleapis.com \
  --project="$ADMIN_PROJECT"

# --- Step 3: deletion lien ---
# Deleting this project would take every app's state and CI identity with it.
# The lien makes `gcloud projects delete` fail until it is removed on purpose.
LIEN_REASON="Holds Terraform state and CI identities for every app"
if gcloud alpha resource-manager liens list --project="$ADMIN_PROJECT" \
  --format="value(reason)" | grep -xF "$LIEN_REASON" >/dev/null; then
  log "Deletion lien already present"
else
  log "Adding a deletion lien to $ADMIN_PROJECT"
  gcloud alpha resource-manager liens create \
    --project="$ADMIN_PROJECT" \
    --restrictions="resourcemanager.projects.delete" \
    --reason="$LIEN_REASON" \
    --origin="admin-bootstrap" >/dev/null
fi

# --- Step 4: Workload Identity Federation ---
if gcloud iam workload-identity-pools describe "$WIF_POOL" \
  --project="$ADMIN_PROJECT" --location="global" &>/dev/null; then
  log "Pool $WIF_POOL already exists"
else
  log "Creating Workload Identity pool $WIF_POOL"
  gcloud iam workload-identity-pools create "$WIF_POOL" \
    --project="$ADMIN_PROJECT" \
    --location="global" \
    --display-name="GitHub Actions"
fi

if gcloud iam workload-identity-pools providers describe "$WIF_PROVIDER" \
  --project="$ADMIN_PROJECT" --location="global" \
  --workload-identity-pool="$WIF_POOL" &>/dev/null; then
  log "Provider $WIF_PROVIDER already exists"
else
  log "Creating OIDC provider $WIF_PROVIDER"
  gcloud iam workload-identity-pools providers create-oidc "$WIF_PROVIDER" \
    --project="$ADMIN_PROJECT" \
    --location="global" \
    --workload-identity-pool="$WIF_POOL" \
    --display-name="GitHub (${GITHUB_OWNER})" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="$WIF_ATTRIBUTE_MAPPING" \
    --attribute-condition="$WIF_ATTRIBUTE_CONDITION"
fi

# Re-assert mapping and condition on every run (create-oidc only sets them
# for a new provider).
log "Setting the provider's attribute mapping and condition..."
gcloud iam workload-identity-pools providers update-oidc "$WIF_PROVIDER" \
  --project="$ADMIN_PROJECT" \
  --location="global" \
  --workload-identity-pool="$WIF_POOL" \
  --attribute-mapping="$WIF_ATTRIBUTE_MAPPING" \
  --attribute-condition="$WIF_ATTRIBUTE_CONDITION" >/dev/null

ADMIN_PROJECT_NUMBER=$(gcloud projects describe "$ADMIN_PROJECT" --format="value(projectNumber)")

cat <<EOF

=============================================
Admin bootstrap complete
=============================================
Admin project:         $ADMIN_PROJECT
Admin project number:  $ADMIN_PROJECT_NUMBER
WIF provider:          projects/$ADMIN_PROJECT_NUMBER/locations/global/workloadIdentityPools/$WIF_POOL/providers/$WIF_PROVIDER

No repo can use the pool yet: each app's bootstrap binds its own service
accounts to its own repo. Give each app repo the secret
ADMIN_PROJECT_NUMBER=$ADMIN_PROJECT_NUMBER.
EOF
