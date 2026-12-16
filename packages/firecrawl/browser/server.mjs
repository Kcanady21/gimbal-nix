// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: Gimbal's stand-in for Firecrawl's `playwright-service`, driving
// Camoufox (the browser Camofox uses) instead of Chromium. Firecrawl isn't
// changed: only PLAYWRIGHT_MICROSERVICE_URL points here.
//
// The contract is Firecrawl's own (recorded in fixtures/):
//   POST /scrape {url, wait_after_load, timeout, headers, check_selector,
//                 skip_tls_verification}
//     -> {content, pageStatusCode, contentType, url, etag?, pageError?}
//     a refused address -> {content: "", pageStatusCode: 403, pageError}
//   GET /health -> {status: "healthy", maxConcurrentPages, activePages}
//
// Every request the browser makes goes through proxy.mjs, which refuses this
// computer, the home network and Tailscale (guard.mjs), whatever the
// local-pages switch says: in Docker, "this computer" is the container.
// Written for Gimbal; Firecrawl's code (AGPL-3.0) isn't copied.

import http from 'node:http';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { firefox } from './deps/playwright-core/index.mjs';
import { launchOptions } from './deps/camoufox-js/dist/index.js';
import { VirtualDisplay } from './deps/camoufox-js/dist/virtdisplay.js';
import { prepareExternalCamoufoxExecutable } from './camofox-lib/camoufox-executable.js';
import { checkHost, GuardError } from './guard.mjs';
import { startProxy, BLOCKED_HEADER } from './proxy.mjs';

const PORT = Number(process.env.PORT || 3000);
const HOST = process.env.HOST || '0.0.0.0';
const MAX_PAGES = Math.max(1, Number.parseInt(process.env.MAX_CONCURRENT_PAGES ?? '5', 10) || 5);
const EXECUTABLE = process.env.CAMOUFOX_EXECUTABLE;
const MAX_BODY = 1024 * 1024;

function log(msg, extra = {}) {
  // URLs are logged by host only: page addresses can carry tokens.
  process.stdout.write(JSON.stringify({ t: new Date().toISOString(), msg, ...extra }) + '\n');
}

function hostOf(u) {
  try {
    return new URL(u).hostname;
  } catch {
    return '';
  }
}

// ------------------------------------------------------------ concurrency

let active = 0;
const waiting = [];
function acquire() {
  if (active < MAX_PAGES) {
    active++;
    return Promise.resolve();
  }
  return new Promise((resolve) => waiting.push(resolve));
}
function release() {
  const next = waiting.shift();
  if (next) next();
  else active--;
}

// ---------------------------------------------------------------- browser

let proxyPort = 0;
let browser = null;
let launching = null;
let display = null;

export const PREFS = {
  // Loopback must go through the proxy too, or Firefox would skip it.
  'network.proxy.allow_hijacking_localhost': true,
  'network.proxy.no_proxies_on': '',
  'network.proxy.share_proxy_settings': true,
  // No DNS of its own (DoH), no prefetching around the proxy.
  'network.trr.mode': 5,
  'network.dns.disablePrefetch': true,
  'network.prefetch-next': false,
  // No crash reports, no telemetry pings.
  'toolkit.telemetry.enabled': false,
  'datareporting.healthreport.uploadEnabled': false,
};

/** Camoufox's launch options: Camofox's own choices, plus the guard proxy. */
export async function camoufoxOptions(executablePath, port, virtual) {
  const options = await launchOptions({
    executable_path: executablePath,
    headless: !virtual,
    virtual_display: virtual,
    os: 'linux',
    humanize: true,
    enable_cache: true,
    geoip: false,
    block_webrtc: true,
    exclude_addons: ['UBO'],
    firefox_user_prefs: PREFS,
    proxy: { server: `http://localhost:${port}` },
  });
  options.handleSIGTERM = false;
  options.handleSIGINT = false;
  options.handleSIGHUP = false;
  return options;
}

export function installDir() {
  if (process.env.CAMOUFOX_INSTALL_DIR) return process.env.CAMOUFOX_INSTALL_DIR;
  const cache = process.env.XDG_CACHE_HOME || join(homedir(), '.cache');
  return join(cache, 'camoufox');
}

async function launchBrowser() {
  if (!EXECUTABLE) throw new Error('CAMOUFOX_EXECUTABLE is not set');
  // camoufox-js reads the browser's files from its install folder
  // (CAMOUFOX_INSTALL_DIR, read when it loads): Camofox's helper links the
  // Nix store's Camoufox there, as Camofox itself does.
  const ext = prepareExternalCamoufoxExecutable(EXECUTABLE, { cacheDir: installDir() });
  // Like Camofox: a virtual X display, so WebGL works (its absence is a
  // strong robot signal). Headless if Xvfb can't start.
  let virtual;
  if (!display) {
    try {
      display = new VirtualDisplay();
      virtual = await display.get();
    } catch (err) {
      log('xvfb not available, running headless', { error: String(err?.message || err) });
      display = null;
    }
  } else {
    virtual = await display.get();
  }
  const b = await firefox.launch(await camoufoxOptions(ext.executablePath, proxyPort, virtual));
  b.on('disconnected', () => {
    if (browser === b) browser = null;
    log('browser closed');
  });
  log('browser started', { virtualDisplay: !!virtual });
  return b;
}

async function getBrowser() {
  if (browser) return browser;
  if (!launching) {
    launching = launchBrowser().then(
      (b) => {
        browser = b;
        launching = null;
        return b;
      },
      (err) => {
        launching = null;
        throw err;
      },
    );
  }
  return launching;
}

// ---------------------------------------------------------------- scraping

function refused(url, reason) {
  return {
    content: '',
    pageStatusCode: 403,
    pageError: `Blocked insecure target URL "${url}": ${reason}`,
  };
}

function statusError(status) {
  if (status === 200) return undefined;
  return http.STATUS_CODES[status] || `Status ${status}`;
}

function cookieDomain(url) {
  try {
    const labels = new URL(url).hostname.split('.');
    return labels.length > 2 ? labels.slice(-2).join('.') : labels.join('.');
  } catch {
    return undefined;
  }
}

export async function scrape(body) {
  const {
    url,
    wait_after_load: waitAfterLoad = 0,
    timeout = 15000,
    headers,
    check_selector: checkSelector,
    skip_tls_verification: skipTls = false,
  } = body || {};
  if (!url) return [400, { error: 'URL is required' }];
  let parsed;
  try {
    parsed = new URL(url);
  } catch {
    return [400, { error: 'Invalid URL' }];
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    return [200, refused(url, `unsupported protocol "${parsed.protocol}"`)];
  }
  try {
    await checkHost(parsed.hostname);
  } catch (err) {
    if (err instanceof GuardError) {
      log('refused', { host: parsed.hostname });
      return [200, refused(url, 'resolves to a private/internal address')];
    }
    // A name that doesn't resolve: let the browser say so, as Firefox would.
  }

  await acquire();
  let context = null;
  try {
    const b = await getBrowser();
    context = await b.newContext({ viewport: null, ignoreHTTPSErrors: !!skipTls });
    if (headers && typeof headers === 'object') {
      const entries = Object.entries(headers);
      const cookie = entries.find(([k]) => k.toLowerCase() === 'cookie')?.[1];
      if (cookie) {
        const domain = cookieDomain(url);
        const cookies = String(cookie)
          .split(';')
          .map((p) => p.trim())
          .filter(Boolean)
          .map((p) => {
            const eq = p.indexOf('=');
            if (eq < 0) return null;
            return { name: p.slice(0, eq).trim(), value: p.slice(eq + 1).trim(), domain: `.${domain}`, path: '/' };
          })
          .filter(Boolean);
        if (cookies.length) await context.addCookies(cookies).catch(() => {});
      }
      // The user agent stays Camoufox's own: a different one would give the
      // fingerprint away.
      const rest = Object.fromEntries(
        entries.filter(([k]) => !['user-agent', 'cookie'].includes(k.toLowerCase())).map(([k, v]) => [k, String(v)]),
      );
      if (Object.keys(rest).length) await context.setExtraHTTPHeaders(rest);
    }
    const page = await context.newPage();
    let response;
    try {
      response = await page.goto(url, { waitUntil: 'load', timeout });
    } catch (err) {
      const msg = String(err?.message || err);
      // Only the proxy's refusal (403 to CONNECT) means "blocked"; a name
      // that doesn't resolve comes back as a bad gateway, an ordinary failure.
      if (/NS_ERROR_PROXY_FORBIDDEN/.test(msg)) {
        log('refused after a redirect', { host: parsed.hostname });
        return [200, refused(url, 'navigation to private/internal resource is not allowed')];
      }
      throw err;
    }
    if (!response) return [500, { error: 'An error occurred while fetching the page.' }];
    const respHeaders = await response.allHeaders();
    if (respHeaders[BLOCKED_HEADER]) {
      log('refused after a redirect', { host: parsed.hostname });
      return [200, refused(page.url(), 'navigation to private/internal resource is not allowed')];
    }
    if (waitAfterLoad > 0) await page.waitForTimeout(waitAfterLoad);
    if (checkSelector) {
      try {
        await page.waitForSelector(checkSelector, { timeout });
      } catch {
        return [200, { content: '', pageStatusCode: 404, pageError: 'Required selector not found' }];
      }
    }
    const status = response.status();
    const out = {
      content: await page.content(),
      pageStatusCode: status,
      contentType: respHeaders['content-type'],
      url: page.url(),
    };
    if (respHeaders.etag) out.etag = respHeaders.etag;
    const pageError = statusError(status);
    if (pageError) out.pageError = pageError;
    log('scraped', { host: hostOf(out.url), status });
    return [200, out];
  } catch (err) {
    log('scrape failed', { host: parsed.hostname, error: String(err?.message || err).slice(0, 200) });
    return [500, { error: 'An error occurred while fetching the page.' }];
  } finally {
    if (context) await context.close().catch(() => {});
    release();
  }
}

// ------------------------------------------------------------------ server

function send(res, status, value) {
  const text = JSON.stringify(value);
  res.writeHead(status, { 'content-type': 'application/json', 'content-length': Buffer.byteLength(text) });
  res.end(text);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) {
        reject(new Error('too large'));
        req.destroy();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks).toString('utf8')));
    req.on('error', reject);
  });
}

export async function handle(req, res) {
  const path = (req.url || '').split('?')[0];
  if (req.method === 'GET' && path === '/health') {
    try {
      await getBrowser();
      send(res, 200, { status: 'healthy', maxConcurrentPages: MAX_PAGES, activePages: active });
    } catch (err) {
      send(res, 503, { status: 'unhealthy', error: String(err?.message || err) });
    }
    return;
  }
  if (req.method === 'POST' && path === '/scrape') {
    let body;
    try {
      body = JSON.parse((await readBody(req)) || '{}');
    } catch {
      send(res, 400, { error: 'Invalid JSON' });
      return;
    }
    const [status, value] = await scrape(body);
    send(res, status, value);
    return;
  }
  send(res, 404, { error: 'Not found' });
}

async function main() {
  const proxy = await startProxy({
    onBlocked: (host) => log('blocked a request', { host }),
  });
  proxyPort = proxy.address().port;
  const server = http.createServer((req, res) => {
    handle(req, res).catch(() => {
      if (!res.headersSent) send(res, 500, { error: 'An error occurred while fetching the page.' });
    });
  });
  server.listen(PORT, HOST, () => log('listening', { port: PORT, maxConcurrentPages: MAX_PAGES }));
  // Start the browser now, so the first page doesn't wait for it.
  getBrowser().catch((err) => log('browser failed to start', { error: String(err?.message || err) }));
  const stop = async () => {
    server.close();
    proxy.close();
    if (browser) await browser.close().catch(() => {});
    if (display) display.kill();
    process.exit(0);
  };
  process.on('SIGTERM', stop);
  process.on('SIGINT', stop);
}

if (process.argv[1] && import.meta.url === new URL(`file://${process.argv[1]}`).href) {
  main();
}
