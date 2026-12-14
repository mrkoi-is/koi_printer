"""Repeat the standard Android verification using a smaller disposable AVD."""
from pathlib import Path
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from tool.mobile_stability.run import Runner


class SmallAvdRunner(Runner):
    def run(self, log, *cmd, **kwargs):
        result = super().run(log, *cmd, **kwargs)
        if log == 'avd' and cmd[1:3] == ('create', 'avd'):
            # Only the AVD just created by Runner.android in its temp dir.
            config = Path(self.env['ANDROID_AVD_HOME']) / 'device' / 'config.ini'
            key = 'disk.dataPartition.size'
            lines = [s for s in config.read_text().splitlines()
                     if s.partition('=')[0].strip() != key]
            config.write_text('\n'.join([*lines, key + '=4096M', '']))
            (self.out / 'avd-size.txt').write_text(key + '=4096M\n')
        return result


if __name__ == '__main__':
    out = Path(sys.argv[1]).resolve()
    out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix='koi-mobile-', dir='/tmp') as work:
        runner = SmallAvdRunner(Path(work).resolve(), out)
        runner.android(runner.build('android'))
