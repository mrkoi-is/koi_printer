"""Read the frozen input snapshot without the Flutter build directory."""
import argparse
import csv
import gzip
import sys

from corpus import ROOT, require, rows, sha


def table(name):
    path = ROOT/(name+'.tsv.gz')
    expected = next(r['sha256'] for r in rows(ROOT/'inputs.tsv') if r['file']==path.name)
    require(sha(path)==expected,path)
    with gzip.open(path,'rt',encoding='utf-8',newline='') as f:
        yield from csv.DictReader(f,delimiter='\t')


def main():
    parser = argparse.ArgumentParser(description='按字段精确查询第十批登记项或反查输入证据')
    fields = ['id','stage','check','route','command','framing','subject','status']
    for field in fields:
        parser.add_argument('--'+field)
    parser.add_argument('--cases',action='store_true',help='只列出关联的回放输入')
    args = vars(parser.parse_args())
    writer = csv.writer(sys.stdout,delimiter='\t',lineterminator='\n')
    filters = {k:args[k] for k in fields if args[k] is not None}
    related = set()
    first = True
    for row in table('ledger'):
        if not all(row[k]==v for k,v in filters.items()):
            continue
        if args['cases']:
            related.add(row['id'])
            if row['evidence'].startswith('evidence.tsv#rule='):
                related.add(row['evidence'].split('=')[1])
        else:
            if first:
                writer.writerow(row.keys())
                first = False
            writer.writerow(row.values())
    if args['cases']:
        for row in table('evidence'):
            if row['rule'] in related or row['syntax'] in related:
                if first:
                    writer.writerow(row.keys())
                    first = False
                writer.writerow(row.values())
    return 1 if first else 0


if __name__=='__main__':
    sys.exit(main())
