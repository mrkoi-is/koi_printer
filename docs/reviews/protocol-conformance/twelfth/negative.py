"""Verify failure on incomplete or mismatched supporting evidence."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

from check import require,verify


def probe(v,w):
    names=('catalog.tsv','catalog.log','trace.log','editor.log','analyze.log','trace.jsonl','inputs.jsonl')
    with TemporaryDirectory() as temp:
        root=Path(temp)
        for file in names:
            (root/file).symlink_to(w/file)
        for file in names:
            p=root/file
            p.unlink()
            if file=='catalog.tsv':
                p.write_text('\n'.join((w/file).read_text().splitlines()[:-1])+'\n')
            else:
                p.write_text('corrupt')
            try:
                verify(v,root)
            except ValueError:
                pass
            else:
                raise AssertionError('accepted '+file)
            p.unlink()
            p.symlink_to(w/file)
    print('Rejected 7 corrupted inputs')


if __name__=='__main__':
    probe(*(Path(p).resolve() for p in sys.argv[1:]))
