"""Reconcile vendor model indexes without interpreting a mark as a firmware test."""

import csv
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent


def table(name):
    with (HERE / name).open(newline="") as stream:
        return list(csv.reader(stream, delimiter="\t"))


def check(value, message):
    if not value:
        raise ValueError(message)


def epson(data, manual):
    columns = data[0][1:]
    check(len(columns) == len(set(columns)) == 54, "Epson model columns")
    labels = [r[2] for r in manual if r[0] == "escPos"]
    check(len(labels) == len(data) - 1 == 252, "Epson row count")
    counts = Counter()
    for index, (row, *marks) in enumerate(data[1:], 1):
        check(int(row) == index and len(marks) == 54 and set(marks) <= set("Xv-"), row)
        counts.update(marks)
    return counts


def zebra(columns, source, references, proof):
    names = defaultdict(list)
    for group, idx, _, models, *_ in columns:
        check(int(idx) == len(names[group]) + 1, group)
        names[group].append(models)
    check(list(map(len, names.values())) == [7, 10, 10], "Zebra model headings")
    by_location = {}
    for group, page, row, _, key, flags, *_ in source:
        check(len(flags) == len(names[group]) and set(flags) <= set("X-"), key)
        by_location[group, page + "/" + row] = key, flags
    check(len(by_location) == len(source) == 2327, "Zebra source count")
    check(len(proof) == len(references) == 1508, "SGD operations")
    stats = Counter()
    for n, record in enumerate(references, 2):
        index, op, status, *details = record
        check(
            str(n) == index and proof[n - 2][0] == op and proof[n - 2][2] == status, op
        )
        check(len(details) == 4, op)
        for group, ref in zip(names, details[:3], strict=True):
            if ref == "无":
                stats["missing"] += len(names[group])
                continue
            loc, flags = ref.split()
            check(by_location[group, loc] == (op.split(" ", 1)[1], flags), op)
            stats.update(flags)
    return stats


def validate_models(tsc, link):
    check(len(tsc) == 62, "TSC rows")
    models = Counter()
    for (p, i, series, items, language, family, maintainable), pos in zip(
        tsc,
        [
            (str(n), str(i))
            for n, total in [(16, 25), (17, 26), (18, 11)]
            for i in range(1, total + 1)
        ],
        strict=True,
    ):
        check(
            (p, i) == pos
            and series
            and language in ("TSPL", "TSPL2")
            and family in ("A", "V")
            and maintainable in ("Yes", "No"),
            pos,
        )
        models.update(items.split(","))
    check([k for k, v in models.items() if v > 1] == ["DH240T"], "duplicate model")
    check(len(link) == len({(p, m) for p, m, v in link}) == 411, "Link-OS rows")
    check(
        sha256("".join("\t".join(row) + "\n" for row in link).encode()).hexdigest()
        == LINK_ROWS,
        "model build binding",
    )
    return len(models), len({m for _, m, _ in link})


LINK_ROWS = "7f92a72cab85259c85d444e464fd37c2774c1978437c963bdb858899b9615b7c"


def main():
    check(
        sha256((HERE / "tsc.tsv").read_bytes()).hexdigest()
        == "42ef4526c0430642de6342d7114e748e416daf15f63160d8961c9d509fa59028",
        "TSC model inventory",
    )
    print(
        "Unique names TSC / Link-OS",
        validate_models(table("tsc.tsv")[1:], table("link-os.tsv")[1:]),
    )
    for name, digest in [
        (
            "manual-proof",
            "e34493e362bb7272c632eae2016d79bc595a6d0ee7d37d1ffe11d8786189c48c",
        ),
        (
            "sgd-models-columns",
            "21285aad19cfa09952157083f19cc6cd30c58488458f3d24b60aa309cac96e38",
        ),
        (
            "sgd-models-operations",
            "77f2b330de4fed26f043c9fcc70289787196ca29eb70fad585d84f29f863517f",
        ),
    ]:
        check(
            sha256((HERE / "../second" / (name + ".tsv")).read_bytes()).hexdigest()
            == digest,
            name,
        )
    marks = epson(table("epson-models.tsv"), table("../second/manual-proof.tsv")[1:])
    check(
        sha256((HERE / "epson-models.tsv").read_bytes()).hexdigest()
        == "1cf7233387b3d5e07c4e331af95d69a3c15cf37cd4b114de37db79e477cf1058",
        "Epson snapshot",
    )
    print("Epson", marks)
    print(
        "SGD name cross-references",
        zebra(
            *[
                table("../second/" + n + ".tsv")[1:]
                for n in [
                    "sgd-models-columns",
                    "sgd-models",
                    "sgd-models-operations",
                    "sgd-proof",
                ]
            ]
        ),
    )
    print(
        "Conflicts without positive samples",
        *[
            r[0]
            for r in table("../second/sgd-proof.tsv")
            if r[2] == "conflict" and not int(r[4])
        ],
    )


if __name__ == "__main__":
    main()
