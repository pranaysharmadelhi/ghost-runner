# Review Memory: System Architecture Reviewer

> **Auto-maintained** by the architecture review agent after each review.
> Manual edits are welcome — especially in the Suppressions section.
> Pruned to the most recent 50 findings to keep context window manageable.

## Architecture Overview

- **Platform**: Distributed browser execution on Azure — Durable Functions orchestrator → ephemeral VMSS VMs → Docker containers (Playwright/Chromium)
- **Data flow**: HTTP API → Durable Functions → CreateVM → RunCommand (base64-encoded JSON via STDIN) → Docker worker → STDOUT result → DeleteVM
- **Key design**: Orchestrator is payload-agnostic (generic `JsonElement Payload`); worker owns domain validation
- **Regions**: 8 US regions with Spot VMs; ACR geo-replicated
- **Image**: `scraping-worker-webcall` (renamed from `scraping-worker-courtcall` as of 2025-07-10)
- **Security layers**: URL validation (SSRF) via `page.route()` interception → input validation (depth/size/prototype-pollution) → base64 shell encoding → containerized execution (non-root)
- **Worker entrypoint**: `node worker.js` via Docker ENTRYPOINT; reads JSON from STDIN, outputs JSON to STDOUT, logs to STDERR

## Recurring Patterns

| Pattern | First Seen | Occurrences | Example Files | Notes |
|---------|------------|-------------|---------------|-------|
| Env var pass-through to containers | 2025-07-10 | 1 | `run-job.sh` | `AZURE_API_KEY` and others passed to all job types |
| Validate-at-request-time (route interception) | 2025-07-15 | 1 | `browser-automation.js:167-179` | Replaced pre-navigation validation; eliminates TOCTOU |

## Past Findings

<!-- Most recent findings, newest first.
     Each entry: date, file(s), severity, summary, status. -->

### 2025-07-15 — Fix Verification Review

- **LOW** | `browser-automation.js:167-179` | `validateUrl` DNS lookup on every subrequest (CSS, JS, images, fonts). 50+ redundant DNS calls per page load. Consider short-lived LRU cache (30s TTL) for validated hostnames within a page session. | **OPEN**
- **LOW** | `browser-automation.js:177` | `route.abort('blockedbyclient')` not wrapped in try-catch. If the route is already handled/page navigated, this could throw an unhandled rejection. | **OPEN**
- **INFO** | `RunBrowserJobActivity.cs:34` | Script references `/opt/worker/run-job.sh` but Dockerfile entrypoint is `node worker.js`. The shell script must exist on the VM image or be injected via cloud-init. Verify this path is valid. | **OPEN**
- **LOW** | `run-job.sh` (if still exists on VM) | `AZURE_API_KEY` env var passed to all containers — acceptable single-tenant but leaks if platform goes multi-tenant. | **OPEN** (carried from 2025-07-10)
- **INFO** | Breaking change: API contract changed (`caseNumber` → `payload` wrapper). In-flight Durable orchestrations will fail on replay after deployment. Deployment must drain orchestrations first. | **OPEN** (carried from 2025-07-10)

## Suppressions

<!-- Issues the team has acknowledged and chosen to accept. -->

## Verified Fixes

<!-- Findings from past reviews confirmed fixed in a later review. -->

### 2025-07-15 — Verified from 2025-07-14 Review

- **MEDIUM** | `browser-automation.js:167-179` | SSRF bypass via HTTP redirects — **FIXED** via `page.route('**/*', ...)` intercepting every request (navigations, redirects, subresources). `validateUrl()` called at request-execution time. No bypass path identified.
- **MEDIUM** | `url-validator.js` + `browser-automation.js` | DNS TOCTOU race — **FIXED**. Validation moved into route handler; DNS resolution happens milliseconds before request fires rather than seconds. Residual micro-window is negligible for threat model.
- **MEDIUM** | `VmScaleSetService.cs:148-178` | Exit code determined by stderr presence — **FIXED**. Now uses Azure RunCommand API status codes (`output.Code.EndsWith("succeeded")`) as primary signal, with JSON-shape heuristic fallback.
- **LOW** | `url-validator.js:94-95` | CGNAT range (`100.64.0.0/10`) added to blocked IPs. Octet math is correct (`octets[1] >= 64 && octets[1] <= 127`).
- **LOW** | `input-validator.js:5,50` | Prototype pollution protection added via `BLOCKED_KEYS` set (`__proto__`, `constructor`, `prototype`). Checked in `sanitizeObject` before key assignment.

### 2025-07-14 — Verified from 2025-07-10 Review

- **HIGH** | `RunBrowserJobActivity.cs` | Shell injection — **FIXED** via base64 encoding. Payload is `Convert.ToBase64String()` encoded in C#, then `base64 -d` decoded in shell. Base64 alphabet (`[A-Za-z0-9+/=]`) cannot escape single quotes. Clean fix.
- **MEDIUM** | `input-validator.js` | No nesting depth limit — **FIXED** with `MAX_NESTING_DEPTH = 10`. Depth increments correctly on both objects and arrays.
- **MEDIUM** | `BrowserJobRequest.cs` | No payload size limit — **FIXED** with 64KB (`65_536` char) cap in `Validate()`. Rationale documented (base64 expansion vs. 256KB RunCommand limit).
- **MEDIUM** | `browser-automation.js` + docs | Misleading API contract (`action`/`parameters`) — **FIXED**. Worker code and docs now reflect actual contract (`url`/`targetUrl` only).
- **LOW** | `browser-automation.js` | Redundant `waitForLoadState` — **FIXED** (removed).
- **LOW** | `run-job.sh` | No-op `2>&2` redirects — **FIXED**. Logging rewritten with proper `>&2` via helper functions.
