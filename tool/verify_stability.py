"""Bind stability runs to their inputs and independently check the event log."""
import argparse
from collections import Counter
from contextlib import closing
from datetime import datetime
import hashlib
import json
from pathlib import Path
import sqlite3
import statistics
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def check(condition, message):
    if not condition:
        raise ValueError(message)


def snapshot():
    paths = subprocess.check_output([
        'git', 'ls-files', '-z', '--cached', '--others', '--exclude-standard', '--',
        '.fvmrc', 'pubspec.yaml', 'pubspec.lock', 'tool', 'koi_printer*',
        'docs/reviews/2026-12-12/receipts/json_store.dart.txt',
        'docs/remediation/0.3.0/public-command-index.json',
        'docs/reviews/protocol-conformance/*.json',
    ], cwd=ROOT).decode().split('\0')
    return {
        path: hashlib.sha256((ROOT / path).read_bytes()).hexdigest()
        for path in sorted(set(paths))
        if path and not path.endswith('.md') and (ROOT / path).is_file()
    }


def verify_sources(file):
    expected = json.loads(file.read_text())
    actual = snapshot()
    differences = sorted(key for key in expected.keys() | actual.keys()
                         if expected.get(key) != actual.get(key))
    check(not differences, f'Stale or missing inputs: {differences}')
    return {'sources': len(actual), 'sha256': hashlib.sha256(file.read_bytes()).hexdigest()}


def read_database(path):
    # Opening an absent evidence file must fail, never create an empty database.
    return closing(sqlite3.connect(path.resolve().as_uri() + '?mode=ro', uri=True))


def verify_receipts(path, receiver, receipts):
    """Compare each persisted response with the wire response or crash checkpoint."""
    with read_database(path) as db:
        check(db.execute('PRAGMA quick_check').fetchall() == [('ok',)], f'Damaged {path.name}')
        check(db.execute('SELECT id FROM receiver').fetchall() == [(receiver,)],
              f'Wrong receiver in {path.name}')
        remaining = set(receipts)
        for token, pending, body in db.execute('SELECT id, pending, response FROM receipts'):
            check(token in remaining, f'Unexpected receipt {token}')
            remaining.remove(token)
            expected = receipts[token]
            check(expected['requestId'] == token and expected['receiverId'] == receiver and
                  pending == int(expected['status'] == 'accepted') and json.loads(body) == expected,
                  f'Database mismatch for {token}')
        check(not remaining, f'{len(remaining)} receipts missing from {path.name}')
    return {'rowsMatched': len(receipts), 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}


def verify_history(path, old):
    # Relative to the controlled clock used for "fresh", only the 4,096
    # recent records may still be inside the reservation window.
    with read_database(path) as db:
        check(db.execute('PRAGMA quick_check').fetchall() == [('ok',)], 'Damaged history database')
        fresh = db.execute("SELECT reserved FROM receipts WHERE id='fresh' AND pending=0").fetchall()
        identities = db.execute('SELECT id FROM receiver').fetchall()
        check(len(fresh) == len(identities) == 1, 'Missing new receipt or changed history receiver')
        stamp, receiver = fresh[0][0], identities[0][0]
        remaining = {f'old-{i}' for i in range(old)} | {f'recent-{i}' for i in range(4096)} | {'fresh'}
        for token, pending, expires, body in db.execute('SELECT id,pending,expires,response FROM receipts'):
            check(token in remaining, f'Unexpected historical receipt {token}')
            remaining.remove(token)
            response = json.loads(body)
            check(response['requestId'] == token and response['receiverId'] == receiver and
                  (expires > stamp) == (not token.startswith('old-')) and
                  pending == int(token != 'fresh') and
                  response['status'] == ('transferred' if token == 'fresh' else 'accepted'),
                  f'Wrong historical receipt {token}')
        check(not remaining, f'Missing {len(remaining)} historical receipts')
    return {'rowsMatched': old + 4097, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}


def timestamp(text):
    return datetime.fromisoformat(text.replace('Z', '+00:00'))


def verify_continuity(rows, run, seconds, *, pilot=False):
    """Replay the dispatch and completion streams against both clocks."""
    start = timestamp(run['start'])
    span = (timestamp(run['utc']) - start).total_seconds()
    check(span >= seconds and run['elapsedMs'] >= seconds * 1000 and
          abs(span * 1000 - run['elapsedMs']) < 5000 and run['jobs'] == seconds // 2,
          'Short or inconsistent load')
    beats, pending, completed = [], {}, {}
    prior_beat = start
    last_us = max_gap = max_delay = max_pending = max_latency = sum_latency = 0
    ended = False
    for row in rows:
        event = row['event']
        if event == 'continuous':
            check(not ended and not pending, 'Undrained or repeated continuous run')
            ended = True
            continue
        if event not in ('heartbeat', 'dispatch') and not (
                event == 'job' and row['id'].startswith('steady-')):
            continue
        check(not ended, 'Activity after continuous run')
        wall = timestamp(row['utc'])
        dispatched = len(completed) + len(pending)
        if event == 'heartbeat':
            i = len(beats)
            observed = (wall - prior_beat).total_seconds() * 1000
            tick = row['elapsedMs'] * 1000
            check(row['jobs'] == dispatched == i * 5 and
                  row['completed'] == len(completed) and row['pending'] == len(pending) and
                  row['maxLatencyUs'] == max_latency and
                  row['meanLatencyUs'] == sum_latency // max(1, len(completed)) and
                  0 <= row['inFlight'] <= row['outstanding'] <= len(pending) <= 12 and
                  row['wsClients'] == 12 and row['tcpClients'] == 1 and
                  0 <= row['gapMs'] < 20000 and 0 <= observed < 20000 and
                  i * 10000 <= row['elapsedMs'] and
                  row['elapsedMs'] - (beats[-1]['elapsedMs'] if beats else 0) < 20000,
                  f'Invalid heartbeat {i}')
            prior_beat = wall
            max_gap = max(max_gap, observed)
            beats.append(row)
        elif event == 'dispatch':
            token, tick = row['id'], row['elapsedUs']
            delay = tick - dispatched * 2000000
            check(token == f'steady-{dispatched}' and dispatched < seconds // 2 and
                  len(beats) == dispatched // 5 + 1 and 0 <= delay < 2000000 and
                  row['pending'] == len(pending) + 1 <= 12,
                  f'Missing, late or out-of-order dispatch {token}')
            if pilot and dispatched == 4:
                check(row.get('delayMs') == 4500, 'Missing pilot delay')
            else:
                check('delayMs' not in row, f'Unexpected delay at {token}')
            pending[token] = tick
            max_delay = max(max_delay, delay)
            max_pending = max(max_pending, len(pending))
        else:
            token, latency = row['id'], row['latencyUs']
            check(token in pending and 0 < latency < 20000000,
                  f'Unmatched or timed-out completion {token}')
            tick = pending.pop(token) + latency
            check(row['receipt']['receiverId'] == beats[0]['receiver'], 'Changed receipt receiver')
            if pilot and token == 'steady-4':
                check(dispatched >= 7 and latency >= 4000000, 'No overlap during pilot delay')
            completed[token] = row
            max_latency = max(max_latency, latency)
            sum_latency += latency
        # Heartbeats truncate the same stopwatch to whole milliseconds.
        precision = 999 if event == 'heartbeat' else 0
        check(tick + precision >= last_us and
              abs((wall - start).total_seconds() * 1000000 - tick) < 5000000,
              f'Clock mismatch at {event} after {dispatched} dispatches')
        last_us = max(last_us, tick)

    check(ended and len(beats) == seconds // 10 + 1 and len(completed) == seconds // 2 and
          last_us // 1000 <= run['elapsedMs'] <= beats[-1]['elapsedMs'] + 20000 and
          len({r['receiver'] for r in beats}) == 1,
          'Incomplete timeline or changed receiver')
    # Completion order can differ from arrival order, including at sample boundaries.
    steady = [completed[f'steady-{i}'] for i in range(len(completed))]
    return steady, beats, {
        'dispatches': len(steady), 'maxWallGapMs': round(max_gap, 3),
        'maxDispatchDelayUs': max_delay, 'maxPending': max_pending,
        'maxLatencyUs': max_latency,
    }


def verify_sampling(beats, mode):
    errors = []
    previous_missing = persistent = False
    for i, beat in enumerate(beats):
        injected = mode == 'short' and i == 1
        check('fds' in beat, 'Missing fds field')
        value = beat['fds']
        if value is None:
            error = beat.get('sampleError')
            check(isinstance(error, dict) and error.get('metric') == 'fds' and
                  error.get('injected') is injected and
                  (type(error.get('code')) is int or error.get('code') == 'filesystem') and
                  (not injected or error['code'] == 9) and
                  isinstance(error.get('message'), str) and error['message'].strip(),
                  f'Invalid sampling error at heartbeat {i}')
            errors.append(dict(error, utc=beat['utc'], jobs=beat['jobs']))
            persistent |= previous_missing
        else:
            check(type(value) is int and value > 0 and not injected and 'sampleError' not in beat,
                  f'Invalid descriptor count or missing injection at heartbeat {i}')
        previous_missing = value is None
    status = 'recovered' if errors else 'complete'
    if persistent or previous_missing:
        status = 'incomplete'
    return {'status': status, 'errors': errors, 'validFds': len(beats) - len(errors)}


def resource_range(beats, key):
    values = [b[key] for b in beats if b[key] is not None]
    check(key == 'fds' or len(values) == len(beats), f'Missing {key}')
    return {'min': min(values, default=None), 'max': max(values, default=None),
            'start': beats[0][key], 'end': beats[-1][key]}


def summarize(file):
    rows = [json.loads(line) for line in file.read_text().splitlines()]
    check(rows and rows[0]['event'] == 'start' and rows[-1]['event'] in ('pass', 'incomplete'),
          'Incomplete run')
    mode = rows[0]['mode']
    check(mode in ('recovery', 'pilot', 'stress', 'short', 'soak') and rows[-1]['mode'] == mode,
          'Mixed or unknown modes')
    check(len({row['pid'] for row in rows}) == 1, 'Process changed')
    counts = Counter(row['event'] for row in rows)
    check(counts['start'] == counts['pass'] + counts['incomplete'] == 1 and not counts['fail'], 'Spliced results')

    def events(name):
        return [row for row in rows if row['event'] == name]

    def single(name):
        check(counts[name] == 1, f'Expected one {name} event')
        return events(name)[0]

    jobs = events('job')
    ids = {row['id'] for row in jobs}
    check(len(ids) == len(jobs), 'Duplicate job')
    for row in jobs:
        reply = row['receipt']
        check(row['outputs'] == row['submitted'] == 1 and
              row['id'] == reply['requestId'] and reply['status'] == 'transferred' and
              reply['protocolVersion'] == 1 and reply['phase'] == 'transferred' and
              reply['confirmationLevel'] == 'transport' and reply['mayHavePrinted'] is True and
              reply['bytesSent'] == row['outputBytes'] > 0,
              f"Invalid job {row['id']}")
        if row['id'].startswith('reconnect-'):
            fault = 'noTerminal' if int(row['id'].split('-')[1]) % 2 else 'noAck'
            check(row['fault'] == fault, f"Unexpected disconnect case {row['id']}")
        else:
            check('fault' not in row, f"Unexpected fault for {row['id']}")
    expected = set()
    evidence = {}
    summary = {'mode': mode, 'start': rows[0]['utc'], 'end': rows[-1]['utc'],
               'pid': rows[0]['pid'], 'elapsedMs': rows[-1]['elapsedMs'],
               'checkedJobs': len(jobs)}
    if mode == 'recovery':
        saved = {r['saved']['requestId']: r for r in events('checkpoint')}
        check(len(saved) == counts['checkpoint'] == counts['recovered'] == 3,
              'Missing restart case')
        check(len({r['worker'] for r in saved.values()}) == 3, 'Worker reused')
        cases = {}
        for row in events('recovered'):
            checkpoint = saved[row['id']]
            stage, lookup = checkpoint['stage'], row['lookup']
            original = checkpoint['saved']
            delivered = checkpoint['delivered']
            check((stage != 'reserved' or not delivered) and
                  all(reply['requestId'] == row['id'] and reply['status'] == 'accepted' and
                      reply['receiverId'] == original['receiverId'] for reply in delivered),
                  f'Premature response at {stage}')
            check(row['id'] == f'crash-{stage}' and
                  row['outputs'] == checkpoint['submissions'] == int(stage != 'reserved') and
                  row['resubmissions'] == 0 and row['outputBytes'] == original['bytesSent'] and
                  (row['outputBytes'] > 0 if stage != 'reserved' else row['outputBytes'] == 0),
                  f'Replay at {stage}')
            if stage == 'terminal':
                check(lookup == original and lookup['status'] == lookup['phase'] == 'transferred'
                      and lookup['confirmationLevel'] == 'transport', 'Lost terminal')
            else:
                phase = 'accepted' if stage == 'reserved' else 'transmitting'
                check(original['status'] == 'accepted' and original['phase'] == phase and
                      lookup == dict(original, status='unknown', phase='unknown', mayHavePrinted=True),
                      f'Lost uncertainty or progress at {stage}')
            cases[stage] = row
            expected.add('new-' + stage)
        check(set(cases) == {'reserved', 'progress', 'terminal'}, 'Missing checkpoint')
        for row in jobs:
            token = 'crash-' + row['id'].removeprefix('new-')
            original = saved[token]['saved']
            evidence[token] = verify_receipts(file.parent / f'{token}.sqlite3', original['receiverId'],
                                              {token: original, row['id']: row['receipt']})
        summary['cases'] = cases
    if mode in ('pilot', 'stress'):
        n, retries, drops, cycles, old = ((30, 5, 6, 5, 200) if mode == 'pilot'
                                         else (10000, 100, 500, 1000, 100000))
        expected.update(f'print-{i}' for i in range(n))
        expected.update(f'reconnect-{i}' for i in range(drops))
        expected.add('concurrent')
        barrier, history = single('retryBarrier'), single('history')
        check(single('controls')['detected'] == 3 and single('batch')['jobs'] == n and
              single('batch')['width'] == 8,
              'Invalid controls or batch')
        check(barrier['acceptedBeforeRelease'] == barrier['retries'] == retries and
              barrier['submissions'] == 1 and
              single('retryResults')['identical'] == retries + 1, 'Incomplete overlap')
        drop = single('reconnects')
        check(drop['noAck'] == drop['noTerminal'] == drops // 2 and
              single('cycles')['startedQueriedClosedAndRefused'] == cycles, 'Lifecycle mismatch')
        check(history['historical'] == old and history['recent'] == 128 and
              history['newSubmissions'] == 1 and history['rejectedAt'] == 4096 and
              history['verifiedPending'] == old + 4096 and history['overflow'] == 'unknown' and
              history['replayed'] == [0, old // 2, old - 1], 'History mismatch')
        evidence['history'] = verify_history(file.parent / 'history.sqlite3', old)
        summary['load'] = {k: single(k) for k in ('batch', 'retryBarrier', 'retryResults',
                                                   'reconnects', 'cycles', 'history')}

    durations = {'pilot': 30, 'short': 1800, 'soak': 28800}
    if mode in durations:
        seconds = durations[mode]
        expected.update(f'steady-{i}' for i in range(seconds // 2))
        run = single('continuous')
        check(rows[-1]['elapsedMs'] >= run['elapsedMs'] and
              timestamp(rows[-1]['utc']) - timestamp(rows[0]['utc']) >=
              timestamp(run['utc']) - timestamp(run['start']),
              'Process shorter than load')
        steady, beats, timing = verify_continuity(rows, run, seconds, pilot=mode == 'pilot')
        window = min(300, len(steady) // 2)
        def latency(sample):
            values = sorted(r['latencyUs'] for r in sample)
            return {'medianUs': statistics.median(values),
                    'p95Us': values[(95 * len(values) - 1) // 100]}
        summary['continuous'] = {
            **run, **timing, 'heartbeats': len(beats), 'sampleJobs': window,
            'first': latency(steady[:window]), 'last': latency(steady[-window:]),
            'all': latency(steady),
            'sampling': verify_sampling(beats, mode),
            'resources': {k: resource_range(beats, k) for k in
                          ('rssBytes', 'fds', 'tcpClients', 'wsClients', 'outstanding',
                           'inFlight', 'pending')},
        }
    incomplete = mode in durations and summary['continuous']['sampling']['status'] == 'incomplete'
    check(incomplete == (rows[-1]['event'] == 'incomplete'), 'Sampling verdict mismatch')
    check(ids == expected, 'Missing or extra job IDs')
    drains, databases, released = events('drain'), events('database'), events('released')
    names = {'recovery': set(), 'pilot': {'load', 'continuous'},
             'stress': {'load'}, 'short': {'continuous'}, 'soak': {'continuous'}}[mode]
    for group in (drains, databases, released):
        check(len(group) == len(names) and {r['test'] for r in group} == names, 'Missing teardown')
    check(all(r['tcpClients'] == 0 for r in released), 'Leaked TCP clients')
    for drain in drains:
        name = drain['test']
        db = next(d for d in databases if d['test'] == name)
        replies = {j['id']: j['receipt'] for j in jobs
                   if j['id'].startswith('steady-') == (name == 'continuous')}
        check(drain['active'] == drain['cancels'] == db['pending'] == 0 and
              drain['outputs'] == drain['submissions'] == db['rows'] == len(replies),
              'Final database and TCP counts disagree')
        evidence[name] = verify_receipts(file.parent / f'{name}.sqlite3', drain['receiver'], replies)
    summary['drain'] = drains
    summary['database'] = databases
    summary['released'] = released
    summary['sqlite'] = evidence
    summary['eventsSha256'] = hashlib.sha256(file.read_bytes()).hexdigest()
    return summary


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['snapshot', 'check', 'summarize'])
    parser.add_argument('file', type=Path)
    args = parser.parse_args()
    if args.action == 'snapshot':
        with args.file.open('x') as output:
            json.dump(snapshot(), output, indent=2)
            output.write('\n')
    elif args.action == 'check':
        print(json.dumps(verify_sources(args.file)))
    else:
        result = summarize(args.file)
        print(json.dumps(result, indent=2))
        if result.get('continuous', {}).get('sampling', {}).get('status') == 'incomplete':
            raise SystemExit(2)
