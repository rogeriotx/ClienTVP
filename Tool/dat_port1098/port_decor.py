"""Port 6: decoracoes da store House (vasos, estatuas, trono, aquario, trofeus) vindas do 10.98,
gravadas no lugar de slots que ficaram sem uso depois do port de tapetes/fontes/flores/altares.
Mesmo criterio do port2: flags de comportamento (otb/dat) do slot antigo; do 10.98 so visual, Light e Displacement.
Uso: python port_decor.py            -> so mostra o que faria
     python port_decor.py --apply    -> grava dat/spr/items.xml (backups *.bak-antes-decor)"""
import struct, sys, os, re, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
from port2 import enc_attrs, layer0

XML = 'X:/data/items/items.xml'
BAK = '.bak-antes-decor'

# (server id pbOT, server id 10.98, nome). Slots >= 7691 tem client = server - 23; abaixo, client = server.
SPEC = [
    # flores (slot andavel, desenhado como clip, igual ao Moon Flower)
    (7941, 9982, 'bitter-smack leaf'),
    (7942, 9988, 'pink roses'),
    (7943, 10147, 'red roses'),
    (7944, 10144, 'yellow roses'),
    (7945, 10145, 'natural flower'),
    (7946, 2733, 'blooming cactus'),
    # bloqueantes (slots de altar/fonte)
    (7995, 7823, 'demon statue'),
    (7996, 7824, 'dragon statue'),
    (7997, 9948, 'dracoyle statue'),
    (7923, 8766, 'aquarium'),
    (7924, 10127, 'golden warrior trophy'),
    (7925, 10128, 'silver warrior trophy'),
    (7927, 10129, 'bronze warrior trophy'),
    # andavel e fixo (ship rudder 7220, sem uso no mapa)
    (7220, 10950, 'dragon throne'),
]


def cid(slot):
    return slot - 23 if slot >= 7691 else slot


def main(apply, only=None):
    spec = [e for e in SPEC if not only or e[0] in only]
    s2c98 = dat1098.otb_map(dat1098.SRV); it98, _, _ = dat1098.read_items(dat1098.DAT)
    spr98 = open(port.SPR1098, 'rb').read()
    dat, items, _, _ = dat800.read(port.DAT); spr8 = open(port.SPR, 'rb').read()
    scount = struct.unpack_from('<I', spr8, 4)[0]
    new_sprites = []; remap = {}

    def add(s):
        if s == 0: return 0
        if s not in remap:
            blob = port.encode_rgb(port.decode_rgba(spr98, s))
            if blob is None: remap[s] = 0
            else: new_sprites.append(blob); remap[s] = scount + len(new_sprites)
        return remap[s]

    entries = {}
    for slot, src, name in spec:
        old = items[cid(slot)]; t = it98[s2c98[src]]
        flags = {k: v for k, v in old['flags'].items() if k not in (22, 25)}
        if 'Light' in t['flags']: flags[22] = t['flags']['Light']
        if 'Displacement' in t['flags']: flags[25] = t['flags']['Displacement']
        sprites = [add(s) for s in layer0(t)]
        g = bytearray([t['w'], t['h']])
        if t['w'] > 1 or t['h'] > 1: g.append(t['exact'])
        g += bytes([1, t['px'], t['py'], t['pz'], t['frames']]) + t['anim']
        g += struct.pack('<%dI' % len(sprites), *sprites)
        entries[cid(slot)] = enc_attrs(flags) + bytes(g)
        print('%d (client %d) <- 10.98 %d %s  %dx%d frames %d  flags %s' % (
            slot, cid(slot), src, name, t['w'], t['h'], t['frames'], sorted(flags)))
    print('sprites novos:', len(new_sprites))

    out = bytearray(dat)
    for c in sorted(entries, reverse=True):
        out[items[c]['attr'][0]:items[c]['group'][1]] = entries[c]
    n = len(new_sprites); old_tab = struct.unpack_from('<%dI' % scount, spr8, 8); body = spr8[8 + 4 * scount:]
    tab = [o + 4 * n if o else 0 for o in old_tab]; pos = 8 + 4 * (scount + n) + len(body); extra = bytearray()
    for b in new_sprites: tab.append(pos + len(extra)); extra += b
    new_spr = spr8[:4] + struct.pack('<I', scount + n) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    x = open(XML, encoding='latin-1', newline='').read()
    for slot, _, name in spec:
        art = 'an' if name[0] in 'aeiou' else 'a'
        m = re.search(r'<item id="%d"[^>]*?(/>|>(.*?)</item>)' % slot, x, re.S)
        if m:
            body = m.group(2) or ''
            body = re.sub(r'\s*<attribute key="(rotateTo|fluidSource)" value="[^"]*"\s*/>', '', body)
            new = '<item id="%d" article="%s" name="%s">%s</item>' % (slot, art, name, body) if body.strip() \
                else '<item id="%d" article="%s" name="%s" />' % (slot, art, name)
            x = x[:m.start()] + new + x[m.end():]
        else:
            # faixa fromid/toid (ex.: ship rudder 7220-7227): separa o slot
            rng = [mm for mm in re.finditer(r'<item fromid="(\d+)" toid="(\d+)"([^>]*?)/>', x)
                   if int(mm.group(1)) <= slot <= int(mm.group(2))]
            assert len(rng) == 1, slot
            mm = rng[0]; a, b, rest = int(mm.group(1)), int(mm.group(2)), mm.group(3)
            nl = '\r\n' if '\r\n' in x else '\n'; parts = []
            if a < slot: parts.append('<item fromid="%d" toid="%d"%s/>' % (a, slot - 1, rest) if slot - 1 > a else '<item id="%d"%s/>' % (a, rest))
            parts.append('<item id="%d" article="%s" name="%s" />' % (slot, art, name))
            if slot < b: parts.append('<item fromid="%d" toid="%d"%s/>' % (slot + 1, b, rest) if b > slot + 1 else '<item id="%d"%s/>' % (b, rest))
            x = x[:mm.start()] + (nl + '\t').join(parts) + x[mm.end():]

    if apply:
        for f in (port.DAT, port.SPR, XML):
            bak = f + BAK
            if not os.path.exists(bak): shutil.copy2(f, bak)
        # spr primeiro: com o cliente aberto ele fica travado e nada mais e gravado
        open(port.SPR, 'wb').write(new_spr); open(port.DAT, 'wb').write(out)
        open(XML, 'w', encoding='latin-1', newline='').write(x)
        print('gravado (backups *%s)' % BAK)


if __name__ == '__main__':
    # --only=7946,7947 grava so esses slots (os outros ja aplicados)
    only = [int(v) for a in sys.argv if a.startswith('--only=') for v in a[7:].split(',')]
    main('--apply' in sys.argv, only)
