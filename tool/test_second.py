"""Mutation checks for the second set of manual-derived witnesses."""

from unittest import TestCase

from . import check_second as gate
from .conformance.second import editor


class EvidenceIntegrity(TestCase):
    def setUp(self):
        self.vector = dict(
            page="1", form="A", args=["1"], rule="literal", expected=b"A", reply=None, after={"startKey": 5}
        )
        self.cases = gate.prepare("cpcl", [self.vector])
        self.row = dict(id=self.cases[0]["id"], actual=self.cases[0]["expected"])

    def test_invalid_or_duplicate_expectation(self):
        v = self.vector
        for rows in (
            [],
            [v, dict(v, expected=b"B")],
            [dict(v, page="0")],
            [dict(v, expected=b"")],
            [dict(v, rule=" ")],
            [dict(v, expected=None)],
            [dict(v, state={"other": 1})],
        ):
            with self.assertRaises(ValueError):
                gate.prepare("cpcl", rows)

    def test_missing_duplicate_skipped_or_unknown(self):
        for rows in ([], [self.row] * 2, [dict(self.row, skipped=True)], [dict(self.row, id="X")]):
            with self.assertRaises(ValueError):
                gate.verify(self.cases, rows)

    def test_wire_reply_and_state_are_enforced(self):
        self.assertFalse(gate.verify(self.cases, [self.row]))
        for changes in (
            dict(bytes=[66]),
            dict(bytes=[65.0]),
            dict(reply="other"),
            dict(after={}),
            dict(after={"startKey": 4}),
        ):
            row = dict(self.row, actual={**self.row["actual"], **changes})
            self.assertTrue(gate.verify(self.cases, [row]))

    def test_wrong_catalog_or_only_rejections(self):
        for names in ([], ["A", "B"], ["A", "A"], ["B"]):
            with self.assertRaises(ValueError):
                gate.index("cpcl", self.cases, names)
        with self.assertRaises(ValueError):
            gate.index("cpcl", [dict(self.cases[0], expected={"error": "argument"})], ["A"])

    def test_each_sgd_mode_is_required(self):
        cases = [dict(self.cases[0], sgd=mode) for mode in ("crLf", "space", "batch")]
        self.assertEqual(len(gate.index("cpcl.sgd", cases, ["A"])), 1)
        for index in range(3):
            with self.assertRaises(ValueError):
                gate.index("cpcl.sgd", cases[:index] + cases[index + 1 :], ["A"])

    def test_editor_cannot_truncate_or_reorder_lines(self):
        batch = list(editor.programs("cpcl", {"A": self.cases}, gate.DEFAULTS))
        self.assertEqual(batch[0][0]["syntax"], [33, "crLf"])
        self.assertEqual(editor.check(["41"], batch), 1)
        for lines in ([], ["42"], ["41\n41"], ["41", "41"]):
            with self.assertRaises(ValueError):
                editor.check(lines, batch)

    def test_case_signature_includes_expected_output(self):
        replacement = gate.prepare("cpcl", [dict(self.vector, expected=b"B")])
        self.assertEqual(self.cases[0]["id"], replacement[0]["id"])
        self.assertNotEqual(gate.signature(self.cases), gate.signature(replacement))

    def test_editor_sgd_multi_operation_framing(self):
        forms = {}
        bodies = [b'getvar "a"', b'setvar "b" " END "']
        for name, body in zip(("getvar a", "setvar b"), bodies):
            forms[name] = [
                dict(id=name, command=name, args=[], sgd=mode, expected=dict(bytes=list(wire)))
                for mode, wire in [
                    ("crLf", b"! U1 " + body + b"\r\n"),
                    ("space", b"! U1 " + body + b" "),
                    ("batch", b"! U " + body + b" END \r\n"),
                ]
            ]
        batches = list(editor.programs("cpcl.sgd", forms, gate.DEFAULTS))
        self.assertEqual([p["sgd"] for p, _ in batches], ["crLf", "space", "batch"])
        received = [
            "\n".join((b"! U1 " + body + b"\r\n").hex() for body in bodies),
            b'! U1 getvar "a" ! U1 setvar "b" " END " '.hex(),
            b'! U getvar "a" setvar "b" " END " END \r\n'.hex(),
        ]
        self.assertEqual(editor.check(received, batches), 6)
        for i in range(3):
            broken = received.copy()
            broken[i] = broken[i][:-2]
            with self.assertRaises(ValueError):
                editor.check(broken, batches)
