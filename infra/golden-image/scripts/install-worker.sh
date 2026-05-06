#!/usr/bin/env bash
set -euo pipefail

# install-worker.sh — Deploy the run-job.sh worker script into the
# golden image at /opt/worker/run-job.sh.
#
# Azure Image Builder uploads customization artifacts to a staging
# directory. This script copies run-job.sh from the staging path
# into its final location.

echo ">>> Installing worker script…"

STAGING_DIR="${1:-.}"

# Create target directory
mkdir -p /opt/worker

# Copy the worker script
cp "${STAGING_DIR}/run-job.sh" /opt/worker/run-job.sh

# Set ownership and permissions
chown root:root /opt/worker/run-job.sh
chmod 0755 /opt/worker/run-job.sh

# Verify
ls -la /opt/worker/run-job.sh

echo ">>> Worker script installed at /opt/worker/run-job.sh."
