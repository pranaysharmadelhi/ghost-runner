# GhostRunner — Distributed Browser Execution Platform

GhostRunner is a serverless, distributed browser automation platform built on Azure. It spins up
ephemeral VMs across 8 US regions, executes headless Playwright tasks inside Docker containers, and
tears everything down — all in a single HTTP request/response cycle.

```
┌──────────────────────────────────────────────────────────────────────────────┐
│                          GhostRunner Architecture                          │
├──────────────────────────────────────────────────────────────────────────────┤
│                                                                            │
│  Client                                                                    │
│    │                                                                       │
│    │ POST /api/browser-job                                                 │
│    ▼                                                                       │
│  ┌──────────────────────┐    ┌───────────────────────────────────────────┐  │
│  │  Azure Functions     │    │  Azure VMSS Fleet  (8 US regions)        │  │
│  │  Durable Orchestrator│    │                                          │  │
│  │                      │    │  ┌──────────┐  ┌──────────┐             │  │
│  │  1. Select region ───┼───▶│  │ eastus   │  │ westus2  │  ...        │  │
│  │  2. Create VM   ─────┼───▶│  │ Spot VM  │  │ Spot VM  │             │  │
│  │  3. Wait ready  ─────┼───▶│  └────┬─────┘  └──────────┘             │  │
│  │  4. RunCommand  ─────┼───▶│       │                                  │  │
│  │  5. Delete VM   ─────┼───▶│       ▼                                  │  │
│  │  6. Return JSON      │    │  ┌────────────────────────┐              │  │
│  └──────────────────────┘    │  │ run-job.sh             │              │  │
│    │                         │  │  az acr login          │              │  │
│    │ 202 Accepted            │  │  docker pull ACR image │              │  │
│    │ + statusQueryUrl        │  │  docker run -i         │              │  │
│    ▼                         │  │  ├─ Playwright/Chrome  │              │  │
│  Client polls                │  │  └─ JSON → stdout     │              │  │
│  GET /api/browser-job/{id}   │  └────────────────────────┘              │  │
│                              │                                          │  │
│                              │  Golden Image (Ubuntu 22.04)             │  │
│                              │   ├─ Docker Engine pre-installed         │  │
│                              │   ├─ Azure CLI pre-installed             │  │
│                              │   └─ /opt/worker/run-job.sh baked in    │  │
│                              └───────────────────────────────────────────┘  │
│                                                                            │
│  ┌─────────────────────────────────────────┐                               │
│  │  ACR (Premium, geo-replicated)          │                               │
│  │   └─ scraping-worker-webcall:latest   │                               │
│  │      ├─ Node 20 + Playwright + Chromium │                               │
│  │      └─ Web call browser automation   │                               │
│  └─────────────────────────────────────────┘                               │
└──────────────────────────────────────────────────────────────────────────────┘
```

## Repository Structure

```
ghost-runner/
├── functions/                        # Azure Durable Functions orchestrator (.NET 8)
│   └── BrowserOrchestrator/
│       ├── Functions/                # HTTP triggers & orchestrator
│       ├── Activities/               # Durable activity functions
│       ├── Models/                   # Request/response DTOs
│       ├── Services/                 # VMSS and region services
│       └── Extensions/              # DI registration
├── docker/                           # Docker worker images
│   └── scraping-worker-webcall/   # Playwright-based web call scraper
│       ├── lib/                     # Browser automation & input validation
│       ├── worker.js                # Entry point (reads STDIN, writes STDOUT)
│       └── Dockerfile               # Multi-stage build with Chromium
├── infra/                            # Infrastructure as Code (Bicep + ARM)
│   ├── acr/                         # Azure Container Registry (Premium)
│   ├── vmss/                        # VMSS fleet (8 regions)
│   │   └── modules/                 # Networking, identity, VMSS modules
│   ├── golden-image/                # Azure Image Builder template
│   │   └── scripts/                 # Docker, CLI, worker install scripts
│   └── shared/                      # Shared parameters and tags
├── pipelines/                        # Azure DevOps CI/CD pipelines
│   ├── templates/                   # Shared pipeline variables
│   ├── docker-build.yml             # Build → Scan → Push Docker image
│   ├── infra-deploy.yml             # Validate → Deploy ACR → Deploy VMSS
│   ├── golden-image-build.yml       # Build golden VM image
│   └── function-deploy.yml          # Build and deploy Function App
├── scripts/                          # Local utility scripts
│   ├── deploy.sh                    # Master deployment orchestrator
│   ├── build-docker.sh              # Build/push Docker worker image
│   └── test-local.sh               # Local integration test
├── docs/                             # Documentation
│   ├── architecture.md              # System architecture deep-dive
│   ├── security.md                  # Security model and threat analysis
│   ├── operations.md                # Operations runbook
│   └── development.md              # Developer guide
├── GhostRunner.sln                   # .NET solution file
└── README.md                        # This file
```

## Quick Start

### Prerequisites

| Tool | Version | Purpose |
|------|---------|---------|
| [.NET SDK](https://dot.net) | 8.0+ | Durable Functions project |
| [Azure Functions Core Tools](https://learn.microsoft.com/en-us/azure/azure-functions/functions-run-local) | 4.x | Local Functions runtime |
| [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/) | 2.50+ | Azure resource management |
| [Docker](https://www.docker.com/) | 24+ | Build and run worker images |
| [Node.js](https://nodejs.org/) | 20+ | Docker worker development |
| [Bicep CLI](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/) | Latest | Infrastructure deployment |

### Setup

```bash
# 1. Clone the repository
git clone https://github.com/pranaysharmadelhi/ghost-runner.git
cd ghost-runner

# 2. Build the Functions project
cd functions/BrowserOrchestrator
dotnet restore
dotnet build
cd ../..

# 3. Build the Docker worker locally
cd docker/scraping-worker-webcall
docker build -t scraping-worker-webcall:local .
cd ../..

# 4. Run local smoke test
echo '{"url":"https://example.com"}' | docker run -i --rm scraping-worker-webcall:local

# 5. Start Functions locally (requires Azurite or storage emulator)
cd functions/BrowserOrchestrator
func start
```

## Component Overview

| Component | Description | Docs |
|-----------|-------------|------|
| **Durable Functions Orchestrator** | .NET 8 Durable Functions that orchestrate the full VM lifecycle | [Architecture](docs/architecture.md) |
| **Docker Worker** | Node.js + Playwright container that performs browser automation | [docker/scraping-worker-webcall/README.md](docker/scraping-worker-webcall/README.md) |
| **Golden Image Pipeline** | Azure Image Builder template producing Ubuntu 22.04 images with Docker + Azure CLI | [infra/golden-image/README.md](infra/golden-image/README.md) |
| **VMSS Fleet** | Flexible-orchestration Spot VMSS across 8 US regions | [Architecture](docs/architecture.md) |
| **ACR** | Premium Container Registry with geo-replication for fast image pulls | [Architecture](docs/architecture.md) |

## Security Model

GhostRunner follows a **zero-trust, credential-free** security model:

- **No SSH keys, no passwords** — VMs have password auth disabled, no SSH access
- **Managed Identity everywhere** — VMSS uses system-assigned identity for ACR pulls
- **NSG deny-all-inbound** — Worker VMs accept zero inbound traffic
- **No public IPs** — VMs have private networking only
- **Admin user disabled** on ACR — only managed identity (RBAC) access
- **Trivy vulnerability scanning** on every Docker build
- **Content trust (Notary)** enabled on ACR

See [docs/security.md](docs/security.md) for the full security model.

## Deployment Order

Infrastructure must be deployed in this order due to resource dependencies:

```
1. ACR             →  Container registry for Docker images
2. Golden Image    →  VM image with Docker + tooling baked in
3. Docker Image    →  Build and push worker container to ACR
4. VMSS Fleet      →  Scale sets referencing golden image + ACR
5. Function App    →  Durable Functions orchestrator
```

Use `scripts/deploy.sh` for automated end-to-end deployment:

```bash
./scripts/deploy.sh \
  --subscription "your-sub-id" \
  --resource-group "rg-ghostrunner" \
  --environment prod
```

## Configuration Reference

### Orchestrator Settings (`appsettings.json`)

| Setting | Default | Description |
|---------|---------|-------------|
| `Orchestrator:SubscriptionId` | — | Azure subscription ID |
| `Orchestrator:ResourceGroupPattern` | `rg-ghostrunner-{region}` | Resource group naming pattern |
| `Orchestrator:VmssNamePattern` | `vmss-ghostrunner-{region}` | VMSS naming pattern |
| `Orchestrator:AcrName` | `ghostrunneracr` | ACR name for image pulls |
| `Orchestrator:Regions` | 8 US regions | Target deployment regions |
| `Orchestrator:MaxVmWaitSeconds` | `300` | Max time to wait for VM provisioning |
| `Orchestrator:RunCommandTimeoutSeconds` | `600` | Max time for browser job execution |

### Pipeline Variables (`pipelines/templates/common-vars.yml`)

| Variable | Value | Description |
|----------|-------|-------------|
| `ACR_NAME` | `ghostrunneracr` | ACR resource name |
| `PRIMARY_REGION` | `eastus2` | Primary deployment region |
| `SECONDARY_REGION` | `westus2` | Secondary region |
| `DOCKER_IMAGE_NAME` | `scraping-worker-webcall` | Docker image name |
| `AZURE_SERVICE_CONNECTION` | `GhostRunner-Azure-ServiceConnection` | Azure DevOps service connection |

### VM Environment Variables (set by RunCommand)

| Variable | Description |
|----------|-------------|
| `ACR_NAME` | ACR name for `az acr login` |
| `ACR_LOGIN_SERVER` | ACR FQDN (e.g., `ghostrunneracr.azurecr.io`) |
| `AZURE_RESOURCE_NAME` | Optional — passed through to Docker container |
| `AZURE_API_KEY` | Optional — passed through to Docker container |
| `AZURE_ENDPOINT` | Optional — passed through to Docker container |
| `AZURE_DEPLOYMENT` | Optional — passed through to Docker container |

### VMSS Configuration

| Parameter | Default | Description |
|-----------|---------|-------------|
| `vmSize` | `Standard_D4as_v5` | VM SKU (4 vCPU, 16 GB RAM) |
| `defaultCapacity` | `0` | Scale-to-zero by default |
| `maxCapacity` | `50` | Maximum instances per region |
| `priority` | `Spot` | Use Spot VMs for cost savings |
| `evictionPolicy` | `Deallocate` | Behavior on Spot eviction |

## API Reference

### Start a Browser Job

```bash
curl -X POST https://<function-app>.azurewebsites.net/api/browser-job \
  -H "Content-Type: application/json" \
  -H "x-functions-key: <function-key>" \
  -d '{
    "payload": {
      "url": "https://example.com"
    },
    "timeout": 300
  }'
```

**Response (202 Accepted):**
```json
{
  "instanceId": "abc123",
  "correlationId": "def456",
  "statusQueryUrl": "/api/browser-job/abc123",
  "message": "Orchestration started successfully."
}
```

### Check Job Status

```bash
curl https://<function-app>.azurewebsites.net/api/browser-job/abc123 \
  -H "x-functions-key: <function-key>"
```

**Response (completed):**
```json
{
  "success": true,
  "data": {
    "title": "Example Domain",
    "url": "https://example.com",
    "content": "This domain is for use in illustrative examples..."
  },
  "metadata": {
    "durationMs": 45000,
    "region": "eastus2",
    "vmInstanceId": "3",
    "correlationId": "def456"
  }
}
```

### Request Constraints

| Constraint | Limit |
|------------|-------|
| Max payload size | 64 KB |
| Timeout range | 1–1800 seconds |
| Max JSON nesting | 10 levels |

See [Input Constraints](docker/scraping-worker-webcall/README.md#input-constraints) and [SSRF Protection](docs/security.md#ssrf-protection) for full validation rules.

## Contributing

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/my-feature`)
3. Make changes and ensure tests pass
4. Submit a pull request targeting `main`

### Branch Policies

- All changes require a pull request
- Docker image changes trigger the `docker-build.yml` pipeline
- Infrastructure changes trigger the `infra-deploy.yml` pipeline
- Pipeline runs Trivy vulnerability scanning on all Docker builds

### Code Style

- **C# (.NET 8)**: Follow standard .NET conventions; nullable reference types enabled
- **JavaScript (Node.js 20)**: Strict mode; all logs to stderr, structured JSON output to stdout
- **Bicep**: Follow [Bicep best practices](https://learn.microsoft.com/en-us/azure/azure-resource-manager/bicep/best-practices)
- **Shell scripts**: `set -euo pipefail`; ShellCheck clean

## License

Private repository — all rights reserved.
# ghost-runner
