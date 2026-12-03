#!/bin/bash

# shellcheck source=lib/common.sh
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"

cmd="${1:-}"

compose run --rm -i certbot "$@"

case "$cmd" in
  new | renew)
    # nginx user is 65532
    compose run --rm -T --entrypoint=/bin/sh certbot -c 'chown -R 65532:65532 /etc/letsencrypt'
    make nginx-reload
    ;;
  revoke | delete)
    make nginx-reload
    ;;
esac
