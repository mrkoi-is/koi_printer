'use strict';

// Runs the built example unmodified. Only the local fixture sends receipts.
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const { startFixture, until, receiverId, receipt } = require('./fixture.cjs');

const root = path.resolve(__dirname, '../..');
const web = path.join(root, 'koi_printer_editor/build/web');
const out = process.argv[2];
if (!out || process.argv.length !== 3) throw Error('Usage: node tool/web_stability/run.cjs <new-directory>');
fs.mkdirSync(path.dirname(out), { recursive: true });
fs.mkdirSync(out);
const sha256 = file => createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const summary = { start: new Date().toISOString(), passed: [], blocked: [], errors: [] };
function log(event, data = {}) {
  const line = JSON.stringify({ time: new Date().toISOString(), event, ...data });
  fs.appendFileSync(path.join(out, 'events.jsonl'), line + '\n');
}
function pass(name) {
  summary.passed.push(name);
  log('pass', { name });
  console.log('PASS', name);
}

function editor(page) {
  const dialog = page.getByRole('alertdialog');
  const button = name => page.getByRole('button', { name, exact: true });
  const click = name => button(name).click();
  const address = dialog.getByRole('textbox', { name: 'WebSocket 地址' });
  async function ready(name) {
    await button(name).and(page.locator(':not([aria-disabled=true])')).waitFor();
  }
  return {
    page,
    click,
    ready,
    async setAddress(value) {
      await page.bringToFront();
      await address.click();
      // DOM focus precedes Flutter's semantics update. This build associates
      // the field with its form when it attaches the editing listeners.
      const active = address.and(page.locator('input[form]:focus'));
      await active.fill(value);
      // Check the dialog field again after Flutter can restore its controller
      // value. An immediate read can see an unhandled DOM edit.
      const observed = await active.evaluate(input => new Promise(resolve =>
        requestAnimationFrame(() => resolve(input.value))));
      assert.equal(observed, value);
    },
    see: text => dialog.getByText(text, { exact: false }).waitFor(),
    async load(url) {
      await page.goto(url);
      // Flutter creates its semantics tree when this invisible button fires.
      await button('Enable accessibility').dispatchEvent('click');
      await ready('真机打样');
    },
    async open(pending = false) {
      await click('真机打样');
      await ready(pending ? '查询原作业' : '发送打样');
      assert.equal(await button(pending ? '发送打样' : '查询原作业').count(), 0);
    },
    async close() {
      await click('关闭');
      await ready('真机打样');
    },
    async check(name, id, peer, address) {
      const storage = await page.evaluate(() => {
        const read = key => JSON.parse(localStorage.getItem('flutter.koi_' + key));
        return {
          last: read('last_remote_ip'),
          pending: read('v2_pending_remote_job'),
          scope: JSON.parse(read('v2_pending_remote_scope')),
        };
      });
      log('snapshot', { name, storage, ui: await page.locator('body').ariaSnapshot() });
      assert.equal(storage.pending, id ?? null);
      if (id) {
        assert.equal(storage.scope.requestId, id);
        assert.equal(storage.scope.address, address);
        assert.equal(storage.scope.receiverId, peer);
      } else {
        assert.equal(storage.scope, null);
      }
    },
    photo: name => page.screenshot({ path: path.join(out, name + '.png') }),
  };
}

async function test(context, fixture) {
  const { address, origin, upgrades, frames } = fixture;
  const a = editor(await context.newPage());
  await a.load(origin);
  await a.open();
  await a.setAddress(address);
  await a.photo('dialog');
  await a.close();
  assert.equal(upgrades.length, 0);
  await a.open();
  await a.setAddress(address);
  fixture.holdUpgrade();
  await a.click('发送打样');
  await until(() => upgrades.length > 0, 'held handshake');
  await a.close();
  const held = upgrades[0];
  if (!held.closed) held.release();
  await until(() => held.closed, 'detached handshake close');
  await a.open();
  await a.check('closed-before-send');
  assert.equal(frames.length, 0);
  pass('close before send and during WebSocket upgrade, zero frames');

  const b = editor(await context.newPage());
  await b.load(origin);
  await b.open();
  await b.setAddress(address);

  // Prove that the browser bridge actually takes the cross-tab lock.
  await b.page.evaluate(() => new Promise(ready => {
    navigator.locks.request('koi_v2_pending_remote_job', () => new Promise(resolve => {
      window.releaseHistoryLock = resolve;
      ready();
    }));
  }));
  await a.click('发送打样');
  await a.page.waitForFunction(async () => (await navigator.locks.query()).pending
    .some(lock => lock.name === 'koi_v2_pending_remote_job'));
  assert.equal(frames.length, 0);
  await b.page.evaluate(() => window.releaseHistoryLock());
  const first = await fixture.request('print');
  const id = first.frame.requestId;
  await a.close();
  await until(() => first.entry.closed, 'socket close before ACK');
  await a.check('detached-without-ack', id, undefined, address);
  assert.equal(frames.length, 1);
  pass('close after print without ACK, original ID kept, zero cancel');

  // This other tab cached an empty history before the first tab submitted.
  await b.click('发送打样');
  await b.ready('查询原作业');
  await b.check('stale-tab-rejected', id, undefined, address);
  await b.photo('stale-tab');
  assert.equal(frames.length, 1);
  pass('two pre-opened tabs, pending ID cannot be overwritten');

  await a.open(true);
  await a.setAddress(address.replace('127.0.0.1', 'localhost'));
  await a.click('查询原作业');
  await a.see('请使用原主机地址');
  assert.equal(upgrades.length, 2);
  await a.check('rejected-other-host', id, undefined, address);
  // Reopen from persisted state. The invalid host must not replace the original.
  await a.close();
  await a.open(true);
  await a.click('查询原作业');
  const missing = await fixture.request('status', id);
  fixture.reply(missing, receipt('unknown', { receiverId: 'unrelated', expiresAt: undefined }));
  await a.see('接收端无法确认此作业');
  await a.ready('查询原作业');
  await a.check('lookup-miss-no-bind', id, undefined, address);
  await a.photo('unknown');
  pass('unbound job requires original host, missing lookup stays unbound');

  await a.click('查询原作业');
  const invalid = await fixture.request('status', id);
  fixture.reply(invalid, { status: 'transferred' });
  await a.see('结果未确认');
  await a.ready('查询原作业');
  await a.check('malformed-rejected', id, undefined, address);
  await a.photo('malformed');
  pass('incomplete success reply cannot clear the job');

  await a.close();
  await a.load(origin);
  await a.open(true);
  // Both tabs start a lookup with no known receiver. An accepted receipt in A
  // binds the job while B still has an outstanding response from another peer.
  await b.click('查询原作业');
  const race = await fixture.request('status', id);
  await a.click('查询原作业');
  const lookup = await fixture.request('status', id);
  fixture.reply(lookup, receipt('accepted'));
  await a.see('已接收');
  await a.click('停止查单');
  await a.ready('查询原作业');
  await a.check('stopped-lookup', id, receiverId, address);
  fixture.reply(race, receipt('transferred', { receiverId: 'receiver-B' }));
  await until(() => race.entry.closed, 'late reply to other tab');
  await b.see('结果未确认');
  await b.ready('查询原作业');
  await b.check('stale-receiver', id, receiverId, address);
  await b.close();
  await b.page.close();
  pass('an outstanding lookup cannot clear a job bound to another receiver');
  await a.click('查询原作业');
  const done = await fixture.request('status', id, receiverId);
  fixture.reply(done, receipt('transferred'));
  await a.see('已传输至打印机 (137 bytes)');
  await a.ready('发送打样');
  await a.check('confirmed');
  pass('reload, stop lookup, retry status with bound identity and resolve');

  // LAN origins without Web Locks can still reject a stale cached state.
  const fallback = editor(await context.newPage());
  await fallback.page.addInitScript(() => Object.defineProperty(navigator, 'locks', { value: undefined }));
  await fallback.load(origin);
  await fallback.open();
  await fallback.setAddress(address);
  await a.click('发送打样');
  const second = await fixture.request('print');
  const id2 = second.frame.requestId;
  assert.notEqual(id2, id);
  fixture.reply(second, receipt('accepted'));
  await a.see('已接收');
  await a.close();
  await until(() => second.entry.closed, 'socket close after ACK');
  await a.check('detached-after-ack', id2, receiverId, address);
  const countBefore = frames.length;
  await fallback.click('发送打样');
  await fallback.ready('查询原作业');
  await fallback.check('no-web-locks', id2, receiverId, address);
  assert.equal(frames.length, countBefore);
  await fallback.page.close();
  pass('without Web Locks, a stale tab reloads the latest pending job');
  await a.load(origin);
  await a.open(true);
  await a.click('查询原作业');
  const wrong = await fixture.request('status', id2, receiverId);
  fixture.reply(wrong, receipt('transferred', { receiverId: 'receiver-B' }));
  await a.see('different or unidentified receiver');
  await a.ready('查询原作业');
  await a.check('receiver-mismatch', id2, receiverId, address);
  await a.photo('wrong-receiver');
  pass('close after ACK, wrong receiver cannot clear job after reload');

  await a.click('查询原作业');
  const lost = await fixture.request('status', id2, receiverId);
  lost.client.terminate();
  await a.see('结果未确认');
  await a.ready('查询原作业');
  await a.check('connection-lost', id2, receiverId, address);
  await a.click('查询原作业');
  const uncertain = await fixture.request('status', id2, receiverId);
  fixture.reply(uncertain, receipt('unknown', { bytesSent: 31 }));
  await a.see('接收端无法确认此作业');
  await a.ready('查询原作业');
  await a.check('interrupted-transfer', id2, receiverId, address);
  await a.click('已核对出纸，解除限制');
  await a.see('未发送新作业');
  await a.ready('发送打样');
  await a.check('manually-confirmed');
  await a.close();
  await until(() => upgrades.every(u => u.closed), 'all WebSocket connections closed');
  assert.deepEqual(frames.map(item => item.frame.type), [
    'print', 'status', 'status', 'status', 'status', 'status',
    'print', 'status', 'status', 'status',
  ]);
  pass('disconnect and unknown result stay pending, manual confirmation sends nothing');
  assert.deepEqual(summary.errors, []);
  assert.deepEqual(summary.blocked, []);
  pass('offline editor and proofing dialog requested no external assets');
}

async function main() {
  const fixture = await startFixture(web, log);
  let browser;
  let context;
  try {
    browser = await chromium.launch({
      executablePath: process.env.CHROMIUM_EXECUTABLE_PATH,
      args: ['--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE 127.0.0.1, EXCLUDE localhost'],
    });
    context = await browser.newContext({
      viewport: { width: 1780, height: 980 }, serviceWorkers: 'block',
    });
    context.setDefaultTimeout(10000);
    context.setDefaultNavigationTimeout(30000);
    context.on('weberror', error => {
      summary.errors.push(error.error().message);
      log('page-error', { error: error.error().stack });
    });
    await context.route('**/*', route => {
      const url = route.request().url();
      if (new URL(url).origin === fixture.origin) return route.continue();
      if (!summary.blocked.includes(url)) summary.blocked.push(url);
      return route.abort();
    });
    const files = [__filename, path.join(__dirname, 'fixture.cjs'), path.join(__dirname, 'package-lock.json'), path.join(root, 'pubspec.lock'),
      ...['main.dart.js', 'flutter_bootstrap.js', 'assets/FontManifest.json'].map(f => path.join(web, f))];
    Object.assign(summary, {
      origin: fixture.origin, browser: browser.version(), node: process.version,
      packages: Object.fromEntries(['express', 'playwright', 'ws'].map(k => [k, require(k + '/package.json').version])),
      editor: JSON.parse(fs.readFileSync(path.join(web, 'version.json'))),
      sha256: Object.fromEntries(files.map(file => [path.relative(root, file), sha256(file)])),
    });
    log('start', summary);
    await test(context, fixture);
    assert.equal(sha256(path.join(web, 'main.dart.js')), summary.sha256['koi_printer_editor/build/web/main.dart.js']);
    summary.result = 'passed';
  } catch (error) {
    summary.result = 'failed';
    summary.error = error.stack;
    for (const [index, page] of (context?.pages() ?? []).entries()) {
      const storage = await page.evaluate(() => Object.entries(localStorage)
        .filter(([key]) => key.startsWith('flutter.koi_'))).catch(String);
      log('failure', { index, storage, ui: await page.locator('body').ariaSnapshot().catch(String) });
      await editor(page).photo('failure-' + index).catch(() => {});
    }
    throw error;
  } finally {
    await browser?.close();
    await fixture.stop();
    summary.end = new Date().toISOString();
    summary.frames = fixture.frames.map(({ frame }) => [frame.type, frame.requestId, frame.receiverId]);
    fs.writeFileSync(path.join(out, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
    console.log('Evidence:', out);
  }
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
