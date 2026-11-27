"""Port 7: decoracoes da store House com os sprites originais do Tibia 12.x (cliente 12.61 do Desktop),
nos mesmos slots livres usados pelo port_decor.py. Os itens ficam como mobilia de store do Tibia:
bloqueiam a passagem, podem ser arrastados e girados (otb 0x8041, igual aos slots de fonte).
O spr 12.61 e RGB sem alpha, mesmo formato do 8.00: os sprites sao copiados byte a byte.
Uso: python port_decor1261.py            -> so mostra o que faria
     python port_decor1261.py --apply    -> grava Tibia.dat/spr, items.otb e items.xml (backups *.bak-antes-decor1261)"""
import struct, sys, os, re, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
from port2 import enc_attrs, layer0

DAT1261 = r'C:/Users/roger/Desktop/Cliente/data/things/1261/Tibia.dat'
SPR1261 = DAT1261.replace('Tibia.dat', 'Tibia.spr')
OTB1310 = r'C:/Users/roger/Downloads/TVP/TVP-MapEditor-main/TVP-MapEditor-main/data/1310/items.otb'  # server id -> client 12.61
OTB = 'X:/data/items/items.otb'
XML = 'X:/data/items/items.xml'
BAK = '.bak-antes-decor1261'

# (server id pbOT, server id Tibia 13.10 ou None = so ajusta flags, nome, rotateTo)
SPEC = [
    (7941, 27873, 'bitter-smack leaf', None),
    (7942, 27874, 'pink roses', None),
    (7943, 27875, 'red roses', None),
    (7944, 27876, 'yellow roses', None),
    (7945, None, 'natural flower', None),      # sprite do 10.98 (port_decor), so vira mobilia
    (7946, 27872, 'blooming cactus', None),
    (7923, 26347, 'aquarium', None),            # fish in a tank
    (7921, 28825, 'snake terrarium', None),
    (7922, 28734, 'spider terrarium', None),
    (7929, 27088, 'parrot', None),
    (7930, 27091, 'skull lamp', None),           # acesa (com luz)
    (7931, 27869, 'chameleon', None),
    (7934, 31584, 'grizzly bear', 7935),         # stuffed bear display, 2 direcoes
    (7935, 31585, 'grizzly bear', 7934),
]
# poços que sobraram sem uso e giravam para dentro dos slots acima
CLEAR_ROTATE = [7932, 7933]

OTB_FURNITURE = 0x8041            # BLOCK_SOLID | MOVEABLE | ROTATABLE
DAT_DROP = {1, 2, 3, 14, 17}      # clip/bottom/top, NotMoveable, Pickupable
DAT_NOTWALKABLE, DAT_ROTATEABLE, DAT_LIGHT = 13, 21, 22


def cid(slot):
    return slot - 23 if slot >= 7691 else slot


def otb_escape(b):
    out = bytearray()
    for x in b:
        if x in (0xFD, 0xFE, 0xFF): out.append(0xFD)
        out.append(x)
    return bytes(out)


def patch_otb(data, slots):
    """Troca flags (u32) e remove o atributo topOrder (0x2B) dos nos dos slots."""
    out = bytearray(data[:4]); i = 4; depth = 0; done = set()
    while i < len(data):
        b = data[i]
        if b == 0xFE and depth == 1:
            # no de item: le ate o 0xFF correspondente (itens nao tem filhos)
            j = i + 2; raw = bytearray()
            while data[j] != 0xFF:
                if data[j] == 0xFD: j += 1
                raw.append(data[j]); j += 1
            group = data[i + 1]; p = bytes(raw); k = 4; sid = None; attrs = []
            while k < len(p):
                a = p[k]; ln = struct.unpack_from('<H', p, k + 1)[0]; v = p[k + 3:k + 3 + ln]; k += 3 + ln
                if a == 0x10: sid = struct.unpack('<H', v[:2])[0]
                attrs.append((a, v))
            if sid in slots:
                props = struct.pack('<I', OTB_FURNITURE) + b''.join(
                    struct.pack('<BH', a, len(v)) + v for a, v in attrs if a != 0x2B)
                out += b'\xfe' + bytes([group]) + otb_escape(props) + b'\xff'; done.add(sid)
            else:
                out += data[i:j + 1]
            i = j + 1; continue
        if b == 0xFE: depth += 1; out += data[i:i + 2]; i += 2; continue
        if b == 0xFF: depth -= 1; out.append(b); i += 1; continue
        if b == 0xFD: out += data[i:i + 2]; i += 2; continue
        out.append(b); i += 1
    assert done == set(slots), set(slots) - done
    return bytes(out)


def main(apply):
    s2c = dat1098.otb_map(OTB1310); it61, _, _ = dat1098.read_items(DAT1261)
    spr61 = open(SPR1261, 'rb').read()
    dat, items, _, _ = dat800.read(port.DAT); spr8 = open(port.SPR, 'rb').read()
    scount = struct.unpack_from('<I', spr8, 4)[0]
    new_sprites = []; remap = {}

    def add(s):
        if s == 0: return 0
        if s not in remap:
            off = struct.unpack_from('<I', spr61, 8 + (s - 1) * 4)[0]
            if not off: remap[s] = 0
            else:
                size = struct.unpack_from('<H', spr61, off + 3)[0]
                new_sprites.append(spr61[off:off + 5 + size]); remap[s] = scount + len(new_sprites)
        return remap[s]

    entries = {}
    for slot, src, name, _ in SPEC:
        old = items[cid(slot)]
        flags = {k: v for k, v in old['flags'].items() if k not in DAT_DROP}
        flags[DAT_NOTWALKABLE] = True; flags[DAT_ROTATEABLE] = True
        if src is None:
            group = dat[old['group'][0]:old['group'][1]]
            info = 'so flags'
        else:
            t = it61[s2c[src]]
            flags.pop(DAT_LIGHT, None); flags.pop(25, None)
            if 'Light' in t['flags']: flags[DAT_LIGHT] = t['flags']['Light']
            if 'Displacement' in t['flags']: flags[25] = t['flags']['Displacement']
            sprites = [add(s) for s in layer0(t)]
            g = bytearray([t['w'], t['h']])
            if t['w'] > 1 or t['h'] > 1: g.append(t['exact'])
            g += bytes([1, t['px'], t['py'], t['pz'], t['frames']]) + t['anim']
            g += struct.pack('<%dI' % len(sprites), *sprites)
            group = bytes(g); info = '12.x %d (%dx%d, %d frames)' % (src, t['w'], t['h'], t['frames'])
        entries[cid(slot)] = enc_attrs(flags) + bytes(group)
        print('%d (client %d) %-18s <- %s  flags %s' % (slot, cid(slot), name, info, sorted(flags)))
    print('sprites novos:', len(new_sprites))

    out = bytearray(dat)
    for c in sorted(entries, reverse=True):
        out[items[c]['attr'][0]:items[c]['group'][1]] = entries[c]
    n = len(new_sprites); old_tab = struct.unpack_from('<%dI' % scount, spr8, 8); body = spr8[8 + 4 * scount:]
    tab = [o + 4 * n if o else 0 for o in old_tab]; pos = 8 + 4 * (scount + n) + len(body); extra = bytearray()
    for b in new_sprites: tab.append(pos + len(extra)); extra += b
    new_spr = spr8[:4] + struct.pack('<I', scount + n) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    new_otb = patch_otb(open(OTB, 'rb').read(), [s for s, *_ in SPEC])

    x = open(XML, encoding='latin-1', newline='').read()
    nl = '\r\n' if '\r\n' in x else '\n'
    for slot, _, name, rot in SPEC:
        art = 'an' if name[0] in 'aeiou' else 'a'
        m = re.search(r'<item id="%d"[^>]*?(/>|>(.*?)</item>)' % slot, x, re.S); assert m, slot
        body = re.sub(r'\s*<attribute key="(rotateTo|fluidSource)" value="[^"]*"\s*/>', '', m.group(2) or '')
        if rot: body = body.rstrip() + '%s\t\t<attribute key="rotateTo" value="%d" />%s\t' % (nl, rot, nl)
        new = '<item id="%d" article="%s" name="%s">%s</item>' % (slot, art, name, body) if body.strip() \
            else '<item id="%d" article="%s" name="%s" />' % (slot, art, name)
        x = x[:m.start()] + new + x[m.end():]
    for slot in CLEAR_ROTATE:
        m = re.search(r'(<item id="%d"[^>]*>)(.*?)(</item>)' % slot, x, re.S)
        if m:
            body = re.sub(r'\s*<attribute key="rotateTo" value="\d+"\s*/>', '', m.group(2))
            x = x[:m.start()] + m.group(1) + body + m.group(3) + x[m.end():]

    if apply:
        for f in (port.DAT, port.SPR, OTB, XML):
            bak = f + BAK
            if not os.path.exists(bak): shutil.copy2(f, bak)
        # spr primeiro: com o cliente aberto ele fica travado e nada mais e gravado
        open(port.SPR, 'wb').write(new_spr); open(port.DAT, 'wb').write(out)
        open(OTB, 'wb').write(new_otb)
        open(XML, 'w', encoding='latin-1', newline='').write(x)
        print('gravado (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
