"""Join explicit release rows. Never infer a printer's currently installed build."""

import re
import sys
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
OLD = HERE.parent / "third"


def read(path, digest):
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(path)
    return path.read_text()


def history(source):
    pages = read(
        source, "76ff484780c41565ab00e232bddb48eef0490d1aee194449cfb56b8d0f3cbc15"
    ).split("--- PAGE ")
    if "ZT630 Plus\nV100" not in pages[5]:
        raise ValueError("Review changed overview")
    old = read(
        OLD / "link-os.tsv",
        "7670e2bd198c2df2192a94f4a64d94c77e2365a010366579687399cbf89b5458",
    )
    current = read(
        OLD / "supplement.tsv",
        "de8c55efd45045dc6ed56342498619f80f16775b7e2d21af1cfa1ec96e4aea3d",
    )
    release = {
        (name, build): p
        for p, name, build in [s.split("\t") for s in old.splitlines()[1:]]
    }
    new = {
        (name, build)
        for edition, _, _, name, build, _ in [
            s.split("\t") for s in current.splitlines()[1:]
        ]
        if edition == "7.3"
    }
    rows = []
    for page in [6, 10, 13, 17, 29, 32, 34, 37, 43]:
        text = pages[page]
        matched = re.search(
            r"ZQ610 Plus\nZQ620 Plus\nZQ630 Plus\nV100\. (21\.\d+Z)", text
        )
        if not matched:
            raise ValueError(page)
        build = "V100." + matched[1]
        for model in ("ZQ610 Plus", "ZQ620 Plus", "ZQ630 Plus"):
            key = model, build
            if page == 6:
                if key not in new:
                    raise ValueError(key)
            elif key not in release:
                raise ValueError(key)
            rows.append(
                [
                    str(page),
                    model,
                    build,
                    release.get(key, "-"),
                    "概览拼写冲突，按发行表" if model == "ZQ630 Plus" else "概览一致",
                ]
            )
    if len({tuple(r[1:3]) for r in rows}) != 27:
        raise ValueError(rows)
    return "7.3页\t机型\t构建\t7.2对照页\t分支表\n" + "".join(
        "\t".join(row) + "\n" for row in rows
    )


if __name__ == "__main__":
    (HERE / "zebra.tsv").write_text(history(Path(sys.argv[1])))
