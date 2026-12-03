# Shared setup for the bin/ scripts. Sourced, never executed:
#   # shellcheck source=lib/common.sh
#   source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"
#
# Strict mode, cd to the repo root, .env, log/warn/die, compose, require_days
# and load_wrangler. Scripts work from any directory.
# shellcheck shell=bash

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "🤖 ERROR: ${BASH_SOURCE[0]} is a library: source it, don't run it." >&2
  exit 1
fi

set -Eeuo pipefail

# Prefix the scripts' own messages so they stand out from apt/docker/npm output.
# No timestamp: cron output goes to the journal, which adds one.
log() { echo "🤖 $*"; }
warn() { echo "🤖 WARNING: $*" >&2; }
die() {
  echo "🤖 ERROR: $*" >&2
  exit 1
}

INFRA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$INFRA_ROOT"

# Plain source, not `set -a`: scripts choose what reaches child processes
# (deploy-ephemeral-web.sh unsets its tag variable so compose reads .env)
[[ -f .env ]] || die "No .env in $INFRA_ROOT. Copy .env.<env>.example to .env."
# shellcheck source=/dev/null
source .env

compose() { docker compose -f "compose.${SERVER_HOSTNAME:?}.yml" "$@"; }

# require_days VAR_NAME: prints the variable's value if it's a whole number of
# days from 2 to 30, else exits. Retention is promised on the terms page.
# Use as: days="$(require_days VAR_NAME)"
require_days() {
  local name="$1" value="${!1:-}"
  if ! [[ $value =~ ^[0-9]+$ ]] || ((10#$value < 2 || 10#$value > 30)); then
    die "$name must be a whole number from 2 to 30 (got '$value')."
  fi
  echo "$((10#$value))"
}

# cron runs with a minimal PATH, so wrangler (installed via nvm by
# setup-host.sh) isn't found. Load nvm and its default node version instead of
# hardcoding a path. Doesn't fail: callers check `command -v wrangler`.
load_wrangler() {
  command -v wrangler >/dev/null 2>&1 && return 0
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  if [[ -s "$NVM_DIR/nvm.sh" ]]; then
    # nvm.sh isn't compatible with `set -eu`
    set +eu
    # shellcheck source=/dev/null
    source "$NVM_DIR/nvm.sh"
    set -eu
  fi
  return 0
}
