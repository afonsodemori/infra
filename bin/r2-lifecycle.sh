#!/bin/bash

# Expire the PostgreSQL backups in R2 (bucket "backup", prefix "postgres/")
# before they reach PG_BACKUP_RETENTION_DAYS days old.
# The rule is per bucket, not per server: run it by hand from one server.
# Safe to rerun: it replaces its own rule and leaves the bucket's others alone.

set -Eeuo pipefail
cd "$(dirname "$0")/.."
source .env

log() { echo "🤖 $*"; }
die() {
  echo "🤖 ERROR: $*" >&2
  exit 1
}

bucket="backup"
prefix="postgres/"
rule="postgres-retention"
retention_days="${PG_BACKUP_RETENTION_DAYS:?}"

# Retention is promised on the terms page: whole days, 2 to 30
if ! [[ ${retention_days} =~ ^[0-9]+$ ]] || ((retention_days < 2 || retention_days > 30)); then
  die "PG_BACKUP_RETENTION_DAYS must be a whole number from 2 to 30 (got '${retention_days}')."
fi

# Same lookup as postgres-backup.sh: wrangler comes from nvm's default node
if ! command -v wrangler >/dev/null 2>&1; then
  export NVM_DIR="${NVM_DIR:-${HOME}/.nvm}"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # nvm.sh isn't compatible with `set -eu`
    set +eu
    source "${NVM_DIR}/nvm.sh"
    set -eu
  fi
fi
command -v wrangler >/dev/null 2>&1 || die "wrangler not found. Run bin/setup-host.sh."

# R2 deletes expired objects up to a day late, hence one day of margin
expire_days=$((retention_days - 1))

if wrangler r2 bucket lifecycle list "${bucket}" | grep -qw "${rule}"; then
  log "Removing the current ${rule} rule..."
  wrangler r2 bucket lifecycle remove "${bucket}" --name "${rule}"
fi

log "Adding ${rule}: expire ${bucket}/${prefix}* after ${expire_days} days..."
wrangler r2 bucket lifecycle add "${bucket}" "${rule}" "${prefix}" --expire-days "${expire_days}" --force

log "Lifecycle rules on ${bucket}:"
wrangler r2 bucket lifecycle list "${bucket}"
