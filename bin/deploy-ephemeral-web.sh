#!/bin/bash

# Deploy an ephemeral-web image tag on this server.
#
# Called over SSH by ephemeral-web's Deploy workflow. The deploy key's
# authorized_keys entry forces this script, and the tag arrives as
# $SSH_ORIGINAL_COMMAND:
#   command="/fns/infra/bin/deploy-ephemeral-web.sh",restrict ssh-ed25519 AAAA... github-deploy-ephemeral-staging
# By hand: bin/deploy-ephemeral-web.sh <tag>
#
# 1. Validate the tag. Don't trust the caller.
# 2. Pull the image. A failed pull leaves .env and the container untouched.
# 3. Save the tag in .env, then recreate only this service and wait until it's healthy.
# 4. If it doesn't get healthy, put the previous tag back and exit non-zero.
#
# Output goes to the workflow log, which is public: don't print container logs
# or anything from .env here.

set -Eeuo pipefail

log() { echo "🤖 $*"; }
die() {
  echo "🤖 ERROR: $*" >&2
  exit 1
}

script_path="$(realpath "${BASH_SOURCE[0]}")"
cd "$(dirname "$script_path")/.."
source .env

image="ghcr.io/afonsodemori/ephemeral-web"
compose=(docker compose -f "compose.${SERVER_HOSTNAME:?}.yml")

case "$SERVER_HOSTNAME" in
  oci-staging)
    service="ephemeral-web-staging"
    tag_var="EPHEMERAL_WEB_STAGING_TAG"
    ;;
  oci-prod)
    service="ephemeral-web"
    tag_var="EPHEMERAL_WEB_TAG"
    ;;
  *)
    die "ephemeral-web isn't deployed on $SERVER_HOSTNAME."
    ;;
esac

# The regex also keeps the value safe to write into .env
tag="${SSH_ORIGINAL_COMMAND:-${1:-}}"
if [[ ! "$tag" =~ ^[a-z0-9][a-z0-9-]{0,99}-[0-9a-f]{7}$ ]]; then
  die "Invalid tag '$tag'. Expected <branch-slug>-<sha7>."
fi
if [[ "$service" == "ephemeral-web" && "$tag" != main-* ]]; then
  die "Production only accepts images built from main (main-<sha7>)."
fi

# One deploy at a time. GitHub serializes per environment, this also covers manual runs
exec 9<"$script_path"
flock -w 300 9 || die "Another deploy is still running."

# Write .env through a temp file + rename, so a failure never leaves it half-written.
# mktemp creates it 0600 (.env holds secrets); the trap removes it if we exit early.
tmp_env=""
trap '[[ -n "$tmp_env" ]] && rm -f "$tmp_env"' EXIT
set_tag() {
  tmp_env="$(mktemp .env.XXXXXX)"
  awk -v key="$tag_var" -v value="$1" '
    index($0, key "=") == 1 { print key "=" value; found = 1; next }
    { print }
    END { if (!found) print key "=" value }
  ' .env >"$tmp_env"
  chmod --reference=.env "$tmp_env"
  mv -f "$tmp_env" .env
  tmp_env=""
}

up() {
  "${compose[@]}" up -d --no-deps --wait --wait-timeout 120 "$service"
}

previous="$(sed -n "s/^${tag_var}=//p" .env | tail -n 1)"
# From here on compose must read the tag from .env, not from an inherited variable
unset "$tag_var"
log "Deploying $image:$tag as $service (currently: ${previous:-none})..."

log "Pulling $tag..."
env "$tag_var=$tag" "${compose[@]}" pull --quiet "$service"

log "Saving $tag_var=$tag in .env..."
set_tag "$tag"

log "Recreating $service and waiting for it to be healthy..."
if ! up; then
  "${compose[@]}" ps --all "$service" >&2 || true
  if [[ -z "$previous" || "$previous" == "$tag" ]]; then
    die "$service:$tag didn't get healthy, and there's no other tag to roll back to. Check 'make logs' on the server."
  fi
  echo "🤖 ERROR: $service:$tag didn't get healthy. Rolling back to $previous..." >&2
  set_tag "$previous"
  up || die "Rollback to $previous failed too. $service needs a look on the server."
  die "Deploy failed. Rolled back to $previous. Check 'make logs' on the server."
fi

# Keep the current and previous images (fast manual rollback), remove older ones.
# Images still used by a container can't be removed; ignore those errors.
log "Removing old $image images..."
docker image ls "$image" --format '{{.Repository}}:{{.Tag}}' |
  grep -vxF -e "$image:$tag" -e "$image:${previous:-$tag}" |
  xargs -r docker image rm >/dev/null 2>&1 || true

log "Deployed $tag ($service)."
