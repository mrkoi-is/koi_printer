"""Fresh iOS verification with extra cold boot and simulator launch time."""

from pathlib import Path
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from tool.mobile_stability.run import Runner


class ColdBootRunner(Runner):
    def run(self, log, *cmd, **kwargs):
        if cmd[:3] == ("xcrun", "simctl", "bootstatus"):
            kwargs["timeout"] = 720
        return super().run(log, *cmd, **kwargs)

    def verify(self, platform, device):
        driver = self.work / "tool/mobile_stability/verify.mjs"
        before = driver.read_text()
        if before.count("timeout:45000") != 1:
            raise ValueError("Unexpected simulator driver")
        driver.write_text(
            before.replace("timeout:45000", "timeout:args[0]==='xcrun' && args[2]==='launch'?180000:45000")
        )
        super().verify(platform, device)


if __name__ == "__main__":
    out = Path(sys.argv[1]).resolve()
    out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix="koi-mobile-", dir="/tmp") as tmp:
        runner = ColdBootRunner(Path(tmp).resolve(), out)
        app = runner.build("ios")
        # Retain the exact signed content if an external simulator process stalls.
        subprocess.run(["cp", "-cR", app, out / "Runner.app"], check=True)
        runner.ios(app)
