# Review Memory: Technical Writer

> **Auto-maintained** by the technical writing review agent after each review.
> Manual edits are welcome — especially in the Suppressions section.
> Pruned to the most recent 50 findings to keep context window manageable.

## Recurring Patterns

<!-- Patterns observed multiple times across reviews.
     Agents use this to flag systemic documentation gaps. -->

| Pattern | First Seen | Occurrences | Example Files | Notes |
|---------|------------|-------------|---------------|-------|
| API examples not updated after model refactoring | 2025-07-14 | 3 | README.md, docs/development.md | ✅ Resolved 2025-07-16. Curl examples sent flat JSON instead of `{"payload":{...}}` wrapper after BrowserJobRequest refactoring |
| Domain-specific response examples surviving genericization | 2025-07-14 | 2 | README.md, docs/development.md | ✅ Resolved 2025-07-16. Response samples still showed `meetingLink`, `confirmationNumber` fields after worker was made payload-agnostic |
| Image name truncated in ASCII diagrams | 2025-07-14 | 2 | README.md, docs/architecture.md | ✅ Resolved 2025-07-16. `scraping-worker:latest` instead of `scraping-worker-webcall:latest` — ASCII art width constraints led to silent truncation |
| Security hardening code changes not accompanied by doc updates | 2025-07-16 | 7 | docker/scraping-worker-webcall/README.md, docs/security.md, docs/development.md, README.md | ✅ Resolved 2025-07-17. All 7 gaps fixed: BLOCKED_URL error code, url-validator.js in file tree, Request Constraints, Input Constraints, SSRF Protection, base64 in diagram, validation rules |

## Past Findings

<!-- Most recent findings, newest first.
     Each entry: date, file(s), severity, summary, status. -->

| Date | File(s) | Severity | Summary | Status |
|------|---------|----------|---------|--------|
| 2025-07-16 | `docker/scraping-worker-webcall/README.md` L71-85 | High | `BLOCKED_URL` error code missing from Error Codes table — new `url-validator.js` returns this code but README doesn't list it | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `docs/development.md` L336-343 | High | `url-validator.js` missing from Docker Worker file tree in Project Structure section | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `README.md` L220-234 | Medium | 64KB payload size limit (`MaxPayloadLength = 65_536` in `BrowserJobRequest.cs`) not documented in API Reference | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `docker/scraping-worker-webcall/README.md` | Medium | Max nesting depth (10) for input JSON not documented — `input-validator.js` enforces `MAX_NESTING_DEPTH = 10` | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `docker/scraping-worker-webcall/README.md`, `docs/security.md` | Medium | URL validation constraints (blocked protocols, private IPs, IMDS, DNS rebinding) not documented anywhere | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `docs/architecture.md` L80 | Low | ASCII diagram step 4 shows `echo $payload \| docker run` but code now uses `base64 -d` pipe | ✅ Fixed (verified 2025-07-17) |
| 2025-07-16 | `docker/scraping-worker-webcall/README.md` | Low | `MAX_STRING_LENGTH = 500` in `input-validator.js` not documented — any string field over 500 chars is rejected | ✅ Fixed (verified 2025-07-17) |
| 2025-07-17 | `README.md` L271-278 | Low | Request Constraints section has no cross-reference to Docker worker README (detailed Input Constraints) or `docs/security.md` (SSRF details) — readers may miss the full constraint picture | **OPEN** |
| 2025-07-17 | `docs/security.md` L199-213 | Low | Threat Model Summary table has no SSRF row — SSRF is covered in its own section below, but the summary table is the first place security reviewers scan | **OPEN** |
| 2025-07-14 | `README.md` L228-233 | High | API example used old flat payload format; should use `{"payload":{...},"timeout":300}` | ✅ Fixed (verified 2025-07-16) |
| 2025-07-14 | `README.md` L253-269 | High | Response example showed domain-specific fields (`meetingLink`, `confirmationNumber`, etc.) instead of generic (`title`, `url`, `content`) | ✅ Fixed (verified 2025-07-16) |
| 2025-07-14 | `docs/architecture.md` L78 | Medium | ASCII diagram referenced `scraping-worker:latest` (missing `-webcall` suffix) | ✅ Fixed (verified 2025-07-16) |
| 2025-07-14 | `docs/development.md` L107-109 | High | Local Functions curl used old flat format instead of `{"payload":{...}}` | ✅ Fixed (verified 2025-07-16) |
| 2025-07-14 | `docs/development.md` L138-149 | High | Expected success output showed domain-specific fields instead of generic worker output | ✅ Fixed (verified 2025-07-16) |
| 2025-07-14 | `docs/development.md` L224-227 | High | E2E test curl used old flat format instead of `{"payload":{...}}` | ✅ Fixed (verified 2025-07-16) |

## Suppressions

<!-- Issues the team has acknowledged and chosen to accept.
     The agent will skip any finding that matches a suppression rule.

     Supported formats:
       - `pattern: <description>`  — suppress any finding matching this text
       - `file: <path>`            — suppress ALL findings for this file
       - `file: <path> # <note>`   — suppress a specific finding in a file

     Example:
       - pattern: missing JSDoc on internal helpers
       - file: samples/ # sample code, docs not required
-->

## Verified Fixes

<!-- Findings from past reviews confirmed fixed in a later review.
     Helps track documentation improvement over time. -->

| Date Verified | Original Finding | File(s) | Notes |
|---------------|-----------------|---------|-------|
| 2025-07-17 | `BLOCKED_URL` error code missing from Error Codes table | `docker/scraping-worker-webcall/README.md` | Added at L95 with accurate description including private IP, IMDS, non-HTTP protocol |
| 2025-07-17 | `url-validator.js` missing from Docker Worker file tree | `docs/development.md` | Added at L341 with correct description "SSRF protection and URL validation" |
| 2025-07-17 | 64KB payload size limit not documented in API Reference | `README.md` | Added in new Request Constraints table (L271-278) with 64 KB, timeout range, and nesting depth |
| 2025-07-17 | Max nesting depth (10) not documented | `docker/scraping-worker-webcall/README.md` | Added in new Input Constraints table (L28-34) — matches `MAX_NESTING_DEPTH = 10` in code |
| 2025-07-17 | URL validation / SSRF constraints not documented | `docker/scraping-worker-webcall/README.md`, `docs/security.md` | Worker README has Input Constraints + URL Security subsection; security.md has dedicated SSRF Protection section — consistent and thorough |
| 2025-07-17 | Architecture diagram showed `echo $payload` instead of `base64 -d` | `docs/architecture.md` | Step 4 (L80) and data flow table step 7 (L108) both now show `base64 -d` pipe — consistent |
| 2025-07-17 | `MAX_STRING_LENGTH = 500` not documented | `docker/scraping-worker-webcall/README.md` | Added in Input Constraints table (L31): "500 characters per field" |
| 2025-07-16 | API curl examples used flat JSON format | `README.md`, `docs/development.md` | All 4 curl examples now use `{"payload":{...}}` wrapper — verified in diff |
| 2025-07-16 | Response examples showed domain-specific fields | `README.md`, `docs/development.md` | Now show generic `title`/`url`/`content` — verified in diff |
| 2025-07-16 | ASCII diagram had truncated image name | `docs/architecture.md` | Now shows `scraping-worker-webcall:latest` split across two lines — verified in diff |
| 2025-07-16 | Smoke test and local test used `action`/`parameters` | `README.md`, `docker/scraping-worker-webcall/README.md`, `infra/golden-image/README.md`, `scripts/` | All examples stripped of `action`/`parameters` fields — verified in diff |
| 2025-07-14 | `scraping-worker-courtcall` renamed to `scraping-worker-webcall` | `docker/`, `infra/golden-image/run-job.sh`, `scripts/`, `pipelines/README.md`, `docs/security.md` | All code references updated correctly in the refactoring commits |
| 2025-07-14 | `caseNumber` references removed from Docker worker | `docker/scraping-worker-webcall/`, `infra/golden-image/run-job.sh` | Worker is now fully payload-agnostic; input-validator.js accepts any non-empty JSON object |
| 2025-07-14 | Docker worker README is payload-agnostic | `docker/scraping-worker-webcall/README.md` | Correctly documents generic input/output contract |
| 2025-07-14 | Golden image README is accurate | `infra/golden-image/README.md` | No stale references found |
| 2025-07-14 | Pipelines README is accurate | `pipelines/README.md` | Correctly references `scraping-worker-webcall` |
| 2025-07-14 | Security docs are accurate | `docs/security.md` | Correctly references `scraping-worker-webcall:latest`; no domain-specific language |
| 2025-07-14 | Operations docs are accurate | `docs/operations.md` | Correctly references `scraping-worker-webcall`; no stale payload examples |

<!-- (auto-populated by agent) -->
