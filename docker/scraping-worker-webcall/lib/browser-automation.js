'use strict';

const { chromium } = require('playwright');
const path = require('path');
const { validateUrl } = require('./url-validator');

const TARGET_URL = process.env.TARGET_URL || 'https://www.webcall.com/';
const DEFAULT_TIMEOUT_MS = parseInt(process.env.TIMEOUT_MS, 10) || 30000;
const BROWSER_KILL_TIMEOUT_MS = 60000;

function log(level, message, data) {
  const entry = {
    timestamp: new Date().toISOString(),
    level,
    message,
    ...(data && { data }),
  };
  process.stderr.write(JSON.stringify(entry) + '\n');
}

function classifyError(err) {
  const message = err.message || String(err);

  if (message.includes('Timeout') || message.includes('timeout')) {
    return {
      code: 'BROWSER_TIMEOUT',
      message: `Page operation timed out after ${DEFAULT_TIMEOUT_MS}ms`,
      retryable: true,
    };
  }

  if (message.includes('net::ERR_') || message.includes('NS_ERROR_')) {
    return {
      code: 'NETWORK_ERROR',
      message: `Network error: ${message}`,
      retryable: true,
    };
  }

  if (
    message.includes('waiting for selector') ||
    message.includes('waiting for locator')
  ) {
    return {
      code: 'ELEMENT_NOT_FOUND',
      message: `Required page element not found: ${message}`,
      retryable: false,
    };
  }

  if (message.includes('Target closed') || message.includes('crashed')) {
    return {
      code: 'BROWSER_CRASHED',
      message: 'Browser process crashed or was terminated',
      retryable: true,
    };
  }

  if (message.includes('BLOCKED_URL') || message.includes('blocked')) {
    return {
      code: 'BLOCKED_URL',
      message: `URL blocked by security policy: ${message}`,
      retryable: false,
    };
  }

  if (message.includes('Navigation failed')) {
    return {
      code: 'NAVIGATION_ERROR',
      message: `Navigation failed: ${message}`,
      retryable: true,
    };
  }

  return {
    code: 'AUTOMATION_ERROR',
    message: message.substring(0, 500),
    retryable: false,
  };
}

async function takeErrorScreenshot(page, label) {
  try {
    const screenshotDir = process.env.SCREENSHOT_DIR || '/screenshots';
    const filename = `error-${label}-${Date.now()}.png`;
    const filepath = path.join(screenshotDir, filename);
    await page.screenshot({ path: filepath, fullPage: true });
    log('info', `Error screenshot saved: ${filepath}`);
    return filepath;
  } catch (screenshotErr) {
    log('warn', `Failed to take screenshot: ${screenshotErr.message}`);
    return null;
  }
}

async function runAutomation(payload) {
  let browser = null;
  let killTimer = null;

  // Hard kill timer — ensures the browser never outlives the timeout
  const killPromise = new Promise((_, reject) => {
    killTimer = setTimeout(() => {
      reject(new Error(`Timeout: browser killed after ${BROWSER_KILL_TIMEOUT_MS}ms`));
    }, BROWSER_KILL_TIMEOUT_MS);
  });

  try {
    const targetUrl = payload.url || payload.targetUrl || TARGET_URL;

    try {
      await validateUrl(targetUrl);
    } catch (validationErr) {
      validationErr.code = 'BLOCKED_URL';
      validationErr.retryable = false;
      throw validationErr;
    }

    log('info', 'Launching browser', { targetUrl });

    browser = await chromium.launch({
      headless: true,
      args: [
        '--disable-gpu',
        '--disable-dev-shm-usage',
        '--disable-extensions',
        '--no-first-run',
        '--disable-background-networking',
        '--disable-default-apps',
        '--disable-sync',
        '--disable-translate',
        '--metrics-recording-only',
        '--mute-audio',
        '--no-sandbox',
      ],
    });

    const automationResult = await Promise.race([
      performAutomation(browser, payload, targetUrl),
      killPromise,
    ]);

    return automationResult;
  } finally {
    if (killTimer) clearTimeout(killTimer);
    if (browser) {
      try {
        await browser.close();
        log('info', 'Browser closed');
      } catch (closeErr) {
        log('warn', `Error closing browser: ${closeErr.message}`);
      }
    }
  }
}

async function performAutomation(browser, payload, targetUrl) {
  const context = await browser.newContext({
    viewport: { width: 1280, height: 720 },
    userAgent:
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  });

  const page = await context.newPage();
  page.setDefaultTimeout(DEFAULT_TIMEOUT_MS);

  // Cache validated hostnames to avoid redundant DNS lookups on same-origin subrequests
  const validatedHosts = new Map();
  const VALIDATED_HOST_TTL_MS = 30000;

  // Intercept ALL requests to prevent SSRF via redirects or subresources
  await page.route('**/*', async (route) => {
    const requestUrl = route.request().url();
    try {
      // Check cache first — skip re-validation for recently validated hostnames
      const hostname = new URL(requestUrl).hostname;
      const cached = validatedHosts.get(hostname);
      if (!cached || Date.now() - cached > VALIDATED_HOST_TTL_MS) {
        await validateUrl(requestUrl);
        validatedHosts.set(hostname, Date.now());
      }
      await route.continue();
    } catch (err) {
      log('warn', 'Blocked request to disallowed URL', {
        url: requestUrl,
        reason: err.message,
      });
      try {
        await route.abort('blockedbyclient');
      } catch (abortErr) {
        log('warn', 'Failed to abort route (page may have navigated)', {
          error: abortErr.message,
        });
      }
    }
  });

  try {
    log('info', 'Navigating to target URL', { url: targetUrl });
    await page.goto(targetUrl, {
      waitUntil: 'domcontentloaded',
      timeout: DEFAULT_TIMEOUT_MS,
    });

    log('info', 'Page loaded', { payload: Object.keys(payload) });

    log('info', 'Extracting results from page');

    // Extract page metadata
    const result = await page.evaluate(() => {
      return {
        title: document.title || null,
        url: window.location.href,
        content: document.body ? document.body.innerText.substring(0, 5000) : null,
      };
    });

    log('info', 'Automation complete', { title: result.title });

    return result;
  } catch (err) {
    await takeErrorScreenshot(page, 'automation');
    throw err;
  } finally {
    await context.close();
  }
}

module.exports = { runAutomation, classifyError };
