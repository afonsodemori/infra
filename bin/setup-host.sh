#!/bin/bash

# Set up this host: packages, Docker, config files, node + wrangler, data
# directories and the crontab.
# Safe to rerun.

# Exit immediately if a command exits with a non-zero status
set -e

# nvm, dotfiles and group checks are per-user; sudo is used where root is needed
if [[ $EUID -eq 0 ]]; then
  echo "Run as the ops user, not root." >&2
  exit 1
fi

NVM_VERSION="v0.41.0"

cd "$(dirname "$0")/.."
source .env

INFRA_DIR="${INFRA_DIR:?}"
NODE_VERSION="${NODE_VERSION:?}"

sudo apt update && sudo apt upgrade -y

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

sudo locale-gen en_US.UTF-8

# Install docker
if ! command -v docker >/dev/null; then
  # See https://docs.docker.com/engine/install/debian/
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc

  echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" |
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt update

  sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

if ! id -nG "$USER" | grep -qw docker; then
  echo "WARNING: $USER is not in the docker group. See docs/operations.md." >&2
fi

# Rotate container logs host-wide (applies to containers created after the restart).
# Rewrite and restart only when the repo copy differs from what's installed.
daemon_json="/etc/docker/daemon.json"
if ! sudo cmp -s "$INFRA_DIR/config/docker-daemon.json" "$daemon_json"; then
  sudo install -m 0644 "$INFRA_DIR/config/docker-daemon.json" "$daemon_json"
  sudo systemctl restart docker
  echo "Updated $daemon_json and restarted docker."
fi

# Dotfiles: symlink vimrc so repo changes apply, keep a backup of a local copy
vimrc_path="$HOME/.vimrc"
if [[ -f $vimrc_path && ! -L $vimrc_path ]]; then
  mv -v "$vimrc_path" "$vimrc_path.bak"
fi
ln -sfn "$INFRA_DIR/config/vimrc" "$vimrc_path"

profile_line="[ -f \"$INFRA_DIR/config/profile\" ] && . \"$INFRA_DIR/config/profile\""
if ! grep -qxF "$profile_line" "$HOME/.bashrc" 2>/dev/null; then
  printf '\n%s\n' "$profile_line" >>"$HOME/.bashrc"
  echo "Added config/profile to ~/.bashrc."
fi

# Node (via nvm) + wrangler, used by bin/postgres-backup.sh to upload to R2.
# The nvm installer adds its loader to ~/.bashrc.
export NVM_DIR="$HOME/.nvm"
if [[ ! -s $NVM_DIR/nvm.sh ]]; then
  curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | bash
fi

# nvm isn't compatible with `set -e`. postgres-backup.sh uses nvm's `default` alias.
# npm 11 skips dependency install scripts by default; wrangler needs these two.
set +e
source "$NVM_DIR/nvm.sh"
nvm install "$NODE_VERSION" &&
  nvm alias default "$NODE_VERSION" &&
  npm install -g wrangler@latest --allow-scripts=esbuild,workerd
rc=$?
set -e
if [[ $rc -ne 0 ]]; then
  echo "ERROR: installing node $NODE_VERSION or wrangler failed." >&2
  exit 1
fi
echo "wrangler $(wrangler --version)"

if wrangler whoami 2>&1 | grep -qi "not authenticated"; then
  echo "WARNING: wrangler is not logged in. Run 'wrangler login', or backups won't upload to R2." >&2
fi

# Data directories (cron jobs log into $DATA_DIR/crontab)
mkdir -pv "${DATA_DIR:?}/crontab"

bin/install-crontab.sh

echo "Done."
