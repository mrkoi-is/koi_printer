"""Build a conservative register. Only audit.py may publish a verified result."""
from collections import Counter, defaultdict
from itertools import product
import csv
import re
import json

from corpus import DOC, ROOT, cases, key, log, require, rows, stimulus
from oracle import observe

HEADER = 'id stage check route command framing subject rule status evidence'.split()
MODES = ['crLf','space','batch']
SCOPES = {'P2':'grammar', 'P4':'device', 'P7':'editor', 'P8':'preview'}


class Register:
    def __init__(self):
        self.data = {}
        self.refs = defaultdict(set)

    def add(self, stage, check, route, cmd, framing, subject, rule, status, ref):
        fields = (stage,check,route,cmd,framing,subject,rule)
        uid = key(*fields)
        require(status in {'PASS','OPEN','UNKNOWN'},uid)
        if uid in self.data:
            require(self.data[uid][:7]==fields and self.data[uid][-1]==status,uid)
        self.data[uid] = (*fields,status)
        self.refs[uid].add(ref)
        return uid

    def save(self, out):
        with (out/'ledger.tsv').open('w',newline='') as file:
            w = csv.writer(file,delimiter='\t',lineterminator='\n')
            w.writerow(HEADER)
            for uid, fields in sorted(self.data.items()):
                w.writerow([uid,*fields,';'.join(sorted(self.refs[uid]))])


def commands(out, book):
    editor = {r['用例'] for r in rows(out/'confirmed-replay/positive-editor.tsv')}
    require(len(editor)==53083,'editor IDs')
    additional = {(p['protocol'],p['sgd']) for p in
                  json.loads((out/'final/second/editor-inputs.json').read_text())
                  if ['getvar wlan.region_code',[]] in p['commands']}
    require(additional==set(product(['cpcl','zpl'],MODES)), 'region editor')
    matrix = {(r['entry'],r['id']):i for i,r in
              enumerate(rows(out/'final/second/form-matrix.tsv'),2)}
    require(len(matrix)==4521,'forms')
    covered, counts = set(), Counter()
    with (out/'evidence.tsv').open('w',newline='') as f:
        w = csv.writer(f,delimiter='\t',lineterminator='\n')
        w.writerow('case file line trace rule syntax basis'.split())
        inputs = zip(cases(out),log(out/'inputs.jsonl'),log(out/'trace.jsonl'),strict=True)
        for i,((r,src,line),stim,got) in enumerate(inputs,1):
            require(stim==stimulus(r),r['id'])
            result,basis = observe(r,src,got)
            counts[result,basis]+=1
            if '/surplus/' in src:
                require(result=='reject', r['id'])
                w.writerow([r['id'],src,line,i,'surplus','-',basis])
                continue
            sgd = r.get('sgd')
            route = r['protocol'] + ('.sgd' if sgd else '')
            cmd = r['command']
            form = route,cmd
            require(form in matrix, form)
            fields = (route,cmd,sgd or '-',str(r['source']),r['rule'])
            branch = book.add('P2',result,*fields,'PASS','evidence.tsv#rule')
            syntax = '-'
            if result=='encode':
                covered.add(form)
                if src.startswith('final/'):
                    require(cmd=='getvar wlan.region_code' and sgd,r['id'])
                    additional.remove((r['protocol'],sgd))
                else:
                    editor.remove(r['id'])
                if basis!='n/a':
                    syntax = book.add('P4','parser',*fields,
                                      'OPEN' if basis=='open' else 'PASS','evidence.tsv#syntax')
                if r['expected'].get('reply') is not None:
                    book.add('P5','reply',route,cmd,sgd or '-','-','完整分帧、异常及归属',
                             'OPEN',f'final/second/form-matrix.tsv:{matrix[form]}')
                if cmd=='^PR' and route=='zpl':
                    book.add('P8','speed',*fields,'PASS','evidence.tsv#rule='+branch)
            w.writerow([r['id'],src,line,i,branch,syntax,basis])
    require(not additional and not editor and covered==matrix.keys(), ('unmatched',len(editor),len(covered)))
    require(counts['encode','explicit']==1725 and counts['encode','ninth']==8742,counts)
    for (route,cmd),n in matrix.items():
        for stage,domain in SCOPES.items():
            book.add(stage,domain,route,cmd,'*','-','适用性与全部分支复核',
                     'OPEN',f'final/second/form-matrix.tsv:{n}')
    for i,r in enumerate(rows(out/'confirmed-replay/direct-reply.tsv'),2):
        if r['类别']=='context':
            book.add('P5','context',r['协议'],r['命令'],'-','-',r['依据'],
                     'OPEN',f'confirmed-replay/direct-reply.tsv:{i}')
    for i,r in enumerate(rows(out/'limits/endpoints.tsv'),2):
        book.add('P2','endpoint',r['入口'],r['命令'],'-',r['语法页'],
                 '/'.join(r[k] for k in ['槽位','字段','目标','字面值','结果']),
                 'PASS',f'limits/endpoints.tsv:{i}')
    print('Observations',dict(counts))


def history(out, book):
    require((out/'version-observed.tsv').read_bytes()==(DOC/'sixth/versions.tsv').read_bytes(),
            'threshold fixture')
    for i,r in enumerate(rows(out/'version-observed.tsv'),2):
        book.add('P1','version','tspl',r['命令'],'-',r['固件'],
                 r['参数']+' '+r['结论'],'PASS',f'sixth/versions.tsv:{i}+version-final.log')
    for i,r in enumerate(rows(ROOT/'history.tsv'),2):
        book.add('P1','build','zpl','^PR','-',r['model']+'/'+r['version'],
                 r['check'],r['status'],f'tenth/history.tsv:{i}')
    for i,r in enumerate(rows(DOC/'seventh/zt610.tsv'),2):
        for p,f,value in product(['cpcl','zpl'], MODES, ['getvar','enabled','disabled']):
            book.add('P1','calibration',p+'.sgd','media.small_label.enhanced_length_calibration',
                     f,r['model']+'/'+r['build'],value,'PASS',f'seventh/zt610.tsv:{i}+sgd.log')
    for i,r in enumerate(rows(out/'targets.tsv'),2):
        for name,cmd in [('menulock','SET MENULOCK'),('export','EXPORT CONFIG'),('response','SET RESPONSE')]:
            target = r['model']+'/'+r['firmware']
            book.add('P1','threshold','tspl',cmd,'-',target,'双模式策略 '+r[name],
                     'PASS',f'targets.tsv:{i}+targets.log')
            book.add('P1','historical','tspl',cmd,'-',target,'候选机型与构建适用性',
                     'UNKNOWN',f'targets.tsv:{i}')
    manual = (DOC.parents[2]/'build/quality/full-command-reference/zpl.txt').read_text()
    for i,r in enumerate(rows(ROOT/'hc100.tsv'),2):
        page = r['page']
        part = manual.split(f'--- PAGE {page} ---')[1].split('--- PAGE')[0]
        require('HC100' in part and (r['status']=='PASS')==(r['command']=='^PR'),page)
        ref = f'tenth/hc100.tsv:{i}+zpl.txt:{page}'
        book.add('P1','model','zpl',r['command'],'-','HC100',r['check'],r['status'],
                 ref+('+tenth-workflows.log' if r['status']=='PASS' else ''))
    before = len(book.data)
    for i,r in enumerate(rows(DOC/'third/disputes.tsv'),2):
        if r['操作']=='setvar device.unpause':
            book.add('P3','dispute',r['入口']+'.sgd',r['操作'],r['封装'],r['机型']+'/'+r['固件'],
                     'setter 适用性','UNKNOWN',f'third/disputes.tsv:{i}')
    for i,r in enumerate(rows(out/'disputes.tsv'),2):
        book.add('P3','dispute',r['protocol']+'.sgd','setvar device.unpause',
                 r['framing'],r['model']+'/'+r['build'],'setter 适用性','UNKNOWN',f'disputes.tsv:{i}')
    require(len(book.data)-before==2778,'SGD coverage drift')


def workflows(out, book):
    require('No issues found!' in (out/'tenth-analyze.log').read_text(),'analysis')
    for suite,n in [('trace',1),('workflows',31),('transitions',7)]:
        text = (out/f'tenth-{suite}.log').read_text()
        require(text.rstrip().endswith(f'+{n}: All tests passed!') and '[E]' not in text,suite)
        if suite=='trace':
            continue
        tests = re.findall(r'^\S+ \+\d+: (P\d) (.+)$',text,re.M)
        require(len(set(tests))==len(tests)==n,'workflow identities')
        for stage,name in tests:
            book.add(stage,'workflow','app','-','-','-',name,'PASS',f'tenth-{suite}.log')
    for i,r in enumerate(rows(ROOT/'gaps.tsv'),2):
        require(r['status']=='open',r)
        book.add(r['stage'],'scope','*','*','*','-',r['id'],'OPEN',f'tenth/gaps.tsv:{i}')


def build(out):
    book = Register()
    commands(out,book)
    history(out,book)
    workflows(out,book)
    book.save(out)
