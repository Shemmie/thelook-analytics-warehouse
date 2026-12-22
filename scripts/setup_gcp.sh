#!/usr/bin/env bash
#
# Create the BigQuery datasets, the pipeline service account and its grants.
#
# Idempotent: safe to re-run. Creates nothing that costs money on its own -
# empty datasets and a service account are free; you are billed for stored
# bytes and scanned bytes, neither of which this script produces.
#
#   ./scripts/setup_gcp.sh              # datasets + service account, no key
#   ./scripts/setup_gcp.sh --with-key   # also mint secrets/sa.json
#
set -euo pipefail

# --- shared preamble ------------------------------------------------------
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "$ROOT/.env" ]]; then
  set -a; # shellcheck disable=SC1091
  source "$ROOT/.env"; set +a
else
  echo "ERROR: $ROOT/.env not found. Run: cp .env.example .env  (then edit it)" >&2
  exit 1
fi

: "${GCP_PROJECT_ID:?GCP_PROJECT_ID is not set in .env}"
BQ_LOCATION="${BQ_LOCATION:-US}"
BQ_RAW_DATASET="${BQ_RAW_DATASET:-raw_thelook}"
BQ_STAGING_DATASET="${BQ_STAGING_DATASET:-staging}"
BQ_MARTS_DATASET="${BQ_MARTS_DATASET:-marts}"
SERVICE_ACCOUNT_NAME="${SERVICE_ACCOUNT_NAME:-dataeng-sa}"
SA_EMAIL="${SERVICE_ACCOUNT_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"

green() { printf "\033[32m%s\033[0m\n" "$*"; }
red()   { printf "\033[31m%s\033[0m\n" "$*"; }
yellow(){ printf "\033[33m%s\033[0m\n" "$*"; }
need()  { command -v "$1" >/dev/null 2>&1 || { red "missing required command: $1"; exit 1; }; }


WITH_KEY=0
[[ "${1:-}" == "--with-key" ]] && WITH_KEY=1

need gcloud
need bq

echo "project   : $GCP_PROJECT_ID"
echo "location  : $BQ_LOCATION"
echo "datasets  : $BQ_RAW_DATASET, $BQ_STAGING_DATASET, $BQ_MARTS_DATASET"
echo "service ac: $SA_EMAIL"
echo

if [[ "$BQ_LOCATION" != "US" ]]; then
  red "BQ_LOCATION must be US - bigquery-public-data.thelook_ecommerce is a US"
  red "multi-region dataset and BigQuery cannot query across locations."
  exit 1
fi

gcloud config set project "$GCP_PROJECT_ID" >/dev/null
green "==> enabling APIs (no charge)"
gcloud services enable bigquery.googleapis.com bigquerystorage.googleapis.com --quiet

green "==> creating datasets in $BQ_LOCATION"
mk_dataset() {
  local name="$1" desc="$2"
  if bq --project_id="$GCP_PROJECT_ID" show --dataset "${GCP_PROJECT_ID}:${name}" >/dev/null 2>&1; then
    local loc
    loc="$(bq --format=prettyjson show --dataset "${GCP_PROJECT_ID}:${name}" | python3 -c 'import json,sys;print(json.load(sys.stdin)["location"])')"
    if [[ "$loc" != "$BQ_LOCATION" ]]; then
      red "  $name exists in $loc, not $BQ_LOCATION. A dataset location cannot be"
      red "  changed - drop it (scripts/teardown_gcp.sh) and re-run this script."
      exit 1
    fi
    echo "  $name already exists in $loc"
  else
    bq --location="$BQ_LOCATION" mk --dataset --description "$desc" "${GCP_PROJECT_ID}:${name}"
    echo "  created $name"
  fi
}
mk_dataset "$BQ_RAW_DATASET"     "Bronze: byte-for-byte copies of bigquery-public-data.thelook_ecommerce"
mk_dataset "$BQ_STAGING_DATASET" "Silver: cleaned, typed, deduplicated views (dbt staging models)"
mk_dataset "$BQ_MARTS_DATASET"   "Gold: dimensional model and BI aggregates (dbt marts)"

green "==> creating service account"
if gcloud iam service-accounts describe "$SA_EMAIL" >/dev/null 2>&1; then
  echo "  $SA_EMAIL already exists"
else
  gcloud iam service-accounts create "$SERVICE_ACCOUNT_NAME" \
    --display-name "Transaction analytics pipeline" \
    --description "Runs ingestion and dbt. Read/write on this project's datasets only." --quiet
  echo "  created $SA_EMAIL"
fi

green "==> granting roles"
# Project level: may start query jobs. Deliberately NOT bigquery.admin or
# dataEditor at project level - data access is granted per dataset below.
# A service account created a moment ago can take a few seconds to be visible
# to IAM, so the grant is retried.
for attempt in 1 2 3 4 5; do
  gcloud projects add-iam-policy-binding "$GCP_PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="roles/bigquery.jobUser" \
    --condition=None --quiet >/dev/null && break
  [[ "$attempt" == 5 ]] && { red "  could not grant the role"; exit 1; }
  echo "  service account not ready yet, retrying..."; sleep 5
done
echo "  roles/bigquery.jobUser on the project"

# Dataset level, via SQL DCL - the only reliable CLI path for dataset grants.
for ds in "$BQ_RAW_DATASET" "$BQ_STAGING_DATASET" "$BQ_MARTS_DATASET"; do
  bq query --use_legacy_sql=false --quiet --nouse_cache \
    "GRANT \`roles/bigquery.dataEditor\` ON SCHEMA \`${GCP_PROJECT_ID}.${ds}\` TO \"serviceAccount:${SA_EMAIL}\"" >/dev/null
  echo "  roles/bigquery.dataEditor on $ds"
done

if [[ "$WITH_KEY" == "1" ]]; then
  green "==> minting a service account key"
  if [[ -f "$ROOT/secrets/sa.json" ]]; then
    yellow "  secrets/sa.json already exists - leaving it alone"
  else
    gcloud iam service-accounts keys create "$ROOT/secrets/sa.json" \
      --iam-account "$SA_EMAIL" --quiet
    chmod 600 "$ROOT/secrets/sa.json"
    echo "  wrote secrets/sa.json (gitignored, chmod 600)"
  fi
else
  yellow "==> no key minted. Local development uses Application Default Credentials:"
  yellow "      gcloud auth application-default login"
  yellow "    Re-run with --with-key when Metabase or CI needs one (milestones 5 and 7)."
fi

echo
green "done. Next: ./scripts/verify_setup.sh"
echo
yellow "Two cost guardrails still have to be set in the console:"
yellow "  1. BigQuery custom quota: 'Query usage per day' -> 20 GiB"
yellow "  2. Billing budget with an alert at \$1"
