# Security Model — GhostRunner

## Zero-Trust Design Principles

GhostRunner is built on a **zero-trust, credential-free** security model. Every component
authenticates using Azure Managed Identity. No secrets, passwords, or SSH keys exist anywhere in
the codebase, configuration, or deployed infrastructure.

### Core Tenets

1. **No credentials in code** — Zero secrets committed to source control
2. **No SSH access** — VMs have password authentication disabled and no SSH keys deployed
3. **No public IPs** — Worker VMs are entirely on private networking
4. **No inbound traffic** — NSGs deny all inbound connections to worker VMs
5. **No admin users** — ACR admin user is disabled; only RBAC access
6. **Ephemeral everything** — VMs live for one job, then they're destroyed

## Authentication and Identity

### Managed Identity Map

| Component | Identity Type | Purpose |
|-----------|--------------|---------|
| VMSS instances | System-assigned | Pull images from ACR; authenticate with `az acr login --identity` |
| Azure Image Builder | User-assigned | Access Compute Gallery and storage during image builds |
| Function App | System-assigned | Call Azure ARM API (VMSS create/delete/RunCommand) |
| ACR | System-assigned | Internal registry operations |

### No Passwords, No SSH

Worker VMs are configured with:

```bicep
osProfile: {
  adminUsername: 'ghostrunner'
  linuxConfiguration: {
    disablePasswordAuthentication: true
    provisionVMAgent: true
  }
  // No SSH keys configured
}
```

There is **no way to SSH into a worker VM**. All execution happens via Azure RunCommand API,
which is authenticated through the Function App's managed identity and ARM RBAC.

## RBAC Role Assignments

| Principal | Role | Scope | Purpose |
|-----------|------|-------|---------|
| VMSS Managed Identity (per region) | `AcrPull` | ACR resource | Pull Docker images |
| Function App Managed Identity | `Contributor` | VMSS resource groups | Create/delete VM instances, execute RunCommand |
| Image Builder Identity | `Contributor` | Compute Gallery | Write image versions |
| Azure DevOps Service Connection | `Contributor` | Resource groups | Deploy infrastructure |

### AcrPull Role Definition

The `AcrPull` built-in role (`7f951dda-4ed3-4680-a7ca-43fe172d538d`) grants read-only access to
pull container images. It does not allow pushing, deleting, or managing the registry.

```bicep
resource acrPullRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acrId, principalId, acrPullRoleDefinitionId, regionSuffix)
  scope: acr
  properties: {
    principalId: vmssIdentityPrincipalId
    roleDefinitionId: acrPullRoleDefinitionId
    principalType: 'ServicePrincipal'
  }
}
```

## Network Security

### NSG Rules

Every worker subnet is protected by a Network Security Group with:

| Rule | Priority | Direction | Action | Protocol | Source | Destination |
|------|----------|-----------|--------|----------|--------|-------------|
| `DenyAllInbound` | 4096 | Inbound | **Deny** | `*` | `*` | `*` |
| `AllowAllOutbound` | 100 | Outbound | Allow | `*` | `*` | `*` |

**Rationale:** Worker VMs need outbound access to:
- Pull Docker images from ACR
- Navigate to target websites (browser automation)
- Communicate with Azure management plane

Worker VMs **never** need to accept inbound connections — all commands are pushed via
RunCommand API (which uses the Azure management plane, not direct network access).

### No Public IPs

VMSS instances have **no public IP addresses**. The network interface configuration includes only
a private IP in the worker subnet:

```bicep
ipConfigurations: [
  {
    name: 'ipconfig1'
    properties: {
      primary: true
      subnet: { id: subnetId }
      // No publicIPAddress property
    }
  }
]
```

### Network Topology (per region)

```
VNet: 10.0.0.0/16
└── snet-workers: 10.0.0.0/20 (4,094 usable IPs)
    └── NSG: DenyAllInbound + AllowAllOutbound
        └── VMSS instances (private IPs only)
```

## ACR Security

### Admin User Disabled

```bicep
properties: {
  adminUserEnabled: false  // Only managed identity / RBAC access
}
```

### Content Trust (Notary)

ACR has Docker Content Trust enabled:

```bicep
policies: {
  trustPolicy: {
    type: 'Notary'
    status: 'enabled'
  }
}
```

### Image Retention

Untagged images are automatically cleaned up after 30 days:

```bicep
policies: {
  retentionPolicy: {
    status: 'enabled'
    days: 30
  }
}
```

### Private Image Pulls

VMs authenticate to ACR using managed identity — no credentials are passed or stored:

```bash
# run-job.sh — on the worker VM
az acr login --name "${ACR_NAME}" --identity
docker pull "${ACR_LOGIN_SERVER}/scraping-worker-webcall:latest"
```

## Image Supply Chain Security

### Docker Image Build Pipeline

1. **Multi-stage build** — Separates dependency installation from runtime
2. **Non-root user** — Container runs as `worker` user, not root
3. **Trivy vulnerability scan** — Blocks pushes with HIGH/CRITICAL CVEs
4. **Minimal base image** — `node:20-slim` (Debian slim variant)
5. **Pinned dependencies** — `npm ci --production` from lockfile
6. **Tagged by git SHA** — Every image traceable to its source commit

### Golden Image Build Pipeline

1. **Canonical base** — Ubuntu 22.04 LTS from official Canonical publisher
2. **Official Docker repo** — Docker Engine installed from `download.docker.com` (GPG-verified)
3. **Official Azure CLI** — Installed from `packages.microsoft.com` (GPG-verified)
4. **Immutable versions** — Image versions in Azure Compute Gallery are never overwritten
5. **Cleanup step** — `apt-get clean` removes package caches from the final image

## Docker Container Isolation

Worker containers run with:

| Flag | Purpose |
|------|---------|
| `--rm` | Container is automatically removed after exit |
| `--ipc=host` | Required for Chromium shared memory (controlled environment) |
| `-i` | STDIN piped (no TTY) |
| No `--privileged` | Container has no elevated privileges |
| No volume mounts | No host filesystem access (except `/screenshots` for error captures) |

The container process runs as a non-root user (`worker`) with a 512 MB memory limit
(`NODE_OPTIONS="--max-old-space-size=512"`).

## Threat Model Summary

| Threat | Mitigation |
|--------|------------|
| **Credential theft** | No credentials exist — managed identity only |
| **VM compromise via SSH** | SSH disabled; no keys deployed |
| **Lateral movement** | VMs are ephemeral (destroyed after each job); no inbound traffic |
| **Container escape** | Non-root user; no privileged mode; VM destroyed after job |
| **Supply chain attack (Docker)** | Trivy scanning; content trust; private ACR |
| **Supply chain attack (OS)** | Canonical base image; GPG-verified packages |
| **Data exfiltration** | VMs have no persistent storage; ephemeral OS disks |
| **DDoS on worker VMs** | No public IPs; NSG denies all inbound |
| **SSRF via browser** | Two-layer URL validation (pre-nav + request interception); blocks private IPs, IMDS, CGNAT, IPv6 ULA |
| **Unauthorized API access** | Function-level auth key required for HTTP triggers |
| **Orphaned VMs (cost risk)** | try/finally cleanup; monitoring alerts for stale VMs |
| **ACR image tampering** | Notary content trust; admin user disabled |

## SSRF Protection

The Docker worker validates all URLs at two layers:
1. **Pre-navigation** — `url-validator.js` checks the initial URL before browser launch
2. **Request interception** — Playwright route handler validates every HTTP request (including redirects and subresource loads)

Blocked targets:
- Azure IMDS (`169.254.169.254`)
- Private networks (RFC 1918)
- Loopback interfaces
- CGNAT ranges
- IPv6 Unique Local Addresses (`fc00::/7`)
- Non-HTTP protocols
- DNS rebinding (resolved IPs checked against blocklist)

## Compliance Considerations

- **No PII stored** — Worker VMs are ephemeral; no data persists after job completion
- **Audit trail** — Application Insights captures all orchestration events with correlation IDs
- **RBAC least privilege** — Each identity has only the minimum roles required
- **Resource tagging** — All resources tagged with `project`, `environment`, and `managedBy`
