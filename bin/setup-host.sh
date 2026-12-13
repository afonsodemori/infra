#!/bin/bash

# Set up this host: packages, Docker, config files, node + wrangler + cf, data
# directories and the crontab.
# Safe to rerun.

# shellcheck source=lib/common.sh
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib/common.sh"

# nvm, dotfiles and group checks are per-user; sudo is used where root is needed
if [[ $EUID -eq 0 ]]; then
  die "Run as the ops user, not root."
fi

NVM_VERSION="v0.41.0"

INFRA_DIR="${INFRA_DIR:?}"
NODE_VERSION="${NODE_VERSION:?}"
LOG_RETENTION_DAYS="$(require_days LOG_RETENTION_DAYS)"

# OCI hosts run Ubuntu; Debian works too. Only Docker's apt repo differs.
os_id="$(. /etc/os-release && echo "$ID")"
os_codename="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
case "$os_id" in
  ubuntu | debian) ;;
  *) die "Unsupported distro '$os_id': Ubuntu or Debian only." ;;
esac

log "Updating apt packages..."
sudo apt update && sudo apt upgrade -y

log "Installing host packages..."
sudo apt install -y \
  locales \
  ca-certificates \
  bash-completion \
  cron \
  curl \
  vim \
  make \
  htop \
  tree \
  git \
  sqlite3

sudo apt autoremove -y && sudo apt autoclean -y

log "Generating en_US.UTF-8 locale..."
sudo locale-gen en_US.UTF-8

if command -v docker >/dev/null; then
  log "Docker already installed."
else
  log "Installing Docker..."
  # See https://docs.docker.com/engine/install/ubuntu/ (or /debian/)
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL "https://download.docker.com/linux/$os_id/gpg" -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$os_id \
    $os_codename stable" |
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt update

  sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

if ! grep -qw docker <<<"$(id -nG "$USER")"; then
  warn "$USER is not in the docker group. See docs/operations.md."
fi

# Keep the journal (container logs, cron jobs, host) for at most LOG_RETENTION_DAYS.
# Rewrite and restart only when the rendered copy differs from what's installed.
journald_conf="/etc/systemd/journald.conf.d/retention.conf"
journald_rendered="$(mktemp)"
trap 'rm -f "$journald_rendered"' EXIT
sed "s/{MAX_RETENTION_DAYS}/$((LOG_RETENTION_DAYS - 1))/" \
  "$INFRA_DIR/config/journald-retention.conf" >"$journald_rendered"
if sudo cmp -s "$journald_rendered" "$journald_conf"; then
  log "$journald_conf up to date."
else
  log "Updating $journald_conf and restarting systemd-journald..."
  sudo install -d -m 0755 "$(dirname "$journald_conf")"
  sudo install -m 0644 "$journald_rendered" "$journald_conf"
  sudo systemctl restart systemd-journald
fi

# Send container logs to the journal host-wide (applies to containers created
# after the restart). Rewrite and restart only when the repo copy differs.
daemon_json="/etc/docker/daemon.json"
if sudo cmp -s "$INFRA_DIR/config/docker-daemon.json" "$daemon_json"; then
  log "$daemon_json up to date."
else
  log "Updating $daemon_json and restarting docker..."
  sudo install -m 0644 "$INFRA_DIR/config/docker-daemon.json" "$daemon_json"
  sudo systemctl restart docker
fi

# Dotfiles: symlink vimrc so repo changes apply, keep a backup of a local copy
log "Linking ~/.vimrc to config/vimrc..."
vimrc_path="$HOME/.vimrc"
if [[ -f $vimrc_path && ! -L $vimrc_path ]]; then
  mv "$vimrc_path" "$vimrc_path.bak"
  log "Backed up existing ~/.vimrc to ~/.vimrc.bak."
fi
ln -sfn "$INFRA_DIR/config/vimrc" "$vimrc_path"

profile_line="[ -f \"$INFRA_DIR/config/profile\" ] && . \"$INFRA_DIR/config/profile\""
if grep -qxF "$profile_line" "$HOME/.bashrc" 2>/dev/null; then
  log "config/profile already sourced from ~/.bashrc."
else
  printf '\n%s\n' "$profile_line" >>"$HOME/.bashrc"
  log "Added config/profile to ~/.bashrc."
fi

# Node (via nvm) + wrangler, used by bin/postgres-backup.sh to upload to R2, and cf
# (Cloudflare CLI), for working with Cloudflare by hand.
# The nvm installer adds its loader to ~/.bashrc.
export NVM_DIR="$HOME/.nvm"
if [[ ! -s $NVM_DIR/nvm.sh ]]; then
  log "Installing nvm $NVM_VERSION..."
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | bash
fi

# nvm isn't compatible with `set -eu`. load_wrangler (bin/lib/common.sh) uses nvm's `default` alias.
# npm 11 skips dependency install scripts by default; wrangler needs these two.
log "Installing node $NODE_VERSION, wrangler@latest and cf..."
set +eu
# shellcheck source=/dev/null
source "$NVM_DIR/nvm.sh"
nvm install "$NODE_VERSION" &&
  nvm alias default "$NODE_VERSION" &&
  npm install -g wrangler@latest --allow-scripts=esbuild,workerd &&
  npm install -g cf
rc=$?
set -eu
if [[ $rc -ne 0 ]]; then
  die "Installing node $NODE_VERSION, wrangler or cf failed."
fi
log "wrangler $(wrangler --version)"
log "cf $(cf --version)"

# Capture first: wrangler may exit non-zero when logged out, which pipefail would turn into "logged in"
whoami="$(wrangler whoami 2>&1 || true)"
if grep -qi "not authenticated" <<<"$whoami"; then
  warn "wrangler is not logged in. Run 'wrangler login', or backups won't upload to R2."
fi

# Data dirs. nginx/dist belongs to the ops user, so bin/update-nginx-assets.sh
# (run from cron on cert renewal) writes it without sudo. Older hosts have it,
# and the files in it, owned by root: converge them.
# (Cron jobs log to the journal: journalctl -t <job>.)
log "Creating data directories..."
nginx_dist="${DATA_DIR:?}/nginx/dist"
sudo install -d -o "$USER" -g "$USER" -m 0755 "$nginx_dist"
sudo find "$nginx_dist" -mindepth 1 -maxdepth 1 -type f ! -user "$USER" -exec chown "$USER:$USER" {} +

# App data dirs, per server, as dir:uid. Each belongs to the uid its container runs as:
# ephemeral-web runs as node (1000), afonsodev-api as nobody (65534). Both write to /data.
# install -d only sets the directory's owner. Files in it that belong to someone else
# (e.g. a -wal/-shm left by sqlite3 run as ops or root) make the DB read-only: give them back.
app_data_dirs=()
case "${SERVER_HOSTNAME:?}" in
  oci-staging)
    app_data_dirs=("$DATA_DIR/ephemeral-web-staging:1000" "$DATA_DIR/afonsodev-api-staging:65534")
    ;;
  oci-prod)
    app_data_dirs=("$DATA_DIR/ephemeral-web:1000" "$DATA_DIR/afonsodev-api:65534")
    ;;
esac
for entry in "${app_data_dirs[@]}"; do
  dir="${entry%:*}"
  uid="${entry##*:}"
  sudo install -d -o "$uid" -g "$uid" -m 0750 "$dir"
  sudo find "$dir" -mindepth 1 \( ! -user "$uid" -o ! -group "$uid" \) \
    -printf "🤖 chown $uid:$uid %p (was %u:%g)\n" -exec chown -h "$uid:$uid" {} +
done

log "Installing crontab..."
bin/install-crontab.sh
