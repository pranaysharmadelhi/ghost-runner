# scraping-worker-webcall

Docker worker container for web call browser automation using Playwright.

## Overview

This container reads a JSON payload from STDIN, performs browser automation to interact with a web call scheduling website, and returns structured JSON results to STDOUT. All logging is written to STDERR to keep the output stream clean for machine consumption.

## Build

```bash
docker build -t scraping-worker-webcall .
```

## Usage

```bash
echo '{"url":"https://example.com"}' \
  | docker run --rm -i --ipc=host scraping-worker-webcall
```

### Input (STDIN)

JSON object with a `url` or `targetUrl` field specifying the page to navigate to. If neither is provided, the `TARGET_URL` environment variable is used as the fallback.

### Input Constraints

| Constraint | Limit | Error |
|------------|-------|-------|
| Max nesting depth | 10 levels | `INVALID_INPUT` |
| Max string length | 500 characters per field | `INVALID_INPUT` |
| URL validation | Only `http:`/`https:` to public IPs | `BLOCKED_URL` |
| Blocked keys | `__proto__`, `constructor`, `prototype` | `INVALID_INPUT` |

**URL Security**: The worker validates all URLs (including redirect targets) against:
- Private IP ranges (10.x, 172.16-31.x, 192.168.x)
- Loopback (127.x, localhost, ::1)
- Link-local / IMDS (169.254.x)
- CGNAT (100.64-127.x)
- Non-HTTP protocols (file:, javascript:, data:, ftp:)
- DNS rebinding (hostname resolved and IP checked)

### Output (STDOUT)

**Success:**

```json
{
  "success": true,
  "data": {
    "title": "Example Domain",
    "url": "https://example.com",
    "content": "..."
  },
  "metadata": {
    "duration_ms": 4520,
    "worker_version": "1.0.0"
  }
}
```

**Error:**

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

## Environment Variables

| Variable         | Default                        | Description                        |
|------------------|--------------------------------|------------------------------------|
| `TARGET_URL`     | `https://www.webcall.com/`   | Target website URL                 |
| `TIMEOUT_MS`     | `30000`                        | Page operation timeout (ms)        |
| `SCREENSHOT_DIR` | `/screenshots`                 | Directory for error screenshots    |
| `NODE_OPTIONS`   | `--max-old-space-size=512`     | Node.js memory limit               |

## Error Codes

| Code               | Retryable | Description                          |
|--------------------|-----------|--------------------------------------|
| `EMPTY_INPUT`      | No        | No data received on STDIN            |
| `INVALID_JSON`     | No        | Input is not valid JSON              |
| `INVALID_INPUT`    | No        | Input fails schema validation        |
| `BLOCKED_URL`      | No        | URL blocked by security policy (private IP, IMDS, non-HTTP protocol) |
| `BROWSER_TIMEOUT`  | Yes       | Page operation timed out             |
| `NETWORK_ERROR`    | Yes       | Network connectivity issue           |
| `ELEMENT_NOT_FOUND`| No        | Required page element missing        |
| `BROWSER_CRASHED`  | Yes       | Browser process terminated           |
| `NAVIGATION_ERROR` | Yes       | Page navigation failed               |
| `AUTOMATION_ERROR` | No        | Unclassified automation failure      |
| `UNHANDLED_ERROR`  | No        | Unexpected runtime error             |

## Design

- **STDOUT** is reserved exclusively for the result JSON — no logging, no debug output.
- **STDERR** receives structured JSON log lines for observability.
- The process always writes a result JSON before exiting, even on fatal errors.
- Exit code `0` = success, `1` = error (but JSON is always emitted).
- A hard kill timer (60s) ensures the browser process never hangs indefinitely.
