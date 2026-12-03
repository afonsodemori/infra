#!/bin/bash

# shellcheck source=lib/common.sh
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"

crontab "${INFRA_DIR:?}/config/crontab.${SERVER_HOSTNAME:?}"

log "Installed crontab:"
crontab -l

log "Done."
