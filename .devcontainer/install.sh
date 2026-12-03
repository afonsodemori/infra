#!/bin/bash

# postCreateCommand: database clients, shellcheck and the docker shim. Safe to rerun.
# The shared debian-13 image stays lean; these are only for this project.

set -Eeuo pipefail

log() { echo "🤖 $*"; }

devcontainer_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"

# Debian ships an older postgresql-client, and pg_dump refuses a newer server.
# PGDG has every major; install the one the servers run.
pg_major="${DATABASE_POSTGRES_VERSION:?Set it in .devcontainer/.env}"
pg_major="${pg_major%%[.-]*}"

if [[ ! -f /etc/apt/sources.list.d/pgdg.list ]]; then
  log "Adding the PostgreSQL apt repository (PGDG)..."
  sudo install -d -m 0755 /etc/apt/keyrings
  sudo curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc -o /etc/apt/keyrings/postgresql.asc
  echo "deb [signed-by=/etc/apt/keyrings/postgresql.asc] https://apt.postgresql.org/pub/repos/apt ${codename}-pgdg main" |
    sudo tee /etc/apt/sources.list.d/pgdg.list >/dev/null
fi

# `make lint` needs shellcheck (shfmt comes with the debian-13 image).
# These are Debian's versions; CI pins its own (.github/workflows/lint.yml).
log "Installing postgresql-client-${pg_major}, mariadb-client and shellcheck..."
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  "postgresql-client-${pg_major}" mariadb-client shellcheck >/dev/null

# mysql/mysqldump connect to the mysql service as root without flags.
# MySQL's certificate is self-signed, which MariaDB 11.x clients reject by default.
cat >"$HOME/.my.cnf" <<'CNF'
[client]
host=mysql
user=root
password=mysql
ssl-verify-server-cert=0
CNF
chmod 600 "$HOME/.my.cnf"

# The devcontainer has no docker. The shim runs the scripts' `docker compose exec`
# against the database services. Never shadow a real docker.
shim="$devcontainer_dir/bin/docker"
current="$(command -v docker || true)"
if [[ -z "$current" || "$(readlink -f "$current")" == "$shim" ]]; then
  log "Linking the docker shim into /usr/local/bin..."
  sudo ln -sfn "$shim" /usr/local/bin/docker
else
  log "A real docker is installed ($current); not linking the shim."
fi

log "Done."
