"""Publish only after full replay. Exit 1 for open scope, 2 for invalid evidence."""
from collections import Counter, defaultdict
from pathlib import Path
import csv
import gzip
import io
import subprocess
import sys
import tempfile

from corpus import ROOT, DOC, rows, sha, key, require
from ledger import build, HEADER


def read(path):
    op = gzip.open if path.suffix=='.gz' else open
    registry = {}
    with op(path,'rt',newline='') as f:
        reader = csv.reader(f,delimiter='\t')
        require(next(reader)==HEADER,'bad ledger header')
        for row in reader:
            require(len(row)==len(HEADER) and key(*row[1:8])==row[0],'wrong key')
            uid = row[0]
            require(uid not in registry and row[8] in {'PASS','OPEN','UNKNOWN','FAIL'}
                    and row[9],uid)
            registry[uid]=row
    require(registry,'empty inventory')
    return registry


def summary(registry):
    groups = defaultdict(Counter)
    for row in registry.values():
        for name in ('total', 'stage:'+row[1], 'category:'+row[2], 'route:'+row[3]):
            groups[name][row[8]]+=1
    stream = io.StringIO()
    w = csv.writer(stream,delimiter='\t',lineterminator='\n')
    w.writerow(['group','total','pass','fail','open','unknown','percent'])
    for name in sorted(groups,key=lambda k:(k!='total',k)):
        counts = groups[name]
        n = sum(counts.values())
        w.writerow([name,n,counts['PASS'],counts['FAIL'],counts['OPEN'],counts['UNKNOWN'],
                    f"{100*counts['PASS']/n:.2f}"])
    return stream.getvalue()


def compare(old, new, output):
    w = csv.writer(output,delimiter='\t',lineterminator='\n')
    w.writerow(['id','before','after','stage','check','route','command','subject','rule'])
    for uid in sorted(old.keys()|new.keys()):
        a = old[uid][8] if uid in old else 'NEW'
        b = new[uid][8] if uid in new else 'REMOVED'
        if a!=b:
            r = new.get(uid) or old[uid]
            w.writerow([uid,a,b,*r[1:5],*r[6:8]])


def verify(out):
    frozen = {r['file']:r['sha256'] for r in rows(ROOT/'inputs.tsv')}
    for file in ['history.tsv','hc100.tsv','gaps.tsv','cases.tsv','corpus.py','ledger.py',
                 'oracle.py','audit.py','negative.py','run.sh','test/trace_test.dart',
                 'test/transitions_test.dart','test/workflows_test.dart','ledger.tsv.gz',
                 'evidence.tsv.gz','summary.tsv','../third/disputes.tsv','../seventh/zt610.tsv',
                 '../sixth/versions.tsv']:
        require(sha(ROOT/file)==frozen[file],f'changed {file}')
    previous = subprocess.run([sys.executable,'-B',str(DOC/'ninth/audit.py'),str(out)],
                              text=True,stdout=subprocess.PIPE)
    print(previous.stdout,end='')
    require(previous.returncode==0 or
            (previous.returncode==1 and previous.stdout.splitlines()[-1].startswith('NOT ACCEPTED: ')),
            'prior audit failed')
    with tempfile.TemporaryDirectory(dir=out) as name:
        tmp = Path(name)
        # Rebuild in place, withhold a summary on interrupted or stale runs.
        build(out)
        book = read(out/'ledger.tsv')
        with (out/'delta.tsv').open('w',newline='') as diff:
            compare(read(ROOT/'ledger.tsv.gz'),book,diff)
        for table in ['ledger.tsv','evidence.tsv']:
            with gzip.open(ROOT/(table+'.gz'),'rb') as data:
                require(data.read()==(out/table).read_bytes(),f'new baseline required for {table}')
        result = summary(book)
        require(result==(ROOT/'summary.tsv').read_text(),'summary mismatch')
        subprocess.run([sys.executable,'-B',str(ROOT/'negative.py'),str(out)],check=True)
        files = ['ledger.tsv','evidence.tsv','trace.jsonl','inputs.jsonl','final/source-sha256.json',
                 'tenth-analyze.log','tenth-workflows.log','tenth-transitions.log','tenth-trace.log',
                 'quality.tsv','web.log','delta.tsv']
        (out/'proof.tsv').write_text('file\tsha256\n'+''.join(f'{f}\t{sha(out/f)}\n' for f in files))
        (tmp/'summary.tsv').write_text(result)
        (tmp/'summary.tsv').replace(out/'summary.tsv')
    print('\n'.join(result.splitlines()[:2]))
    if previous.returncode or any(row[8]!='PASS' for row in book.values()):
        print('NOT ACCEPTED: 未关闭的适用性、历史资料和分支验证缺口')
        return 1
    return 0


if __name__=='__main__':
    if sys.argv[1]=='--compare':
        compare(read(Path(sys.argv[2])), read(Path(sys.argv[3])),sys.stdout)
    else:
        folder = Path(sys.argv[1]).resolve()
        require((folder/'final/source-sha256.json').is_file() and not folder.samefile(ROOT),
                'expected a replay directory')
        try:
            for report in ['summary.tsv','proof.tsv']:
                (folder/report).unlink(missing_ok=True)
            code = verify(folder)
        except Exception:
            import traceback
            traceback.print_exc()
            sys.exit(2)
        sys.exit(code)
