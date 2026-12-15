"""Compare the fixed cohort against batch 12. Fail closed on gaps or drift."""
import csv
import json
from collections import defaultdict, Counter
from pathlib import Path
import sys

HERE=Path(__file__).resolve().parent
BASE=HERE.parent/'twelfth'
TEN=HERE.parent/'tenth'
sys.path.insert(0,str(TEN))
from audit import read,summary,compare
from corpus import key,cases,log,rows,sha,require,stimulus,SYNTAX
from ledger import HEADER
from oracle import observe
from importlib.util import spec_from_file_location,module_from_spec

spec=spec_from_file_location('batch12',BASE/'check.py')
prior=module_from_spec(spec)
spec.loader.exec_module(prior)

# Only verify parser coordinates. No device effects inferred.
CPCL=set("""! <BEL> <BS> <CR> <ESC>I <ESC>N <ESC>V <ESC>g <ESC>h <ESC>i
<ESC>p <ESC>v <FF> <LF> AUTO-PACE AUTOCAL BAR-SENSE BAT-INDICATOR BAUD
BI CHECKSUM CONCAT DEL DELETE DIR DUMP-IMAGE END ENDAZTEC ENDCONCAT
ENDDATAMATRIX ENDMAXICODE ENDML ENDMULTILINE ENDPDF ENDQR FEED FILE FORM
GAP-SENSE IMAGE JOURNAL LABEL LP-ORIENT MAX-LABEL-HEIGHT MCR MCR-CAN MCR-QUERY
MOVE MULTI NAME NO-PACE OLB ON-FEED ON-INDEX-MARK-ERROR ON-LOW-BATTERY
ON-OUT-OF-PAPER OOP PA PACE PAPER-JAM PJ POSTFEED PREFEED PRESENT-AT PRINT
SET-TOF SETFF SETLP SETLP-BUFFER SETLP-TIMEOUT TEMP-MOVE TIMEOUT TURN TYPE
VCHECKSUM VCONCAT VERSION WAIT BEEP CENTER CHAR-SET CONTRAST COUNTRY FG
FONT-GROUP GETVAR SETSP SPEED TONE CISDF CISDFCRC16 CISDFRCRC16""".split())
ZPL=set('! ^DF ^JM ^JS ^ZZ ~DN ~JA ~JF ~JK ~JL ~JN ~JO ~JP ~JQ ~JX ~KB ~NC ~NR ~NT ~PH ~PL ~PM ~PR ~RO ~WR'.split())
SGD_PREFIX=('alerts.','weblink.ip.','weblink.logging.','device.position.',
            'device.syslog.','device.applicator.','device.light.','device.user_',
            'zbi.control.variable_','zbi.control.line_','zbi.control.add_breakpoint',
            'zbi.control.clear_breakpoints','zbi.control.delete_breakpoint')
SGD_EXACT=set("""device.company_contact device.location device.friendly_name device.orientation
device.diagnostic_print device.download_connection_timeout device.download_interactive_mode
device.allow_firmware_downloads device.allow_non_display_numeric_comparison
device.sensor_profile device.sensor_profile_select device.sensor_select
device.set_clock_to_build_date device.frontpanel.feedenabled device.frontpanel.line1
device.frontpanel.line2 device.reset_button_enable device.internal_wired_setting_location
display.language capture.channel1.max_length capture.channel1.port
file.dir file.dir_format file.type file.delete bluetooth.clear_bonding_cache
display.calibrate ezpl.manual_calibration formats.cancel_all head.element_test
media.cut_now media.present.eject mqtt.logging.clear rfid.log.clear zpl.calibrate
usb.mirror.reset_delay zpl.label_length zpl.label_length_always zpl.label_orientation
zpl.left_position zpl.relative_darkness zbi.program_list zbi.reseller_key""".split())


def basis(r):
    command=r['command']
    if r.get('sgd'):
        op,_,name=command.partition(' ')
        if op in ('do','setvar') and (name.startswith(SGD_PREFIX) or name in SGD_EXACT):
            return 'sgd-setting'
        return None
    if r['protocol']=='zpl':
        return 'zpl-field' if command.split()[0] in ZPL or (
            command=='^JU' and r['args']==['S']) else None
    op=command.removeprefix('! U1 ').removeprefix('! ').split()[0]
    if op in CPCL or command in {'! U','! U1','! UTILITIES'}:
        return 'cpcl-field'
    if op.lower()=='setvar' and r['args'][:1]==['comm.baud']:
        return 'cpcl-baud'
    return None


SINGLE={'ESC L':'页模式，请求页模式，须在行首','ESC S':'标准模式',
        'CAN':'页模式下清除当前区域','ESC FF':'页模式下打印并保留页缓冲',
        **{k:'换页效果取决于设备模式' for k in ('FF','FF (in Page mode)','FF (in Standard mode)')}}
CHOICE={'ESC T':['页方向 '+d for d in ('从左向右','从下向上','从右向左','从上向下')],
        'ESC a':['标准对齐 '+d+'，标准模式行首有效' for d in ('左对齐','居中','右对齐')],
        'ESC V':['标准旋转 '+d for d in ('关','90°','90°（间距依机型）')]}
ESC=set(SINGLE)|set(CHOICE)|{'ESC {'}


def page(r):
    cmd=r['command']
    n=r['expected']['bytes'][-1]
    if cmd=='ESC {':
        part='标准倒置'+('开' if n%2 else '关')+'，标准模式行首有效'
    elif cmd in SINGLE:
        part=SINGLE[cmd]
    else:
        part=CHOICE[cmd][n%16]
    return '模拟 · ESC/POS 单字节排版请求，'+part+' · 无直接回包'


def suites(v,w):
    for item in rows(HERE/'inputs.tsv'):
        require(sha(HERE/item['file'])==item['sha256'],item['file'])
    for item in rows(TEN/'proof.tsv'):
        if item['file'] in ('trace.jsonl','inputs.jsonl','evidence.tsv'):
            require(sha(v/item['file'])==item['sha256'],item['file'])
    require('No issues found!' in (w/'analyze.log').read_text(),'analysis')
    for f,n in [('trace',64),('editor',24),('state',15),*((f'catalog-{i}',1) for i in range(3))]:
        text=(w/(f+'.log')).read_text()
        require(text.rstrip().endswith(f'+{n}: All tests passed!') and '[E]' not in text,f)
    ordered={}
    for i in range(3):
        entries=list(rows(w/f'catalog-{i}.tsv'))
        require([int(e['index']) for e in entries]==list(range(i,354,3)),i)
        ordered.update({int(e['index']):e for e in entries})
    with (w/'catalog.tsv').open('w',newline='') as f:
        writer=csv.DictWriter(f,fieldnames=['index','protocol','framing','count'],delimiter='\t',lineterminator='\n')
        writer.writeheader()
        writer.writerows(ordered[i] for i in range(354))
    prior.catalog(v,w)


def verify(v,w):
    suites(v,w)
    old=read(BASE/'ledger.tsv.gz')
    new={uid:r.copy() for uid,r in old.items()}
    require(len(old)==86751 and sum(r[8]=='PASS' for r in old.values())==58595,'baseline')
    groups=defaultdict(list)
    count=Counter()
    for (r,src,line),got,prev,stim,idx in zip(
            cases(v),log(w/'trace.jsonl'),log(v/'trace.jsonl'),log(w/'inputs.jsonl'),
            rows(v/'evidence.tsv'),strict=True):
        require(stim==stimulus(r) and idx['case']==r['id'],r['id'])
        outcome,_=observe(r,src,got)
        if r['protocol']=='escPos' and outcome=='encode':
            if r['command'] in prior.ESC:
                prev[2]='模拟 · '+prior.expected(r)+' · 无直接回包'
            if r['command'] in ESC:
                prev[2]=page(r)
                count[r['command']]+=1
        require(got==prev,(r['id'],got[2:3],prev[2:3]))
        uid=idx['syntax']
        if uid=='-' or old[uid][8]!='OPEN':
            continue
        why=basis(r)
        if why:
            p=r['protocol']
            state=[r.get('state',SYNTAX[p])[k] for k in SYNTAX[p]]
            label=('ZPL {}/{}/{} {}' if p=='zpl' else 'CPCL {} {}').format(*state)
            require(got[5 if p=='cpcl' else 4]==state and got[2].split(' · ')[1]==label,r['id'])
        groups[uid].append((why,r['id'],idx['trace']))
    require(len(groups)==1707 and sum(map(len,groups.values()))==2988,'parser inventory')
    require(set(count)==ESC,count)
    with (w/'checks.tsv').open('w') as stream:
        print('id\tbasis\tcase\ttrace',file=stream)
        for uid,items in sorted(groups.items()):
            if all(i[0] for i in items):
                new[uid][8:]=['PASS','thirteenth/checks.tsv#'+uid]
            for why,sample,line in items:
                print(uid,why or 'OPEN',sample,line,sep='\t',file=stream)
    for uid,r in new.items():
        if r[2]=='grammar' and r[3]=='escPos' and r[4] in ESC:
            require(r[8]=='OPEN',uid)
            r[8:]=['PASS','thirteenth/test/state_test.dart+state.log']
    require(sum(r[2]=='dispute' and r[8]=='UNKNOWN' for r in new.values())==2778,'setter')
    (w/'cohort.tsv').write_text(summary(new))
    for line,h in enumerate(rows(HERE/'history.tsv'),2):
        fields=['P1','build','escPos',h['feature'],'-',h['model']+'/'+h['firmware'],'面板功能与指令等价性待证']
        uid=key(*fields)
        require(uid not in new,uid)
        new[uid]=[uid,*fields,'UNKNOWN',f'thirteenth/history.tsv:{line}']
    require(len(new)==86754,'history')
    with (w/'ledger.tsv').open('w',newline='') as f:
        writer=csv.writer(f,delimiter='\t',lineterminator='\n')
        writer.writerow(HEADER)
        writer.writerows(new[k] for k in sorted(new))
    with (w/'delta.tsv').open('w',newline='') as f:
        compare(old,new,f)
    result=summary(new)
    (w/'summary.tsv').write_text(result)
    print(count)
    print(result.splitlines()[1])
    print('NOT ACCEPTED: outstanding history, SGD, syntax, device, replies, storage, editor and preview')
    return 1


if __name__=='__main__':
    try:
        code=verify(*map(Path,sys.argv[1:]))
    except Exception:
        import traceback
        traceback.print_exc()
        sys.exit(2)
    sys.exit(code)
