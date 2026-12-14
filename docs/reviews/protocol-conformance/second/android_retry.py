"""Run the same native application on a fresh, smaller Android 35 AVD."""
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "verification"))
from android_small import SmallAvdRunner


class CompactRunner(SmallAvdRunner):
    def run(self, log, *cmd, **options):
        if log == "build" and cmd[0] == "./gradlew":
            cmd = (cmd[0], "--rerun-tasks", "--no-build-cache", *cmd[1:])
        result = super().run(log, *cmd, **options)
        if log == "avd" and cmd[1:3] == ("create", "avd"):
            config = Path(self.env["ANDROID_AVD_HOME"]) / "device/config.ini"
            text = config.read_text()
            marker = "disk.dataPartition.size=4096M"
            if text.count(marker) != 1:
                raise ValueError("Unexpected temporary emulator settings")
            small = "disk.dataPartition.size=2048M"
            config.write_text(text.replace(marker, small))
            (self.out / "avd-size.txt").write_text(small + "\n")
        return result


if __name__ == "__main__":
    out = Path(sys.argv[1]).resolve()
    out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix="koi-mobile-", dir="/tmp") as tmp:
        runner = CompactRunner(Path(tmp).resolve(), out)
        runner.android(runner.build("android"))
