"""Ring of Experience com sprites proprios e animados: o anel do death ring com o texto "XP".
- client 8011 (server 8034, equipado): 8 frames, texto brilhante com reflexo passando + fases do death ring equipado.
- client 8012 (server 7671, desequipado): 4 frames, texto pulsando em dourado.
O otb passa a apontar 7671 -> 8012 e 8034 -> 8011, e ganha o server 8035 -> 8012 (reservado),
para manter a regra client = server - 23 no fim da lista.
Uso: python ring_exp_xp.py            -> so gera a previa (scratch/ring_exp_xp.png e .gif)
     python ring_exp_xp.py --apply    -> grava Tibia.dat/spr e items.otb (backups *.bak-antes-ringxp)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
import proposal as P
from PIL import Image

OTB = 'X:/data/items/items.otb'
BAK = '.bak-antes-ringxp'
PREVIEW = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'ring_exp_xp_preview')

FONT = {
    'X': ['1.1', '1.1', '.1.', '1.1', '1.1'],
    'P': ['11.', '1.1', '11.', '1..', '1..'],
}
TEXT_X, TEXT_Y = 22, 1          # canto superior direito, livre no sprite do anel
OUTLINE = (24, 14, 6, 255)
DIM, GOLD, BRIGHT, WHITE = (170, 110, 20), (230, 170, 40), (255, 225, 80), (255, 250, 200)


def text_pixels():
    pts = []; x0 = TEXT_X
    for ch in 'XP':
        for y, row in enumerate(FONT[ch]):
            for x, c in enumerate(row):
                if c == '1': pts.append((x0 + x, TEXT_Y + 1 + y))
        x0 += 4
    return pts


def draw(base, color_of):
    """base: RGBA 32x32; color_of(x, y) -> RGB do pixel do texto."""
    im = base.copy(); pts = text_pixels(); s = set(pts)
    for x, y in pts:
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                q = (x + dx, y + dy)
                if q not in s and 0 <= q[0] < 32 and 0 <= q[1] < 32: im.putpixel(q, OUTLINE)
    for x, y in pts: im.putpixel((x, y), color_of(x, y) + (255,))
    return im


def frames(it, spr):
    off = P.spr(spr, it[6299]['sprites'][0], False)
    on = [P.spr(spr, s, False) for s in it[6300]['sprites']]
    unequip = [draw(off, lambda x, y, c=c: c) for c in (DIM, GOLD, BRIGHT, GOLD)]
    equip = []
    for k in range(8):
        shine = TEXT_X - 1 + k            # coluna do reflexo andando da esquerda para a direita
        def col(x, y, shine=shine):
            d = abs(x - shine)
            return WHITE if d == 0 else BRIGHT if d == 1 else GOLD
        equip.append(draw(on[(k // 2) % 2], col))
    return unequip, equip


def group(sprite_ids, ms):
    n = len(sprite_ids)
    g = bytes([1, 1, 1, 1, 1, 1, n])
    if n > 1: g += b'\x00' + struct.pack('<i', 0) + b'\x00' + struct.pack('<II', ms, ms) * n
    return g + struct.pack('<%dI' % n, *sprite_ids)


def to_px(im):
    return [im.getpixel((i % 32, i // 32)) if im.getpixel((i % 32, i // 32))[3] else None for i in range(1024)]


def preview(unequip, equip):
    os.makedirs(PREVIEW, exist_ok=True)
    bg = (90, 90, 96)
    def big(im):
        b = Image.new('RGB', (32, 32), bg); b.paste(im, (0, 0), im); return b.resize((256, 256), Image.NEAREST)
    sheet = Image.new('RGB', (8 * 132, 2 * 132), (40, 40, 44))
    for k, f in enumerate(unequip): sheet.paste(big(f).resize((128, 128), Image.NEAREST), (k * 132, 0))
    for k, f in enumerate(equip): sheet.paste(big(f).resize((128, 128), Image.NEAREST), (k * 132, 132))
    sheet.save(os.path.join(PREVIEW, 'frames.png'))
    for name, fr, ms in (('desequipado', unequip, 300), ('equipado', equip, 150)):
        g = [big(f) for f in fr]; g[0].save(os.path.join(PREVIEW, name + '.gif'), save_all=True, append_images=g[1:], duration=ms, loop=0)
    print('previa em', PREVIEW)


def patch_otb(data, client_of, add):
    root = dat1098.parse_nodes(data, 4); out = bytearray(data[:4]); i = 4; depth = 0; done = set()
    while i < len(data):
        b = data[i]
        if b == 0xFE and depth == 1:
            j = i + 2; raw = bytearray()
            while data[j] != 0xFF:
                if data[j] == 0xFD: j += 1
                raw.append(data[j]); j += 1
            p = bytes(raw); k = 4; sid = None; attrs = []
            while k < len(p):
                a = p[k]; ln = struct.unpack_from('<H', p, k + 1)[0]; v = p[k + 3:k + 3 + ln]; k += 3 + ln
                if a == 0x10: sid = struct.unpack('<H', v[:2])[0]
                attrs.append((a, v))
            if sid in client_of:
                c = struct.pack('<H', client_of[sid])
                props = p[:4] + b''.join(struct.pack('<BH', a, len(v)) + (c if a in (0x11, 0x2D) else v) for a, v in attrs)
                out += b'\xfe' + bytes([data[i + 1]]) + esc(props) + b'\xff'; done.add(sid)
                if sid == add[1]: template = (data[i + 1], p[:4], attrs)
            else:
                out += data[i:j + 1]
            i = j + 1; continue
        if b == 0xFE: depth += 1; out += data[i:i + 2]; i += 2; continue
        if b == 0xFF: depth -= 1; out.append(b); i += 1; continue
        if b == 0xFD: out += data[i:i + 2]; i += 2; continue
        out.append(b); i += 1
    assert done == set(client_of)
    new_sid, _, new_cid = add
    grp, flags, attrs = template
    props = flags + b''.join(struct.pack('<BH', a, len(v)) + (struct.pack('<H', new_sid) if a == 0x10 else
            struct.pack('<H', new_cid) if a in (0x11, 0x2D) else v) for a, v in attrs if a != 0x12)
    assert out[-1] == 0xFF
    return bytes(out[:-1]) + b'\xfe' + bytes([grp]) + esc(props) + b'\xff\xff'


def esc(b):
    out = bytearray()
    for x in b:
        if x in (0xFD, 0xFE, 0xFF): out.append(0xFD)
        out.append(x)
    return bytes(out)


def main(apply):
    dat, it, (sig, ni, no, ne, nm), _ = dat800.read(port.DAT)
    spr = open(port.SPR, 'rb').read(); ssig, scount = struct.unpack_from('<II', spr, 0)
    unequip, equip = frames(it, spr)
    preview(unequip, equip)
    assert ni == 8010, 'dat ja tem %d itens: ja aplicado?' % ni
    otb = open(OTB, 'rb').read(); m = dat1098.otb_map(OTB)
    assert m[7671] == 6299 and m[8034] == 6300 and 8035 not in m

    blobs = [port.encode_rgb(to_px(f)) for f in equip + unequip]
    ids = list(range(scount + 1, scount + 1 + len(blobs)))
    eq_ids, un_ids = ids[:len(equip)], ids[len(equip):]
    pick = b'\x11'  # Pickupable
    entries = pick + b'\xff' + group(eq_ids, 150) + pick + b'\xff' + group(un_ids, 300)  # 8011, 8012
    item_end = it[ni]['group'][1]
    out = bytearray(dat[:item_end]) + entries + dat[item_end:]
    struct.pack_into('<H', out, 4, ni + 2)

    k = len(blobs); old_tab = struct.unpack_from('<%dI' % scount, spr, 8); body = spr[8 + 4 * scount:]
    tab = [o + 4 * k if o else 0 for o in old_tab]; pos = 8 + 4 * (scount + k) + len(body); extra = bytearray()
    for b in blobs: tab.append(pos + len(extra)); extra += b
    new_spr = struct.pack('<II', ssig, scount + k) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    new_otb = patch_otb(otb, {7671: 8012, 8034: 8011}, (8035, 7671, 8012))
    print('dat itens %d -> %d | sprites novos %d' % (ni, ni + 2, k))
    if apply:
        for f in (port.DAT, port.SPR, OTB):
            if not os.path.exists(f + BAK): shutil.copy2(f, f + BAK)
        open(port.SPR, 'wb').write(new_spr); open(port.DAT, 'wb').write(out); open(OTB, 'wb').write(new_otb)
        _, it2, hdr2, _ = dat800.read(port.DAT); m2 = dat1098.otb_map(OTB)
        assert hdr2[1] == 8012 and it2[8011]['ph'] == 8 and it2[8012]['ph'] == 4
        assert m2[7671] == 8012 and m2[8034] == 8011 and m2[8035] == 8012 and len(m2) == len(m) + 1
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
