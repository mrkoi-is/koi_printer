import csv,json,sys
from pathlib import Path
here=Path(__file__).resolve().parent
v,u=map(Path,sys.argv[1:])
forms={r['command'] for r in csv.DictReader((here.parent/'tenth/hc100.tsv').open(),delimiter='\t') if r['status']=='OPEN'}
with (u/'hc.jsonl').open('w') as out:
 for r in map(json.loads,(v/'confirmed-replay/replay/zpl/cases.jsonl').open()):
    if r['command'] in forms and 'bytes' in r['expected']:
        print(json.dumps(dict(command=r['command'],args=r['args'])),file=out)
 for i in [-1,0,1,119,120,121]:
    print(json.dumps(dict(command='^LT',args=[str(i)])),file=out)
