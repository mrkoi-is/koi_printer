"""Missing rows and stale suite outputs must invalidate verification."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys
from check import suites

def probe(v,z):
    files=['state.log','analyze.log','trace.log','editor.log']
    files.extend(f'catalog-{i}.{ext}' for i in range(3) for ext in ('log','tsv'))
    with TemporaryDirectory() as t:
        p=Path(t)
        for name in files:
            (p/name).symlink_to(z/name)
        suites(v,p)
        for name in files:
            f=p/name
            f.unlink()
            f.write_text('\n'.join((z/name).read_text().splitlines()[:-1]))
            try:
                suites(v,p)
            except ValueError:
                pass
            else:
                raise AssertionError(name)
            f.unlink()
            f.symlink_to(z/name)
    print('Rejected 10 mutations')

if __name__=='__main__':
    probe(*(Path(f).resolve() for f in sys.argv[1:]))
