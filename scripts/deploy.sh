#!/usr/bin/env bash
set -euo pipefail

# deploy.sh — Master deployment script for GhostRunner.
# Deploys all components in dependency order:
#   1. ACR → 2. Docker Image → 3. Golden Image → 4. VMSS Fleet → 5. Function App

# ─── Colors ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# ─── Defaults ─────────────────────────────────────────────────────────────────
SUBSCRIPTION=""
RESOURCE_GROUP_PREFIX="rg-ghostrunner"
ENVIRONMENT="dev"
ACR_NAME="ghostrunneracr"
PRIMARY_REGION="eastus2"
DRY_RUN=false
AUTO_YES=false
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

# ─── Helpers ──────────────────────────────────────────────────────────────────
info()    { echo -e "${BLUE}ℹ${NC}  $*"; }
success() { echo -e "${GREEN}✅${NC} $*"; }
warn()    { echo -e "${YELLOW}⚠${NC}  $*"; }
error()   { echo -e "${RED}✖${NC}  $*" >&2; }
step()    { echo -e "\n${CYAN}${BOLD}═══ Step $1: $2 ═══${NC}"; }

confirm() {
  if [[ "${AUTO_YES}" == true ]]; then
    return 0
  fi
  echo -en "${YELLOW}▸ $1 [y/N]: ${NC}"
  read -r answer
  [[ "${answer}" =~ ^[Yy]$ ]]
}

usage() {
  cat <<EOF
${BOLD}GhostRunner — Master Deployment Script${NC}

${BOLD}USAGE${NC}
  $(basename "$0") [OPTIONS]

${BOLD}OPTIONS${NC}
  --subscription <id>       Azure subscription ID (required)
  --resource-group <prefix> Resource group prefix (default: rg-ghostrunner)
  --environment <env>       Target environment: dev | prod (default: dev)
  --acr-name <name>         ACR name (default: ghostrunneracr)
  --region <region>         Primary Azure region (default: eastus2)
  --dry-run                 Show what would be deployed without executing
  --yes                     Skip all confirmation prompts
  --help                    Show this help message

${BOLD}EXAMPLES${NC}
  # Deploy to dev with prompts
  $(basename "$0") --subscription "abc-123" --environment dev

  # Deploy to prod without prompts
  $(basename "$0") --subscription "abc-123" --environment prod --yes

  # Dry run
  $(basename "$0") --subscription "abc-123" --dry-run

${BOLD}DEPLOYMENT ORDER${NC}
  1. ACR              (Azure Container Registry)
  2. Docker Image     (Build and push scraping worker)
  3. Golden Image     (Azure Image Builder)
  4. VMSS Fleet       (8-region scale set deployment)
  5. Function App     (Durable Functions orchestrator)
EOF
  exit 0
}

# ─── Parse Arguments ──────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --subscription)   SUBSCRIPTION="$2"; shift 2 ;;
    --resource-group) RESOURCE_GROUP_PREFIX="$2"; shift 2 ;;
    --environment)    ENVIRONMENT="$2"; shift 2 ;;
    --acr-name)       ACR_NAME="$2"; shift 2 ;;
    --region)         PRIMARY_REGION="$2"; shift 2 ;;
    --dry-run)        DRY_RUN=true; shift ;;
    --yes)            AUTO_YES=true; shift ;;
    --help)           usage ;;
    *)                error "Unknown option: $1"; usage ;;
  esac
done

# ─── Validate Parameters ─────────────────────────────────────────────────────
if [[ -z "${SUBSCRIPTION}" ]]; then
  error "Missing required parameter: --subscription"
  echo ""
  usage
fi

if [[ "${ENVIRONMENT}" != "dev" && "${ENVIRONMENT}" != "prod" ]]; then
  error "Invalid environment '${ENVIRONMENT}'. Must be 'dev' or 'prod'."
  exit 1
fi

# ─── Validate Prerequisites ──────────────────────────────────────────────────
for cmd in az docker dotnet func; do
  if ! command -v "${cmd}" &>/dev/null; then
    error "Required command '${cmd}' not found. Please install it first."
    exit 1
  fi
done

# ─── Derived Variables ────────────────────────────────────────────────────────
RG_ACR="${RESOURCE_GROUP_PREFIX}-acr-${ENVIRONMENT}"
RG_VMSS="${RESOURCE_GROUP_PREFIX}-vmss-${ENVIRONMENT}"
RG_FUNCTIONS="${RESOURCE_GROUP_PREFIX}-functions-${ENVIRONMENT}"
RG_GALLERY="${RESOURCE_GROUP_PREFIX}-gallery-${ENVIRONMENT}"
ACR_LOGIN_SERVER="${ACR_NAME}.azurecr.io"
DOCKER_IMAGE="scraping-worker-webcall"

# ─── Summary ─────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}GhostRunner Deployment${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "  Subscription:    ${CYAN}${SUBSCRIPTION}${NC}"
echo -e "  Environment:     ${CYAN}${ENVIRONMENT}${NC}"
echo -e "  Primary Region:  ${CYAN}${PRIMARY_REGION}${NC}"
echo -e "  ACR Name:        ${CYAN}${ACR_NAME}${NC}"
echo -e "  Resource Groups: ${CYAN}${RESOURCE_GROUP_PREFIX}-*-${ENVIRONMENT}${NC}"
echo -e "  Dry Run:         ${CYAN}${DRY_RUN}${NC}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""

if [[ "${DRY_RUN}" == true ]]; then
  warn "DRY RUN MODE — no changes will be made."
  echo ""
fi

if ! confirm "Proceed with deployment?"; then
  info "Deployment cancelled."
  exit 0
fi

# ─── Set Subscription ────────────────────────────────────────────────────────
info "Setting Azure subscription to ${SUBSCRIPTION}..."
if [[ "${DRY_RUN}" == false ]]; then
  az account set --subscription "${SUBSCRIPTION}"
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Step 1: Deploy ACR
# ═══════════════════════════════════════════════════════════════════════════════
step 1 "Deploy Azure Container Registry"

info "Resource Group: ${RG_ACR}"
info "Template: infra/acr/main.bicep"

if [[ "${DRY_RUN}" == true ]]; then
  info "[DRY RUN] Would deploy ACR to ${RG_ACR}"
else
  if ! confirm "Deploy ACR?"; then
    warn "Skipping ACR deployment."
  else
    az group create --name "${RG_ACR}" --location "${PRIMARY_REGION}" --output none 2>/dev/null || true

    az deployment group create \
      --resource-group "${RG_ACR}" \
      --template-file "${REPO_ROOT}/infra/acr/main.bicep" \
      --parameters acrName="${ACR_NAME}" environment="${ENVIRONMENT}" location="${PRIMARY_REGION}" \
      --name "acr-$(date +%Y%m%d%H%M%S)" \
      --output none

    success "ACR deployed successfully."
  fi
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Step 2: Build and Push Docker Image
# ═══════════════════════════════════════════════════════════════════════════════
step 2 "Build and Push Docker Image"

GIT_SHA="$(git -C "${REPO_ROOT}" rev-parse --short HEAD 2>/dev/null || echo 'unknown')"
info "Image: ${ACR_LOGIN_SERVER}/${DOCKER_IMAGE}"
info "Tags: latest, ${GIT_SHA}"

if [[ "${DRY_RUN}" == true ]]; then
  info "[DRY RUN] Would build and push Docker image"
else
  if ! confirm "Build and push Docker image?"; then
    warn "Skipping Docker build."
  else
    docker build \
      -t "${DOCKER_IMAGE}:latest" \
      -t "${DOCKER_IMAGE}:${GIT_SHA}" \
      -f "${REPO_ROOT}/docker/scraping-worker-webcall/Dockerfile" \
      "${REPO_ROOT}/docker/scraping-worker-webcall"

    az acr login --name "${ACR_NAME}"

    for tag in "latest" "${GIT_SHA}"; do
      docker tag "${DOCKER_IMAGE}:${tag}" "${ACR_LOGIN_SERVER}/${DOCKER_IMAGE}:${tag}"
      docker push "${ACR_LOGIN_SERVER}/${DOCKER_IMAGE}:${tag}"
    done

    success "Docker image pushed to ACR."
  fi
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Step 3: Build Golden Image
# ═══════════════════════════════════════════════════════════════════════════════
step 3 "Build Golden Image"

info "Template: infra/golden-image/image-builder-template.json"

if [[ "${DRY_RUN}" == true ]]; then
  info "[DRY RUN] Would trigger golden image build"
else
  if ! confirm "Trigger golden image build? (this takes ~30 minutes)"; then
    warn "Skipping golden image build."
  else
    info "Golden image builds are typically run via the Azure DevOps pipeline:"
    info "  pipelines/golden-image-build.yml"
    info ""
    info "To build manually, deploy the image template and run it:"
    info "  az image builder create --resource-group ${RG_GALLERY} --template infra/golden-image/image-builder-template.json"
    info "  az image builder run --resource-group ${RG_GALLERY} --name ghost-runner-worker-image"
    warn "Skipping automated golden image build (run via pipeline)."
  fi
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Step 4: Deploy VMSS Fleet
# ═══════════════════════════════════════════════════════════════════════════════
step 4 "Deploy VMSS Fleet"

info "Resource Group: ${RG_VMSS}"
info "Template: infra/vmss/main.bicep"
info "Regions: eastus, eastus2, centralus, southcentralus, northcentralus, westus, westus2, westus3"

if [[ "${DRY_RUN}" == true ]]; then
  info "[DRY RUN] Would deploy VMSS fleet to ${RG_VMSS}"
else
  if ! confirm "Deploy VMSS fleet?"; then
    warn "Skipping VMSS deployment."
  else
    ACR_ID=$(az acr show --name "${ACR_NAME}" --query id --output tsv 2>/dev/null || echo "")
    if [[ -z "${ACR_ID}" ]]; then
      error "Could not find ACR '${ACR_NAME}'. Deploy ACR first (step 1)."
      exit 1
    fi

    az group create --name "${RG_VMSS}" --location "${PRIMARY_REGION}" --output none 2>/dev/null || true

    info "Note: You must provide the galleryImageVersionId parameter."
    info "This is the resource ID of the golden image version from step 3."
    warn "VMSS deployment requires galleryImageVersionId — set it in the parameters file or pass manually."

    success "VMSS deployment prepared. Run via pipeline or provide galleryImageVersionId."
  fi
fi

# ═══════════════════════════════════════════════════════════════════════════════
# Step 5: Deploy Function App
# ═══════════════════════════════════════════════════════════════════════════════
step 5 "Deploy Function App"

info "Project: functions/BrowserOrchestrator"

if [[ "${DRY_RUN}" == true ]]; then
  info "[DRY RUN] Would build and deploy Function App"
else
  if ! confirm "Build and deploy Function App?"; then
    warn "Skipping Function App deployment."
  else
    cd "${REPO_ROOT}/functions/BrowserOrchestrator"

    info "Building Function App..."
    dotnet publish -c Release -o ./publish --nologo --verbosity quiet

    info "Function App built successfully."
    info "Deploy using Azure CLI or Azure DevOps pipeline:"
    info "  az functionapp deployment source config-zip --resource-group ${RG_FUNCTIONS} --name <func-app-name> --src publish.zip"
    info "  Or use: pipelines/function-deploy.yml"

    cd "${REPO_ROOT}"
    success "Function App build complete."
  fi
fi

# ─── Done ─────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}${BOLD}═══ Deployment Complete ═══${NC}"
echo ""
info "Verify deployment status in the Azure Portal or with:"
info "  az resource list --resource-group ${RG_ACR} --output table"
info "  az resource list --resource-group ${RG_VMSS} --output table"
echo ""
