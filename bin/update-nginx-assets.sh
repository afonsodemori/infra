#!/bin/bash

# Write the nginx assets (health.json, 404.html) into $DATA_DIR/nginx/dist,
# which nginx mounts as its html root. Runs from cron (cert renewal), so no
# sudo: bin/setup-host.sh gives the directory to the ops user.

# shellcheck source=lib/common.sh
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"

server_hostname="${SERVER_HOSTNAME:?}"
dist="${DATA_DIR:?}/nginx/dist"

[[ -d $dist && -w $dist ]] || die "$dist is missing or not writable by $USER: rerun bin/setup-host.sh."

tmp=""
trap 'if [[ -n $tmp ]]; then rm -f "$tmp"; fi' EXIT

# write_atomic NAME CMD...: write CMD's output to $dist/NAME through a temp file
# in the same dir, so nginx never serves a half-written file. 0644 so nginx can
# read it. Takes a command, not stdin: a pipe would run it in a subshell, out of
# reach of the EXIT trap.
write_atomic() {
  local name="$1"
  shift
  tmp="$(mktemp "$dist/.$name.XXXXXX")"
  "$@" >"$tmp"
  chmod 0644 "$tmp"
  mv -f "$tmp" "$dist/$name"
  tmp=""
}

health_json() {
  printf '{"status": "up", "service": "%s", "build_time": "%s"}\n' \
    "$server_hostname" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}

write_atomic health.json health_json
write_atomic 404.html sed "s/{HOSTNAME}/${server_hostname}/g" docker/nginx/html/404.html

log "Wrote health.json and 404.html to $dist."
