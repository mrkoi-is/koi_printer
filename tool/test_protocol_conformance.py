import copy
import json
from unittest import TestCase

from . import protocol_conformance as gate


class IndependentEvidence(TestCase):
    def setUp(self):
        self.cases = [next(fn()) for fn in (gate.vectors.epson, gate.vectors.tspl,
                                             gate.vectors.cpcl, gate.vectors.zebra)]
        self.cases.append(gate.vectors.parse(
            'tspl', 129, '<ESC>!S', [2, 64, 64, 64, 64, 3, 13, 10],
            {'activity': 'normal', 'flags': [0, 0, 0]}))
        self.rows = [{'id': item['id'], 'actual': copy.deepcopy(item['expected'])}
                     for item in self.cases]

    def test_valid_and_shuffled(self):
        gate.inventory(self.cases)
        gate.verify(self.cases, reversed(self.rows))

    def test_skip_or_missing(self):
        for invalid in ([], self.rows[1:], self.rows + self.rows[:1],
                        [dict(self.rows[0], skipped=True), *self.rows[1:]]):
            with self.assertRaises(ValueError):
                gate.verify(self.cases, invalid)

    def test_bad_byte_and_wrong_frame(self):
        self.rows[1]['actual']['bytes'][0] ^= 1
        with self.assertRaises(ValueError):
            gate.verify(self.cases, self.rows)
        self.rows[1]['actual']['bytes'][0] ^= 1
        self.rows[-1]['actual'] = {'error': 'frame'}
        with self.assertRaises(ValueError):
            gate.verify(self.cases, self.rows)

    def test_blank_assertions_and_duplicate_cases(self):
        with self.assertRaises(ValueError):
            gate.inventory(self.cases + self.cases[:1])
        for value in ({}, {'bytes': [], 'reply': None}, {'error': 'missing command'}):
            self.cases[1]['expected'] = value
            with self.assertRaises(ValueError):
                gate.inventory(self.cases)

    def test_changed_inventory(self):
        data = json.loads(gate.manuals.MANIFEST.read_text())
        data['protocols']['zpl']['additionalBodyRows'].pop()
        with self.assertRaises(ValueError):
            gate.manuals.validate(data)
        self.assertNotEqual(gate.inventory(self.cases), json.loads(gate.LOCK.read_text()))

    def test_malformed_sources_inputs_and_replies(self):
        for i, change in [(0, {'source': 'XYZ'}), (1, {'source': '0,999999,xxx'}),
                          (2, {'args': None}), (3, {'frame': []}), (4, {'frame': [300]}),
                          (4, {'command': 'TEXT'}),
                          (1, {'expected': {'bytes': [1], 'reply': {}}})]:
            bad = self.cases.copy()
            bad[i] = {**bad[i], **change}
            with self.assertRaises(ValueError):
                gate.inventory(bad)

    def test_failed_rerun_invalidates_completion_marker(self):
        from tempfile import TemporaryDirectory
        from unittest.mock import patch
        with TemporaryDirectory() as directory, patch.object(gate.vectors, 'cases', return_value=self.cases), \
             patch.object(gate.sys, 'argv', ['check', '--output', directory]), \
             patch.object(gate, 'observe', side_effect=[self.rows, self.rows[:-1]]), \
             patch('builtins.print'):
            marker = gate.Path(directory) / 'vectors.json'
            lock = gate.Path(directory) / 'lock.json'
            gate.write(lock, gate.inventory(self.cases))
            with patch.object(gate, 'LOCK', lock):
                gate.main()
                self.assertTrue(marker.exists())
                with self.assertRaises(ValueError):
                    gate.main()
                self.assertFalse(marker.exists())


class TestRunEvents(TestCase):
    def test_filtered_failed_skipped_duplicate_incomplete_runs_are_rejected(self):
        from .conformance.test_events import check_events
        events = [
            {'type': 'suite', 'suite': {'id': 1, 'path': 'test/a_test.dart'}},
            {'type': 'testStart', 'test': {'id': 2, 'name': 'bytes', 'suiteID': 1,
                                           'metadata': {'skip': False}}},
            {'type': 'testDone', 'testID': 2, 'result': 'success', 'hidden': False, 'skipped': False},
            {'type': 'done', 'success': True},
        ]
        paths = {'test/a_test.dart'}
        self.assertEqual(check_events(events, gate.ROOT, paths)['passed'], 1)
        with self.assertRaises(ValueError):
            check_events(events, gate.ROOT, paths | {'test/b_test.dart'})
        for invalid in (events[:-1], events[:3] + events[2:],
                        *[events[:2] + [{**events[2], **change}, events[3]]
                          for change in ({'hidden': True}, {'skipped': True}, {'result': 'error'})]):
            with self.assertRaises(ValueError):
                check_events(invalid, gate.ROOT, paths)
