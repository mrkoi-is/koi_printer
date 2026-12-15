"""Demonstrate that a stale or incomplete supplement cannot clear the gate."""
from pathlib import Path
from tempfile import TemporaryDirectory
import contextlib
import io
import shutil
import sys

from audit import SUITES, merge, check_new, require


def probe(folder):
    def reject(action, name, edit):
        path = tmp / name
        old = path.read_text()
        try:
            modified = edit(old)
            require(modified != old, f'no mutation: {name}')
            path.write_text(modified)
            with contextlib.redirect_stdout(io.StringIO()):
                try:
                    action(tmp)
                except ValueError:
                    return
            raise ValueError(f'Accepted corrupted {name}')
        finally:
            path.write_text(old)

    with TemporaryDirectory() as root:
        tmp = Path(root)
        for f in ['analyze-ninth.log', 'matrix.tsv', 'expectations.tsv', 'targets.tsv',
                  'disputes.tsv', *(s+'.log' for s in SUITES),
                  *(p+'-'+v+'.ids' for p in ['cpcl','zpl'] for v in ['true','false'])]:
            shutil.copyfile(folder/f, tmp/f)
        with contextlib.redirect_stdout(io.StringIO()):
            check_new(tmp)
            merge(tmp)
        reject(check_new,'targets.tsv',lambda s:s.replace('unknownFirmware','ok',1))
        reject(check_new,'disputes.tsv',lambda s:s.replace('unverified','approved',1))
        reject(check_new,'transport.log',lambda s:s.replace('All tests passed!', ''))
        reject(merge,'cpcl-true.ids',lambda s:s.split('\n',1)[1])
        reject(merge,'zpl-false.ids',lambda s:s+s.splitlines()[0]+'\n')
        reject(merge,'zpl-true.ids',lambda s:'other\n'+s.split('\n',1)[1])
        print('Rejected 6 corrupted evidence sets')


if __name__ == '__main__':
    probe(Path(sys.argv[1]))
