"""Tibia Coin como item NOVO (saque de coins da store), sprites da "Tibia Coins" (22118) do Tibia 12.x.
Server 8039 -> client 8016 (regra client = server - 23; 8036-8038 ficam livres).
Item: empilhavel, pegavel, 12 frames de 100 ms com inicio aleatorio (como no 12.x).
Uso: python port_tibiacoin.py            -> so mostra o que faria e salva a previa
     python port_tibiacoin.py --apply    -> grava Tibia.dat/spr e items.otb (backups *.bak-antes-tibiacoin)"""
import struct, sys, os, shutil, json
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
from port_potions import otb_node, DAT_FLAG, OTB_MOVEABLE, OTB_PICKUPABLE, OTB_STACKABLE

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', '.claude', 'skills', 'tibia-sprite', 'scripts'))
import assets12 as A12

ASSETS12 = 'C:/Users/roger/Desktop/game_market/Sprites Recort/Sprites Recort/assets'
OTB = 'X:/data/items/items.otb'
DAT, SPR = port.DAT, port.SPR
SID, CID, SRC12 = 8039, 8016, 22118
BAK = '.bak-antes-tibiacoin'


def appearance12(item_id):
    """sprites e duracoes dos frames do item no appearances do 12.x"""
    cat = json.load(open(os.path.join(ASSETS12, 'catalog-content.json'), encoding='utf-8'))
    data = open(os.path.join(ASSETS12, next(c['file'] for c in cat if c['type'] == 'appearances')), 'rb').read()
    for f, wt, v in A12.fields(data):
        if f != 1: continue
        fs = list(A12.fields(v))
        if fs[0][0] != 1 or fs[0][2] != item_id: continue
        sprites, durs, info = [], [], {}
        for f2, _, v2 in fs:
            if f2 != 2 or sprites: continue
            for f3, _, v3 in A12.fields(v2):
                if f3 != 3: continue
                for f4, wt4, v4 in A12.fields(v3):
                    if f4 == 5: sprites += A12._packed(v4, wt4)
                    elif f4 in (1, 2, 3, 4): info[f4] = v4
                    elif f4 == 6:
                        for f5, _, v5 in A12.fields(v4):
                            if f5 == 6:
                                p = dict((a, b) for a, _, b in A12.fields(v5)); durs.append((p.get(1, 100), p.get(2, 100)))
        assert info.get(1, 1) == info.get(2, 1) == info.get(3, 1) == info.get(4, 1) == 1, info
        return sprites, durs
    raise KeyError(item_id)


def main(apply):
    A = A12.Assets(ASSETS12)
    sprites12, durs = appearance12(SRC12)
    assert len(sprites12) == len(durs) == 12, (len(sprites12), len(durs))

    dat, items, (sig, ni, no, ne, nm), _ = dat800.read(DAT)
    spr = open(SPR, 'rb').read(); ssig, scount = struct.unpack_from('<II', spr, 0)
    otb = open(OTB, 'rb').read(); s2c = dat1098.otb_map(OTB)
    assert ni == CID - 1, ('dat deveria terminar em %d (ni=%d): ja aplicado?' % (CID - 1, ni))
    assert SID not in s2c and max(s2c) < SID, ('otb ja tem %d ou maior (max %d)' % (SID, max(s2c)))

    frames = []; blobs = []
    for sid12 in sprites12:
        im = A.sprite(sid12).convert('RGBA'); assert im.size == (32, 32), im.size
        frames.append(im)
        px = [p if p[3] else None for p in im.getdata()]
        blob = port.encode_rgb(px); assert blob is not None
        blobs.append(blob)
    new_ids = [scount + 1 + k for k in range(len(blobs))]

    attr = bytes([DAT_FLAG['Stackable'], DAT_FLAG['Pickupable']]) + b'\xff'
    anim = struct.pack('<Bib', 0, 0, -1) + b''.join(struct.pack('<II', a, b) for a, b in durs)  # async, loop infinito, inicio aleatorio
    group = bytes([1, 1, 1, 1, 1, 1, len(new_ids)]) + anim + struct.pack('<%dI' % len(new_ids), *new_ids)

    item_end = items[ni]['group'][1]
    out = bytearray(dat[:item_end]) + attr + group + dat[item_end:]
    struct.pack_into('<H', out, 4, ni + 1)

    k = len(blobs); old_tab = struct.unpack_from('<%dI' % scount, spr, 8); body = spr[8 + 4 * scount:]
    tab = [o + 4 * k if o else 0 for o in old_tab]; pos = 8 + 4 * (scount + k) + len(body); extra = bytearray()
    for b in blobs: tab.append(pos + len(extra)); extra += b
    new_spr = struct.pack('<II', ssig, scount + k) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    assert otb[-1] == 0xFF
    new_otb = otb[:-1] + otb_node(SID, CID, OTB_MOVEABLE | OTB_PICKUPABLE | OTB_STACKABLE) + b'\xff'

    # previa: os 12 frames convertidos para 8.00 (sem alpha)
    from PIL import Image
    prev = Image.new('RGBA', (34 * len(frames), 34), (60, 60, 60, 255))
    for n, im in enumerate(frames):
        flat = Image.new('RGBA', (32, 32)); flat.putdata([p[:3] + (255,) if p[3] >= 128 else (0, 0, 0, 0) for p in im.getdata()])
        prev.alpha_composite(flat, (n * 34 + 1, 1))
    prev_path = os.path.join(__import__('tempfile').gettempdir(), 'tibiacoin_preview.png')
    prev.resize((prev.width * 3, prev.height * 3), Image.NEAREST).save(prev_path)

    print('server %d -> client %d | %d frames %s | sprites %d..%d | dat itens %d -> %d'
          % (SID, CID, len(new_ids), durs[0], new_ids[0], new_ids[-1], ni, ni + 1))
    if apply:
        for f in (DAT, SPR, OTB):
            if not os.path.exists(f + BAK): shutil.copy2(f, f + BAK)
        open(DAT, 'wb').write(out); open(SPR, 'wb').write(new_spr); open(OTB, 'wb').write(new_otb)
        _, it2, hdr2, _ = dat800.read(DAT); m2 = dat1098.otb_map(OTB)
        assert hdr2[1] == CID and m2[SID] == CID and it2[CID]['ph'] == 12
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
