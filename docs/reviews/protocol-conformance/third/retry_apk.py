"""Exercise the retained Android binary, with original runtime assertions and deadlines."""

import hashlib
import json
import shutil
import sys
import tempfile
from pathlib import Path

from android import CompactRunner


def retry(previous, out):
    from tool.mobile_stability.run import snapshot

    out.mkdir()
    binary = json.loads((previous / "binary.json").read_text())
    apk = previous / "app-debug.apk"
    if hashlib.sha256(apk.read_bytes()).hexdigest() != binary["apk"]:
        raise ValueError("APK changed")
    with tempfile.TemporaryDirectory(prefix="koi-mobile-", dir="/tmp") as tmp:
        work = Path(tmp).resolve()
        snapshot(work, out)
        if (out / "sources.json").read_bytes() != (
            previous / "sources.json"
        ).read_bytes():
            raise ValueError("Mobile sources changed")
        # Restore the exact Gradle metadata from Runner.android's saved record.
        target = work / "outputs/flutter-apk/app-debug.apk"
        target.parent.mkdir(parents=True)
        shutil.copyfile(apk, target)
        info = work / "outputs/apk/debug/output-metadata.json"
        info.parent.mkdir(parents=True)
        info.write_text(json.dumps(binary["artifacts"]))
        CompactRunner(work, out).android(target)
        if json.loads((out / "binary.json").read_text()) != binary:
            raise ValueError("Binary metadata changed")


if __name__ == "__main__":
    retry(*(Path(p).resolve() for p in sys.argv[1:]))
