'use strict';

const { runAutomation, classifyError } = require('./lib/browser-automation');
const { validateInput, ValidationError } = require('./lib/input-validator');

const WORKER_VERSION = '1.0.0';

function log(level, message, data) {
  const entry = {
    timestamp: new Date().toISOString(),
    level,
    message,
    ...(data && { data }),
  };
  process.stderr.write(JSON.stringify(entry) + '\n');
}

function writeResult(obj) {
  process.stdout.write(JSON.stringify(obj) + '\n');
}

function buildResult(success, dataOrError, durationMs) {
  const metadata = {
    duration_ms: durationMs,
    worker_version: WORKER_VERSION,
  };

  if (success) {
    return { success: true, data: dataOrError, metadata };
  }
  return { success: false, error: dataOrError, metadata };
}

function readStdin() {
  return new Promise((resolve, reject) => {
    const chunks = [];
    const timeout = setTimeout(() => {
      reject(new Error('Timeout reading STDIN after 10 seconds'));
    }, 10000);

    process.stdin.setEncoding('utf8');
    process.stdin.on('data', (chunk) => chunks.push(chunk));
    process.stdin.on('end', () => {
      clearTimeout(timeout);
      resolve(chunks.join(''));
    });
    process.stdin.on('error', (err) => {
      clearTimeout(timeout);
      reject(err);
    });
    process.stdin.resume();
  });
}

async function main() {
  const startTime = Date.now();
  log('info', 'Worker starting', { version: WORKER_VERSION, pid: process.pid });

  let exitCode = 0;

  try {
    // Read input
    log('info', 'Reading STDIN');
    const rawInput = await readStdin();

    if (!rawInput || rawInput.trim().length === 0) {
      const duration = Date.now() - startTime;
      writeResult(
        buildResult(false, {
          code: 'EMPTY_INPUT',
          message: 'No input received on STDIN',
          retryable: false,
        }, duration)
      );
      process.exit(1);
      return;
    }

    // Parse JSON
    let parsed;
    try {
      parsed = JSON.parse(rawInput);
    } catch (parseErr) {
      const duration = Date.now() - startTime;
      writeResult(
        buildResult(false, {
          code: 'INVALID_JSON',
          message: `Failed to parse JSON input: ${parseErr.message}`,
          retryable: false,
        }, duration)
      );
      process.exit(1);
      return;
    }

    // Validate input
    const validatedInput = validateInput(parsed);
    log('info', 'Input validated', { keys: Object.keys(validatedInput) });

    // Run automation
    const data = await runAutomation(validatedInput);
    const duration = Date.now() - startTime;

    log('info', 'Automation succeeded', { duration_ms: duration });
    writeResult(buildResult(true, data, duration));
  } catch (err) {
    const duration = Date.now() - startTime;
    exitCode = 1;

    if (err instanceof ValidationError) {
      log('error', 'Input validation failed', { error: err.message, field: err.field });
      writeResult(
        buildResult(false, {
          code: err.code,
          message: err.message,
          retryable: false,
        }, duration)
      );
    } else {
      const classified = classifyError(err);
      log('error', 'Automation failed', {
        error: err.message,
        code: classified.code,
        stack: err.stack,
      });
      writeResult(buildResult(false, classified, duration));
    }
  }

  log('info', 'Worker exiting', { exitCode });
  process.exit(exitCode);
}

// Catch unhandled rejections so the process never hangs
process.on('unhandledRejection', (reason) => {
  log('error', 'Unhandled rejection', { error: String(reason) });
  writeResult(
    buildResult(false, {
      code: 'UNHANDLED_ERROR',
      message: String(reason),
      retryable: false,
    }, 0)
  );
  process.exit(1);
});

process.on('uncaughtException', (err) => {
  log('error', 'Uncaught exception', { error: err.message, stack: err.stack });
  writeResult(
    buildResult(false, {
      code: 'UNHANDLED_ERROR',
      message: err.message,
      retryable: false,
    }, 0)
  );
  process.exit(1);
});

main();
