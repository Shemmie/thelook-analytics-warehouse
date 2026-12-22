#!/usr/bin/env bash
#
# Milestone 1 acceptance test. Read-only: creates nothing, deletes nothing,
# and the single BigQuery query it runs is a dry run, which is free.
#
set -uo pipefail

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


PASS=0; FAIL=0
ok()   { green "  PASS  $*"; PASS=$((PASS+1)); }
bad()  { red   "  FAIL  $*"; FAIL=$((FAIL+1)); }

echo "Verifying milestone 1 for project: $GCP_PROJECT_ID"
echo

echo "[1] toolchain"
for c in gcloud bq git python3; do
  command -v "$c" >/dev/null 2>&1 && ok "$c on PATH" || bad "$c not found"
done

echo
echo "[2] credentials"
ACTIVE="$(gcloud auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null | head -1)"
[[ -n "$ACTIVE" ]] && ok "gcloud authenticated as $ACTIVE" || bad "no active gcloud account (gcloud auth login)"
if [[ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]]; then
  [[ -f "$GOOGLE_APPLICATION_CREDENTIALS" ]] \
    && ok "key file present at GOOGLE_APPLICATION_CREDENTIALS" \
    || bad "GOOGLE_APPLICATION_CREDENTIALS points at a missing file"
else
  if gcloud auth application-default print-access-token >/dev/null 2>&1; then
    ok "application default credentials present"
  else
    bad "no ADC - run: gcloud auth application-default login"
  fi
fi

echo
echo "[3] datasets"
for ds in "$BQ_RAW_DATASET" "$BQ_STAGING_DATASET" "$BQ_MARTS_DATASET"; do
  if META="$(bq --format=prettyjson show --dataset "${GCP_PROJECT_ID}:${ds}" 2>/dev/null)"; then
    LOC="$(printf '%s' "$META" | python3 -c 'import json,sys;print(json.load(sys.stdin)["location"])')"
    [[ "$LOC" == "US" ]] && ok "$ds exists in US" || bad "$ds is in $LOC, must be US"
  else
    bad "$ds does not exist (run ./scripts/setup_gcp.sh)"
  fi
done

echo
echo "[4] service account"
if gcloud iam service-accounts describe "$SA_EMAIL" >/dev/null 2>&1; then
  ok "$SA_EMAIL exists"
  if gcloud projects get-iam-policy "$GCP_PROJECT_ID" --flatten="bindings[].members" \
      --format='value(bindings.role)' --filter="bindings.members:${SA_EMAIL}" 2>/dev/null \
      | grep -q "roles/bigquery.jobUser"; then
    ok "has roles/bigquery.jobUser"
  else
    bad "missing roles/bigquery.jobUser"
  fi
else
  bad "$SA_EMAIL does not exist (run ./scripts/setup_gcp.sh)"
fi

echo
echo "[5] can reach the public source dataset (dry run - free, scans nothing)"
DRY="$(bq query --use_legacy_sql=false --dry_run --format=json \
  "SELECT COUNT(*) FROM \`bigquery-public-data.thelook_ecommerce.orders\`" 2>&1)"
if printf '%s' "$DRY" | grep -q "totalBytesProcessed"; then
  BYTES="$(printf '%s' "$DRY" | python3 -c 'import json,sys;print(json.load(sys.stdin)["statistics"]["totalBytesProcessed"])' 2>/dev/null || echo 0)"
  ok "cross-project read works (that query would scan ${BYTES} bytes)"
else
  bad "cannot dry-run against bigquery-public-data - $(printf '%s' "$DRY" | head -2 | tr '\n' ' ')"
fi

echo
echo "[6] secrets are not committable"
if git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  ok "git repository initialised"
  git -C "$ROOT" check-ignore -q .env && ok ".env is gitignored" || bad ".env is NOT gitignored"
  TRACKED="$(git -C "$ROOT" ls-files | grep -iE 'sa\.json|(^|/)\.env$' || true)
$(git -C "$ROOT" ls-files secrets/ | grep -v '^secrets/.gitkeep$' || true)"
  TRACKED="$(printf '%s' "$TRACKED" | tr -d '[:space:]')"
  [[ -z "$TRACKED" ]] && ok "no secret files tracked by git" || bad "tracked secrets: $TRACKED"
  if [[ -f "$ROOT/secrets/sa.json" ]]; then
    git -C "$ROOT" check-ignore -q secrets/sa.json \
      && ok "secrets/sa.json is gitignored" || bad "secrets/sa.json is NOT gitignored"
  fi
else
  bad "not a git repository (run: git init)"
fi

echo
echo "[7] python config"
PY="$ROOT/.venv/bin/python"; [[ -x "$PY" ]] || PY=python3
if (cd "$ROOT" && "$PY" -c "
from python.utils.config import load_settings
s = load_settings()
print('    project', s.project_id, '| location', s.location, '| cap', s.max_bytes_billed, 'bytes')
" 2>/dev/null); then
  ok "python/utils/config.py loads .env cleanly"
else
  bad "config failed to load (run make setup first, then check .env)"
fi

echo
if [[ "$FAIL" -eq 0 ]]; then
  green "=============================================="
  green " milestone 1 verified: $PASS checks passed"
  green "=============================================="
else
  red "=============================================="
  red " $FAIL check(s) failed, $PASS passed"
  red "=============================================="
  exit 1
fi
