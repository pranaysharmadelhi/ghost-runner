# GhostRunner – Azure DevOps Pipelines

This directory contains CI/CD pipelines for the GhostRunner project.

## Pipelines

| File | Purpose | Trigger |
|------|---------|---------|
| `docker-build.yml` | Build, scan & push Docker images to ACR | `docker/scraping-worker-webcall/**` changes |
| `infra-deploy.yml` | Deploy infrastructure via Bicep (ACR → VMSS) | `infra/**` changes + manual |
| `golden-image-build.yml` | Build golden VM image & distribute via Compute Gallery | `infra/golden-image/**` changes |
| `function-deploy.yml` | Build, test & deploy Azure Functions (dev → staging → prod) | `functions/**` changes |
| `templates/common-vars.yml` | Shared variables used by all pipelines | — |

## Prerequisites

### Service Connection

Create an Azure DevOps service connection named **`GhostRunner-Azure-ServiceConnection`** with permissions to:

- Manage Azure Container Registry
- Deploy Bicep / ARM templates
- Run Azure Image Builder
- Deploy Azure Functions

### Environments

Create the following environments in Azure DevOps (with approval gates as needed):

| Environment | Used By |
|---|---|
| `ghostrunner-dev` | `infra-deploy`, `function-deploy` |
| `ghostrunner-staging` | `function-deploy` |
| `ghostrunner-prod` | `infra-deploy`, `golden-image-build`, `function-deploy` |

### Variable Groups (optional)

For secrets and environment-specific overrides, create Azure DevOps variable groups (Library) and link them in each pipeline.

## Pipeline Details

### docker-build.yml

Three-stage pipeline: **Build → Scan → Push**.

- **Build** – builds the Docker image and exports it as an artifact.
- **Scan** – loads the image and runs [Trivy](https://aquasecurity.github.io/trivy/) for HIGH/CRITICAL vulnerabilities.
- **Push** – tags with `BuildId`, `latest`, and git short SHA; pushes to ACR. *Only runs on `main`.*

### infra-deploy.yml

Three-stage pipeline: **Validate → Deploy ACR → Deploy VMSS**.

- Runs `az bicep build` to lint all templates.
- Runs `what-if` before every deployment.
- Uses Azure DevOps environments for approval gates.
- Parameterised for `dev` / `prod`.

### golden-image-build.yml

Four-stage pipeline: **Prepare → Build → Distribute → Update VMSS**.

- Creates/updates Image Builder template from Bicep.
- Runs the image build (can take 30-60 min).
- Verifies the image version in the Compute Gallery.
- Updates the VMSS model and starts a rolling upgrade.

### function-deploy.yml

Four-stage pipeline: **Build → Dev → Staging → Prod**.

- .NET 8 build with test results published to Azure DevOps.
- Staging deploys to a deployment slot; production swaps slots.
- Smoke tests at every stage via `/api/health`.
- Production deploy gated by `deployToProd` parameter.

## Shared Variables (`templates/common-vars.yml`)

| Variable | Description |
|---|---|
| `ACR_NAME` | Azure Container Registry name |
| `ACR_LOGIN_SERVER` | Full ACR login server URL |
| `AZURE_SERVICE_CONNECTION` | Azure DevOps service connection |
| `RG_PREFIX` | Resource group naming prefix |
| `PRIMARY_REGION` | Primary Azure region (`eastus2`) |
| `SECONDARY_REGION` | Secondary Azure region (`westus2`) |
| `COMMON_TAGS` | JSON tags applied to all resources |
