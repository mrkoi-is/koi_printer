"""Independent wire and parser examples. Never import production catalogs here."""
from itertools import product


def wire(protocol, locator, command, args, payload=None, reply=None):
    if isinstance(payload, str):
        payload = payload.encode('ascii')
    args = list(map(str, args))
    return {
        'id': '/'.join([protocol, command, *args]),
        'protocol': protocol, 'source': str(locator), 'command': command, 'args': args,
        'expected': {'error': 'argument'} if payload is None else {
            'bytes': list(payload), 'reply': reply},
    }


def parse(protocol, locator, command, frame, result=None):
    return {
        'id': f'{protocol}/{command}/frame/{bytes(frame).hex()}',
        'protocol': protocol, 'source': str(locator), 'command': command, 'frame': list(frame),
        'expected': result if result is not None else {'error': 'frame'},
    }


def epson():
    # TM Printer command references, Range & Format. Where the range varies
    # by model, test the union here. This does not certify any single model.
    triple = [0, 1, 2, 48, 49, 50]
    four = [0, 1, 2, 3, 48, 49, 50, 51]
    fonts = [*four, 4, 52, 97, 98]
    for command, prefix, valid in (
        ('ESC E', b'\x1bE', range(256)), ('ESC G', b'\x1bG', range(256)),
        ('ESC J', b'\x1bJ', range(256)), ('ESC 3', b'\x1b3', range(256)),
        ('ESC d', b'\x1bd', range(256)), ('GS h', b'\x1dh', range(1, 256)),
        ('ESC -', b'\x1b-', triple), ('ESC a', b'\x1ba', triple),
        ('ESC V', b'\x1bV', triple), ('ESC T', b'\x1bT', four),
        ('GS H', b'\x1dH', four), ('ESC M', b'\x1bM', fonts), ('GS f', b'\x1df', fonts),
        ('ESC R', b'\x1bR', [*range(18), *range(66, 76), 82]),
        ('ESC t', b'\x1bt', [*range(9), *range(11, 27), *range(30, 54),
                               *range(66, 76), 82, 254, 255]),
        ('GS w', b'\x1dw', [*range(2, 7), *range(68, 77)]),
    ):
        for n in range(-1, 257):
            yield wire('escPos', command, command, [n], prefix + bytes([n]) if n in valid else None)
    # GS k, function B. The two-byte selector and escaped characters count
    # towards n. The printer generates check and stop symbols.
    for payload in (b'{A\0_', b'{B\x7f', b'{B{{', b'{C12{Babc', b'{C00{199', b'{B{S\x03',
                    b'{A{1{2{3{4', b'{B' + b'X' * 253):
        yield wire('escPos', 'GS k', 'GS k <m=73>', [payload.hex()],
                   bytes([29, 107, 73, len(payload)]) + payload)
    for invalid in (b'{C1', b'{A\x60', b'{B\x1f', b'{C12{2', b'{B{S', b'{B' + b'X' * 254):
        yield wire('escPos', 'GS k', 'GS k <m=73>', [invalid.hex()])
    for n in range(1, 5):
        yield wire('escPos', 'DLE EOT', 'DLE EOT', [n], [16, 4, n], 'escPosPolledStatus')
    for x, y in product(range(10), repeat=2):
        ok = 1 <= x <= 8 and 1 <= y <= 8
        yield wire('escPos', 'GS !', 'GS !', [x, y], [29, 33, 16 * (x-1) + y-1] if ok else None)
    for mode in (0, 1, 32, 33):
        for width in (1, 2, 256):
            data = b'\xa5' * width * (3 if mode in (32, 33) else 1)
            yield wire('escPos', 'ESC *', 'ESC *', [mode, width, data.hex()],
                       bytes([27, 42, mode]) + width.to_bytes(2, 'little') + data)
            yield wire('escPos', 'ESC *', 'ESC *', [mode, width, data.hex() + '00'])
    for args in product((0, 65535), (0, 65535), (1, 256, 65535), (1, 257, 65535)):
        yield wire('escPos', 'ESC W', 'ESC W', args,
                   b'\x1bW' + b''.join(n.to_bytes(2, 'little') for n in args))


def tspl():
    for n in range(61):
        args = [10, 10, 3, 0, 1, 1, '', f'@{n}']
        yield wire('tspl', '31,114,269', 'TEXT <expression>', args, f'TEXT 10,10,"3",0,1,1,@{n}\r\n')
        yield wire('tspl', 114, 'TEXT', args, f'TEXT 10,10,"3",0,1,1,"@{n}"\r\n')
        for step in (-999999999, 0, 1, 999999999):
            yield wire('tspl', 269, 'SET COUNTER', [n, step], f'SET COUNTER @{n} {step}\r\n')
    for n in (-1, 61):
        yield wire('tspl', 269, 'TEXT <expression>', [10, 10, 3, 0, 1, 1, '', f'@{n}'])
    for i, code in enumerate('?CDOPQRS'):
        reply = {'?': 'singleByteStatus', 'S': 'tsplExtendedStatus'}.get(code)
        yield wire('tspl', 122+i, '<ESC>!'+code, [], '\x1b!'+code, reply)
    for page, code, reply in ((135, '@', 'tsplDecimal'), (136, 'A', 'tsplDecimal'),
                              (137, 'C', 'tsplRtc'), (138, 'D', None), (139, 'E', None),
                              (140, 'F', 'tsplFiles'), (141, 'I', 'tsplCodePage'),
                              (142, 'T', 'responseWindow')):
        yield wire('tspl', page, '~!'+code, [], '~!'+code, reply)
    for page, code in ((133, '!F'), (134, '!.'), (143, 'Y'), (144, 'Z')):
        yield wire('tspl', page, '<ESC>'+(' ' if len(code) == 1 else '')+code, [], '\x1b'+code)
    for message, activity in zip(b'@`BCEFKLPW', (
            'normal', 'paused', 'backfeeding', 'cutting', 'error', 'formFeeding',
            'waitingForPrintKey', 'waitingForLabelRemoval', 'printing', 'imaging')):
        for flags in ([0, 0, 0], [1, 2, 4], [32, 8, 1]):
            yield parse('tspl', '129–131', '<ESC>!S', [2, message, *[64+n for n in flags], 3, 13, 10],
                        {'activity': activity, 'flags': flags})
    base = b'\x02@@@@\x03\r\n'
    for pos in range(8):
        yield parse('tspl', 129, '<ESC>!S', base[:pos] + b'\0' + base[pos+1:])
        yield parse('tspl', 129, '<ESC>!S', base[:pos])
    yield parse('tspl', 129, '<ESC>!S', base + base)


def cpcl():
    for page, cmd, value in ((183, '<LF>', 10), (184, '<CR>', 13), (237, '<FF>', 12),
                             (291, '<BEL>', 7), (292, '<BS>', 8)):
        yield wire('cpcl', page, cmd, [], [value])
    for page, command in ((212, 'BAR-SENSE'), (216, 'GAP-SENSE')):
        for prefix in ('', '! U1 '):
            name = prefix + command
            yield wire('cpcl', page, name, [], name + '\r\n')
            for n in range(-1, 257):
                yield wire('cpcl', page, name + ' <threshold>', [n],
                           f'{name} {n}\r\n' if 0 <= n <= 255 else None)
    for end in ('ENDML', 'ENDMULTILINE'):
        yield wire('cpcl', 125, end, [], end + '\r\n')
        for opener, sep in product(('MULTILINE', 'ML'), (' ', '\r\n')):
            option = ('NEWLINE + ' if sep != ' ' else '') + end
            args = [24, 'TEXT', 7, 0, 40, 20, 'One\nTwo', option]
            yield wire('cpcl', '124–126', opener, args,
                       f'{opener} 24{sep}TEXT 7 0 40 20\r\nOne\r\nTwo\r\n{end}\r\n')


def zebra():
    yield wire('zpl', 306, '~JK', [], '~JK')
    yield wire('zpl', 218, '~HB', [], '~HB', 'zplBattery')
    frame = b'\x0212.25,11.85,-4\x03\r\n'
    yield parse('zpl', 218, '~HB', frame, {'volts': [12.25, 11.85], 'temperature': -4})
    for cut in range(len(frame)):
        yield parse('zpl', 218, '~HB', frame[:cut])
    for invalid in (frame + frame, frame.replace(b'.25', b'.2x'), frame.replace(b',', b' ')):
        yield parse('zpl', 218, '~HB', invalid)
    for speed in (4, 6):
        yield wire('zpl', '54,326', '^PR', [speed], f'^PR{speed}')
    # pp.326–327. Values 1, 13, 14 require compatible hardware. For each
    # supported field test every rate and the omitted argument on the wire.
    rates = ['', *map(str, range(2, 15)), *'ABCDE']
    for args in product(['1', *rates], rates, rates):
        yield wire('zpl', '326–327', '^PR', args, '^PR' + ','.join(args).rstrip(','))
    for args in (['0'], ['15'], ['F'], ['2', '1'], ['2', '', '1']):
        yield wire('zpl', '326–327', '^PR', args)
    for height in (120, 193):
        yield wire('zpl', 148, '^BY', [2, '2.5', height], f'^BY2,2.5,{height}')
    flags = ('', 'Y', 'N')
    for args in product(('', *'NRIB'), ('', '1', '120', '193', '32000'),
                        flags, flags, flags, ('', *'NUAD')):
        yield wire('zpl', '94–95', '^BC', args, '^BC' + ','.join(args).rstrip(','))
    for args in (['X'], ['', '0'], ['', '32001'], ['', '', '1'], ['', '', '', '', '', 'Z']):
        yield wire('zpl', '94–95', '^BC', args)


def cases():
    return [*epson(), *tspl(), *cpcl(), *zebra()]
