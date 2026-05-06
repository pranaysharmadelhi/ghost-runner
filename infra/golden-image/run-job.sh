#!/usr/bin/env bash
set -euo pipefail

# run-job.sh — Worker entry point for ghost-runner VMs.
# Reads a JSON job payload from STDIN, pulls the latest scraping-worker
# container from ACR via managed identity, executes it, and returns
# the container's STDOUT.

readonly SCRIPT_NAME="$(basename "$0")"
readonly LOG_PREFIX="[ghost-runner]"

# ---------------------------------------------------------------------------
# Logging helpers (all log output goes to stderr so STDOUT stays clean)
# ---------------------------------------------------------------------------
log()   { echo "${LOG_PREFIX} $(date -u '+%Y-%m-%dT%H:%M:%SZ') INFO  ${SCRIPT_NAME}: $*" >&2; }
warn()  { echo "${LOG_PREFIX} $(date -u '+%Y-%m-%dT%H:%M:%SZ') WARN  ${SCRIPT_NAME}: $*" >&2; }
error() { echo "${LOG_PREFIX} $(date -u '+%Y-%m-%dT%H:%M:%SZ') ERROR ${SCRIPT_NAME}: $*" >&2; }

# ---------------------------------------------------------------------------
# Validate required environment variables
# ---------------------------------------------------------------------------
require_env() {
  local var_name="$1"
  if [[ -z "${!var_name:-}" ]]; then
    error "Required environment variable ${var_name} is not set."
    exit 1
  fi
}

require_env "ACR_NAME"
require_env "ACR_LOGIN_SERVER"

readonly IMAGE="${ACR_LOGIN_SERVER}/scraping-worker-webcall:latest"

# ---------------------------------------------------------------------------
# Read STDIN into a variable (the JSON job payload)
# ---------------------------------------------------------------------------
if [[ -t 0 ]]; then
  error "No input detected on STDIN. Pipe a JSON payload into this script."
  error "Usage: echo '{\"url\":\"https://example.com\",\"action\":\"scrape\"}' | ${SCRIPT_NAME}"
  exit 1
fi

JOB_PAYLOAD="$(cat)"

if [[ -z "${JOB_PAYLOAD}" ]]; then
  error "Empty payload received on STDIN."
  exit 1
fi

# Basic JSON validation (jq is pre-installed on the golden image)
if ! echo "${JOB_PAYLOAD}" | jq empty 2>/dev/null; then
  error "STDIN payload is not valid JSON."
  exit 1
fi

log "Received job payload ($(echo "${JOB_PAYLOAD}" | wc -c | tr -d ' ') bytes)."

# ---------------------------------------------------------------------------
# 1. Login to ACR using managed identity
# ---------------------------------------------------------------------------
log "Logging in to ACR '${ACR_NAME}' via managed identity…"
if ! az acr login --name "${ACR_NAME}" --identity; then
  error "ACR login failed."
  exit 2
fi
log "ACR login succeeded."

# ---------------------------------------------------------------------------
# 2. Pull the latest container image
# ---------------------------------------------------------------------------
log "Pulling image: ${IMAGE}"
if ! docker pull "${IMAGE}"; then
  error "Failed to pull image: ${IMAGE}"
  exit 3
fi
log "Image pulled successfully."

# ---------------------------------------------------------------------------
# 3. Run the container
# ---------------------------------------------------------------------------
log "Starting container…"

# Build docker-run env-var flags for every variable that is set.
DOCKER_ENV_FLAGS=()
for var in AZURE_RESOURCE_NAME AZURE_API_KEY AZURE_ENDPOINT AZURE_DEPLOYMENT; do
  if [[ -n "${!var:-}" ]]; then
    DOCKER_ENV_FLAGS+=("-e" "${var}=${!var}")
  fi
done

# Execute: pipe the job payload into the container and capture STDOUT.
# --ipc=host is required for Chromium/Playwright shared-memory usage.
if ! CONTAINER_OUTPUT="$(echo "${JOB_PAYLOAD}" \
  | docker run -i --rm --ipc=host \
      "${DOCKER_ENV_FLAGS[@]}" \
      "${IMAGE}")"; then
  error "Container execution failed."
  exit 4
fi

log "Container finished successfully."

# ---------------------------------------------------------------------------
# 4. Return container output on STDOUT
# ---------------------------------------------------------------------------
echo "${CONTAINER_OUTPUT}"
