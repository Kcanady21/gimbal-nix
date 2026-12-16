// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: the guard inside a real Camoufox. Not part of `node --test` (it needs
// the browser and Xvfb): run by hand and by the live check with
//   CAMOUFOX_EXECUTABLE=… node test/browser-guard.mjs
// Two loopback addresses stand in for the internet and the home network:
// 127.0.0.1 is treated as public here, 127.0.0.2 as private. Everything the
// page asks for must go through the proxy, loopback included.
import http from 'node:http';
import { firefox } from '../deps/playwright-core/index.mjs';
import { VirtualDisplay } from '../deps/camoufox-js/dist/virtdisplay.js';
import { prepareExternalCamoufoxExecutable } from '../camofox-lib/camoufox-executable.js';
import { camoufoxOptions, installDir } from '../server.mjs';
import { startProxy } from '../proxy.mjs';

const hits = { secret: 0, redirectTarget: 0 };
const isBlocked = (ip) => ip !== '127.0.0.1';
const lookup = (host, opts, cb) => {
  const address = host === 'public.test' ? '127.0.0.1' : host === 'private.test' ? '127.0.0.2' : null;
  if (!address) return cb(Object.assign(new Error('ENOTFOUND'), { code: 'ENOTFOUND' }));
  return opts.all ? cb(null, [{ address, family: 4 }]) : cb(null, address, 4);
};

const privateServer = http.createServer((req, res) => {
  if (req.url.startsWith('/secret')) hits.secret++;
  if (req.url.startsWith('/target')) hits.redirectTarget++;
  res.end('private');
});
await new Promise((r) => privateServer.listen(0, '127.0.0.2', r));
const pport = privateServer.address().port;

const publicServer = http.createServer((req, res) => {
  if (req.url === '/page') {
    res.writeHead(200, { 'content-type': 'text/html' });
    res.end(`<html><body><p>hello guard</p>
      <img src="http://private.test:${pport}/secret.png">
      <img src="http://127.0.0.2:${pport}/secret2.png">
      <script>fetch("http://private.test:${pport}/secret-fetch").catch(()=>{});
      new WebSocket("ws://127.0.0.2:${pport}/secret-ws");</script></body></html>`);
  } else if (req.url === '/redirect') {
    res.writeHead(302, { location: `http://private.test:${pport}/target` });
    res.end();
  } else res.end('public');
});
await new Promise((r) => publicServer.listen(0, '127.0.0.1', r));
const port = publicServer.address().port;

const blocked = [];
const proxy = await startProxy({ lookup, isBlocked, onBlocked: (h) => blocked.push(h) });
const ext = prepareExternalCamoufoxExecutable(process.env.CAMOUFOX_EXECUTABLE, { cacheDir: installDir() });
let display = null;
let virtual;
try {
  display = new VirtualDisplay();
  virtual = await display.get();
} catch {
  display = null;
}
const browser = await firefox.launch(await camoufoxOptions(ext.executablePath, proxy.address().port, virtual));
const results = [];
const check = (name, ok, detail = '') => {
  results.push({ name, ok, detail });
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name} ${detail}`);
};
try {
  const ctx = await browser.newContext({ viewport: null });
  const page = await ctx.newPage();
  const resp = await page.goto(`http://public.test:${port}/page`, { waitUntil: 'load', timeout: 20000 });
  await page.waitForTimeout(1500);
  check('the public page reads through the proxy', resp?.status() === 200 && (await page.content()).includes('hello guard'));
  check('no image, fetch or websocket reached the private server', hits.secret === 0, `hits=${hits.secret}`);
  check('the proxy refused them', blocked.length >= 3, `refused=${blocked.join(',')}`);
  const r2 = await page.goto(`http://public.test:${port}/redirect`, { waitUntil: 'load', timeout: 20000 }).catch((e) => e);
  const h = r2 && !(r2 instanceof Error) ? await r2.allHeaders() : {};
  check('a redirect to a private address is refused', hits.redirectTarget === 0 && (r2 instanceof Error || h['x-gimbal-blocked'] === '1'),
    r2 instanceof Error ? String(r2.message).slice(0, 80) : `status=${r2?.status()}`);
  const direct = await page.goto(`http://127.0.0.2:${pport}/secret-direct`, { waitUntil: 'load', timeout: 20000 }).catch((e) => e);
  const dh = direct && !(direct instanceof Error) ? await direct.allHeaders() : {};
  check('a loopback address does not skip the proxy', hits.secret === 0 && (direct instanceof Error || dh['x-gimbal-blocked'] === '1'));
  const tls = await page.goto(`https://private.test:${pport}/`, { waitUntil: 'load', timeout: 20000 }).catch((e) => e);
  check('https to a private address fails with the proxy\'s refusal', tls instanceof Error && /NS_ERROR_PROXY_FORBIDDEN/.test(tls.message),
    tls instanceof Error ? String(tls.message).split('\n')[0].slice(0, 80) : 'no error');
  const gone = await page.goto('https://nowhere.test/', { waitUntil: 'load', timeout: 20000 }).catch((e) => e);
  check('a name that does not resolve is not a refusal', gone instanceof Error && !/NS_ERROR_PROXY_FORBIDDEN/.test(gone.message),
    gone instanceof Error ? String(gone.message).split('\n')[0].slice(0, 80) : 'no error');
  await ctx.close();
} finally {
  await browser.close();
  if (display) display.kill();
  proxy.close();
  publicServer.close();
  privateServer.close();
}
process.exit(results.every((r) => r.ok) ? 0 : 1);
