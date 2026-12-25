"""Links one object file into a small Windows program, so that building the app needs nothing but Xcode.

    link-runtime.py OBJECT PROGRAM [--icon PNG]... DLL=symbol,symbol ...

It knows what Runtime.c needs and nothing more: one 64-bit object, imports by name, no relocations at load time.
"""
import struct
import sys

IMAGE, SECTION, FILE = 0x140000000, 0x1000, 0x200


def align(x, to):
    return (x + to - 1) // to * to


def read_object(data):
    _, count, _, symbols_at, symbol_count, optional, _ = struct.unpack_from('<HHIIIHH', data, 0)
    strings = symbols_at + symbol_count * 18

    def name(raw):
        if raw[:4] != b'\0\0\0\0':
            return raw.rstrip(b'\0').decode()
        at = strings + struct.unpack('<I', raw[4:])[0]
        return data[at:data.index(b'\0', at)].decode()

    sections, symbols, i = [], [], 0
    for n in range(count):
        raw, _, _, size, at, relocations, _, amount, _, flags = struct.unpack_from('<8sIIIIIIHHI', data, 20 + optional + 40 * n)
        sections.append(dict(name=name(raw), size=size, data=data[at:at + size] if at else b'', flags=flags,
                             relocations=[struct.unpack_from('<IIH', data, relocations + 10 * r) for r in range(amount)]))
    while i < symbol_count:
        raw, value, section, _, _, extra = struct.unpack_from('<8sIhHBB', data, symbols_at + 18 * i)
        symbols += [(name(raw), value, section)] + [None] * extra
        i += 1 + extra
    return sections, symbols


def import_table(imports, rva):
    """Returns the bytes, the address of every __imp_ symbol, and where the address table is."""
    out, where, tables = bytearray(20 * (len(imports) + 1)), {}, {}
    for kind in ('names', 'addresses'):
        for dll, symbols in imports.items():
            tables[kind, dll] = len(out)
            out += bytes(8 * (len(symbols) + 1))
    first, size = min(v for k, v in tables.items() if k[0] == 'addresses'), sum(8 * (len(s) + 1) for s in imports.values())
    for n, (dll, symbols) in enumerate(imports.items()):
        for k, symbol in enumerate(symbols):
            out += bytes(len(out) % 2)
            for kind in ('names', 'addresses'):
                struct.pack_into('<Q', out, tables[kind, dll] + 8 * k, rva + len(out))
            where['__imp_' + symbol] = rva + tables['addresses', dll] + 8 * k
            out += b'\0\0' + symbol.encode() + b'\0'
        struct.pack_into('<IIIII', out, 20 * n, rva + tables['names', dll], 0, 0, rva + len(out), rva + tables['addresses', dll])
        out += dll.encode() + b'\0'
    return out, where, (rva + first, size)


def icon_resources(pngs, rva):
    """The icon macOS shows in the Dock while the game runs. Types: 3 is one picture, 14 the list of them."""
    group = struct.pack('<HHH', 0, 1, len(pngs))
    for n, png in enumerate(pngs):
        side = struct.unpack('>I', png[16:20])[0]
        group += struct.pack('<BBBBHHIH', side & 255, side & 255, 0, 0, 1, 32, len(png), n + 1)
    tree = {3: {n + 1: png for n, png in enumerate(pngs)}, 14: {1: group}}
    out, leaves = bytearray(), []

    def directory(ids):
        at = len(out)
        out.extend(struct.pack('<IIHHHH', 0, 0, 0, 0, 0, len(ids)) + bytes(8 * len(ids)))
        return at

    top = directory(tree)
    for a, (kind, items) in enumerate(tree.items()):
        middle = directory(items)
        struct.pack_into('<II', out, top + 16 + 8 * a, kind, middle | 0x80000000)
        for b, (ident, content) in enumerate(items.items()):
            low = directory([1033])
            struct.pack_into('<II', out, middle + 16 + 8 * b, ident, low | 0x80000000)
            leaves.append((low + 16, content))
    for entry, content in leaves:
        struct.pack_into('<II', out, entry, 1033, len(out))
        out.extend(struct.pack('<IIII', rva + len(out) + 16, len(content), 0, 0) + content)
        out.extend(bytes(-len(out) % 8))
    return out


def link(data, imports, pngs):
    sections, symbols = read_object(data)
    kinds = [('.text', 0x60000020, lambda s: s['flags'] & 0x20),
             ('.rdata', 0x40000040, lambda s: s['flags'] & 0x40 and not s['flags'] & 0x80000000 and s['name'] != '.pdata'),
             ('.pdata', 0x40000040, lambda s: s['name'] == '.pdata'),
             ('.data', 0xC0000040, lambda s: s['flags'] & 0x40 and s['flags'] & 0x80000000),
             ('.bss', 0xC0000080, lambda s: s['flags'] & 0x80)]
    rva, image, directories = SECTION, [], {}
    for kind, flags, belongs in kinds:
        content, size = bytearray(), 0
        for s in sections:
            if 'rva' in s or s['flags'] & 0xA00 or s['name'].startswith(('.debug', '.llvm')) or not belongs(s):
                continue                    # 0xA00: notes for the linker, not part of the program
            size = align(size, 4 if kind == '.pdata' else 64)
            s['rva'] = rva + size
            if kind != '.bss':
                content += bytes(size - len(content)) + s['data']
            size += s['size']
        if size:
            image.append((kind, flags, rva, content, size))
            if kind == '.pdata':
                directories[3] = (rva, size)
            rva = align(rva + size, SECTION)
    table, where, addresses = import_table(imports, rva)
    directories[1], directories[12] = (rva, 20 * (len(imports) + 1)), addresses
    image.append(('.idata', 0xC0000040, rva, table, len(table)))
    rva = align(rva + len(table), SECTION)
    if pngs:
        icons = icon_resources(pngs, rva)
        directories[2] = (rva, len(icons))
        image.append(('.rsrc', 0x40000040, rva, icons, len(icons)))
        rva = align(rva + len(icons), SECTION)

    def address(symbol):
        name, value, section = symbol
        if section > 0:
            return sections[section - 1]['rva'] + value
        if name not in where:
            sys.exit(f'{name} is not in any library')
        return where[name]

    for s in sections:
        if 'rva' not in s:
            continue
        content = next(c for _, _, at, c, size in image if at <= s['rva'] < at + size)
        base = next(at for _, _, at, c, _ in image if c is content)
        for offset, index, kind in s['relocations']:
            place, target = s['rva'] + offset, address(symbols[index])
            at = place - base
            if kind == 1:                   # a full address: right as it is, because the program always loads at IMAGE
                struct.pack_into('<Q', content, at, struct.unpack_from('<Q', content, at)[0] + target + IMAGE)
            elif kind == 3:                 # relative to the start of the program
                struct.pack_into('<I', content, at, struct.unpack_from('<I', content, at)[0] + target)
            elif 4 <= kind <= 9:            # relative to the next instruction
                struct.pack_into('<i', content, at, struct.unpack_from('<i', content, at)[0] + target - place - kind)
            else:
                sys.exit(f'relocation {kind} is not supported')

    entry = address(next(s for s in symbols if s and s[0] == 'start'))
    head = bytearray(1024)
    head[:2], head[0x40:0x44] = b'MZ', b'PE\0\0'
    struct.pack_into('<I', head, 0x3C, 0x40)
    struct.pack_into('<HHIIIHH', head, 0x44, 0x8664, len(image), 0, 0, 0, 240, 0x23)
    struct.pack_into('<HBBIIIIIQIIHHHHHHIIIIHHQQQQII', head, 0x58, 0x20B, 14, 0, 0, 0, 0, entry, SECTION, IMAGE, SECTION, FILE,
                     6, 0, 0, 0, 6, 0, 0, rva, len(head), 0, 2, 0x8100, 0x800000, 0x1000, 0x100000, 0x1000, 0, 16)
    for n, (at, size) in directories.items():
        struct.pack_into('<II', head, 0x58 + 112 + 8 * n, at, size)
    body = bytearray()
    for n, (name, flags, at, content, size) in enumerate(image):
        raw = align(len(content), FILE)
        struct.pack_into('<8sIIIIIIHHI', head, 0x58 + 240 + 40 * n, name.encode(), size, at, raw, len(head) + len(body) if raw else 0, 0, 0, 0, 0, flags)
        body += content + bytes(raw - len(content))
    return bytes(head + body)


if __name__ == '__main__':
    source, target, *rest = sys.argv[1:]
    pngs = [open(rest[i + 1], 'rb').read() for i, a in enumerate(rest) if a == '--icon']
    libraries = {a.split('=')[0]: a.split('=')[1].split(',') for a in rest if '=' in a}
    open(target, 'wb').write(link(open(source, 'rb').read(), libraries, pngs))
