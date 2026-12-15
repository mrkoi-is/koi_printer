'use strict';

const assert = require('node:assert/strict');
const { once } = require('node:events');
const { setTimeout: sleep } = require('node:timers/promises');
const express = require('express');
const { WebSocketServer } = require('ws');

async function until(predicate, label) {
  const deadline = Date.now() + 9000;
  while (!predicate()) {
    if (Date.now() >= deadline) throw Error('Timed out waiting for ' + label);
    await sleep(20);
  }
}

// Hold an actual HTTP upgrade until the user closes the dialog. Every client
// frame, including unexpected cancel or duplicate print frames, is counted.
async function startFixture(web, log) {
  const server = express().use(express.static(web)).listen(0, '127.0.0.1');
  await once(server, 'listening');
  const origin = 'http://127.0.0.1:' + server.address().port;
  const sockets = new WebSocketServer({ noServer: true });
  const frames = [];
  const upgrades = [];
  let hold = false;
  let next = 0;

  server.on('upgrade', (request, socket, head) => {
    const connection = upgrades.length + 1;
    const entry = { connection, closed: false, socket };
    upgrades.push(entry);
    log('upgrade', { connection, hold, host: request.headers.host });
    socket.on('error', error => log('socket-error', { connection, error: error.message }));
    socket.on('close', () => {
      entry.closed = true;
      log('close', { connection });
    });
    entry.release = () => {
      sockets.handleUpgrade(request, socket, head, client => {
        log('connected', { connection });
        client.on('message', data => {
          const frame = JSON.parse(data);
          frames.push({ connection, frame, client, entry });
          log('received', { connection, frame });
        });
      });
    };
    if (!hold) entry.release();
    hold = false;
  });

  return {
    origin,
    address: origin.replace('http:', 'ws:'),
    frames,
    upgrades,
    holdUpgrade() { hold = true; },
    async request(type, id, receiverId) {
      await until(() => frames.length > next, type);
      const item = frames[next++];
      const { frame } = item;
      assert.equal(frame.type, type);
      assert.equal(frame.protocolVersion, 2);
      assert.equal(frame.receiverId, receiverId);
      if (type === 'print') {
        assert.match(frame.requestId, /^proof_[0-9a-f]{32}$/);
        assert.ok(frame.manifest?.document);
        assert.equal(frame.options.copies, 1);
      } else {
        assert.equal(frame.requestId, id);
        assert.ok(!('manifest' in frame));
      }
      return item;
    },
    reply(item, payload) {
      const frame = { requestId: item.frame.requestId, ...payload };
      log('reply', { connection: item.connection, frame });
      item.client.send(JSON.stringify(frame));
    },
    async stop() {
      for (const client of sockets.clients) client.terminate();
      for (const entry of upgrades) if (!entry.closed) entry.socket.destroy();
      sockets.close();
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    },
  };
}

const receiverId = 'receiver-A';

function receipt(status, overrides = {}) {
  return {
    protocolVersion: 2,
    receiverId,
    status,
    phase: status,
    confirmationLevel: status === 'transferred' ? 'transport' : 'none',
    bytesSent: status === 'transferred' ? 137 : 0,
    mayHavePrinted: status !== 'accepted',
    expiresAt: new Date(Date.now() + 86400000).toISOString(),
    diagnostics: [],
    ...overrides,
  };
}

module.exports = { startFixture, until, receiverId, receipt };
