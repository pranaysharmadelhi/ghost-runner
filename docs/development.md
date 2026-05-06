# Developer Guide — GhostRunner

## Local Development Setup

### Prerequisites

Install the following tools:

```bash
# .NET 8 SDK
# https://dot.net/download
dotnet --version  # 8.0+

# Azure Functions Core Tools v4
# https://learn.microsoft.com/en-us/azure/azure-functions/functions-run-local
func --version  # 4.x

# Node.js 20
# https://nodejs.org/
node --version  # v20+

# Docker
# https://www.docker.com/products/docker-desktop/
docker --version  # 24+

# Azure CLI
# https://learn.microsoft.com/en-us/cli/azure/install-azure-cli
az --version  # 2.50+
```

### Repository Setup

```bash
git clone https://github.com/pranaysharmadelhi/ghost-runner.git
cd ghost-runner

# Restore .NET dependencies
cd functions/BrowserOrchestrator
dotnet restore
cd ../..

# Install Docker worker dependencies (for local development)
cd docker/scraping-worker-webcall
npm install
cd ../..
```

## Running the Durable Functions Locally

### 1. Start Azurite (Storage Emulator)

Durable Functions requires Azure Storage. Use Azurite for local development:

```bash
# Install Azurite globally
npm install -g azurite

# Start Azurite
azurite --silent --location ./azurite-data --debug ./azurite-debug.log
```

### 2. Configure Local Settings

The local settings file is pre-configured for development:

```bash
cat functions/BrowserOrchestrator/local.settings.json
```

Ensure `AzureWebJobsStorage` points to Azurite:
```json
{
  "IsEncrypted": false,
  "Values": {
    "AzureWebJobsStorage": "UseDevelopmentStorage=true",
    "FUNCTIONS_WORKER_RUNTIME": "dotnet-isolated"
  }
}
```

### 3. Configure Orchestrator Settings

Edit `functions/BrowserOrchestrator/appsettings.Development.json` with your Azure subscription
details for testing against real Azure resources:

```json
{
  "Orchestrator": {
    "SubscriptionId": "your-subscription-id",
    "Regions": ["eastus2"],
    "MaxVmWaitSeconds": 300,
    "RunCommandTimeoutSeconds": 600
  }
}
```

### 4. Start the Function App

```bash
cd functions/BrowserOrchestrator
func start
```

The app starts at `http://localhost:7071`. Test with:

```bash
curl -X POST http://localhost:7071/api/browser-job \
  -H "Content-Type: application/json" \
  -d '{"payload": {"url": "https://example.com"}}'
```

**Note:** Local execution will attempt to create real Azure VMs if the orchestrator settings
point to a valid subscription. Use a dev/test subscription.

## Building and Testing the Docker Worker Locally

### Build the Image

```bash
cd docker/scraping-worker-webcall

# Build locally
docker build -t scraping-worker-webcall:local .
```

### Run with Sample Input

```bash
# Smoke test — the worker will attempt to navigate to the target URL
echo '{"url":"https://example.com"}' | docker run -i --rm --ipc=host \
  scraping-worker-webcall:local
```

### Expected Output Format

On success:
```json
{
  "success": true,
  "data": {
    "title": "Example Domain",
    "url": "https://example.com",
    "content": "This domain is for use in illustrative examples..."
  },
  "metadata": {
    "duration_ms": 12345,
    "worker_version": "1.0.0"
  }
}
```

On failure:
```json
{
  "success": false,
  "error": {
    "code": "BROWSER_TIMEOUT",
    "message": "Page operation timed out after 30000ms",
    "retryable": true
  },
  "metadata": {
    "duration_ms": 30500,
    "worker_version": "1.0.0"
  }
}
```

### Run the Worker Without Docker (Node.js directly)

For faster iteration on the JavaScript code:

```bash
cd docker/scraping-worker-webcall
npm install
npx playwright install chromium

echo '{"url":"https://example.com"}' | node worker.js
```

### Input Validation Test

```bash
# Missing required field
echo '{}' | docker run -i --rm scraping-worker-webcall:local
# Expected: {"success":false,"error":{"code":"INVALID_INPUT",...}}

# Invalid JSON
echo 'not-json' | docker run -i --rm scraping-worker-webcall:local
# Expected: {"success":false,"error":{"code":"INVALID_JSON",...}}
```

### Automated Local Testing

Use the provided test script:

```bash
./scripts/test-local.sh
```

This builds the Docker image, runs multiple test cases, and validates JSON output.

## Running End-to-End Tests

End-to-end testing requires a deployed Azure environment (dev subscription).

### 1. Deploy Dev Infrastructure

```bash
./scripts/deploy.sh \
  --subscription "your-dev-sub-id" \
  --resource-group "rg-ghostrunner" \
  --environment dev
```

### 2. Run an E2E Test

```bash
# Get the Function App URL and key
FUNC_URL="https://your-func-app.azurewebsites.net"
FUNC_KEY="your-function-key"

# Submit a job
RESPONSE=$(curl -s -X POST "${FUNC_URL}/api/browser-job" \
  -H "Content-Type: application/json" \
  -H "x-functions-key: ${FUNC_KEY}" \
  -d '{"payload":{"url":"https://example.com"}}')

INSTANCE_ID=$(echo "$RESPONSE" | jq -r '.instanceId')
echo "Orchestration started: ${INSTANCE_ID}"

# Poll for completion
while true; do
  STATUS=$(curl -s "${FUNC_URL}/api/browser-job/${INSTANCE_ID}" \
    -H "x-functions-key: ${FUNC_KEY}")
  RUNTIME_STATUS=$(echo "$STATUS" | jq -r '.runtimeStatus // empty')

  if [[ "$RUNTIME_STATUS" == "Completed" || "$RUNTIME_STATUS" == "Failed" ]]; then
    echo "$STATUS" | jq .
    break
  fi

  echo "Status: ${RUNTIME_STATUS:-Pending}... waiting 10s"
  sleep 10
done
```

## PR Workflow

### Branch Strategy

1. Create a feature branch from `main`
2. Make changes and commit
3. Push and open a pull request
4. Automated pipelines run on PR:
   - **Docker changes** → `docker-build.yml` (Build + Trivy scan, no push)
   - **Infra changes** → `infra-deploy.yml` (Validate + Bicep build, no deploy)
5. On merge to `main`:
   - Docker pipeline pushes to ACR
   - Infra pipeline deploys to target environment

### Commit Guidelines

- Use conventional commits: `feat:`, `fix:`, `docs:`, `infra:`, `ci:`
- Keep changes focused — one feature/fix per PR
- Update documentation if behavior changes

## Pipeline Descriptions

### `pipelines/docker-build.yml`

**Trigger:** Changes to `docker/scraping-worker-webcall/**`

| Stage | PR | Main |
|-------|-----|------|
| **Build** | ✅ Build image | ✅ Build image |
| **Scan** | ✅ Trivy vulnerability scan | ✅ Trivy vulnerability scan |
| **Push** | ❌ Skipped | ✅ Push to ACR with tags |

### `pipelines/infra-deploy.yml`

**Trigger:** Changes to `infra/**`

| Stage | PR | Main |
|-------|-----|------|
| **Validate** | ✅ Bicep build + lint | ✅ Bicep build + lint |
| **DeployACR** | ❌ Skipped | ✅ What-If + Deploy |
| **DeployVMSS** | ❌ Skipped | ✅ What-If + Deploy |

### `pipelines/golden-image-build.yml`

**Trigger:** Changes to `infra/golden-image/**` (or manual)

Builds a new golden VM image using Azure Image Builder and publishes it to the Compute Gallery.

### `pipelines/function-deploy.yml`

**Trigger:** Changes to `functions/**`

Builds the .NET 8 Function App and deploys to Azure Functions.

## Project Structure Deep-Dive

### Functions Project (`functions/BrowserOrchestrator/`)

```
BrowserOrchestrator/
├── Program.cs                          # Host builder + DI setup
├── Functions/
│   ├── HttpStartFunction.cs            # POST /api/browser-job (HTTP trigger)
│   ├── BrowserJobOrchestrator.cs       # Durable orchestrator (6-step workflow)
│   └── StatusQueryFunction.cs          # GET /api/browser-job/{id} (status query)
├── Activities/
│   ├── SelectRegionActivity.cs         # Pick random region
│   ├── CreateEphemeralVmActivity.cs    # Scale up VMSS, find new instance
│   ├── WaitForVmReadyActivity.cs       # Poll until VM is Succeeded
│   ├── RunBrowserJobActivity.cs        # Execute RunCommand on VM
│   └── DeleteVmActivity.cs             # Delete VM instance (fire-and-forget)
├── Services/
│   ├── IVmScaleSetService.cs           # VMSS operations interface
│   ├── VmScaleSetService.cs            # ARM SDK implementation
│   ├── IRegionSelector.cs              # Region selection interface
│   └── RegionSelector.cs               # Random region selector
├── Models/
│   ├── BrowserJobRequest.cs            # Input DTO with validation
│   ├── BrowserJobResult.cs             # Output DTO with success/error/metadata
│   ├── VmInstanceInfo.cs               # VM identity for cross-activity tracking
│   ├── RunCommandResult.cs             # stdout/stderr/exitCode from RunCommand
│   └── OrchestratorConfig.cs           # Configuration POCO
└── Extensions/
    └── ServiceCollectionExtensions.cs  # DI registration (ArmClient, services)
```

### Docker Worker (`docker/scraping-worker-webcall/`)

```
scraping-worker-webcall/
├── worker.js                   # Entry point: reads STDIN → runs automation → writes STDOUT
├── lib/
│   ├── browser-automation.js   # Playwright browser automation + error classification
│   ├── input-validator.js      # Input validation and sanitization
│   └── url-validator.js        # SSRF protection and URL validation
├── Dockerfile                  # Multi-stage build: deps → runtime with Chromium
├── package.json                # Node.js 20, Playwright dependency
└── .dockerignore               # Excludes node_modules, .git, etc.
```

### Key Design Patterns

1. **STDIN/STDOUT contract** — Worker reads JSON from STDIN, writes JSON to STDOUT, logs to STDERR
2. **Error classification** — All errors are classified with a code, message, and retryable flag
3. **Correlation IDs** — Every request carries a `correlationId` through the entire pipeline
4. **Durable orchestration** — Fault-tolerant workflow with automatic replay on failure
5. **Fire-and-forget cleanup** — VM deletion never fails the parent orchestration
