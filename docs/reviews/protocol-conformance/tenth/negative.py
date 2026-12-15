"""Mutations exercise the observer/oracle boundary, inventory and scoring."""
from copy import deepcopy
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from audit import read, summary
from corpus import cases, log, require
from oracle import observe


def refuse(action):
    try:
        action()
    except ValueError:
        return
    raise ValueError('mutation went undetected')


def probe(out):
    with TemporaryDirectory() as name:
        path = Path(name)/'probe.tsv'
        with (out/'ledger.tsv').open() as f:
            header = f.readline()
            one = f.readline()
        path.write_text(header+one+one)
        refuse(lambda:read(path))
        path.write_text(header+'0'*24+one[24:])
        refuse(lambda:read(path))
    fixtures = {}
    for (r,src,_),got in zip(cases(out),log(out/'trace.jsonl'),strict=True):
        if got[1]=='encoded':
            if r['command']=='^PR':
                fixtures['speed']=r,src,got
            if r['command']=='^CC':
                fixtures['syntax']=r,src,got
            if got[3]:
                fixtures['reply']=r,src,got
        else:
            fixtures['negative']=r,src,got
        if len(fixtures)==4:
            break
    require(len(fixtures)==4,'mutation fixtures')
    for label in ['speed','syntax','reply','negative','wire','id','hint']:
        r,src,g = deepcopy(fixtures.get(label,fixtures['reply']))
        observe(r,src,g)
        if label=='speed':
            g[2]+='0'
        elif label=='syntax':
            g[4][0]+=1
        elif label=='reply':
            g[3]=False
        elif label=='negative':
            g[1]='encoded'
        elif label=='wire':
            g[6]=''
        elif label=='hint':
            g[2]=g[2].replace('等待设备回包','无直接回包')
        else:
            g[0]='unrelated'
        refuse(lambda:observe(r,src,g))
    sentinel = {k:['-']*8+[k] for k in ['PASS','FAIL','OPEN','UNKNOWN']}
    require(summary(sentinel).splitlines()[1]=='total\t4\t1\t1\t1\t1\t25.00','weighting')
    print('Rejected 9 mutations. Scoring sentinel passed.')


if __name__=='__main__':
    probe(Path(sys.argv[1]))
