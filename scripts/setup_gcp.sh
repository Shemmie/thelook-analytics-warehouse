#!/usr/bin/env bash
#
# Create the BigQuery datasets, the service accounts and their grants.
#
# Idempotent: safe to re-run. Creates nothing that costs money on its own -
# empty datasets and service accounts are free; you are billed for stored
# bytes and scanned bytes, neither of which this script produces.
#
#   ./scripts/setup_gcp.sh              # datasets + service accounts
#   ./scripts/setup_gcp.sh --with-key   # also create the key files in secrets/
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
METABASE_ACCOUNT_NAME="metabase-sa"
METABASE_EMAIL="${METABASE_ACCOUNT_NAME}@${GCP_PROJECT_ID}.iam.gserviceaccount.com"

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
echo "accounts  : $SA_EMAIL"
echo "            $METABASE_EMAIL"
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
mk_dataset "$BQ_STAGING_DATASET" "Silver: cleaned, typed views (dbt staging models)"
mk_dataset "$BQ_MARTS_DATASET"   "Gold: dimensional model and BI aggregates (dbt marts)"

create_account() {
  local name="$1" display="$2" email="$1@${GCP_PROJECT_ID}.iam.gserviceaccount.com"
  if gcloud iam service-accounts describe "$email" >/dev/null 2>&1; then
    echo "  $email already exists"
  else
    gcloud iam service-accounts create "$name" --display-name "$display" --quiet
    echo "  created $email"
  fi
  # Project level: may start query jobs, and nothing else. Data access is
  # granted per dataset below. A service account created a moment ago can take
  # a few seconds to be visible to IAM, so the grant is retried.
  local attempt
  for attempt in 1 2 3 4 5; do
    gcloud projects add-iam-policy-binding "$GCP_PROJECT_ID" \
      --member="serviceAccount:${email}" \
      --role="roles/bigquery.jobUser" \
      --condition=None --quiet >/dev/null && break
    [[ "$attempt" == 5 ]] && { red "  could not grant the role"; exit 1; }
    echo "  service account not ready yet, retrying..."; sleep 5
  done
  echo "  roles/bigquery.jobUser on the project"
}

grant_on_dataset() {
  local role="$1" dataset="$2" email="$3"
  bq query --use_legacy_sql=false --quiet --nouse_cache \
    "GRANT \`${role}\` ON SCHEMA \`${GCP_PROJECT_ID}.${dataset}\` TO \"serviceAccount:${email}\"" >/dev/null
  echo "  $role on $dataset"
}

create_key() {
  local file="$ROOT/secrets/$1" email="$2"
  if [[ -f "$file" ]]; then
    yellow "  secrets/$1 already exists - leaving it alone"
  else
    gcloud iam service-accounts keys create "$file" --iam-account "$email" --quiet
    chmod 600 "$file"
    echo "  wrote secrets/$1 (gitignored)"
  fi
}

green "==> pipeline account: reads and writes this project's datasets"
create_account "$SERVICE_ACCOUNT_NAME" "thelook pipeline"
for ds in "$BQ_RAW_DATASET" "$BQ_STAGING_DATASET" "$BQ_MARTS_DATASET"; do
  grant_on_dataset roles/bigquery.dataEditor "$ds" "$SA_EMAIL"
done

green "==> Metabase account: reads the marts and nothing else"
create_account "$METABASE_ACCOUNT_NAME" "thelook Metabase"
grant_on_dataset roles/bigquery.dataViewer "$BQ_MARTS_DATASET" "$METABASE_EMAIL"

if [[ "$WITH_KEY" == "1" ]]; then
  green "==> creating key files"
  create_key sa.json "$SA_EMAIL"
  create_key metabase-sa.json "$METABASE_EMAIL"
else
  yellow "==> no key files created. On your own machine, sign in with:"
  yellow "      gcloud auth application-default login"
  yellow "    Airflow and Metabase need key files: make gcp-keys"
fi

echo
green "done. Next: ./scripts/verify_setup.sh"
echo
yellow "Two cost guardrails still have to be set in the console:"
yellow "  1. BigQuery custom quota: 'Query usage per day' -> 20 GiB"
yellow "  2. Billing budget with an alert at \$1"
