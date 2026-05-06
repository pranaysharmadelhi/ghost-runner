'use strict';

const MAX_STRING_LENGTH = 500;
const MAX_NESTING_DEPTH = 10;
const BLOCKED_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

class ValidationError extends Error {
  constructor(message, field) {
    super(message);
    this.name = 'ValidationError';
    this.code = 'INVALID_INPUT';
    this.field = field;
  }
}

function sanitizeValue(value, keyPath, depth = 0) {
  if (depth > MAX_NESTING_DEPTH) {
    throw new ValidationError(
      `Nesting too deep at "${keyPath}" (max depth: ${MAX_NESTING_DEPTH})`,
      keyPath
    );
  }

  if (typeof value === 'string') {
    const trimmed = value.trim();
    if (trimmed.length > MAX_STRING_LENGTH) {
      throw new ValidationError(
        `Field "${keyPath}" exceeds maximum length of ${MAX_STRING_LENGTH} characters`,
        keyPath
      );
    }
    return trimmed;
  }

  if (Array.isArray(value)) {
    return value.map((item, i) => sanitizeValue(item, `${keyPath}[${i}]`, depth + 1));
  }

  if (value !== null && typeof value === 'object') {
    return sanitizeObject(value, keyPath, depth);
  }

  // Numbers, booleans, null — pass through unchanged
  return value;
}

function sanitizeObject(obj, parentKey, depth = 0) {
  const result = {};
  for (const [key, value] of Object.entries(obj)) {
    if (BLOCKED_KEYS.has(key)) {
      throw new ValidationError(
        `Key "${key}" is not allowed`,
        parentKey ? `${parentKey}.${key}` : key
      );
    }
    const keyPath = parentKey ? `${parentKey}.${key}` : key;
    result[key] = sanitizeValue(value, keyPath, depth + 1);
  }
  return result;
}

function validateInput(raw) {
  if (raw === null || raw === undefined) {
    throw new ValidationError('Input is required', 'input');
  }

  if (typeof raw !== 'object' || Array.isArray(raw)) {
    throw new ValidationError('Input must be a JSON object', 'input');
  }

  if (Object.keys(raw).length === 0) {
    throw new ValidationError('Input must be a non-empty JSON object', 'input');
  }

  return sanitizeObject(raw, '', 0);
}

module.exports = { validateInput, ValidationError };
