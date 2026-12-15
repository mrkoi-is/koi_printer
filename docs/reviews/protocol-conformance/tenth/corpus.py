"""Create blinded stimuli and validate the union against frozen case files."""
import csv
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent
DOC = ROOT.parent
SYNTAX = {'cpcl':{'startKey':33,'lineMode':'crLf'},
          'zpl':{'formatPrefix':94,'controlPrefix':126,'delimiter':44,'measurementUnit':'dots'}}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def rows(path):
    with path.open(newline='', encoding='utf-8') as stream:
        yield from csv.DictReader(stream, delimiter='\t')


def log(path):
    with path.open() as stream:
        for line in stream:
            yield json.loads(line)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def key(*parts):
    return hashlib.sha256(json.dumps(parts,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()[:24]


def cases(out):
    seen = set()
    for lock in rows(ROOT/'cases.tsv'):
        file = out/lock['file']
        require(sha(file)==lock['sha256'], f'changed input: {file}')
        for index,row in enumerate(log(file), 1):
            uid=row['id']
            if uid in seen:
                require(lock['file'].startswith('final/second/'),uid)
                continue
            seen.add(uid)
            yield row,lock['file'],index
    require(len(seen)==68382, f'unexpected input count {len(seen)}')


def stimulus(r):
    p=r['protocol']
    program={'version':1,'protocol':p,'sgd':r.get('sgd'),'commands':[[r['command'],r['args']]]}
    if p in SYNTAX and not r.get('sgd'):
        state=r.get('state',SYNTAX[p])
        program['syntax']=[state[k] for k in SYNTAX[p]]
    return {'id':r['id'],'program':program}


def prepare(out):
    with (out/'inputs.jsonl').open('w') as w:
        for row,_,_ in cases(out):
            print(json.dumps(stimulus(row),separators=(',',':')),file=w)


if __name__=='__main__':
    prepare(Path(sys.argv[1]))
