#!/usr/bin/env bash
#
# Delete everything this project created in GCP. Storage is the only thing
# that accrues charges while idle, so this is the off switch.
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


red "This will PERMANENTLY delete, in project $GCP_PROJECT_ID:"
echo "  datasets : $BQ_RAW_DATASET, $BQ_STAGING_DATASET, $BQ_MARTS_DATASET (and every table in them)"
echo "  service accounts: $SA_EMAIL, $METABASE_EMAIL"
echo
echo "Tables in those datasets right now - check none of them belong to something else:"
for ds in "$BQ_RAW_DATASET" "$BQ_STAGING_DATASET" "$BQ_MARTS_DATASET"; do
  echo "  [$ds]"
  bq ls --max_results=1000 "${GCP_PROJECT_ID}:${ds}" 2>/dev/null | sed 's/^/  /' || echo "    (does not exist)"
done
echo
read -r -p "Type the project id to confirm: " CONFIRM
[[ "$CONFIRM" == "$GCP_PROJECT_ID" ]] || { echo "aborted"; exit 1; }

for ds in "$BQ_RAW_DATASET" "$BQ_STAGING_DATASET" "$BQ_MARTS_DATASET"; do
  bq rm -r -f --dataset "${GCP_PROJECT_ID}:${ds}" 2>/dev/null && echo "deleted $ds" || echo "$ds not present"
done
for email in "$SA_EMAIL" "$METABASE_EMAIL"; do
  gcloud iam service-accounts delete "$email" --quiet 2>/dev/null \
    && echo "deleted $email" || echo "$email not present"
done
# The keys stopped working with the accounts. Left here, setup would reuse them.
rm -f "$ROOT/secrets/sa.json" "$ROOT/secrets/metabase-sa.json"
green "torn down. Storage charges stop accruing now."
