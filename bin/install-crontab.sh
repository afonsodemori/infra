#!/bin/bash

set -e

log() { echo "🤖 $*"; }

cd "$(dirname "$0")/.."
source .env

home_dir="${INFRA_DIR:?}"
hostname="${SERVER_HOSTNAME:?}"

crontab "$home_dir/config/crontab.$hostname"

log "Installed crontab:"
crontab -l

log "Done."
