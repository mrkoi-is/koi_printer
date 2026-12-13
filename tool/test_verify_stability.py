"""Fast negative controls for the offline evidence checker."""
from contextlib import closing
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

from tool.verify_stability import (resource_range, summarize, verify_continuity,
                                   verify_receipts, verify_sampling)


def utc(us):
    return (datetime(2026, 12, 12, tzinfo=timezone.utc) + timedelta(microseconds=us)).isoformat()


def timeline(*, tail=False):
    # A small synthetic fixture for unit tests only. The fifth job completes
    # after the next two dispatches, and optionally the last drains after t=20.
    events = [(t, 'heartbeat', None) for t in (0, 10000000, 20000000)]
    for i in range(10):
        sent = i * 2000000 + 1000
        duration = 4500000 if i == 4 or (tail and i == 9) else 1000
        if i == 5:
            duration = 2250000
        events.extend([(sent, 'dispatch', i), (sent + duration, 'job', i)])

    rows, pending, latencies = [], {}, []
    for tick, event, index in sorted(events):
        row = dict(event=event, utc=utc(tick))
        if event == 'heartbeat':
            row.update(elapsedMs=tick // 1000, gapMs=10000 if tick else 0, receiver='r',
                       jobs=tick // 2000000, completed=len(latencies), pending=len(pending),
                       tcpClients=1, wsClients=12, inFlight=len(pending), outstanding=len(pending),
                       meanLatencyUs=sum(latencies) // max(1, len(latencies)),
                       maxLatencyUs=max(latencies, default=0))
        elif event == 'dispatch':
            pending[index] = tick
            row.update(id=f'steady-{index}', elapsedUs=tick, pending=len(pending))
        else:
            latencies.append(tick - pending.pop(index))
            row.update(id=f'steady-{index}', latencyUs=latencies[-1], receipt={'receiverId': 'r'})
        rows.append(row)
    rows.append(dict(event='continuous', start=utc(0), utc=utc(tick), elapsedMs=tick // 1000, jobs=10))
    return rows


class TimelineTests(unittest.TestCase):
    def setUp(self):
        self.rows = timeline()
        self.beat = next(r for r in self.rows if r.get('jobs') == 5)
        self.delayed = next(r for r in self.rows if r.get('id') == 'steady-4')

    def verify(self, pilot=False):
        return verify_continuity(self.rows, self.rows[-1], 20, pilot=pilot)

    def test_out_of_order_results_grouped_by_dispatch(self):
        jobs, _, stats = self.verify()
        self.assertEqual(jobs[4]['id'], 'steady-4')
        self.assertEqual(jobs[4]['latencyUs'], 4500000)
        self.assertEqual(stats['maxDispatchDelayUs'], 1000)
        self.assertEqual(stats['maxPending'], 3)

    def test_pilot_injection_is_required_and_exclusive(self):
        with self.assertRaises(ValueError):
            self.verify(pilot=True)
        self.delayed['delayMs'] = 4500
        self.verify(pilot=True)
        with self.assertRaises(ValueError):
            self.verify()

    def test_final_heartbeat_can_precede_drain(self):
        self.rows = timeline(tail=True)
        self.verify()
        self.rows.pop(-2)
        with self.assertRaises(ValueError):
            self.verify()

    def test_clock_correction(self):
        self.beat['utc'] = utc(9000000)
        self.assertEqual(self.verify()[2]['maxWallGapMs'], 11000)

    def test_missing_work_with_unchanged_counts(self):
        self.rows.remove(self.delayed)
        with self.assertRaises(ValueError):
            self.verify()

    def test_dispatch_cannot_borrow_the_next_slot(self):
        self.delayed.update(elapsedUs=10000000, utc=utc(10000000))
        with self.assertRaises(ValueError):
            self.verify()

    def test_gap_despite_reported_cadence(self):
        self.beat['utc'] = utc(21000000)
        with self.assertRaises(ValueError):
            self.verify()

    def test_both_clocks_must_reach_the_target(self):
        for change in [dict(elapsedMs=19999), dict(utc=utc(19999000))]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                verify_continuity(self.rows, dict(self.rows[-1], **change), 20)

    def test_dispatch_and_heartbeat_counts_must_reconcile(self):
        for change in [dict(pending=0), dict(completed=5), dict(wsClients=11),
                       dict(inFlight=2), dict(outstanding=2)]:
            with self.subTest(change=change), patch.dict(self.beat, change):
                with self.assertRaises(ValueError):
                    self.verify()

    def test_matching_ids_cannot_hide_a_timeout(self):
        job = next(r for r in self.rows if r['event'] == 'job')
        job['latencyUs'] = 20000000
        with self.assertRaisesRegex(ValueError, 'timed-out'):
            self.verify()

    def test_joined_logs_from_different_processes(self):
        rows = [dict(event='start', mode='soak', pid=1),
                dict(event='heartbeat', pid=2), dict(event='pass', mode='soak', pid=1)]
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory) / 'events.jsonl'
            file.write_text(chr(10).join(map(json.dumps, rows)))
            with self.assertRaisesRegex(ValueError, 'Process changed'):
                summarize(file)


class ReceiptTests(unittest.TestCase):
    def test_wrong_bytes_with_unchanged_row_count(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'sample.sqlite3'
            record = dict(requestId='job', receiverId='r', status='transferred', bytesSent=17)
            with closing(sqlite3.connect(path)) as db:
                db.execute('CREATE TABLE receiver (id)')
                db.execute("INSERT INTO receiver VALUES ('r')")
                db.execute('CREATE TABLE receipts (id, pending, response)')
                db.execute("INSERT INTO receipts VALUES ('job', 0, ?)", [json.dumps(record)])
                db.commit()
            self.assertEqual(verify_receipts(path, 'r', {'job': record})['rowsMatched'], 1)
            with self.assertRaisesRegex(ValueError, 'mismatch'):
                verify_receipts(path, 'r', {'job': dict(record, bytesSent=18)})


class SamplingTests(unittest.TestCase):
    def setUp(self):
        self.beats = [dict(utc=utc(i * 10000000), jobs=i * 5, fds=22 + i) for i in range(4)]

    def miss(self, i, injected=False):
        self.beats[i].update(fds=None, sampleError=dict(
            metric='fds', code=9, message='Bad file descriptor', injected=injected))

    def test_injection_and_recovery(self):
        self.miss(1, True)
        result = verify_sampling(self.beats, 'short')
        self.assertEqual(result['status'], 'recovered')
        self.assertEqual(result['errors'][0]['utc'], utc(10000000))
        self.assertEqual(result['validFds'], 3)
        self.assertEqual(resource_range(self.beats, 'fds')['min'], 22)
        with self.assertRaises(ValueError):
            verify_sampling(self.beats, 'soak')

    def test_injection_required(self):
        with self.assertRaises(ValueError):
            verify_sampling(self.beats, 'short')
        self.miss(1, True)
        self.beats[1]['sampleError']['code'] = 13
        with self.assertRaises(ValueError):
            verify_sampling(self.beats, 'short')

    def test_unexplained_or_hidden_gap(self):
        for beat in [{}, {'fds': None}, {'fds': 0}, {'fds': 10, 'sampleError': {}}]:
            with self.subTest(beat=beat), self.assertRaises(ValueError):
                verify_sampling([beat], 'pilot')

    def test_incomplete_even_after_late_recovery(self):
        for indices in [(3,), (1, 2), range(4)]:
            beats = [b.copy() for b in self.beats]
            for i in indices:
                self.miss(i)
            self.assertEqual(verify_sampling(self.beats, 'pilot')['status'], 'incomplete')
            if len(indices) == 4:
                self.assertEqual(set(resource_range(self.beats, 'fds').values()), {None})
            self.beats = beats
