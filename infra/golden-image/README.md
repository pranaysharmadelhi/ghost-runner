# Ghost-Runner — Golden Image Pipeline

This directory contains everything needed to build and distribute a **Golden VM Image** for ghost-runner worker nodes using [Azure Image Builder](https://learn.microsoft.com/en-us/azure/virtual-machines/image-builder-overview).

## What the image contains

| Layer | Details |
|-------|---------|
| Base OS | Ubuntu 22.04 LTS (Canonical, Gen2) |
| Docker Engine | Installed from the official Docker repository |
| Azure CLI | Installed from the Microsoft apt repository |
| jq | For JSON processing |
| Worker script | `/opt/worker/run-job.sh` |

**No application code** is baked into the image. The worker script pulls the latest container from ACR at runtime.

## File layout

```
infra/golden-image/
├── azure-pipelines.yml          # Azure DevOps CI/CD pipeline
├── image-builder-template.json  # ARM template for Azure Image Builder
├── run-job.sh                   # Worker entry-point (deployed to /opt/worker/)
├── README.md                    # This file
└── scripts/
    ├── install-docker.sh        # Docker Engine installation
    ├── install-tools.sh         # Azure CLI + jq installation
    └── install-worker.sh        # Copies run-job.sh into /opt/worker/
```

## How it works

1. **Pipeline triggers** on any change to `infra/golden-image/**` on `main`.
2. Scripts are uploaded to Azure Blob Storage with a short-lived SAS token.
3. The ARM template is deployed, creating an Image Builder resource.
4. Image Builder spins up a build VM, runs the customization scripts, and captures the image.
5. The image is distributed to an **Azure Compute Gallery** for consumption by VMSS.

## Prerequisites

| Resource | Purpose |
|----------|---------|
| Azure Compute Gallery | Stores the golden image versions |
| Gallery Image Definition (`ghost-runner-worker`) | Must exist with `Linux` OS type, Gen2 |
| User-Assigned Managed Identity | Used by Image Builder (needs Contributor on the RG and image gallery roles) |
| Storage Account | Hosts the customization scripts during build |
| Azure DevOps Service Connection (`ghost-runner-azure-connection`) | Service principal with permissions to deploy |

## Worker script usage

The VM runs jobs by piping JSON into the worker script:

```bash
echo '{"url":"https://example.com"}' | /opt/worker/run-job.sh
```

### Required environment variables on the VM

| Variable | Description |
|----------|-------------|
| `ACR_NAME` | Azure Container Registry name |
| `ACR_LOGIN_SERVER` | ACR login server (e.g. `myacr.azurecr.io`) |
| `AZURE_RESOURCE_NAME` | Passed through to the container |
| `AZURE_API_KEY` | Passed through to the container |
| `AZURE_ENDPOINT` | Passed through to the container |
| `AZURE_DEPLOYMENT` | Passed through to the container |

These should be set via VMSS instance metadata, Key Vault references, or the orchestrator that invokes the script.

## Building locally (dry-run)

You can validate the ARM template without running a full build:

```bash
az deployment group validate \
  --resource-group ghost-runner-rg \
  --template-file infra/golden-image/image-builder-template.json \
  --parameters galleryName=ghostRunnerGallery \
               userAssignedIdentityResourceId=/subscriptions/.../identity \
               scriptsBaseUri=https://example.blob.core.windows.net/scripts
```

## Security notes

- **No secrets** are stored in scripts or templates.
- ACR access uses **Managed Identity** (`az acr login --identity`).
- No SSH keys are baked into the image.
- SAS tokens for script blobs are short-lived (4 hours).
