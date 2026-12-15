"""Rerun all original observations on current sources without rewriting the baseline."""

import sys
from pathlib import Path

OLD = Path(__file__).resolve().parent.parent / "second"
sys.path.insert(1, str(OLD))
import positive_editor
import replay
import tspl_replay


def compare(out, name):
    if (out / name).read_bytes() != (OLD / name).read_bytes():
        raise ValueError("Changed observations: " + name)


def run(out):
    out.mkdir()
    for module in (replay, tspl_replay, positive_editor):
        module.HERE = out
    replay.run(out / "replay")
    compare(out, "replay.tsv")
    tspl_replay.run(out / "replay", out / "tspl-replay")
    compare(out, "tspl-replay.tsv")
    positive_editor.main(out, "--replay")
    compare(out, "positive-editor.tsv")
    positive_editor.main(out, "--replay", verify=True)


if __name__ == "__main__":
    run(Path(sys.argv[1]).resolve())
