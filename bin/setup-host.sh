#!/bin/bash

# Set up this host: packages, Docker, config files and data directories.
# Safe to rerun.

# Exit immediately if a command exits with a non-zero status
set -e

cd "$(dirname "$0")/.."
source .env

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

# Rotate container logs host-wide (applies to containers created after the restart)
daemon_json="/etc/docker/daemon.json"
if [[ ! -f $daemon_json ]]; then
  echo '{"log-driver": "local", "log-opts": {"max-size": "10m", "max-file": "3"}}' | sudo tee $daemon_json >/dev/null
  sudo systemctl restart docker
fi

vimrc_path="$HOME/.vimrc"
if [[ ! -f $vimrc_path ]]; then
  home_dir="${INFRA_DIR:?}"
  sudo cp "$home_dir/config/vimrc" $vimrc_path
  sudo chown ops:ops $vimrc_path
fi

# Data directories
mkdir -pv "${DATA_DIR:?}/crontab"

echo "Done."
