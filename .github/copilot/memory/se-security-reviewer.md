# Review Memory: Security Reviewer

> **Auto-maintained** by the security review agent after each review.
> Manual edits are welcome — especially in the Suppressions section.
> Pruned to the most recent 50 findings to keep context window manageable.

## Recurring Patterns

| Pattern | First Seen | Occurrences | Example Files | Notes |
|---------|------------|-------------|---------------|-------|
| Secrets passed as env vars to containers processing untrusted input | 2025-07-16 | 1 | `infra/golden-image/run-job.sh` | AZURE_API_KEY still injected into Docker container — unresolved across 3 reviews |
| Missing IPv6 private range blocking | 2025-07-17 | 1 | `docker/scraping-worker-webcall/lib/url-validator.js` | `fc00::/7` (ULA) not blocked; only `::1` and `fe80::/10` checked |

## Past Findings

<!-- Most recent findings, newest first.
     Each entry: date, file(s), severity, OWASP category, summary, status. -->

### 2025-07-18 — Security Fix Verification (Round 2)

| Date | File(s) | Severity | OWASP | Summary | Status |
|------|---------|----------|-------|---------|--------|
| 2025-07-18 | `functions/BrowserOrchestrator/Services/VmScaleSetService.cs:175-177` | 💡 LOW | A04 Insecure Design | Exit code fallback heuristic: when Azure API code doesn't contain "succeeded", falls back to `stdout.StartsWith('{') ? 0 : 1`. A failed command outputting JSON error details would be misclassified as success. Should add explicit `"failed"` check before fallback. | **OPEN** |
| 2025-07-18 | `docker/scraping-worker-webcall/lib/url-validator.js:60-99` | 💡 LOW | A10 SSRF | IPv6 ULA range `fc00::/7` not blocked. Could allow access to internal IPv6 services in dual-stack cloud environments. Low priority — most Azure VMSS are IPv4-only. | **OPEN** |
| 2025-07-18 | `docker/scraping-worker-webcall/lib/browser-automation.js:167-179` | 💡 LOW | A10 SSRF | Residual DNS TOCTOU: `validateUrl()` in route handler resolves DNS, then `route.continue()` lets Chromium re-resolve. Window is now milliseconds (vs seconds before). Practically unexploitable with OS DNS cache. Ideal fix: `route.continue({ url: resolvedUrl })`. | **OPEN** |

### Carried-over findings (still open, not addressed in latest commit)

| Date | File(s) | Severity | OWASP | Summary | Status |
|------|---------|----------|-------|---------|--------|
| 2025-07-17 | `infra/golden-image/run-job.sh:86-89` | 💡 MEDIUM | A07 Auth Failures | `AZURE_API_KEY` still passed as env var to container processing untrusted payloads. Lines 86-89 iterate and inject via `-e` flag. | **OPEN** (3 reviews) |
| 2025-07-17 | `infra/vmss/modules/networking.bicep:58-71` | 💡 MEDIUM | Defense in Depth | NSG AllowAllOutbound allows all ports/protocols — enables data exfiltration. Should restrict to 80/443. | **OPEN** (2 reviews) |
| 2025-07-17 | `functions/BrowserOrchestrator/Functions/HttpStartFunction.cs:25` | 💡 MEDIUM | A09 Logging Failures | `X-Correlation-Id` header used in logs without format validation. | **OPEN** (2 reviews) |
| 2025-07-17 | `docker/scraping-worker-webcall/lib/browser-automation.js:133` | 💡 MEDIUM | Defense in Depth | `--no-sandbox` disables Chromium sandbox. | **OPEN** (2 reviews) |

### 2025-07-16 — Payload-Agnostic Refactor Review

(Moved to Verified Fixes or carried over above.)

**Positive findings (no action needed):**
- Shell escaping replaced with base64 encoding — even more robust
- Zero-trust identity model (managed identity, no secrets in code)
- NSG deny-all-inbound, no public IPs, no SSH access
- Ephemeral VMs with try/finally cleanup
- Non-root Docker user, content trust on ACR
- Function-level auth on HTTP trigger
- URL protocol allowlist (http/https only)
- IMDS IP range (169.254.0.0/16) blocked
- Payload size limit (64KB) enforced before orchestration
- Recursion depth limit (10) in input validator

## Suppressions

<!-- Issues the team has acknowledged and chosen to accept.
     The agent will skip any finding that matches a suppression rule.

     ⚠️  Security suppressions should include a justification and expiry.

     Supported formats:
       - `pattern: <description>`  — suppress any finding matching this text
       - `file: <path>`            — suppress ALL findings for this file
       - `file: <path> # <note>`   — suppress a specific finding in a file

     Example:
       - pattern: HTTP used for internal health checks # internal-only, no sensitive data
       - file: samples/demo-insecure.py # intentionally insecure for training
-->

## Verified Fixes

<!-- Findings from past reviews confirmed fixed in a later review.
     Helps track improvement velocity and regression detection. -->

| Original Date | Fixed Date | File(s) | Summary | Verification Notes |
|---------------|------------|---------|---------|-------------------|
| 2025-07-17 | 2025-07-18 | `functions/BrowserOrchestrator/Services/VmScaleSetService.cs` | ⛔ CRITICAL: Exit code = `IsNullOrWhiteSpace(stderr) ? 0 : 1` — every job reported as failed | ✅ Now uses Azure API `ComponentStatus/StdOut/succeeded` code (line 161). Stderr presence no longer affects exit code. Residual fallback heuristic tracked as LOW. |
| 2025-07-17 | 2025-07-18 | `docker/scraping-worker-webcall/lib/browser-automation.js` | ⚠️ HIGH: SSRF redirect bypass — no request interception | ✅ `page.route('**/*')` intercepts all requests (line 167). Route set up before `page.goto()`. Each request validated via `validateUrl()`. Blocked requests aborted. Residual DNS TOCTOU downgraded to LOW. |
| 2025-07-17 | 2025-07-18 | `docker/scraping-worker-webcall/lib/input-validator.js` | ⚠️ HIGH: Prototype pollution — `__proto__`/`constructor` keys allowed | ✅ `BLOCKED_KEYS = new Set(['__proto__', 'constructor', 'prototype'])` (line 5). Check via `BLOCKED_KEYS.has(key)` before assignment (line 50). Throws `ValidationError` — explicit rejection. |
| 2025-07-17 | 2025-07-18 | `docker/scraping-worker-webcall/lib/url-validator.js` | 💡 MEDIUM: CGNAT range `100.64.0.0/10` not blocked | ✅ Added at line 95: `octets[0] === 100 && octets[1] >= 64 && octets[1] <= 127`. Mathematically correct for /10 CIDR. |
| 2025-07-17 | 2025-07-18 | `docker/scraping-worker-webcall/lib/url-validator.js` | ⚠️ HIGH: DNS TOCTOU — validation-time vs navigation-time DNS gap | ✅ Mitigated by request interception: DNS now validated at request time (millisecond window) vs previous seconds-long gap. Residual risk downgraded to LOW. |
| 2025-07-16 | 2025-07-17 | `docker/scraping-worker-webcall/lib/browser-automation.js`, `url-validator.js` | SSRF — no URL validation on payload.url | ✅ `validateUrl()` added with protocol allowlist, private IP blocking, IMDS blocking, DNS resolution check. Called before `page.goto()`. |
| 2025-07-16 | 2025-07-17 | `functions/BrowserOrchestrator/Models/BrowserJobRequest.cs` | No payload size limit | ✅ 64KB `MaxPayloadLength` enforced in `Validate()`, called in `HttpStartFunction` before orchestration. |
| 2025-07-16 | 2025-07-17 | `functions/BrowserOrchestrator/Activities/RunBrowserJobActivity.cs` | Shell injection risk in RunCommand script | ✅ Payload now base64-encoded before embedding in shell command. Base64 charset is shell-safe. |
| 2025-07-16 | 2025-07-17 | `docker/scraping-worker-webcall/lib/input-validator.js` | No recursion depth limit | ✅ `MAX_NESTING_DEPTH = 10` with depth tracking through sanitizeValue/sanitizeObject. |
