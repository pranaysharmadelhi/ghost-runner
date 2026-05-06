#!/usr/bin/env bash
set -euo pipefail

# install-tools.sh — Install Azure CLI and jq on Ubuntu 22.04.

echo ">>> Installing Azure CLI and jq…"

export DEBIAN_FRONTEND=noninteractive

# ---- jq ----
apt-get update -y
apt-get install -y jq

# ---- Azure CLI (official Microsoft method) ----
# https://learn.microsoft.com/en-us/cli/azure/install-azure-cli-linux
apt-get install -y ca-certificates curl apt-transport-https lsb-release gnupg

# Import Microsoft signing key
curl -sLS https://packages.microsoft.com/keys/microsoft.asc \
  | gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg
chmod go+r /etc/apt/keyrings/microsoft.gpg

# Add the Azure CLI repository
echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/microsoft.gpg] \
  https://packages.microsoft.com/repos/azure-cli/ \
  $(lsb_release -cs) main" \
  | tee /etc/apt/sources.list.d/azure-cli.list > /dev/null

apt-get update -y
apt-get install -y azure-cli

# Verify installations
az version
jq --version

echo ">>> Azure CLI and jq installed successfully."
