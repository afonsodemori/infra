#!/bin/bash

set -Eeuo pipefail
source .env

# cron runs with a minimal PATH, so wrangler (installed via nvm) isn't found.
# Load nvm and its default node version instead of hardcoding a path.
if ! command -v wrangler >/dev/null 2>&1; then
  export NVM_DIR="${NVM_DIR:-${HOME}/.nvm}"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # nvm.sh isn't compatible with `set -eu`
    set +eu
    source "${NVM_DIR}/nvm.sh"
    set -eu
  fi
fi

server_hostname="${SERVER_HOSTNAME:?}"
compose_service="${PG_BACKUP_COMPOSE_SERVICE:-postgres}"
backup_dir="${PG_BACKUP_BACKUP_DIR:-./backups}"
retention_days="${PG_BACKUP_RETENTION_DAYS:?}"

timestamp="$(date -u +%Y%m%d-%H%M%S)"
compose="docker compose -f compose.${server_hostname}.yml exec -T ${compose_service}"

log() {
  echo "[$(date -u +'%Y-%m-%d %H:%M:%S')] $*"
}

# Retention is promised on the terms page: whole days, 2 to 30
if ! [[ ${retention_days} =~ ^[0-9]+$ ]] || ((retention_days < 2 || retention_days > 30)); then
  log "ERROR: PG_BACKUP_RETENTION_DAYS must be a whole number from 2 to 30 (got '${retention_days}')."
  exit 1
fi

# ---- Retention policy ----
# Runs first, so it holds even when a later step (dump, upload) fails.
# Deleting at retention_days - 1 keeps every archive under retention_days,
# since the job runs at least daily. <timestamp>/ dirs are leftovers of failed
# runs (or extracted for a restore) and hold dumps too.
log "Cleaning local backups older than $((retention_days - 1)) days..."
mkdir -p "${backup_dir}"
find "${backup_dir}" -mindepth 1 -maxdepth 1 \
  \( -type f -name "*.tgz" -o -type d -name "????????-??????" \) \
  -mmin +$(((retention_days - 1) * 1440)) \
  -print -exec rm -rf {} +

mkdir -p "${backup_dir}/${timestamp}"

log "Discovering user databases from pg_database..."

db_list=$($compose \
  psql -U postgres -d postgres -Atc "
    SELECT datname
    FROM pg_database
    WHERE datistemplate = false
      AND datallowconn = true
      AND datname NOT IN ('postgres')
    ORDER BY datname;
")

if [[ -z "${db_list}" ]]; then
  log "No user databases found. Exiting."
  exit 0
fi

log "Databases detected:"
while IFS= read -r db; do log "  - ${db}"; done <<<"${db_list}"

# ---- Dump global roles ----
log "Dumping global roles (excluding postgres)..."
$compose pg_dumpall -U postgres --globals-only |
  { grep -vE '^(CREATE|ALTER) ROLE postgres( |;)' || true; } \
    >"${backup_dir}/${timestamp}/00_globals.sql"

# ---- Dump each database ----
while IFS= read -r db; do
  log "Dumping database: ${db}"
  $compose pg_dump -U postgres -Fc -d "${db}" >"${backup_dir}/${timestamp}/${db}.dump" </dev/null
done <<<"${db_list}"

# ---- Generate tarball ----
log "Compressing backup directory..."
tar -czf "${backup_dir}/${timestamp}.tgz" -C "${backup_dir}" "${timestamp}"
rm -rf "${backup_dir}/${timestamp}"
log "Backup complete: ${backup_dir}/${timestamp}.tgz"

# ---- Upload to R2 ----
# Bucket "backup" is shared: the postgres/ prefix scopes its lifecycle rule (bin/r2-lifecycle.sh)
r2_key="backup/postgres/${timestamp}_${server_hostname}.tgz"
if ! command -v wrangler >/dev/null 2>&1; then
  log "ERROR: wrangler not found (looked in PATH and ${NVM_DIR:-~/.nvm}). Local backup kept, not uploaded to R2."
  exit 1
fi
log "Uploading to R2: ${r2_key}"
wrangler r2 object put --remote "${r2_key}" --file "${backup_dir}/${timestamp}.tgz"

log "Backup finished successfully."
