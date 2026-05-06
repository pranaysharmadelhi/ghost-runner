#!/usr/bin/env bash
set -euo pipefail

# install-docker.sh — Install Docker Engine from the official Docker
# repository (not the Ubuntu/snap package).

echo ">>> Installing Docker Engine from official repository…"

export DEBIAN_FRONTEND=noninteractive

# Remove any distro-bundled Docker packages
apt-get remove -y docker docker-engine docker.io containerd runc 2>/dev/null || true

# Prerequisites
apt-get update -y
apt-get install -y \
  ca-certificates \
  curl \
  gnupg \
  lsb-release

# Add Docker's official GPG key
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
chmod a+r /etc/apt/keyrings/docker.gpg

# Set up the Docker apt repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] \
  https://download.docker.com/linux/ubuntu \
  $(lsb_release -cs) stable" \
  | tee /etc/apt/sources.list.d/docker.list > /dev/null

# Install Docker Engine
apt-get update -y
apt-get install -y \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

# Enable and start Docker
systemctl enable docker
systemctl start docker || true   # may not start during image build (no systemd)

# Verify installation
docker --version

echo ">>> Docker Engine installed successfully."
