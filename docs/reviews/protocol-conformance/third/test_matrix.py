"""Intentional evidence corruption must fail validation."""

import unittest

from matrix import epson, main, table, validate_models, zebra


class MatrixTest(unittest.TestCase):
    def test_reference(self):
        main()

    def test_epson(self):
        manual = table("../second/manual-proof.tsv")[1:]
        rows = table("epson-models.tsv")
        for broken in (rows[:-1], [rows[0], rows[2], rows[1], *rows[3:]]):
            with self.assertRaises(ValueError):
                epson(broken, manual)
        rows[1][1] = "?"
        with self.assertRaises(ValueError):
            epson(rows, manual)

    def test_sgd(self):
        args = [
            table("../second/" + name + ".tsv")[1:]
            for name in [
                "sgd-models-columns",
                "sgd-models",
                "sgd-models-operations",
                "sgd-proof",
            ]
        ]
        for index in range(4):
            broken = args.copy()
            broken[index] = broken[index][:-1]
            with self.assertRaises(ValueError):
                zebra(*broken)
        args[2][0][3] = args[2][1][3]
        with self.assertRaises(ValueError):
            zebra(*args)

    def test_model_version(self):
        tsc = table("tsc.tsv")[1:]
        link = table("link-os.tsv")[1:]
        for a, b in [(tsc[:-1], link), (tsc, link[:-1]), (tsc, [*link[:-1], link[0]])]:
            with self.assertRaises(ValueError):
                validate_models(a, b)
        link[0][2] = link[-1][2]
        with self.assertRaisesRegex(ValueError, "model build binding"):
            validate_models(tsc, link)


class BranchTest(unittest.TestCase):
    def setUp(self):
        self.args = [
            table(name + ".tsv")[1:]
            for name in [
                "../second/sgd-models-operations",
                "../second/sgd-models-columns",
                "link-os",
                "firmware-index",
            ]
        ]

    def test_no_promotion(self):
        from branches import generate

        records, versions = generate(*self.args)
        self.assertEqual({r[10] for r in records}, {"待证"})
        self.assertEqual({r[9] for r in records if r[1] == "ZD220"}, {"X"})
        self.assertEqual(
            {r[9] for r in records if r[1] == "ZQ610 Plus"}, {"无同名机型"}
        )
        for version, maximum in [
            ("V6.36 EZ", 50),
            ("V6.37 EZ", 55),
            ("V6.73 EZ", 55),
            ("V6.74 EZ", 60),
        ]:
            self.assertEqual(
                [r[2] for r in versions if r[1] == version and r[5] == "版本条件满足"],
                list(range(51, maximum + 1)),
            )

    def test_bad_anchor(self):
        from branches import generate

        next(r for r in self.args[-1] if r[2] == "6678")[3] = "V6.36 EZ"
        with self.assertRaisesRegex(ValueError, "counter anchors"):
            generate(*self.args)

    def test_duplicate(self):
        from branches import generate

        self.args[2][-1] = self.args[2][0]
        with self.assertRaisesRegex(ValueError, "duplicate SGD"):
            generate(*self.args)
