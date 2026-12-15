"""Export unresolved rule IDs with catalog anchors and their exact case IDs."""
import csv
from collections import defaultdict
from pathlib import Path
import sys
from check import read,rows,require

def export(root):
    book=read(root/'ledger.tsv.gz')
    samples=defaultdict(list)
    for r in rows(root/'checks.tsv'):
        samples[r['id']].append(r['case'])
    with (root/'pending.tsv').open('w',newline='') as f:
        writer=csv.writer(f,delimiter='\t',lineterminator='\n')
        writer.writerow(['id','route','command','framing','source','rule','cases'])
        for uid,r in sorted(book.items(),key=lambda p:p[1][3:8]):
            if r[2]=='parser' and r[8]=='OPEN':
                require(samples[uid],uid)
                writer.writerow([uid,*r[3:8],'|'.join(samples[uid])])

if __name__=='__main__':
    export(Path(__file__).resolve().parent)
