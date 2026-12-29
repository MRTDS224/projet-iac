#!/usr/bin/env bash
# Étape 1 du TP4, une fois par groupe : crée l'identité GCP du pipeline (Workload Identity
# Federation + compte de service) et sa confiance envers GitHub Actions.
# Usage : bash scripts/creer-identite-pipeline.sh <groupe> <compte>/<depot> <bucket de l'état>
# Exemple : bash scripts/creer-identite-pipeline.sh g100 MRTDS224/IaC tfstate-g100-mon-projet
# On peut le relancer : il met à jour les ressources existantes.
set -euo pipefail

G="${1:?Usage : $0 <groupe> <compte>/<depot> <bucket>}"
REPO="${2:?Dépôt GitHub attendu, sous la forme compte/depot}"
BUCKET="${3:?Nom du bucket GCS attendu}"

PROJET="$(gcloud config get-value project)"
if [ -z "$PROJET" ]; then
  echo "Erreur : aucun projet GCP configuré. Lancez : gcloud config set project <ID_DU_PROJET>" >&2
  exit 1
fi
PROJET_NUM="$(gcloud projects describe "$PROJET" --format='value(projectNumber)')"

SA_NAME="pipeline-${G}"
SA_EMAIL="${SA_NAME}@${PROJET}.iam.gserviceaccount.com"
POOL="github-pool-${G}"
PROVIDER="github-provider"

# Depuis le 15 juillet 2026, GitHub désigne un nouveau dépôt par son nom et son numéro :
# repo:<compte>@<numéro>/<depot>@<numéro>. On lit les numéros sur GitHub (gh auth login avant).
# Dépôt créé avant cette date : le sujet reste sans numéros, remplacer la ligne suivante par P="$REPO".
P=$(gh api "repos/$REPO" --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"')

echo "== Activation des APIs IAM / STS"
gcloud services enable \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  sts.googleapis.com \
  cloudresourcemanager.googleapis.com \
  --project="$PROJET"

echo "== Compte de service : ${SA_EMAIL}"
if ! gcloud iam service-accounts describe "$SA_EMAIL" --project="$PROJET" > /dev/null 2>&1; then
  gcloud iam service-accounts create "$SA_NAME" \
    --project="$PROJET" \
    --display-name="Pipeline GitHub Actions (${G})"
fi

echo "== Droits IAM (Compute Engine + bucket d'état GCS)"
gcloud projects add-iam-policy-binding "$PROJET" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/compute.admin" \
  --condition=None \
  --quiet > /dev/null

gcloud projects add-iam-policy-binding "$PROJET" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/iam.serviceAccountUser" \
  --condition=None \
  --quiet > /dev/null

gcloud storage buckets add-iam-policy-binding "gs://${BUCKET}" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/storage.objectAdmin" \
  --quiet > /dev/null

echo "== Workload Identity Pool : ${POOL}"
if ! gcloud iam workload-identity-pools describe "$POOL" \
  --project="$PROJET" --location="global" > /dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$POOL" \
    --project="$PROJET" \
    --location="global" \
    --display-name="GitHub Actions (${G})"
fi

echo "== Provider OIDC GitHub : ${PROVIDER}"
if ! gcloud iam workload-identity-pools providers describe "$PROVIDER" \
  --project="$PROJET" --location="global" --workload-identity-pool="$POOL" > /dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "$PROVIDER" \
    --project="$PROJET" \
    --location="global" \
    --workload-identity-pool="$POOL" \
    --display-name="GitHub OIDC" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.repository_owner=assertion.repository_owner" \
    --attribute-condition="assertion.repository=='${REPO}'"
fi

echo "== Confiance OIDC pour les 4 contextes du pipeline"
for S in pull_request ref:refs/heads/main environment:dev environment:prod; do
  gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" \
    --project="$PROJET" \
    --role="roles/iam.workloadIdentityUser" \
    --member="principal://iam.googleapis.com/projects/${PROJET_NUM}/locations/global/workloadIdentityPools/${POOL}/subject/repo:${P}:${S}" \
    --quiet > /dev/null
done

WIF_PROVIDER="projects/${PROJET_NUM}/locations/global/workloadIdentityPools/${POOL}/providers/${PROVIDER}"

echo
echo "Identité créée. Valeurs à mettre dans les variables du dépôt GitHub :"
echo "  GCP_WORKLOAD_IDENTITY_PROVIDER = ${WIF_PROVIDER}"
echo "  GCP_SERVICE_ACCOUNT            = ${SA_EMAIL}"
echo "  GCP_PROJECT_ID                 = ${PROJET}"
