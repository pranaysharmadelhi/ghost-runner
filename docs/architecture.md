# Architecture — GhostRunner

## System Overview

GhostRunner is a **distributed browser execution platform** that turns HTTP requests into headless
browser automation results. The system provisions ephemeral VMs on-demand, executes Playwright-based
browser tasks inside Docker containers, and returns structured JSON — all within a single
request/response cycle.

### Design Principles

1. **Ephemeral by default** — Every VM is created for a single job and deleted immediately after
2. **Zero trust** — No SSH, no passwords, no secrets in code; managed identity everywhere
3. **Scale to zero** — No idle infrastructure; VMs spin up only when work arrives
4. **Geo-distributed** — 8 US regions for low-latency and high availability
5. **Immutable infrastructure** — Golden images are versioned and never mutated in place
6. **Fail-safe cleanup** — VM deletion runs in a `finally` block; orchestrator never leaks VMs

## Component Interaction

```
┌─────────────────────────────────────────────────────────────────────────┐
│                                                                         │
│  ┌─────────┐   POST /api/browser-job   ┌───────────────────────────┐   │
│  │  Client  │ ───────────────────────▶  │  HttpStartFunction        │   │
│  │          │ ◀──── 202 + instanceId ── │  (HTTP Trigger)           │   │
│  └────┬─────┘                           └───────────┬───────────────┘   │
│       │                                             │                   │
│       │ GET /api/browser-job/{id}                   │ Starts             │
│       │                                             ▼                   │
│       │                                 ┌───────────────────────────┐   │
│       │                                 │  BrowserJobOrchestrator   │   │
│       │                                 │  (Durable Orchestrator)   │   │
│       │                                 │                           │   │
│  ┌────┴─────┐                           │  ┌─ SelectRegionActivity  │   │
│  │  Status  │                           │  │   (random from 8)      │   │
│  │  Query   │◀── reads status ──────────│  │                        │   │
│  │  Function│                           │  ├─ CreateEphemeralVm     │   │
│  └──────────┘                           │  │   Activity (3 retries) │   │
│                                         │  │                        │   │
│                                         │  ├─ WaitForVmReady        │   │
│                                         │  │   Activity (poll 10s)  │   │
│                                         │  │                        │   │
│                                         │  ├─ RunBrowserJob         │   │
│                                         │  │   Activity (RunCmd)    │   │
│                                         │  │                        │   │
│                                         │  └─ DeleteVmActivity      │   │
│                                         │     (always, finally)     │   │
│                                         └───────────────────────────┘   │
│                                                     │                   │
│                         ┌───────────────────────────┘                   │
│                         │ Azure ARM API                                 │
│                         ▼                                               │
│  ┌──────────────────────────────────────────────────────────────────┐   │
│  │  VMSS Fleet (Flexible Orchestration, Spot VMs)                  │   │
│  │                                                                  │   │
│  │  eastus │ eastus2 │ centralus │ southcentralus                  │   │
│  │  northcentralus │ westus │ westus2 │ westus3                    │   │
│  │                                                                  │   │
│  │  Each VMSS:                                                      │   │
│  │   ├─ Scale-to-zero (defaultCapacity: 0)                         │   │
│  │   ├─ Spot priority (pay up to on-demand price)                  │   │
│  │   ├─ Ephemeral OS disk (local SSD, no managed disk I/O)         │   │
│  │   ├─ System-assigned managed identity                           │   │
│  │   ├─ AcrPull RBAC role on ACR                                   │   │
│  │   └─ Golden image with Docker + Azure CLI baked in              │   │
│  └──────────────────────────────────────────────────────────────────┘   │
│                         │                                               │
│                         │ VM boots → cloud-init starts Docker           │
│                         │ RunCommand executes /opt/worker/run-job.sh    │
│                         ▼                                               │
│  ┌──────────────────────────────────────────────────────────────────┐   │
│  │  Worker VM Execution                                            │   │
│  │                                                                  │   │
│  │  run-job.sh:                                                     │   │
│  │   1. Read JSON payload from STDIN                               │   │
│  │   2. az acr login --name ghostrunneracr --identity              │   │
│  │   3. docker pull ghostrunneracr.azurecr.io/                      │   │
│  │      scraping-worker-webcall:latest                              │   │
│  │   4. echo <base64> | base64 -d | docker run -i --rm --ipc=host  │   │
│  │   5. Return container STDOUT                                    │   │
│  └──────────────────────────────────────────────────────────────────┘   │
│                         │                                               │
│                         ▼                                               │
│  ┌──────────────────────────────────────────────────────────────────┐   │
│  │  ACR (Premium, geo-replicated)                                  │   │
│  │   ├─ scraping-worker-webcall:latest                           │   │
│  │   ├─ Notary content trust enabled                               │   │
│  │   ├─ 30-day retention policy                                    │   │
│  │   └─ Replicated to 5 additional US regions                      │   │
│  └──────────────────────────────────────────────────────────────────┘   │
│                                                                         │
└─────────────────────────────────────────────────────────────────────────┘
```

## Data Flow — Request Lifecycle

### Step-by-step walkthrough

| Step | Component | Action | Duration (est.) |
|------|-----------|--------|-----------------|
| 1 | **Client** | `POST /api/browser-job` with JSON body | — |
| 2 | **HttpStartFunction** | Validates input, assigns correlationId, starts orchestration | ~100 ms |
| 3 | **HttpStartFunction** | Returns `202 Accepted` with `instanceId` and `statusQueryUrl` | — |
| 4 | **SelectRegionActivity** | Randomly selects one of 8 configured US regions | ~10 ms |
| 5 | **CreateEphemeralVmActivity** | Calls VMSS API to scale up capacity by 1 in selected region | 30–60 s |
| 6 | **WaitForVmReadyActivity** | Polls VM provisioning state every 10s until `Succeeded` | 30–120 s |
| 7 | **RunBrowserJobActivity** | Executes `RunCommand` on VM: `echo <base64> \| base64 -d \| /opt/worker/run-job.sh` | — |
| 7a | **run-job.sh** | Authenticates to ACR via managed identity | 2–5 s |
| 7b | **run-job.sh** | Pulls Docker image (cached on subsequent runs within same image) | 5–30 s |
| 7c | **Docker container** | Launches headless Chromium, navigates, scrapes, returns JSON | 10–60 s |
| 8 | **RunBrowserJobActivity** | Receives STDOUT from RunCommand, returns to orchestrator | — |
| 9 | **DeleteVmActivity** | Deletes the VM instance from VMSS (runs in `finally`, fire-and-forget) | 10–30 s |
| 10 | **BrowserJobOrchestrator** | Parses result JSON, wraps in `BrowserJobResult` | ~10 ms |
| 11 | **Client** | Polls `GET /api/browser-job/{id}`, receives final result | — |

**Total estimated latency: 90–300 seconds** (dominated by VM provisioning and browser execution).

## Azure Resource Topology

```
Subscription
├── rg-ghostrunner-acr-{env}
│   └── ghostrunneracr (ACR Premium)
│       └── Geo-replications: eastus2, centralus, southcentralus, westus2, westus3
│
├── rg-ghostrunner-gallery-{env}
│   └── Azure Compute Gallery
│       └── ghost-runner-worker (Image Definition)
│           └── 1.x.x (Image Versions, replicated across regions)
│
├── rg-ghostrunner-vmss-{env}
│   └── Per region (×8):
│       ├── vnet-ghostrunner-{env}-{region}
│       │   └── snet-workers (10.0.0.0/20)
│       ├── nsg-ghostrunner-{env}-{region}
│       │   ├── DenyAllInbound (priority 4096)
│       │   └── AllowAllOutbound (priority 100)
│       └── vmss-ghostrunner-{env}-{region}
│           ├── Flexible orchestration
│           ├── Spot priority
│           ├── Ephemeral OS disk
│           └── System-assigned managed identity → AcrPull on ACR
│
├── rg-ghostrunner-functions-{env}
│   ├── Function App (Consumption or Premium plan)
│   ├── Storage Account (Durable Functions state)
│   └── Application Insights
│
└── Shared
    └── User-assigned managed identity (Image Builder)
```

## Region Strategy

GhostRunner deploys across **8 US regions** for geographic distribution and Spot VM availability:

| Region | Short Name | Purpose |
|--------|------------|---------|
| `eastus` | `eus` | East Coast primary |
| `eastus2` | `eus2` | East Coast secondary / ACR primary |
| `centralus` | `cus` | Central US |
| `southcentralus` | `scus` | South Central |
| `northcentralus` | `ncus` | North Central |
| `westus` | `wus` | West Coast |
| `westus2` | `wus2` | West Coast secondary |
| `westus3` | `wus3` | West Coast tertiary |

**Region selection** is currently **random** (uniform distribution). The `RegionSelector` service
picks one of the configured regions at random for each job. Future improvements could include:

- Latency-based routing (closest to target website)
- Spot capacity-aware selection (avoid regions with high eviction rates)
- Round-robin with weighted preferences

## Scaling Model

### Scale-to-Zero

Each VMSS has `defaultCapacity: 0`. VMs are created on-demand by the orchestrator and deleted
after each job. There is **no idle fleet** — costs are purely usage-based.

### Spot VMs

All worker VMs use `Spot` priority with `maxPrice: -1` (pay up to on-demand price, never exceed).
Eviction policy is `Deallocate` to allow graceful handling.

### Burst Capacity

Each VMSS can scale up to `maxCapacity: 50` instances per region. With 8 regions, the theoretical
burst capacity is **400 concurrent VMs**.

### VM Sizing

Default VM size: `Standard_D4as_v5` (4 vCPUs, 16 GB RAM, AMD EPYC). This provides sufficient
memory for headless Chromium plus Docker overhead.

### Ephemeral OS Disks

VMs use ephemeral OS disks placed on the local resource disk. This eliminates managed disk I/O
latency and costs — the OS is discarded when the VM is deleted.

## Failure Modes and Recovery

| Failure | Impact | Recovery |
|---------|--------|----------|
| **VM provisioning fails** | Job cannot execute | CreateEphemeralVmActivity retries up to 3× with 5s backoff |
| **VM provisioning timeout** | Job stalls | WaitForVmReadyActivity throws `TimeoutException` after `MaxVmWaitSeconds` (300s) |
| **Spot eviction** | Running job lost | Orchestrator catches `TaskFailedException`, returns retryable error |
| **Docker pull fails** | run-job.sh exits code 3 | ACR geo-replication reduces likelihood; orchestrator returns retryable error |
| **Browser automation fails** | Worker returns error JSON | Error classified by code (BROWSER_TIMEOUT, NETWORK_ERROR, etc.) |
| **RunCommand timeout** | Job exceeds time limit | `RunCommandTimeoutSeconds` (600s) caps execution |
| **VM deletion fails** | Orphaned VM | DeleteVmActivity logs error but does not fail orchestration; requires manual cleanup |
| **Orchestrator crash** | Mid-flight state lost | Durable Functions replays from checkpoint; VM may be orphaned |
| **ACR outage** | Cannot pull images | Geo-replicated ACR across 6 regions provides redundancy |

### Guaranteed Cleanup

The orchestrator uses a `try/finally` pattern to ensure `DeleteVmActivity` always runs:

```csharp
try {
    // Steps 3-5: Wait → Run → Parse
} finally {
    // Step 6: ALWAYS delete VM
    await context.CallActivityAsync(nameof(DeleteVmActivity), vmInfo);
}
```

`DeleteVmActivity` itself catches all exceptions and logs failures without re-throwing, preventing
cleanup errors from masking the actual job result.
