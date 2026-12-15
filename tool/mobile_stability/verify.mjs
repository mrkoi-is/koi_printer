// Node 22.13+; deliberately independent of the application's protocol decoder.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {appendFileSync, copyFileSync, writeFileSync} from 'node:fs';
import {createServer} from 'node:net';
import {join} from 'node:path';
import {createInterface} from 'node:readline';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';

const [platform, device, output] = process.argv.slice(2);
const android = platform === 'android';
assert.ok(android ? /^emulator-\d+$/.test(device) : platform === 'ios' && /^[A-F0-9-]{36}$/i.test(device));
const bundle = android ? 'com.example.koi_printer_example' : 'com.example.koiPrinterExample';
const host = '127.0.0.1';
const events = [], sessions = [], jobs = [], results = [];
const submits = new Map();
const command = (...args) => execFileSync(args[0], args.slice(1), {encoding:'utf8', timeout:45000}).trim();
const adb = (...args) => command('adb', '-s', device, ...args);
const sim = (action, ...args) => command('xcrun', 'simctl', action, device, ...args);
function record(event) {
  events.push(event);
  appendFileSync(join(output, 'events.jsonl'), JSON.stringify({time:new Date().toISOString(), ...event}) + '\n');
}
async function until(label, fn, ms = 30000) {
  const deadline = Date.now() + ms;
  do {
    const error = events.find(e => e.event === 'error' || e.event === 'cancel');
    if (error) throw new Error(JSON.stringify(error));
    const result = fn();
    if (result) return result;
    await delay(25);
  } while (Date.now() < deadline);
  throw new Error('Timeout waiting for ' + label + ': ' + JSON.stringify(events.slice(-4)));
}
async function listen(port, handler) {
  const server = createServer(handler).listen(port, host);
  await once(server, 'listening');
  return server.address().port;
}

const streams = [];
// Parse complete formats per connection. A chunk may span multiple jobs or
// contain a fraction of one. Any residue or unrecognized bytes fail the run.
const printerPort = await listen(0, socket => {
  const stream = {pending:'', closed:false};
  streams.push(stream);
  socket.on('data', bytes => {
    stream.pending += bytes.toString('latin1');
    for (let end; (end = stream.pending.indexOf('^XZ\n')) >= 0;) {
      const body = stream.pending.slice(0, end + 4);
      stream.pending = stream.pending.slice(end + 4);
      const fields = [...body.matchAll(/\^FDLA,([a-zA-Z0-9-]+)\^FS/g)];
      assert.equal(fields.length, 1, body);
      assert.equal(body, [
        '^XA', '^PW592^LL360,Y', '^LH0,0', '^POI', '^CI13^FWN^LRN^PMN',
        '^FO48,48^BQN,2,6^FH_^FDLA,' + fields[0][1] + '^FS', '^PQ1,0,0,N', '^XZ', '',
      ].join('\n'));
      const job = {id:fields[0][1], bytes:body.length, sha256:createHash('sha256').update(body,'latin1').digest('hex')};
      writeFileSync(join(output, 'job-' + jobs.length + '.zpl'), body, 'latin1');
      jobs.push(job);
      record({event:'output', ...job});
    }
  });
  socket.on('error', error => record({event:'tcpDisconnect', reason:error.message}));
  socket.on('close', () => {stream.closed = true;});
});
const controlPort = await listen(39736, socket => {
  socket.write(printerPort + '\n');
  socket.on('error', error => record({event:'controlDisconnect', reason:error.message}));
  createInterface({input:socket}).on('line', line => {
    const e = JSON.parse(line);
    if (e.event === 'submit') submits.set(e.id, (submits.get(e.id) || 0) + 1);
    record(e);
  });
});
if (android) {
  for (const port of [controlPort, printerPort]) adb('reverse','tcp:' + port,'tcp:' + port);
}

let current, ws, receiver, connectedPort;
async function launch() {
  const start = events.length;
  let pid;
  record({event:'launch', platform, device});
  if (android) {
    adb('shell','am','start','-n',bundle + '/.MainActivity');
  } else {
    pid = Number(sim('launch', bundle).split(':').pop().trim());
  }
  current = await until('receiver ready', () => events.slice(start).find(e => e.event === 'ready'), 90000);
  if (android) pid = Number(adb('shell','pidof',bundle));
  assert.ok(Number.isInteger(pid) && pid > 1);
  assert.equal(current.pid, pid);
  assert.ok(!sessions.some(s => s.pid === pid));
  sessions.push(current);
  receiver ??= current.receiverId;
  assert.equal(current.receiverId, receiver);
  assert.match(receiver, /^[\da-f]{32}$/);
  assert.equal(current.targetId, 'zpl:zpl_203_tcp');
  assert.equal(current.sqlitePath, sessions[0].sqlitePath);
  assert.ok(current.sqliteBytes > 0);
  connectedPort = android ? Number(adb('forward', 'tcp:0', 'tcp:' + current.port)) : current.port;
  ws = new WebSocket('ws://' + host + ':' + connectedPort);
  ws.onmessage = ({data}) => record({event:'reply', pid, receipt:JSON.parse(data)});
  ws.onerror = () => record({event:'socketError', pid});
  ws.onclose = ({code}) => record({event:'socketClose', pid, code});
  await until('WebSocket open', () => ws.readyState === WebSocket.OPEN);
}

async function stop(id, expected) {
  // Verify that this *exact* launched PID is still the installed app.
  const {pid} = current;
  assert.equal(ws.readyState, WebSocket.OPEN);
  if (android) {
    assert.equal(Number(adb('shell','pidof',bundle)), pid);
    adb('shell','am','force-stop',bundle);
    adb('forward','--remove','tcp:' + connectedPort);
  } else {
    const path = sim('get_app_container', bundle, 'app');
    assert.ok(command('ps','-ww','-p',String(pid),'-o','command=').includes(path + '/Runner'));
    process.kill(pid, 'SIGKILL');
  }
  record({event:'kill', id, pid, method:android ? 'am force-stop' : 'SIGKILL'});
  await until('receiver disconnect', () => ws.readyState === WebSocket.CLOSED && streams.every(s => s.closed));
  for (const stream of streams) assert.equal(stream.pending, '');
  const name = 'koi-remote-receipts.sqlite3';
  const dest = join(output, 'after-' + id + '.sqlite3');
  if (android) {
    assert.ok(current.sqlitePath.endsWith('/files/' + name));
    writeFileSync(dest, execFileSync('adb', ['-s', device, 'exec-out','run-as',bundle,'cat','files/' + name]));
  } else {
    const path = join(sim('get_app_container', bundle, 'data'), 'Library', 'Application Support', name);
    assert.equal(current.sqlitePath.replace(/^\/private\//,'/'), path.replace(/^\/private\//,'/'));
    copyFileSync(path, dest);
  }
  const db = new DatabaseSync(dest, {readOnly:true});
  assert.equal(db.prepare('PRAGMA integrity_check').get().integrity_check, 'ok');
  assert.equal(db.prepare('SELECT id FROM receiver').get().id, receiver);
  const row = db.prepare('SELECT pending, response FROM receipts WHERE id=?').get(id);
  db.close();
  assert.deepEqual(JSON.parse(row.response), expected);
  assert.equal(row.pending, expected.status === 'accepted' ? 1 : 0);
  record({event:'database', id, pending:row.pending, receipt:expected});
}

function message(id, copies=1) {
  return {
    protocolVersion:2, type:'print', receiverId:receiver, requestId:id,
    manifest:{manifestVersion:1, id:'mobile', name:'Mobile label', document:{
      documentType:'label', elements:[
        {type:'labelSetup', widthMm:74, heightMm:45},
        {type:'positionedQrCode', x:48, y:48, data:id},
      ]}},
    options:{copies, protocol:'zpl', expectedProfileId:'zpl_203_tcp'},
  };
}
function send(request) {
  record({event:'request', pid:current.pid, request});
  ws.send(JSON.stringify(request));
}
async function exchange(request, duplicate=false) {
  const first = events.length;
  send(request);
  const receipt = await until('reply for ' + request.requestId, () =>
    events.slice(first).find(e => e.event === 'reply' && (duplicate || e.receipt.status !== 'accepted'))?.receipt);
  assert.equal(receipt.requestId, request.requestId);
  assert.equal(receipt.receiverId, receiver);
  assert.equal(receipt.targetId, current.targetId);
  return receipt;
}
function count(id, expected) {
  assert.equal(submits.get(id) || 0, expected);
  assert.equal(jobs.filter(j => j.id === id).length, expected);
}
async function fresh(id) {
  const result = await exchange(message(id));
  assert.equal(result.status, 'transferred');
  assert.equal(result.confirmationLevel, 'transport');
  const job = await until('complete output ' + id, () => jobs.find(j => j.id === id));
  assert.equal(result.bytesSent, job.bytes);
  count(id, 1);
  return result;
}
await launch();
let last;
for (const phase of ['transferred','accepted','transmitting']) {
  const id = platform + '-' + phase;
  const req = message(id);
  const index = events.length;
  send(req);
  const committed = await until('committed ' + phase, () =>
    events.slice(index).find(e => e.event === 'commit' && e.receipt.requestId === id && e.paused)?.receipt);
  assert.equal(committed.phase, phase);
  const expectedCount = phase === 'accepted' ? 0 : 1;
  if (expectedCount) {
    await until('ACK ' + id, () => events.slice(index).some(e => e.event === 'reply' && e.receipt.status === 'accepted'));
    const job = await until('complete output ' + id, () => jobs.find(j => j.id === id));
    assert.ok(committed.bytesSent > 0 && committed.bytesSent <= job.bytes);
    if (phase === 'transferred') {
      assert.equal(committed.status, 'transferred');
      assert.equal(committed.confirmationLevel, 'transport');
      assert.equal(committed.bytesSent, job.bytes);
    }
  } else {
    assert.equal(committed.bytesSent, 0);
  }
  count(id, expectedCount);
  const before = current.pid;
  await stop(id, committed);
  const delivered = events.slice(index).filter(e => e.event === 'reply').map(e => e.receipt);
  assert.ok(delivered.every(r => r.requestId === id && r.status === 'accepted'));
  if (!expectedCount) assert.equal(delivered.length, 0);
  await launch();
  const expected = phase === 'transferred' ? committed :
    {...committed, status:'unknown', phase:'unknown', mayHavePrinted:true};
  const status = await exchange({protocolVersion:2, type:'status', receiverId:receiver, requestId:id}, true);
  assert.deepEqual(status, expected);
  const replay = await exchange(req, true);
  assert.deepEqual(replay, status);
  const conflict = await exchange(message(id, 2), true);
  assert.equal(conflict.status, 'failed');
  assert.equal(conflict.error, 'requestId conflict');
  count(id, expectedCount);
  last = await fresh(platform + '-fresh' + results.length);
  results.push({id, before, after:current.pid, committed, delivered, status, replay, conflict,
                submits:submits.get(id) || 0, completeJobs:jobs.filter(j => j.id === id).length, fresh:last});
}
await stop(last.requestId, last);
for (const r of results) {
  count(r.id, r.committed.phase === 'accepted' ? 0 : 1);
  count(r.fresh.requestId, 1);
}
assert.equal(jobs.length, 5);
assert.equal(submits.size, 5);
assert.ok(!events.some(e => ['error','cancel'].includes(e.event)));
writeFileSync(join(output, 'result.json'),
  JSON.stringify({platform, device, receiver, sessions, results, jobs, submits:Object.fromEntries(submits)}, null, 2) + '\n');
console.log(platform, 'PASS', sessions.map(s=>s.pid), jobs.map(j=>j.id));
process.exit(0);
