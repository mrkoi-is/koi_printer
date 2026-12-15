"""Independent expectations for single-step saved programs. No SDK imports."""
from base64 import b64decode
import sys
from corpus import DOC, SYNTAX, require

sys.path.insert(0, str(DOC.parents[2]/'tool'))
from conformance.second.zpl import verify_png

# Only parser settings, not resources, persistent settings or output pixels.
PREVIOUS = {'cpcl': {'B','VB','BARCODE','VBARCODE'}, 'zpl': {'^B0','^BO','^PR','^RLM'}}
STABLE = {
    'cpcl': set('T TEXT VT VTEXT TEXT90 TEXT180 TEXT270 LINE L BOX INVERSE-LINE '
                'IL PCX CG EG COMPRESSED-GRAPHICS EXPANDED-GRAPHICS'.split()),
    'zpl': set('^FO ^FT ^FD ^FS ^GB ^GC ^GD ^GE ^GF ^FH ^FR ^FB ^FP ^FW '
               '^FN ^FV ^BY ^A ^A@ ~PP ~PS'.split()),
}


def syntax_basis(r, src):
    p, cmd = r['protocol'], r['command']
    if p not in SYNTAX:
        return 'n/a'
    if 'after' in r['expected']:
        return 'explicit'
    if cmd in PREVIOUS[p] and src.endswith(f'/replay/{p}/cases.jsonl'):
        return 'ninth'
    if r.get('sgd'):
        if cmd in ('do device.pause','setvar device.pause','do device.unpause'):
            return 'pause'
        return 'query' if cmd.startswith('getvar ') else 'open'
    op = cmd.split(' ')[0]
    if (op in STABLE[p] or
            (p == 'zpl' and op.startswith('^B') and len(op)==3) or
            (p == 'cpcl' and op in PREVIOUS[p] | {'ML', 'MULTILINE'})):
        return 'field'
    return 'open'


def display(p, state):
    if p == 'cpcl':
        return 'CPCL {} {}'.format(*state)
    return 'ZPL {}/{}/{} {}'.format(*state)


def speed(args):
    speeds = {'A':2, 'B':3, 'C':4, 'D':6, 'E':8}
    rates = []
    for i, default in enumerate((2,6,2)):
        arg = args[i] if i < len(args) else ''
        rates.append(speeds.get(arg, arg or default))
    return ' · 请求速度（英寸/秒） 打印 {} · 走纸 {} · 回退 {}'.format(*rates)


def observe(r, src, got):
    uid, p, cmd, want = r['id'], r['protocol'], r['command'], r['expected']
    if 'error' in want:
        require(want=={'error':'argument'} and got==[uid,'rejected'], uid)
        return 'reject', 'n/a'
    require(len(got)==7 and got[:2]==[uid,'encoded'], uid)
    actual, wire = b64decode(got[6], validate=True), bytes(want['bytes'])
    if cmd == '~DY <png>':
        require(verify_png(r['args'],wire) and verify_png(r['args'],actual),uid)
    else:
        require(actual==wire, uid)
    reply = want.get('reply') is not None
    hint = '等待设备回包' if reply else '无直接回包'
    require(got[3] is reply and got[2].split(' · ')[2]==hint, uid)
    basis = syntax_basis(r,src)
    if basis not in ('n/a','open'):
        before = r.get('state',SYNTAX[p])
        after = want.get('after',before)
        a,b = ([state[k] for k in SYNTAX[p]] for state in (before,after))
        require(got[4 if p=='zpl' else 5]==b,uid)
        expected = display(p,a) + (' → '+display(p,b) if a!=b else '')
        trace = '模拟 · '+expected+' · '+hint
        require(got[2].split(' · ')[:3]==trace.split(' · '), (uid,trace,got[2]))
        if cmd=='^PR':
            require(got[2]==trace+speed(r['args']),(uid,r['args'],got[2]))
        if cmd in ('~PP','~PS') or basis=='pause':
            end = '暂停' if cmd=='~PP' or cmd.endswith('device.pause') else '解除暂停'
            require(got[2]==trace+' · 暂停状态 未知 → '+end,(uid,got[2]))
    return 'encode',basis
