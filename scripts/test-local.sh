#!/usr/bin/env bash
set -euo pipefail

# test-local.sh — Build the Docker worker image locally and run integration tests.
#
# Tests:
#   1. Valid input      → expects valid JSON output with 'success' field
#   2. Empty input      → expects error JSON with EMPTY_INPUT code
#   3. Invalid JSON     → expects error JSON with INVALID_JSON code
#   4. Empty object     → expects error JSON with INVALID_INPUT code

# ─── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

# ─── Defaults ─────────────────────────────────────────────────────────────────
IMAGE_NAME="scraping-worker-webcall"
IMAGE_TAG="test-local"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DOCKER_CONTEXT="${REPO_ROOT}/docker/scraping-worker-webcall"

PASS_COUNT=0
FAIL_COUNT=0
TOTAL_COUNT=0

# ─── Helpers ──────────────────────────────────────────────────────────────────
info()    { echo -e "${BLUE}ℹ${NC}  $*"; }
success() { echo -e "${GREEN}✅${NC} $*"; }
warn()    { echo -e "${YELLOW}⚠${NC}  $*"; }
error()   { echo -e "${RED}✖${NC}  $*" >&2; }

run_test() {
  local test_name="$1"
  local input="$2"
  local expect_field="$3"      # jq expression to validate (e.g., '.success', '.error.code')
  local expect_value="$4"      # expected value from the jq expression

  TOTAL_COUNT=$((TOTAL_COUNT + 1))

  echo ""
  echo -e "${BOLD}── Test ${TOTAL_COUNT}: ${test_name} ──${NC}"
  info "Input: ${input:0:100}"

  local output=""
  local exit_code=0

  output=$(echo "${input}" | docker run -i --rm "${IMAGE_NAME}:${IMAGE_TAG}" 2>/dev/null) || exit_code=$?

  # Validate that output is valid JSON
  if ! echo "${output}" | jq empty &>/dev/null; then
    error "FAIL — Output is not valid JSON"
    error "Output: ${output:0:300}"
    FAIL_COUNT=$((FAIL_COUNT + 1))
    return
  fi

  # Extract the field value
  local actual_value
  actual_value=$(echo "${output}" | jq -r "${expect_field}" 2>/dev/null || echo "__JQ_ERROR__")

  if [[ "${actual_value}" == "${expect_value}" ]]; then
    success "PASS — ${expect_field} = ${expect_value}"
    PASS_COUNT=$((PASS_COUNT + 1))
  else
    error "FAIL — Expected ${expect_field} = '${expect_value}', got '${actual_value}'"
    error "Full output: $(echo "${output}" | jq -c . 2>/dev/null || echo "${output:0:300}")"
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
}

# ─── Build Image ──────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}GhostRunner Local Test Suite${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

info "Building Docker image: ${IMAGE_NAME}:${IMAGE_TAG}..."

if ! docker build \
  -t "${IMAGE_NAME}:${IMAGE_TAG}" \
  -f "${DOCKER_CONTEXT}/Dockerfile" \
  "${DOCKER_CONTEXT}" \
  --quiet; then
  error "Docker build failed!"
  exit 1
fi

success "Image built: ${IMAGE_NAME}:${IMAGE_TAG}"

# ─── Run Tests ────────────────────────────────────────────────────────────────

# Test 1: Valid input (browser will fail to connect to real URL, but should return structured JSON)
run_test \
  "Valid input — structured JSON response" \
  '{"url":"https://example.com"}' \
  ".success" \
  "false"
# Note: We expect success=false because the target URL likely isn't reachable in test,
# but the important thing is that we get valid structured JSON back.

# Test 2: Empty input
run_test \
  "Empty input — EMPTY_INPUT error" \
  "" \
  ".error.code" \
  "EMPTY_INPUT"

# Test 3: Invalid JSON
run_test \
  "Invalid JSON — INVALID_JSON error" \
  "this-is-not-json" \
  ".error.code" \
  "INVALID_JSON"

# Test 4: Empty object (no fields)
run_test \
  "Empty object — INVALID_INPUT error" \
  '{}' \
  ".error.code" \
  "INVALID_INPUT"

# ─── Summary ──────────────────────────────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "${BOLD}Results: ${PASS_COUNT}/${TOTAL_COUNT} passed${NC}"

if [[ ${FAIL_COUNT} -gt 0 ]]; then
  echo -e "${RED}${FAIL_COUNT} test(s) failed.${NC}"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 1
else
  echo -e "${GREEN}All tests passed!${NC}"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  exit 0
fi
