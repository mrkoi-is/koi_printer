"""Verify a batch-12 overlay on the frozen batch-11 register."""
import csv
import json
import sys
from collections import defaultdict, Counter
from pathlib import Path

HERE=Path(__file__).resolve().parent
BASE=HERE.parent/'eleventh'
TEN=HERE.parent/'tenth'
sys.path.insert(0,str(TEN))
from audit import read,summary,compare
from corpus import key,cases,log,rows,sha,require,stimulus,SYNTAX
from ledger import HEADER
from oracle import observe

# Only the parser tuple is invariant. Format recalls, reset, embedded
# programs and generic commands deliberately do not match these lists.
CPCL=set("""T90 T180 T270 SCALE-TEXT VSCALE-TO-FIT VST VSCALE-TEXT VSTF STF
SCALE-TO-FIT ST BT BARCODE-TEXT RL VBOX REVERSE-LINE XY PCX180 PCX270 PCX90
PCXMAG VCG VCOMPRESSED-GRAPHICS VEG VEXPANDED-GRAPHICS CHAR-COUNT CENTER
CHAR-SET CONTRAST COUNTRY COUNT FONT-GROUP FG LEFT LMARGIN PAGE-WIDTH
PATTERN PW REVERSE RIGHT ROTATE RX RXY RY SETBOLD SETMAG SETSP SPEED TONE
X Y IN-CENTIMETERS IN-DOTS IN-INCHES IN-MILLIMETERS GET-DATE GET-TIME
SET-DATE SET-TIME BEEP DISPLAY GETVAR getvar""".split())
ZPL=set("""^SQ ^SX ^RF ^HV ^PQ ^WX ~DY ^WE ^SL ^RW ^CI ^ND ^PA ^KC ^KL
^GS ^NS ^TB ^CO ^SC ^WA ^RS ^FC ^ID ~WQ ^CF ^CM ^CN ^CP ^CV ^CW ^FE ^FL
^FM ^FX ^HF ^HG ^HH ^HL ^HR ^HT ^HW ^HY ^HZ ^IL ^IM ^IS ^JH ^JJ ^JT ^JW
^JZ ^KD ^KN ^KP ^KV ^LF ^LH ^LR ^LS ^MA ^MC ^MD ^MF ^MI ^MP ^MW ^NB
^NC ^NI ^NN ^NP ^NT ^NW ^PF ^PH ^PM ^PN ^PP ^RB ^RL ^RLB ^RU ^SE ^SF
^SI ^SN ^SO ^SP ^SR ^ST ^SZ ^TO ^WD ^WL ^WP ^WR ^WS ^XA ^XB ^XG ^XS ^XZ
~DB ~DE ~DG ~DS ~DT ~DU ~EG ~HB ~HD ~HI ~HL ~HM ~HQ ~HS ~HU ~SD ~TA ~WC ~WL""".split())
SGD=set('usb power ezpl comm cradle mcr print interface parallel_port'.split())
ESC={'ESC !','ESC SP','ESC -','ESC E','ESC G','ESC @','GS !','GS B'}


def invariant(r):
    cmd=r['command']
    if r.get('sgd'):
        if not cmd.startswith('setvar '):
            return False
        parts=cmd[7:].split('.')
        return parts[0] in SGD and not any(
            s in cmd for s in ['reset','language','prefix','delimiter','restore','control_character'])
    op=cmd.split()[0]
    return op in (CPCL if r['protocol']=='cpcl' else ZPL)


def expected(r):
    cmd=r['command']
    n=r['expected']['bytes'][-1]
    if cmd=='ESC @':
        return '初始化，恢复设备默认值'
    flag=lambda b:'开' if b else '关'
    if cmd=='ESC !':
        value='字体 {}，倍率 {}×{}，强调{}，下划线{}'.format(
            'AB'[n%2],1+n//32%2,1+n//16%2,flag(n//8%2),flag(n>=128))
    elif cmd=='GS !':
        value='倍率 {}×{}'.format(*r['args'])
    elif cmd=='ESC SP':
        value=f'右间距 {n} 单位'
    elif cmd=='ESC -':
        value=['下划线关','下划线开，1 点','下划线开，2 点'][n%16]
    else:
        value={'ESC E':'强调','ESC G':'双重打印','GS B':'反色'}[cmd]+flag(n%2)
    return 'ESC/POS 单字节排版请求，'+value


def catalog(v,w):
    for item in rows(HERE/'catalog-inputs.tsv'):
        require(sha(v/item['file'])==item['sha256'],item['file'])
    programs=json.loads((v/'final/second/editor-inputs.json').read_text())
    seen=set()
    for i,(program,entry) in enumerate(zip(programs,rows(w/'catalog.tsv'),strict=True)):
        require(entry==dict(index=str(i),protocol=program['protocol'],framing=program['sgd'] or '-',
                            count=str(len(program['commands']))),i)
        for cmd,_ in program['commands']:
            seen.add((program['protocol'],bool(program['sgd']),cmd))
    require(len(programs)==354 and len(seen)==4521 and
            sum(len(p['commands']) for p in programs)==10549,'catalog')
    require(sum(p=='escPos' for p,_,_ in seen)==295,'escPos')


def verify(v,w):
    for lock in rows(HERE/'inputs.tsv'):
        require(sha(HERE/lock['file'])==lock['sha256'],lock['file'])
    for f,n in [('editor',24),('trace',64),('catalog',1)]:
        text=(w/(f+'.log')).read_text()
        require(text.rstrip().endswith(f'+{n}: All tests passed!') and '[E]' not in text,f)
    require('No issues found!' in (w/'analyze.log').read_text(),'analysis')
    for lock in rows(TEN/'proof.tsv'):
        if lock['file'] in {'evidence.tsv','trace.jsonl','inputs.jsonl'}:
            require(sha(v/lock['file'])==lock['sha256'],lock['file'])
    catalog(v,w)
    old=read(BASE/'ledger.tsv.gz')
    new={uid:row.copy() for uid,row in old.items()}
    require(len(old)==86748,'baseline')
    groups=defaultdict(list)
    esc=Counter()
    for (r,src,line),got,prev,stim,idx in zip(
            cases(v),log(w/'trace.jsonl'),log(v/'trace.jsonl'),log(w/'inputs.jsonl'),
            rows(v/'evidence.tsv'),strict=True):
        require(stim==stimulus(r) and idx['case']==r['id'],r['id'])
        outcome,_=observe(r,src,got)
        if r['protocol']=='escPos' and r['command'] in ESC and outcome=='encode':
            prev[2]='模拟 · '+expected(r)+' · 无直接回包'
            esc[r['command']]+=1
        require(got==prev,r['id'])
        uid=idx['syntax']
        if uid=='-' or old[uid][8]!='OPEN':
            continue
        ok=invariant(r)
        if ok:
            p=r['protocol']
            values=[r.get('state',SYNTAX[p])[k] for k in SYNTAX[p]]
            state=('ZPL {}/{}/{} {}' if p=='zpl' else 'CPCL {} {}').format(*values)
            require(got[5 if p=='cpcl' else 4]==values and got[2].split(' · ')[1]==state,r['id'])
        groups[uid].append((ok,r['id'],idx['trace']))
    require(set(esc)==ESC and len(groups)==4099,'coverage')
    with (w/'checks.tsv').open('w') as out:
        print('id\tcase\ttrace',file=out)
        for uid,items in sorted(groups.items()):
            if all(i[0] for i in items):
                new[uid][8:]=['PASS','twelfth/checks.tsv#'+uid]
                for _,case,num in items:
                    print(uid,case,num,sep='\t',file=out)
    for uid,r in new.items():
        if r[2]=='grammar' and r[3]=='escPos' and r[4] in ESC:
            require(r[8]=='OPEN',uid)
            r[8:]=['PASS','twelfth/test/esc_test.dart+editor.log']
    require(sum(r[2]=='dispute' and r[8]=='UNKNOWN' for r in new.values())==2778,'setter')
    require(sum(r[8]!=old[uid][8] for uid,r in new.items())==2400,'unexpected delta')
    (w/'cohort.tsv').write_text(summary(new))
    for line,h in enumerate(rows(HERE/'history.tsv'),2):
        fields=['P1','build','escPos',h['feature'],'-',h['model']+'/'+h['firmware'],h['limitation']]
        uid=key(*fields)
        require(uid not in new,uid)
        new[uid]=[uid,*fields,'UNKNOWN',f'twelfth/history.tsv:{line}']
    require(len(new)==86751,'new inventory')
    with (w/'ledger.tsv').open('w',newline='') as f:
        writer=csv.writer(f,delimiter='\t',lineterminator='\n')
        writer.writerow(HEADER)
        writer.writerows(new.values())
    with (w/'delta.tsv').open('w',newline='') as f:
        compare(old,new,f)
    result=summary(new)
    (w/'summary.tsv').write_text(result)
    print(esc)
    print(result.splitlines()[1])
    print('NOT ACCEPTED: historical data, SGD, parser, device, editor, preview, storage and replies')
    return 1


if __name__=='__main__':
    try:
        code=verify(*map(Path,sys.argv[1:]))
    except Exception:
        import traceback
        traceback.print_exc()
        sys.exit(2)
    sys.exit(code)
