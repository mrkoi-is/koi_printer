"""Reproduce the 225 frozen probes without writing into an earlier batch."""
from pathlib import Path
import shutil
import sys

previous = Path(__file__).resolve().parent.parent / "fourth"
sys.path.insert(0, str(previous))
import endpoints
import clipboard

out = Path(sys.argv[1]).resolve()
(out / "third").mkdir()
shutil.copyfile(previous.parent / "third/bounds.tsv", out / "third/bounds.tsv")
target = out / "limits"
target.mkdir()
endpoints.HERE = clipboard.HERE = target
endpoints.run(out / "endpoints")
clipboard.run(out / "endpoints")
for name in ("endpoints.tsv", "clipboard.tsv"):
    if (target / name).read_bytes() != (previous / name).read_bytes():
        raise ValueError(f"Changed {name}")
