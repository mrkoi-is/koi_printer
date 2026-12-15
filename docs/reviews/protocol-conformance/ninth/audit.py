"""Require the existing independent baseline and overlay only disjoint proofs."""
import csv
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile

from history import HERE, C, render, require, rows

SUITES = {'targets':2,'syntax':4,'branches':12,'epson':7,'recovery':5,'transport':6}
FORMS = {'zpl': {'^B0':333, '^BO':333, '^PR':7220, '^RLM':624},
         'cpcl': {'B':58, 'VB':58, 'BARCODE':58, 'VBARCODE':58}}


def check_new(out):
    ledger = {r['file']:r['sha256'] for r in rows(HERE/'inputs.tsv')}
    expected = {'tsc.tsv','link-os.tsv','epson.tsv','history.py','gaps.tsv',
                *(f'test/{s}_test.dart' for s in SUITES)}
    require(set(ledger)==expected, 'input ledger')
    for name, digest in ledger.items():
        require(hashlib.sha256((HERE/name).read_bytes()).hexdigest()==digest, name)
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        render(tmp)
        for name in ('targets.tsv','disputes.tsv'):
            require((out/name).read_bytes()==(tmp/name).read_bytes(), name)
    for name, n in SUITES.items():
        log = (out/f'{name}.log').read_text()
        require(log.rstrip().endswith(f'+{n}: All tests passed!') and '[E]' not in log, name)
    require('No issues found!' in (out/'analyze-ninth.log').read_text(), 'analyzer')
    print('Additional tests', sum(SUITES.values()))


def merge(out):
    """The original 63,849 inputs remain immutable, including omitted expectations."""
    from collections import Counter
    supplemented = set()
    additions = Counter()
    counts = {r['route']:r for r in rows(out/'matrix.tsv')}
    for route, forms in FORMS.items():
        expected = {}
        for r in rows(out/'expectations.tsv'):
            if (r['入口']==route and r['指令'] in forms and r['语法终态']=='missingState'
                    and r['输入文件']==f'replay/{route}/cases.jsonl'):
                expected[r['ID']] = r['指令']
        require(Counter(expected.values())==forms, (route,'manual scope'))
        for initial in ('true','false'):
            observed = (out/f'{route}-{initial}.ids').read_text().splitlines()
            require(len(observed)==len(expected) and set(observed)==expected.keys(), (route,initial))
        require(not supplemented.intersection(expected), 'duplicate IDs')
        supplemented.update(expected)
        additions[route]=len(expected)
    with (out/'matrix-ninth.tsv').open('w', newline='') as f:
        writer = csv.writer(f,delimiter='\t',lineterminator='\n')
        writer.writerow(['route','encoded','previous','newSyntax','missingSyntax'])
        pending=0
        for route,r in sorted(counts.items()):
            old=int(r['unchanged'])+int(r['transition'])
            missing=int(r['missingState'])-additions[route]
            require(missing>=0 and old+missing+additions[route]==int(r['encoded']), route)
            writer.writerow([route,r['encoded'],old,additions[route],missing])
            pending+=missing
    print('New syntax IDs',len(supplemented),'remaining without explicit syntax expectations',pending)
    return pending


def main(out):
    # Keep the historical gate intact. Any verification failure, even if
    # the gate is already known to be red, must stop evidence collection.
    previous = subprocess.run([sys.executable,'-B',str(C/'eighth/audit.py'),str(out)],
                              text=True,stdout=subprocess.PIPE)
    print(previous.stdout, end='')
    check_new(out)
    require(previous.returncode==0 or
            (previous.returncode==1 and previous.stdout.splitlines()[-1].startswith('NOT ACCEPTED: ')),
            'baseline validation failed')
    missing = merge(out)
    subprocess.run([sys.executable,"-B",str(HERE/"negative.py"),str(out)],check=True)
    gaps = {r['id']:r for r in rows(HERE/'gaps.tsv')}
    require(set(gaps)=={r['id'] for r in rows(C/'eighth/gaps.tsv')},'missing gap')
    pending = {k for k,r in gaps.items() if r['status']!='verified'}
    if missing:
        pending.add('expectations')
    if previous.returncode or pending:
        print('NOT ACCEPTED:', ', '.join(sorted(pending)))
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[1]).resolve()))
