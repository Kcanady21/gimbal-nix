// SPDX-License-Identifier: GPL-3.0-or-later
// AI8c: Camoufox's only way out. Every request the browser makes (pages,
// redirects, images, scripts, websockets) comes here, on 127.0.0.1 inside the
// stand-in's container: plain http as an absolute-URL request, https and
// websockets as CONNECT. Each host is resolved and checked (guard.mjs) before
// anything is sent, and the connection goes to the checked address.

import http from 'node:http';
import net from 'node:net';
import { checkHost, GuardError } from './guard.mjs';

export const BLOCKED_HEADER = 'x-gimbal-blocked';

function splitHostPort(target, defaultPort) {
  const m = target.match(/^\[([^\]]+)\](?::(\d+))?$/) || target.match(/^([^:]+)(?::(\d+))?$/);
  if (!m) return null;
  return { host: m[1], port: Number(m[2] || defaultPort) };
}

/**
 * Starts the proxy. `onBlocked(host)` is told about every refusal (the
 * server uses it to say a page was refused). `lookup` and `isBlocked` are
 * injectable for tests.
 */
export function startProxy({ lookup, isBlocked, onBlocked = () => {}, port = 0 } = {}) {
  const server = http.createServer(async (req, res) => {
    let url;
    try {
      url = new URL(req.url);
    } catch {
      res.writeHead(400).end();
      return;
    }
    if (url.protocol !== 'http:') {
      res.writeHead(400).end();
      return;
    }
    let address;
    try {
      address = await checkHost(url.hostname, lookup, isBlocked);
    } catch (err) {
      if (!(err instanceof GuardError)) {
        // The name didn't resolve: an ordinary failure, not a refusal.
        res.writeHead(502, { 'content-type': 'text/plain' }).end('No address');
        return;
      }
      onBlocked(url.hostname, err);
      res.writeHead(403, { [BLOCKED_HEADER]: '1', 'content-type': 'text/plain' });
      res.end('Blocked: private/internal address');
      return;
    }
    const headers = { ...req.headers };
    delete headers['proxy-connection'];
    delete headers['proxy-authorization'];
    const upstream = http.request(
      {
        host: address,
        port: Number(url.port || 80),
        method: req.method,
        path: url.pathname + url.search,
        headers,
        setHost: false,
      },
      (up) => {
        res.writeHead(up.statusCode || 502, up.rawHeaders);
        up.pipe(res);
      },
    );
    upstream.on('error', () => {
      if (!res.headersSent) res.writeHead(502);
      res.end();
    });
    req.pipe(upstream);
  });

  server.on('connect', async (req, socket, head) => {
    const hp = splitHostPort(req.url, 443);
    if (!hp) {
      socket.end('HTTP/1.1 400 Bad Request\r\n\r\n');
      return;
    }
    let address;
    try {
      address = await checkHost(hp.host, lookup, isBlocked);
    } catch (err) {
      if (!(err instanceof GuardError)) {
        socket.end('HTTP/1.1 502 Bad Gateway\r\n\r\n');
        return;
      }
      onBlocked(hp.host, err);
      socket.end(`HTTP/1.1 403 Forbidden\r\n${BLOCKED_HEADER}: 1\r\n\r\n`);
      return;
    }
    const upstream = net.connect({ host: address, port: hp.port }, () => {
      socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (head && head.length) upstream.write(head);
      upstream.pipe(socket);
      socket.pipe(upstream);
    });
    const close = () => {
      upstream.destroy();
      socket.destroy();
    };
    upstream.on('error', () => {
      if (!socket.destroyed) socket.end('HTTP/1.1 502 Bad Gateway\r\n\r\n');
      close();
    });
    socket.on('error', close);
  });

  return new Promise((resolve) => {
    server.listen(port, '127.0.0.1', () => resolve(server));
  });
}
