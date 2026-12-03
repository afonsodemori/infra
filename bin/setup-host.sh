#!/bin/bash

# Set up this host: packages, Docker, config files, node + wrangler, data
# directories and the crontab.
# Safe to rerun.

# Exit immediately if a command exits with a non-zero status
set -e

# Prefix the script's own messages so they stand out from apt/npm output
log() { echo "🤖 $*"; }
warn() { echo "🤖 WARNING: $*" >&2; }
die() {
  echo "🤖 ERROR: $*" >&2
  exit 1
}

# nvm, dotfiles and group checks are per-user; sudo is used where root is needed
if [[ $EUID -eq 0 ]]; then
  die "Run as the ops user, not root."
fi

NVM_VERSION="v0.41.0"

cd "$(dirname "$0")/.."
source .env

INFRA_DIR="${INFRA_DIR:?}"
NODE_VERSION="${NODE_VERSION:?}"
LOG_RETENTION_DAYS="${LOG_RETENTION_DAYS:?}"

# Retention is promised on the terms page: whole days, 2 to 30
if ! [[ $LOG_RETENTION_DAYS =~ ^[0-9]+$ ]] || ((LOG_RETENTION_DAYS < 2 || LOG_RETENTION_DAYS > 30)); then
  die "LOG_RETENTION_DAYS must be a whole number from 2 to 30 (got '$LOG_RETENTION_DAYS')."
fi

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
  git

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

if ! id -nG "$USER" | grep -qw docker; then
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

# Node (via nvm) + wrangler, used by bin/postgres-backup.sh to upload to R2.
# The nvm installer adds its loader to ~/.bashrc.
export NVM_DIR="$HOME/.nvm"
if [[ ! -s $NVM_DIR/nvm.sh ]]; then
  log "Installing nvm $NVM_VERSION..."
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | bash
fi

# nvm isn't compatible with `set -e`. postgres-backup.sh uses nvm's `default` alias.
# npm 11 skips dependency install scripts by default; wrangler needs these two.
log "Installing node $NODE_VERSION and wrangler@latest..."
set +e
source "$NVM_DIR/nvm.sh"
nvm install "$NODE_VERSION" &&
  nvm alias default "$NODE_VERSION" &&
  npm install -g wrangler@latest --allow-scripts=esbuild,workerd
rc=$?
set -e
if [[ $rc -ne 0 ]]; then
  die "Installing node $NODE_VERSION or wrangler failed."
fi
log "wrangler $(wrangler --version)"

if wrangler whoami 2>&1 | grep -qi "not authenticated"; then
  warn "wrangler is not logged in. Run 'wrangler login', or backups won't upload to R2."
fi

# Cron jobs log into $DATA_DIR/crontab
log "Creating data directories..."
mkdir -p "${DATA_DIR:?}/crontab"

# App data dirs, per server. ephemeral-web runs as node (uid 1000) and writes to /data
case "${SERVER_HOSTNAME:?}" in
  oci-staging)
    sudo install -d -o 1000 -g 1000 -m 0750 "${DATA_DIR:?}/ephemeral-web-staging"
    ;;
  oci-prod)
    sudo install -d -o 1000 -g 1000 -m 0750 "${DATA_DIR:?}/ephemeral-web"
    ;;
esac

log "Installing crontab..."
bin/install-crontab.sh
