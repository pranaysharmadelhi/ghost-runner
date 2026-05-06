# Operations Runbook — GhostRunner

## Deployment Procedures

### Prerequisites

- Azure CLI authenticated with Contributor access to target subscription
- Azure DevOps service connection `GhostRunner-Azure-ServiceConnection` configured
- Resource groups created for each component and environment

### Deployment Order

```
1. ACR              (infra/acr/main.bicep)
2. Golden Image     (infra/golden-image/image-builder-template.json)
3. Docker Image     (pipelines/docker-build.yml → push to ACR)
4. VMSS Fleet       (infra/vmss/main.bicep)
5. Function App     (pipelines/function-deploy.yml)
```

### Manual Deployment (CLI)

```bash
# Deploy ACR
az deployment group create \
  --resource-group rg-ghostrunner-acr-prod \
  --template-file infra/acr/main.bicep \
  --parameters acrName=ghostrunneracr environment=prod

# Deploy VMSS Fleet
az deployment group create \
  --resource-group rg-ghostrunner-vmss-prod \
  --template-file infra/vmss/main.bicep \
  --parameters environment=prod \
               galleryImageVersionId="/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.Compute/galleries/{gallery}/images/ghost-runner-worker/versions/1.0.0" \
               acrName=ghostrunneracr \
               acrId="/subscriptions/{sub}/resourceGroups/rg-ghostrunner-acr-prod/providers/Microsoft.ContainerRegistry/registries/ghostrunneracr"
```

### Automated Deployment

Use the master deployment script:

```bash
./scripts/deploy.sh \
  --subscription "your-subscription-id" \
  --resource-group "rg-ghostrunner" \
  --environment prod \
  --yes  # Skip confirmations
```

Or use Azure DevOps pipelines (recommended for production):

| Pipeline | Trigger | File |
|----------|---------|------|
| Infrastructure | Changes to `infra/**` | `pipelines/infra-deploy.yml` |
| Docker Build | Changes to `docker/**` | `pipelines/docker-build.yml` |
| Golden Image | Manual / Changes to `infra/golden-image/**` | `pipelines/golden-image-build.yml` |
| Function Deploy | Changes to `functions/**` | `pipelines/function-deploy.yml` |

## Monitoring and Alerting

### Application Insights

The Function App sends telemetry to Application Insights. Key queries:

#### Job Success Rate (last 24h)

```kusto
customEvents
| where timestamp > ago(24h)
| where name == "BrowserJobOrchestrator"
| extend success = tobool(customDimensions["success"])
| summarize
    total = count(),
    succeeded = countif(success),
    failed = countif(not(success)),
    successRate = round(100.0 * countif(success) / count(), 2)
```

#### Average Job Duration

```kusto
customMetrics
| where timestamp > ago(24h)
| where name == "DurationMs"
| summarize
    avg_ms = avg(value),
    p50_ms = percentile(value, 50),
    p95_ms = percentile(value, 95),
    p99_ms = percentile(value, 99)
```

#### Failed Jobs with Error Codes

```kusto
customEvents
| where timestamp > ago(24h)
| where customDimensions["success"] == "false"
| extend errorCode = tostring(customDimensions["errorCode"])
| summarize count() by errorCode
| order by count_ desc
```

#### VM Provisioning Failures

```kusto
traces
| where timestamp > ago(24h)
| where message contains "provisioning failed" or message contains "Failed to find new VM"
| project timestamp, message, customDimensions
| order by timestamp desc
```

#### Orphaned VM Detection

```kusto
traces
| where timestamp > ago(24h)
| where message contains "Failed to delete VM"
| extend vmInstanceId = tostring(customDimensions["InstanceId"])
| extend vmssName = tostring(customDimensions["VmssName"])
| project timestamp, vmInstanceId, vmssName, message
```

### Recommended Alerts

| Alert | Condition | Severity |
|-------|-----------|----------|
| High failure rate | Success rate < 90% over 1h window | Critical |
| Job duration spike | P95 duration > 300s over 15min | Warning |
| Orphaned VM detected | "Failed to delete VM" log count > 0 in 1h | Warning |
| VM provisioning failures | Provisioning failure count > 5 in 15min | Critical |
| Function App errors | 5xx response count > 10 in 5min | Critical |

## Troubleshooting

### Common Issues

#### 1. VM Provisioning Timeout

**Symptom:** Job fails with `ORCHESTRATION_FAILED` / `TimeoutException`

**Cause:** VM did not reach `Succeeded` state within `MaxVmWaitSeconds` (300s)

**Resolution:**
- Check Azure Service Health for the selected region
- Verify the golden image version exists and is replicated to the region
- Check Spot VM availability: some regions may have capacity issues
- Increase `MaxVmWaitSeconds` if the image is large

#### 2. Docker Image Pull Failure

**Symptom:** `run-job.sh` exits with code 3

**Cause:** VMSS managed identity cannot pull from ACR

**Resolution:**
- Verify the AcrPull role assignment exists for the VMSS identity:
  ```bash
  az role assignment list --scope "/subscriptions/{sub}/resourceGroups/{rg}/providers/Microsoft.ContainerRegistry/registries/ghostrunneracr" --query "[?roleDefinitionName=='AcrPull']"
  ```
- Check ACR geo-replication status for the VM's region
- Verify the image tag exists:
  ```bash
  az acr repository show-tags --name ghostrunneracr --repository scraping-worker-webcall
  ```

#### 3. Browser Automation Failure

**Symptom:** Job returns `success: false` with error code `BROWSER_TIMEOUT`, `NETWORK_ERROR`, etc.

**Resolution:**
- Check error screenshots (if captured in `/screenshots`)
- Review the error code:
  - `BROWSER_TIMEOUT` — Page load or element wait exceeded timeout. May indicate target site is slow.
  - `NETWORK_ERROR` — DNS or connectivity issue. Check VM outbound connectivity.
  - `ELEMENT_NOT_FOUND` — Target site HTML structure may have changed.
  - `BROWSER_CRASHED` — Chromium crashed; may need more memory. Check VM size.
- Test the same input locally with `scripts/test-local.sh`

#### 4. Orphaned VMs

**Symptom:** VMSS instances exist with no active orchestration

**Cause:** `DeleteVmActivity` failed or orchestrator crashed mid-flight

**Resolution:**
```bash
# List all instances across all regional VMSS
for region in eastus eastus2 centralus southcentralus northcentralus westus westus2 westus3; do
  echo "=== $region ==="
  az vmss list-instances \
    --resource-group "rg-ghostrunner-vmss-prod" \
    --name "vmss-ghostrunner-prod-$region" \
    --query "[].{id:instanceId, name:name, state:provisioningState}" \
    -o table 2>/dev/null
done

# Delete a specific orphaned instance
az vmss delete-instances \
  --resource-group "rg-ghostrunner-vmss-prod" \
  --name "vmss-ghostrunner-prod-eus2" \
  --instance-ids 3
```

#### 5. Function App Not Responding

**Symptom:** HTTP 500 or timeout on `/api/browser-job`

**Resolution:**
- Check Function App health in Azure Portal
- Review Application Insights live metrics
- Verify `Orchestrator:SubscriptionId` is set in Function App configuration
- Check the Durable Functions storage account is accessible
- Restart the Function App: `az functionapp restart --name <app> --resource-group <rg>`

## VM Lifecycle Management

### Instance Lifecycle

```
Created (CreateEphemeralVmActivity)
  → Provisioning (Azure allocating Spot VM)
    → Succeeded (VM ready, cloud-init complete)
      → RunCommand executing (browser job running)
        → Deleted (DeleteVmActivity)
```

### Scaling Behavior

- **Default capacity:** 0 (no idle VMs)
- **Scale up:** Orchestrator increments VMSS capacity by 1 per job
- **Scale down:** Orchestrator deletes the specific instance after job completion
- **Scale-in policy:** `OldestVM` (Azure may also deallocate on Spot eviction)

### Spot Eviction Handling

Spot VMs may be evicted at any time. The eviction policy is `Deallocate`:
- The Durable Functions orchestrator will receive a `TaskFailedException`
- The error is classified as retryable
- The client can retry the request to get a new VM in a potentially different region

## Image Update Procedures

### Updating the Docker Worker Image

1. Make changes in `docker/scraping-worker-webcall/`
2. Push to a feature branch and create a PR
3. The `docker-build.yml` pipeline builds and scans (Trivy) the image
4. On merge to `main`, the pipeline pushes to ACR with tags: `BuildId`, `latest`, `git-sha`
5. New VMs will pull the `latest` tag automatically

### Updating the Golden Image

1. Modify scripts in `infra/golden-image/scripts/`
2. Trigger the `golden-image-build.yml` pipeline
3. Azure Image Builder creates a new image version in the Compute Gallery
4. Update `galleryImageVersionId` parameter in VMSS deployment
5. Re-deploy VMSS fleet to use the new image

**Note:** Existing running VMs are not affected by image updates. Only new VMs will use the
updated image.

## Scaling Configuration

### Per-Region VMSS Parameters

| Parameter | Dev | Prod |
|-----------|-----|------|
| `vmSize` | `Standard_D4as_v5` | `Standard_D4as_v5` |
| `defaultCapacity` | 0 | 0 |
| `maxCapacity` | 10 | 50 |
| `priority` | Spot | Spot |

### Adjusting Capacity Limits

Edit the Bicep parameters file for the target environment:

```bash
# Dev
code infra/vmss/parameters/dev.bicepparam

# Prod
code infra/vmss/parameters/prod.bicepparam
```

## Cost Optimization

### Spot VM Pricing

Spot VMs typically cost **60–90% less** than on-demand. GhostRunner uses `maxPrice: -1` which
means "pay up to on-demand price" — this maximizes availability while still getting Spot discounts.

### Ephemeral OS Disks

Using ephemeral disks placed on the local resource disk eliminates:
- Managed disk creation/deletion time (~10s per operation)
- Managed disk charges ($0.04/GB/month for Standard_LRS)
- Disk I/O throttling

### Scale-to-Zero

With `defaultCapacity: 0`, there are **no idle costs** when no jobs are running. You only pay for:
- ACR storage and geo-replication
- Function App (Consumption plan: per-execution billing)
- VMs during active job execution

### Cost Estimation

| Component | Monthly Cost (est.) | Notes |
|-----------|-------------------|-------|
| ACR Premium | ~$175 | Includes 5 geo-replications |
| Function App (Consumption) | ~$0–20 | Per-execution; negligible for moderate load |
| Spot VMs (per hour) | ~$0.05/VM | Standard_D4as_v5 Spot pricing varies by region |
| Application Insights | ~$2.30/GB | Log ingestion costs |

### Cost Monitoring

```bash
# View current VMSS instance count across all regions
for region in eastus eastus2 centralus southcentralus northcentralus westus westus2 westus3; do
  count=$(az vmss show \
    --resource-group "rg-ghostrunner-vmss-prod" \
    --name "vmss-ghostrunner-prod-$region" \
    --query "sku.capacity" -o tsv 2>/dev/null || echo "0")
  echo "$region: $count instances"
done
```

## Disaster Recovery

### Recovery Scenarios

| Scenario | RTO | RPO | Action |
|----------|-----|-----|--------|
| Single region failure | Minutes | None | Jobs automatically route to other regions (random selection) |
| ACR outage (single region) | None | None | ACR is geo-replicated; VMs pull from nearest replica |
| Function App failure | Minutes | None | Restart or redeploy; Durable Functions replay from checkpoint |
| Golden image corruption | 30 min | None | Re-trigger image build pipeline; previous versions available in Gallery |
| Complete infrastructure loss | 2–4 hours | None | Re-run full deployment pipeline from Bicep templates |

### Backup Strategy

GhostRunner is **stateless by design** — there is no data to back up:
- **Infrastructure** is defined as code (Bicep + ARM templates in Git)
- **Docker images** are stored in ACR with geo-replication and 30-day retention
- **Golden images** are versioned in Azure Compute Gallery
- **Orchestration state** is in Azure Storage (managed by Durable Functions runtime)
- **Logs** are in Application Insights (90-day default retention)

### Runbook: Full Region Recovery

```bash
# 1. Identify failed region
FAILED_REGION="eastus"

# 2. Check VMSS status
az vmss show --resource-group "rg-ghostrunner-vmss-prod" \
  --name "vmss-ghostrunner-prod-${FAILED_REGION}" --query "provisioningState"

# 3. If region is permanently unavailable, remove from orchestrator config
#    Update appsettings.json → Orchestrator:Regions (remove the failed region)
#    Redeploy Function App

# 4. When region recovers, re-add to configuration and redeploy VMSS
```
