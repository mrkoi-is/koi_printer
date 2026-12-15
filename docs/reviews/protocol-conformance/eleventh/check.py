"""Same-cohort progress overlay, never a replacement for full acceptance."""
import csv
import tempfile
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = HERE.parent / 'tenth'
sys.path.insert(0, str(BASE))
from audit import read, compare, summary
from corpus import sha, cases, log, rows, require, stimulus, SYNTAX, key
from oracle import observe
from ledger import HEADER

# Settings outside the CPCL and ZPL parser controls. No claim about the
# persistence, availability or physical effect of a setting.
NETWORK = set('wlan internal_wired external_wired ip mqtt netmanage weblink bluetooth'.split())
PERIPHERAL = set('alerts media rfid ribbon head cutter sensor display odometer rtc'.split())
EXCLUDE = {'default','reset','restore_defaults','command_override','language','languages',
           'delimiter','format_prefix','start_key','line_mode','control_character'}


def basis(r):
    cmd = r['command']
    if r.get('sgd') and cmd.startswith('setvar '):
        parts = cmd[7:].split('.')
        if len(parts)<2 or EXCLUDE.intersection(parts):
            return
        if parts[0] in NETWORK:
            return 'network'
        if parts[0] in PERIPHERAL:
            return 'peripheral'
    if not r.get('sgd') and r['protocol']=='zpl' and cmd in {
        '~JC','~JG','~JS','^LL','^LT','^ML','^MM','^MN','^MN <mark>','^MT','^PO','^PW','^SS'
    }:
        return 'media'


def stable(r, got):
    p = r['protocol']
    syntax = SYNTAX[p]
    initial = r.get('state', syntax)
    values = [initial[k] for k in syntax]
    desc = ('CPCL {} {}' if p=='cpcl' else 'ZPL {}/{}/{} {}').format(*values)
    require(got[5 if p=='cpcl' else 4]==values, r['id'])
    require(got[2].split(' · ')[:2]==['模拟',desc],r['id'])


def verify(v,u):
    for r in rows(HERE/'inputs.tsv'):
        require(sha(HERE/r['file'])==r['sha256'],r['file'])
    with tempfile.TemporaryDirectory() as temp:
        subprocess.run([sys.executable,'-B',str(HERE/'prepare.py'),str(v),temp],check=True)
        require(sha(Path(temp)/'hc.jsonl')==sha(u/'hc.jsonl'),'changed HC100 samples')
    proof = {r['file']:r['sha256'] for r in rows(BASE/'proof.tsv')}
    for lock in rows(BASE/'inputs.tsv'):
        require(sha(BASE/lock['file'])==lock['sha256'],lock['file'])
    for f in ['inputs.jsonl','trace.jsonl']:
        require(sha(u/f)==proof[f],f)
    require(sha(v/'evidence.tsv')==proof['evidence.tsv'],'input mapping')
    for suite,n in [('sdk',13),('editor',45),('async',2),('storage',2),('transport',6)]:
        text=(u/(suite+'.log')).read_text()
        require(text.rstrip().endswith(f'+{n}: All tests passed!') and '[E]' not in text,suite)
    require('No issues found!' in (u/'analyze.log').read_text(),'analysis')
    manual=(HERE.parents[3]/'build/quality/full-command-reference/zpl.txt').read_text()
    page=manual.split('--- PAGE 791 ---')[1].split('--- PAGE 792 ---')[0]
    require('device.unpause' in page and '! U1 SETVAR "device.pause"' in page
            and '! U1 DO "device.pause"' in page and 'SETVAR "device.unpause"' not in page,
            'Re-adjudicate changed SGD evidence')
    old=read(BASE/'ledger.tsv.gz')
    new={uid:row.copy() for uid,row in old.items()}
    groups=defaultdict(list)
    fixtures=list(log(u/'hc.jsonl'))
    require(len(fixtures)==138 and fixtures[-6:]==[
        dict(command='^LT',args=[str(i)]) for i in (-1,0,1,119,120,121)],'thresholds')
    hc={r['command'] for r in rows(BASE/'hc100.tsv') if r['status']=='OPEN'}
    sample=[]
    for (r,src,line),got,stim,idx in zip(cases(v),log(u/'trace.jsonl'),log(u/'inputs.jsonl'),
                                          rows(v/'evidence.tsv'),strict=True):
        require(stim==stimulus(r) and idx['case']==r['id'],r['id'])
        result,prior=observe(r,src,got)
        if result!='encode':
            continue
        if r['command'] in hc and src=='confirmed-replay/replay/zpl/cases.jsonl':
            sample.append(dict(command=r['command'],args=r['args']))
        if idx['syntax']=='-':
            continue
        uid=idx['syntax']
        if old[uid][8]!='OPEN':
            continue
        require(prior=='open' and key(*old[uid][1:8])==uid,uid)
        source=basis(r)
        if source:
            stable(r,got)
        groups[uid].append((source,r['id'],idx['trace']))
    require(sample==fixtures[:-6] and len(groups)==7218,'incomplete replay')
    with (u/'checks.tsv').open('w') as stream:
        print('id\tbasis\tcase\ttrace',file=stream)
        for uid,items in sorted(groups.items()):
            if all(item[0] for item in items):
                new[uid][8:]=['PASS','eleventh/checks.tsv#'+uid]
                for item in items:
                    print(uid,*item,sep='\t',file=stream)
    for uid,row in new.items():
        if row[2]=='model' and row[4] in hc:
            require(row[8]=='OPEN',uid)
            row[8]='PASS'
            row[9]+='+eleventh/test/model_test.dart+editor.log'
    require(sum(r[2]=='dispute' and r[8]=='UNKNOWN' for r in new.values())==2778,'SGD')
    require(sum(old[k][8]!=r[8] for k,r in new.items())==3132,'cohort drift')
    (u/'cohort.tsv').write_text(summary(new))
    for line,item in enumerate(rows(HERE/'history.tsv'),2):
        fields=['P1','build','zpl','^PR','-',item['model']+'/'+item['version'],item['limitation']]
        uid=key(*fields)
        require(uid not in new,uid)
        new[uid]=[uid,*fields,'UNKNOWN',f'eleventh/history.tsv:{line}']
    require(len(new)==86748,'history drift')
    with (u/'ledger.tsv').open('w',newline='') as stream:
        w=csv.writer(stream,delimiter='\t',lineterminator='\n')
        w.writerow(HEADER)
        w.writerows(new[k] for k in sorted(new))
    with (u/'delta.tsv').open('w',newline='') as f:
        compare(old,new,f)
    report=summary(new)
    (u/'summary.tsv').write_text(report)
    print(report.splitlines()[1])
    print('NOT ACCEPTED: historical builds, setter, grammar, device, replies, storage, editor, preview')
    return 1


if __name__=='__main__':
    try:
        code=verify(*map(Path,sys.argv[1:]))
    except Exception:
        import traceback
        traceback.print_exc()
        sys.exit(2)
    sys.exit(code)
