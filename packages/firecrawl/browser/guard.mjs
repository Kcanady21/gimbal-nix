// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: the address guard for every request Camoufox makes for Firecrawl.
// Written for Gimbal (not taken from Firecrawl, which is AGPL-3.0). The ranges
// are the same as Gimbal Manager's `blocked_ip` (crates/gimbal-ai/src/tools.rs):
// this computer, the home network, Tailscale, link-local, and addresses that
// are never public. The Docker networks and the host's gateway are inside
// them, so the browser can't reach Firecrawl's own services or this computer.

import { isIP } from 'node:net';
import { lookup as dnsLookup } from 'node:dns';

const V4 = [
  ['0.0.0.0', 8], ['10.0.0.0', 8], ['100.64.0.0', 10], ['127.0.0.0', 8],
  ['169.254.0.0', 16], ['172.16.0.0', 12], ['192.0.0.0', 24], ['192.0.2.0', 24],
  ['192.88.99.0', 24], ['192.168.0.0', 16], ['198.18.0.0', 15],
  ['198.51.100.0', 24], ['203.0.113.0', 24], ['224.0.0.0', 4], ['240.0.0.0', 4],
];
const V6 = [
  ['::', 128], ['::1', 128], ['fc00::', 7], ['fe80::', 10], ['ff00::', 8],
  ['2001:db8::', 32], ['64:ff9b:1::', 48], ['100::', 64],
];

function v4ToInt(a) {
  return a.split('.').reduce((n, p) => (n << 8n) | BigInt(Number(p)), 0n);
}

function v6ToInt(a) {
  let s = a.toLowerCase();
  const zone = s.indexOf('%');
  if (zone >= 0) s = s.slice(0, zone);
  // An embedded IPv4 tail (::ffff:1.2.3.4) becomes two groups.
  const tail = s.match(/(\d+\.\d+\.\d+\.\d+)$/);
  if (tail) {
    const n = v4ToInt(tail[1]);
    s = s.slice(0, -tail[1].length) + ((n >> 16n) & 0xffffn).toString(16) + ':' + (n & 0xffffn).toString(16);
  }
  let [head, rest] = s.split('::');
  const h = head ? head.split(':') : [];
  const r = rest !== undefined ? (rest ? rest.split(':') : []) : [];
  const groups = rest !== undefined ? [...h, ...Array(8 - h.length - r.length).fill('0'), ...r] : h;
  if (groups.length !== 8) return null;
  return groups.reduce((n, g) => (n << 16n) | BigInt(parseInt(g || '0', 16)), 0n);
}

function inRange(n, base, bits, width) {
  if (bits === 0) return true;
  const mask = ((1n << BigInt(bits)) - 1n) << BigInt(width - bits);
  return (n & mask) === (base & mask);
}

/** Whether an IP address (text) is one tools may never reach. */
export function blockedIp(ip) {
  const kind = isIP(ip);
  if (kind === 4) {
    const n = v4ToInt(ip);
    return V4.some(([b, bits]) => inRange(n, v4ToInt(b), bits, 32));
  }
  if (kind === 6) {
    const n = v6ToInt(ip);
    if (n === null) return true;
    // IPv4-mapped (::ffff:a.b.c.d) is judged as IPv4.
    if (n >> 32n === 0xffffn) {
      const v = n & 0xffffffffn;
      return blockedIp([24n, 16n, 8n, 0n].map((s) => String((v >> s) & 0xffn)).join('.'));
    }
    return V6.some(([b, bits]) => inRange(n, v6ToInt(b), bits, 128));
  }
  return true;
}

/** Every address a host name resolves to, through `lookup` (injectable). */
export function resolveAll(host, lookup = dnsLookup) {
  const bare = host.startsWith('[') && host.endsWith(']') ? host.slice(1, -1) : host;
  if (isIP(bare)) return Promise.resolve([bare]);
  return new Promise((resolve, reject) => {
    lookup(bare, { all: true, verbatim: true }, (err, addrs) => {
      if (err) reject(err);
      else resolve(addrs.map((a) => a.address));
    });
  });
}

/**
 * Checks a host: every address it resolves to must be public. Answers the
 * address to connect to (the first one), so the connection goes to what was
 * checked and a second lookup can't swap in a private one.
 */
export async function checkHost(host, lookup = dnsLookup, isBlocked = blockedIp) {
  const addrs = await resolveAll(host, lookup);
  if (addrs.length === 0) throw new GuardError(host, 'has no address');
  if (addrs.some((a) => isBlocked(a))) throw new GuardError(host, 'resolves to a private/internal address');
  return addrs[0];
}

export class GuardError extends Error {
  constructor(host, reason) {
    super(`${host} ${reason}`);
    this.name = 'GuardError';
    this.host = host;
  }
}

/** A `lookup` for net.connect/http.request that refuses private answers. */
export function guardedLookup(lookup = dnsLookup, isBlocked = blockedIp) {
  return (host, options, callback) => {
    if (typeof options === 'function') {
      callback = options;
      options = {};
    }
    checkHost(host, lookup, isBlocked).then(
      (address) => {
        const family = isIP(address);
        if (options && options.all) callback(null, [{ address, family }]);
        else callback(null, address, family);
      },
      (err) => callback(err),
    );
  };
}
