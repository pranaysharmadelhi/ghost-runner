'use strict';

const dns = require('dns');

/**
 * Validates a URL against SSRF attack vectors.
 * Blocks private/internal IPs, dangerous protocols, and DNS rebinding.
 *
 * @param {string} urlString - The URL to validate.
 * @returns {Promise<string>} The validated URL string.
 * @throws {Error} With code BLOCKED_URL if the URL is blocked.
 */
async function validateUrl(urlString) {
  let parsed;
  try {
    parsed = new URL(urlString);
  } catch {
    throw makeBlockedError(`Invalid URL: ${urlString}`);
  }

  const protocol = parsed.protocol;
  if (protocol !== 'http:' && protocol !== 'https:') {
    throw makeBlockedError(
      `Protocol "${protocol}" is not allowed. Only http: and https: are permitted.`
    );
  }

  const hostname = parsed.hostname;

  if (isBlockedHostname(hostname)) {
    throw makeBlockedError(`Hostname "${hostname}" is blocked by security policy.`);
  }

  // DNS rebinding protection: resolve hostname and check the resulting IP
  let resolvedAddress;
  try {
    const result = await dns.promises.lookup(hostname);
    resolvedAddress = result.address;
  } catch (dnsErr) {
    throw makeBlockedError(`DNS resolution failed for "${hostname}": ${dnsErr.message}`);
  }

  if (isBlockedIP(resolvedAddress)) {
    throw makeBlockedError(
      `Hostname "${hostname}" resolves to blocked IP ${resolvedAddress}.`
    );
  }

  return urlString;
}

function isBlockedHostname(hostname) {
  const lower = hostname.toLowerCase();
  if (lower === 'localhost') return true;
  // Check if hostname is a raw IP (v4 or v6) that is blocked
  if (isBlockedIP(hostname)) return true;
  return false;
}

function isBlockedIP(ip) {
  if (!ip) return false;

  // Normalize IPv6-mapped IPv4 (e.g. ::ffff:127.0.0.1)
  const normalized = ip.replace(/^::ffff:/, '');

  // IPv6 checks
  if (normalized === '::1') return true;
  if (isLinkLocalIPv6(ip)) return true;
  if (isUniqueLocalIPv6(ip)) return true;

  // IPv4 checks
  const parts = normalized.split('.');
  if (parts.length === 4 && parts.every((p) => /^\d+$/.test(p))) {
    const octets = parts.map(Number);
    if (octets.some((o) => o < 0 || o > 255)) return false;

    // 0.0.0.0
    if (octets[0] === 0 && octets[1] === 0 && octets[2] === 0 && octets[3] === 0) return true;

    // 127.0.0.0/8 (loopback)
    if (octets[0] === 127) return true;

    // 10.0.0.0/8 (private)
    if (octets[0] === 10) return true;

    // 172.16.0.0/12 (private)
    if (octets[0] === 172 && octets[1] >= 16 && octets[1] <= 31) return true;

    // 192.168.0.0/16 (private)
    if (octets[0] === 192 && octets[1] === 168) return true;

    // 169.254.0.0/16 (link-local / IMDS)
    if (octets[0] === 169 && octets[1] === 254) return true;

    // 100.64.0.0/10 (CGNAT / carrier-grade NAT)
    if (octets[0] === 100 && octets[1] >= 64 && octets[1] <= 127) return true;
  }

  return false;
}

function isLinkLocalIPv6(ip) {
  // fe80::/10 — first 10 bits are 1111 1110 10
  const cleaned = ip.replace(/^\[|\]$/g, '');
  const match = cleaned.match(/^fe([0-9a-fA-F]{2})/i);
  if (!match) return false;
  const secondByte = parseInt(match[1], 16);
  // fe80-febf covers the /10 range
  return secondByte >= 0x80 && secondByte <= 0xbf;
}

function isUniqueLocalIPv6(ip) {
  // fc00::/7 — first 7 bits are 1111 110
  const cleaned = ip.replace(/^\[|\]$/g, '');
  const match = cleaned.match(/^([0-9a-fA-F]{1,4}):/i);
  if (!match) return false;
  const firstWord = parseInt(match[1], 16);
  // fc00-fdff covers the /7 range
  return firstWord >= 0xfc00 && firstWord <= 0xfdff;
}

function makeBlockedError(detail) {
  const err = new Error(`BLOCKED_URL: ${detail}`);
  err.code = 'BLOCKED_URL';
  err.retryable = false;
  return err;
}

module.exports = { validateUrl };
