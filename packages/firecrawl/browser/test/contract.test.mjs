// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: the stand-in's answers have the shape Firecrawl's own service gives
// (fixtures/). The refusals need no browser; page reads are checked live.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { scrape } from '../server.mjs';

const fixture = (n) => JSON.parse(readFileSync(new URL(`../fixtures/${n}`, import.meta.url)));

test('a private address is refused in Firecrawl\'s shape', async () => {
  for (const [name, url] of [
    ['scrape-private.json', 'http://192.168.1.1/'],
    ['scrape-loopback.json', 'http://127.0.0.1:13300/'],
  ]) {
    const want = fixture(name);
    const [status, got] = await scrape({ url });
    assert.equal(status, 200);
    assert.deepEqual(Object.keys(got).sort(), Object.keys(want).sort());
    assert.equal(got.pageStatusCode, want.pageStatusCode);
    assert.equal(got.content, '');
    assert.equal(got.pageError, want.pageError);
  }
  const [, v6] = await scrape({ url: 'http://[::1]/' });
  assert.equal(v6.pageStatusCode, 403);
  const [, ts] = await scrape({ url: 'http://100.100.100.100/' });
  assert.equal(ts.pageStatusCode, 403);
});

test('missing, invalid and non-web addresses', async () => {
  assert.deepEqual(await scrape({}), [400, { error: 'URL is required' }]);
  assert.deepEqual(await scrape({ url: 'not a url' }), [400, { error: 'Invalid URL' }]);
  const [status, got] = await scrape({ url: 'file:///etc/passwd' });
  assert.equal(status, 200);
  assert.equal(got.pageStatusCode, 403);
  assert.match(got.pageError, /unsupported protocol/);
});

test('the fixtures for pages that read have the keys the stand-in gives', () => {
  for (const n of ['scrape-normal.json', 'scrape-redirect.json', 'scrape-notfound.json']) {
    const f = fixture(n);
    for (const k of ['content', 'pageStatusCode', 'contentType', 'url']) assert.ok(k in f, `${n}: ${k}`);
  }
  assert.ok('pageError' in fixture('scrape-notfound.json'));
  const h = fixture('health.json');
  assert.deepEqual(Object.keys(h).sort(), ['activePages', 'maxConcurrentPages', 'status']);
});
