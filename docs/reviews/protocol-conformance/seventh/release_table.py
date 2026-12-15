"""Compare ZT610 release tables and command syntax against pinned source exports."""

import re
import sys
from pathlib import Path

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "sixth"))
sys.path.insert(0, str(here.parent / "fifth"))
from history import read
from sgd import verify


def rows(source, manual):
    verify(manual)
    key = "media.small_label.enhanced_length_calibration"
    spec = manual.read_text().split("--- PAGE ")[883]
    pages = read(
        source, "76ff484780c41565ab00e232bddb48eef0490d1aee194449cfb56b8d0f3cbc15"
    ).split("--- PAGE ")
    if not all(
        s in spec
        for s in [f'getvar "{key}"', f'setvar "{key}" "enabled"', '"disabled"']
    ):
        raise ValueError("review the programming guide")
    if not all(
        s in pages[7]
        for s in [
            key,
            "A new SGD has been included to support the ZT610",
            'default is "disabled"',
        ]
    ):
        raise ValueError("review the introduction and default")
    old = read(
        here.parent / "third/link-os.tsv",
        "7670e2bd198c2df2192a94f4a64d94c77e2365a010366579687399cbf89b5458",
    )
    new = read(
        here.parent / "third/supplement.tsv",
        "de8c55efd45045dc6ed56342498619f80f16775b7e2d21af1cfa1ec96e4aea3d",
    )
    result = {}
    release_notes = {}
    for page, section in enumerate(pages):
        match = re.search(r"ZT510\nZT610\nZT620\n(V80|V96)\.? (\d+\.\d+Z)", section)
        if match:
            # Use the dated release above the model table, not the running
            # page header (e.g. 6.8.1 and 6.8 Release 2 both say 6.8).
            records = re.findall(
                r"^Link-OS v([\d.]+(?: Release \d+)?)\nRelease Date: ([^\n]+)$",
                section[: match.start()],
                re.MULTILINE,
            )
            if len(records) != 1:
                raise ValueError((page, records))
            release_notes[str(page)] = records[0]
            version = ".".join(match.groups())
            result.setdefault(version, []).append(str(page))
    if len(result) != 15 or len([i for v in result.values() for i in v]) != 16:
        raise ValueError(result)
    yield "model\tbuild\t7.3-pages\t7.2-pages\tLink-OS\trelease-date\tcalibration"
    for build, positions in result.items():
        prior = [
            p
            for p, name, v in (s.split("\t") for s in old.splitlines()[1:])
            if name == "ZT610" and v == build
        ]
        if positions == ["6"]:
            if prior or f"7.3\t6\t原件\tZT610\t{build}\t同名" not in new:
                raise ValueError(build)
        elif len(prior) != len(positions):
            raise ValueError(build)
        yield "\t".join(
            (
                "ZT610",
                build,
                ",".join(positions),
                ",".join(prior) or "-",
                " | ".join(release_notes[p][0] for p in positions),
                " | ".join(release_notes[p][1] for p in positions),
                "before" if prior else "introduced",
            )
        )


if __name__ == "__main__":
    data = "".join(row + "\n" for row in rows(Path(sys.argv[1]), Path(sys.argv[2])))
    if sys.argv[3:] == ["--write"]:
        (here / "zt610.tsv").write_text(data)
    if (here / "zt610.tsv").read_text() != data:
        raise ValueError("ZT610 evidence changed")
    print("ZT610 matched 15 unique builds")
