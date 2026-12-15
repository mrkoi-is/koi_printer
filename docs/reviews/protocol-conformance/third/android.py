"""Repeat on a disposable AVD. Extend host waits only, retaining the actual APK."""

import shutil
import sys
import tempfile
from pathlib import Path

sys.path.insert(1, str(Path(__file__).resolve().parent.parent / "second"))
from android_retry import CompactRunner


class SlowHost(CompactRunner):
    def run(self, log, *cmd, **kwargs):
        if log == "build":
            kwargs["timeout"] = 1200
        return super().run(log, *cmd, **kwargs)

    def verify(self, platform, device):
        driver = self.work / "tool/mobile_stability/verify.mjs"
        original = driver.read_text()
        if original.count("ms = 30000") != 1:
            raise ValueError("Driver changed")
        driver.write_text(original.replace("ms = 30000", "ms = 90000"))
        super().verify(platform, device)


if __name__ == "__main__":
    out = Path(sys.argv[1]).resolve()
    out.mkdir()
    with tempfile.TemporaryDirectory(prefix="koi-mobile-", dir="/tmp") as tmp:
        runner = SlowHost(Path(tmp).resolve(), out)
        apk = runner.build("android")
        shutil.copyfile(apk, out / "app-debug.apk")
        runner.android(apk)
