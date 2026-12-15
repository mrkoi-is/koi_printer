"""Probe the gate in isolated directories without disturbing replay evidence."""
from pathlib import Path
from tempfile import TemporaryDirectory
import sys

from check import verify, require, stable

def reject(fn):
    try:
        fn()
    except ValueError:
        return
    raise AssertionError('accepted mutation')

def probe(v, u):
    with TemporaryDirectory() as temp:
        tmp=Path(temp)
        names=['hc.jsonl','inputs.jsonl','trace.jsonl','async.log','storage.log','sdk.log',
               'editor.log','transport.log','analyze.log']
        for name in names:
            (tmp/name).symlink_to(u/name)
        for name in names:
            file=tmp/name
            file.unlink()
            file.write_text('corrupt\n')
            reject(lambda:verify(v,tmp))
            file.unlink()
            file.symlink_to(u/name)
    row={'protocol':'zpl','id':'probe'}
    trace=['probe','encoded','模拟 · ZPL 94/126/44 dots · 无直接回包',False,[94,126,44,'dots']]
    stable(row,trace)
    trace[4][2]=59
    reject(lambda:stable(row,trace))
    trace[4][2]=44
    trace[2]=trace[2].replace('44','59')
    reject(lambda:stable(row,trace))
    print('Rejected 11 independent mutations')

if __name__=='__main__':
    probe(*map(lambda p:Path(p).resolve(),sys.argv[1:]))
