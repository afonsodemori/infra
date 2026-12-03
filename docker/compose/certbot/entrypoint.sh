#!/bin/sh

usage() {
  echo "Usage: bin/certbot.sh [COMMAND] [OPTIONS]"
  echo
  echo "Commands:"
  echo "    new            Issue a new certificate for -d|--domain DOMAIN.TLD [-d|--domain DOMAIN.TLD]..."
  echo "    revoke         Revoke the certificate for -d|--domain DOMAIN.TLD"
  echo "    register       Create a Let's Encrypt ACME account"
  echo "    certificates   Display information about certificates you have from Certbot"
  echo "    delete         Delete a certificate"
  echo "    renew          Renew all previously obtained certificates that are near expiry"
  exit 0
}

ensure_credentials_file_exists() {
  cloudflare_secret_path="/tmp/cloudflare.ini"
  if [ ! -f "$cloudflare_secret_path" ]; then
    echo "dns_cloudflare_api_token=${CLOUDFLARE_API_TOKEN:?}" > "$cloudflare_secret_path"
    chmod 0600 "$cloudflare_secret_path"
  fi
}

# Arguments stay positional parameters all the way to certbot, never a string
# for eval, so a metacharacter in a domain can't run in the container. This
# parsing is at the top level because a function's `set --` only changes the
# function's own parameters. It walks the original arguments and moves each
# domain value to the end of "$@", so afterwards "$@" holds only the domains.
command=""
n=$#
while [ "$n" -gt 0 ]; do
  arg="$1"
  shift
  n=$((n - 1))

  case $arg in

    register|new|renew|revoke|delete|certificates)
      command="$arg"
      ;;

    -d|--domain)
      if [ "$n" -eq 0 ]; then
        echo "[!] MISSING VALUE FOR ${arg}"
        echo
        usage
      fi
      set -- "$@" "$1"
      shift
      n=$((n - 1))
      ;;

    -h|--help|help)
      usage
      ;;

    *)
      echo "[!] INVALID OPTION ${arg}"
      echo
      usage
      ;;

  esac
done

if [ -z "${command}" ]; then
  usage
fi

# Puts $flag before each domain in "$@". The for list is expanded once, so
# appending inside it is safe; the shift then drops the bare domains.
if [ $# -gt 0 ]; then
  case $command in
    revoke) flag="--cert-name" ;;
    *) flag="-d" ;;
  esac
  n=$#
  for domain; do
    set -- "$@" "$flag" "$domain"
  done
  shift "$n"
fi

case $command in

    register)
        certbot register -m "${EMAIL_ADDRESS:?}" --agree-tos --no-eff-email
        ;;

    new)
        if [ $# -eq 0 ]; then
            usage
        fi
        ensure_credentials_file_exists
        # -v: certbot's debug log isn't kept (see docs/decisions.md, 2026-12-03),
        # so the console output, which reaches the journal, has to explain failures
        certbot certonly -v \
            --dns-cloudflare \
            --dns-cloudflare-credentials "$cloudflare_secret_path" \
            --dns-cloudflare-propagation-seconds "${PROPAGATION_SECONDS:?}" \
            "$@"
        ;;

    renew)
        ensure_credentials_file_exists
        certbot renew -v
        ;;

    revoke)
        if [ $# -eq 0 ]; then
            usage
        fi
        certbot revoke "$@"
        ;;

    delete)
        certbot delete
        ;;

    certificates)
        certbot certificates
        ;;
esac
