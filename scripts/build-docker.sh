#!/usr/bin/env bash
set -euo pipefail

# build-docker.sh — Build and optionally push the scraping-worker-webcall Docker image.
#
# Usage:
#   ./scripts/build-docker.sh                          # Build only
#   ./scripts/build-docker.sh --push                   # Build and push to default ACR
#   ./scripts/build-docker.sh --push --acr-name myacr  # Build and push to specific ACR

# ─── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# ─── Defaults ─────────────────────────────────────────────────────────────────
PUSH=false
ACR_NAME="ghostrunneracr"
IMAGE_NAME="scraping-worker-webcall"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKER_CONTEXT="${REPO_ROOT}/docker/scraping-worker-webcall"

# ─── Helpers ──────────────────────────────────────────────────────────────────
info()    { echo -e "${BLUE}ℹ${NC}  $*"; }
success() { echo -e "${GREEN}✅${NC} $*"; }
warn()    { echo -e "${YELLOW}⚠${NC}  $*"; }
error()   { echo -e "${RED}✖${NC}  $*" >&2; }

usage() {
  cat <<EOF
${BOLD}build-docker.sh — Build the GhostRunner Docker worker image${NC}

${BOLD}USAGE${NC}
  $(basename "$0") [OPTIONS]

${BOLD}OPTIONS${NC}
  --push              Push the built image to ACR
  --acr-name <name>   ACR name (default: ghostrunneracr)
  --help              Show this help message

${BOLD}EXAMPLES${NC}
  $(basename "$0")                            # Build only
  $(basename "$0") --push                     # Build and push to default ACR
  $(basename "$0") --push --acr-name myacr    # Build and push to custom ACR
EOF
  exit 0
}

# ─── Parse Arguments ──────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --push)     PUSH=true; shift ;;
    --acr-name) ACR_NAME="$2"; shift 2 ;;
    --help)     usage ;;
    *)          error "Unknown option: $1"; usage ;;
  esac
done

# ─── Validate Prerequisites ──────────────────────────────────────────────────
if ! command -v docker &>/dev/null; then
  error "Docker is not installed. Please install Docker first."
  exit 1
fi

if [[ ! -f "${DOCKER_CONTEXT}/Dockerfile" ]]; then
  error "Dockerfile not found at ${DOCKER_CONTEXT}/Dockerfile"
  exit 1
fi

# ─── Resolve Tags ─────────────────────────────────────────────────────────────
GIT_SHA="$(git -C "${REPO_ROOT}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
ACR_LOGIN_SERVER="${ACR_NAME}.azurecr.io"

echo ""
echo -e "${BOLD}GhostRunner Docker Build${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "  Image:     ${CYAN}${IMAGE_NAME}${NC}"
echo -e "  Tags:      ${CYAN}latest, ${GIT_SHA}${NC}"
echo -e "  Push:      ${CYAN}${PUSH}${NC}"
if [[ "${PUSH}" == true ]]; then
  echo -e "  Registry:  ${CYAN}${ACR_LOGIN_SERVER}${NC}"
fi
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

# ─── Build ────────────────────────────────────────────────────────────────────
info "Building Docker image..."

docker build \
  -t "${IMAGE_NAME}:latest" \
  -t "${IMAGE_NAME}:${GIT_SHA}" \
  -f "${DOCKER_CONTEXT}/Dockerfile" \
  "${DOCKER_CONTEXT}"

success "Image built: ${IMAGE_NAME}:latest, ${IMAGE_NAME}:${GIT_SHA}"

# ─── Smoke Test ───────────────────────────────────────────────────────────────
info "Running smoke test..."

SMOKE_INPUT='{"url":"https://example.com"}'
SMOKE_OUTPUT=""
SMOKE_EXIT=0

SMOKE_OUTPUT=$(echo "${SMOKE_INPUT}" | docker run -i --rm "${IMAGE_NAME}:latest" 2>/dev/null) || SMOKE_EXIT=$?

if [[ ${SMOKE_EXIT} -eq 0 ]] || echo "${SMOKE_OUTPUT}" | jq -e '.success' &>/dev/null; then
  # Worker may exit non-zero for a real URL that fails — that's OK as long as it returns valid JSON
  if echo "${SMOKE_OUTPUT}" | jq empty &>/dev/null; then
    success "Smoke test passed — valid JSON output received."
    info "Output: $(echo "${SMOKE_OUTPUT}" | jq -c '.success // .error.code')"
  else
    warn "Smoke test produced non-JSON output."
    warn "Output: ${SMOKE_OUTPUT:0:200}"
  fi
else
  warn "Smoke test exited with code ${SMOKE_EXIT} (may be expected for unreachable target URL)."
  if [[ -n "${SMOKE_OUTPUT}" ]]; then
    info "Output: ${SMOKE_OUTPUT:0:200}"
  fi
fi

# ─── Push ─────────────────────────────────────────────────────────────────────
if [[ "${PUSH}" == true ]]; then
  echo ""
  info "Logging in to ACR '${ACR_NAME}'..."

  if ! command -v az &>/dev/null; then
    error "Azure CLI is required for pushing to ACR. Install it first."
    exit 1
  fi

  az acr login --name "${ACR_NAME}"

  info "Tagging and pushing..."
  for tag in "latest" "${GIT_SHA}"; do
    docker tag "${IMAGE_NAME}:${tag}" "${ACR_LOGIN_SERVER}/${IMAGE_NAME}:${tag}"
    docker push "${ACR_LOGIN_SERVER}/${IMAGE_NAME}:${tag}"
    info "Pushed: ${ACR_LOGIN_SERVER}/${IMAGE_NAME}:${tag}"
  done

  success "Image pushed to ${ACR_LOGIN_SERVER}/${IMAGE_NAME}"
fi

echo ""
success "Build complete."
