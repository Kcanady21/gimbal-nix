// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: the address guard's table and the proxy, with no browser and no
// network (names resolve through a stand-in `lookup`).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import net from 'node:net';
import { blockedIp, checkHost, GuardError } from '../guard.mjs';
import { startProxy, BLOCKED_HEADER } from '../proxy.mjs';

test('every range Gimbal refuses is refused, IPv4 and IPv6', () => {
  for (const ip of [
    '0.0.0.0', '10.1.2.3', '100.64.0.1', '100.100.100.100', '127.0.0.1', '127.255.255.254',
    '169.254.169.254', '172.16.0.1', '172.17.0.1', '172.31.255.254', '192.168.1.1',
    '192.0.2.5', '198.18.0.1', '224.0.0.1', '255.255.255.255',
    '::', '::1', 'fc00::1', 'fd7a:115c:a1e0::53', 'fe80::1', 'fe80::1%eth0', 'ff02::1',
    '2001:db8::1', '::ffff:127.0.0.1', '::ffff:192.168.0.1', '::ffff:7f00:1',
  ]) {
    assert.equal(blockedIp(ip), true, ip);
  }
});

test('public addresses are allowed', () => {
  for (const ip of ['93.184.215.14', '1.1.1.1', '8.8.8.8', '172.32.0.1', '100.128.0.1',
    '2606:4700:4700::1111', '2a00:1450:4001:80b::200e', '::ffff:8.8.8.8']) {
    assert.equal(blockedIp(ip), false, ip);
  }
});

test('anything that is not an address is refused', () => {
  assert.equal(blockedIp('not-an-ip'), true);
  assert.equal(blockedIp(''), true);
});

const names = {
  'public.test': ['93.184.215.14'],
  'private.test': ['192.168.1.20'],
  'mixed.test': ['93.184.215.14', '10.0.0.1'],
  'loop6.test': ['::1'],
  'empty.test': [],
};
const lookup = (host, opts, cb) => {
  const list = names[host];
  if (!list) return cb(Object.assign(new Error('ENOTFOUND'), { code: 'ENOTFOUND' }));
  const all = list.map((address) => ({ address, family: address.includes(':') ? 6 : 4 }));
  return opts.all ? cb(null, all) : cb(null, all[0]?.address, all[0]?.family);
};

test('a name is checked by every address it resolves to', async () => {
  assert.equal(await checkHost('public.test', lookup), '93.184.215.14');
  await assert.rejects(checkHost('private.test', lookup), GuardError);
  await assert.rejects(checkHost('mixed.test', lookup), GuardError);
  await assert.rejects(checkHost('loop6.test', lookup), GuardError);
  await assert.rejects(checkHost('empty.test', lookup), GuardError);
  await assert.rejects(checkHost('[::1]', lookup), GuardError);
  await assert.rejects(checkHost('127.0.0.1', lookup), GuardError);
  // A name that doesn't resolve is a failure, not a refusal.
  await assert.rejects(checkHost('nowhere.test', lookup), (e) => !(e instanceof GuardError));
});

// The proxy, with 127.0.0.1 playing the internet and 127.0.0.2 the home network.
const testNames = { 'public.test': '127.0.0.1', 'private.test': '127.0.0.2' };
const testLookup = (host, opts, cb) => {
  const address = testNames[host];
  if (!address) return cb(Object.assign(new Error('ENOTFOUND'), { code: 'ENOTFOUND' }));
  return opts.all ? cb(null, [{ address, family: 4 }]) : cb(null, address, 4);
};
const isBlocked = (ip) => ip !== '127.0.0.1';

async function servers() {
  const hits = [];
  const pub = http.createServer((req, res) => res.end('public ' + req.url));
  const priv = http.createServer((req, res) => {
    hits.push(req.url);
    res.end('private');
  });
  await new Promise((r) => pub.listen(0, '127.0.0.1', r));
  await new Promise((r) => priv.listen(0, '127.0.0.2', r));
  const blocked = [];
  const proxy = await startProxy({ lookup: testLookup, isBlocked, onBlocked: (h) => blocked.push(h) });
  const close = () => {
    pub.close();
    priv.close();
    proxy.close();
  };
  return { pub: pub.address().port, priv: priv.address().port, proxy: proxy.address().port, hits, blocked, close };
}

function viaProxy(proxyPort, url) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port: proxyPort, path: url, headers: { host: new URL(url).host } }, (res) => {
      let body = '';
      res.on('data', (c) => (body += c));
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }));
    });
    req.on('error', reject);
    req.end();
  });
}

function connectVia(proxyPort, target) {
  return new Promise((resolve, reject) => {
    const s = net.connect(proxyPort, '127.0.0.1', () => s.write(`CONNECT ${target} HTTP/1.1\r\nHost: ${target}\r\n\r\n`));
    let data = '';
    s.on('data', (c) => {
      data += c;
      if (data.includes('\r\n\r\n')) {
        s.destroy();
        resolve(data);
      }
    });
    s.on('error', reject);
  });
}

test('plain http through the proxy: public passes, private is refused and marked', async () => {
  const t = await servers();
  try {
    const ok = await viaProxy(t.proxy, `http://public.test:${t.pub}/x`);
    assert.equal(ok.status, 200);
    assert.equal(ok.body, 'public /x');
    const no = await viaProxy(t.proxy, `http://private.test:${t.priv}/secret`);
    assert.equal(no.status, 403);
    assert.equal(no.headers[BLOCKED_HEADER], '1');
    const no2 = await viaProxy(t.proxy, `http://127.0.0.2:${t.priv}/secret`);
    assert.equal(no2.status, 403);
    const gone = await viaProxy(t.proxy, `http://nowhere.test:${t.pub}/`);
    assert.equal(gone.status, 502);
    assert.equal(gone.headers[BLOCKED_HEADER], undefined);
    assert.deepEqual(t.hits, []);
    assert.deepEqual(t.blocked, ['private.test', '127.0.0.2']);
  } finally {
    t.close();
  }
});

test('CONNECT through the proxy: public opens, private is refused', async () => {
  const t = await servers();
  try {
    assert.match(await connectVia(t.proxy, `public.test:${t.pub}`), /^HTTP\/1.1 200/);
    const no = await connectVia(t.proxy, `private.test:${t.priv}`);
    assert.match(no, /^HTTP\/1.1 403/);
    assert.match(no, new RegExp(BLOCKED_HEADER));
    assert.match(await connectVia(t.proxy, `[::1]:${t.priv}`), /^HTTP\/1.1 403/);
    assert.deepEqual(t.hits, []);
  } finally {
    t.close();
  }
});
