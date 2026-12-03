#!/bin/bash

# Expire the PostgreSQL backups in R2 (bucket "backup", prefix "postgres/")
# before they reach PG_BACKUP_RETENTION_DAYS days old.
# The rule is per bucket, not per server: run it by hand from one server.
# Safe to rerun: it replaces its own rule and leaves the bucket's others alone.

# shellcheck source=lib/common.sh
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"

bucket="backup"
prefix="postgres/"
rule="postgres-retention"
retention_days="$(require_days PG_BACKUP_RETENTION_DAYS)"

load_wrangler
command -v wrangler >/dev/null 2>&1 || die "wrangler not found. Run bin/setup-host.sh."

# R2 deletes expired objects up to a day late, hence one day of margin
expire_days=$((retention_days - 1))

# Not piped into grep -q: with pipefail, grep exiting early can fail the pipeline
rules="$(wrangler r2 bucket lifecycle list "${bucket}")"
if grep -qw "${rule}" <<<"${rules}"; then
  log "Removing the current ${rule} rule..."
  wrangler r2 bucket lifecycle remove "${bucket}" --name "${rule}"
fi

log "Adding ${rule}: expire ${bucket}/${prefix}* after ${expire_days} days..."
wrangler r2 bucket lifecycle add "${bucket}" "${rule}" "${prefix}" --expire-days "${expire_days}" --force

log "Lifecycle rules on ${bucket}:"
wrangler r2 bucket lifecycle list "${bucket}"
