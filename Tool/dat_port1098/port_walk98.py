"""Port 7: pose a pe (z0) do 10.98 para os outfits de player do Tibia.dat 8.00.
Depois do port_mounted.py o Moving ja tem 8 frames, mas a pose a pe repete os 2 frames 8.0
([0,0,1,1,0,0,1,1]). Aqui z0 (Idle e Moving, todos os addons) vem do 10.98: passada de 8 frames.
- So outfits com Moving de 8 frames nos dois dats, mesmo formato (w,h,layers,px,py,pz) e mesma arte:
  forma da pose a pe parada (Idle z0, camada base) >= 90% igual a do 10.98.
  Mage/summoner customizados (130/133/138/141) ficam de fora por esse criterio.
- z1 (montado) nao muda (ja veio do 10.98 no port_mounted.py). Atributos do 8.00 mantidos.
- Sprites iguais aos ja existentes no outfit sao reaproveitados.
Uso: python -I port_walk98.py [--apply] [looktype ...]   (backups *.bak-antes-walk98)"""
import struct, sys, os, re, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port, outfits
from port_mounts import pixels_800, pixels_98
from port_mounted import idx

DAT, SPR = port.DAT, port.SPR
XML = 'X:/data/XML/outfits.xml'
BAK = '.bak-antes-walk98'
SAME = 0.90


def main(apply, only):
    dat, _, (sig, ni, no, ne, nm), _ = dat800.read(DAT)
    _, _, _, o8 = outfits.read(DAT, '800'); _, _, _, o98 = outfits.read(dat1098.DAT, '1098')
    spr = open(SPR, 'rb').read(); ssig, scount = struct.unpack_from('<II', spr, 0)
    spr98 = open(port.SPR1098, 'rb').read()
    looks = only or sorted({int(x) for x in re.findall(r'looktype="(\d+)"', open(XML, encoding='latin-1').read())})

    new_sprites = []; enc = {}
    def add_sprite(sid98, index):
        if sid98 == 0: return 0
        if sid98 not in enc:
            hit = index.get(frozenset(pixels_98(spr98, sid98).items()))
            if hit: enc[sid98] = hit
            else:
                blob = port.encode_rgb(port.decode_rgba(spr98, sid98))
                if blob is None: enc[sid98] = 0
                else: new_sprites.append(blob); enc[sid98] = scount + len(new_sprites)
        return enc[sid98]

    def shape(g, pix, sp):
        out = set()
        for x in range(g['px']):
            for h in range(g['h']):
                for w in range(g['w']):
                    out |= {(x, h, w, p) for p in pix(sp, g['spr'][idx(g, 0, 0, 0, x, 0, h, w)])}
        return out

    def copy_z0(g8, g98, index):
        g = dict(g8, spr=list(g8['spr']))
        for f in range(g['ph']):
            for y in range(g['py']):
                for x in range(g['px']):
                    for l in range(g['layers']):
                        for h in range(g['h']):
                            for w in range(g['w']):
                                g['spr'][idx(g, f, 0, y, x, l, h, w)] = add_sprite(g98['spr'][idx(g98, f, 0, y, x, l, h, w)], index)
        return g

    dims = lambda g: (g['w'], g['h'], g['layers'], g['px'], g['py'], g['pz'], g['ph'])
    replace = {}; report = []
    for lt in looks:
        a, b = o8.get(lt), o98.get(lt)
        if not a or not b: report.append('%4d: nao existe nos dois dats' % lt); continue
        ga = {g['type']: g for g in a['groups']}; gb = {g['type']: g for g in b['groups']}
        if set(ga) != {0, 1} or set(gb) != {0, 1}:
            report.append('%4d: sem grupos Idle+Moving, mantido' % lt); continue
        if dims(ga[0]) != dims(gb[0]) or dims(ga[1]) != dims(gb[1]) or ga[1]['ph'] != 8:
            report.append('%4d: formato/frames diferentes %s x %s, mantido' % (lt, dims(ga[1]), dims(gb[1]))); continue
        p, q = shape(ga[0], pixels_800, spr), shape(gb[0], pixels_98, spr98)
        sim = len(p & q) / max(1, len(p | q))
        if sim < SAME:
            report.append('%4d: pose a pe so %.0f%% igual ao 10.98 (arte propria), mantido' % (lt, sim * 100)); continue
        index = {}
        for g in a['groups']:
            for s in g['spr']:
                if s: index.setdefault(frozenset(pixels_800(spr, s).items()), s)
        new = {0: copy_z0(ga[0], gb[0], index), 1: copy_z0(ga[1], gb[1], index)}
        body = bytearray(a['raw_attr']) + bytes([len(a['groups'])])
        for grp in a['groups']:
            body += outfits.write_group(new[grp['type']])
        replace[lt] = body
        report.append('%4d: ATUALIZADO (pose a pe %.0f%% igual ao 10.98)' % (lt, sim * 100))

    print('\n'.join(report))
    out = bytearray(dat)
    for oid in sorted(replace, reverse=True):
        a, b = o8[oid]['span']; out[a:b] = replace[oid]
    k = len(new_sprites); shift = 4 * k
    tab = [o + shift if o else 0 for o in struct.unpack_from('<%dI' % scount, spr, 8)]
    body = spr[8 + 4 * scount:]; pos = 8 + 4 * (scount + k) + len(body); extra = bytearray()
    for b in new_sprites: tab.append(pos + len(extra)); extra += b
    new_spr = struct.pack('<II', ssig, scount + k) + struct.pack('<%dI' % len(tab), *tab) + body + extra
    print('outfits atualizados %d | sprites novos %d (%d -> %d)' % (len(replace), k, scount, scount + k))

    if apply and replace:
        for f in (DAT, SPR):
            if not os.path.exists(f + BAK): shutil.copy2(f, f + BAK)
        data = {DAT: out, SPR: new_spr}
        for f, b in data.items(): open(f + '.tmp', 'wb').write(b)
        done = []
        try:
            for f in (SPR, DAT): os.replace(f + '.tmp', f); done.append(f)
        except PermissionError:
            for f in done: shutil.copy2(f + BAK, f)
            for f in data:
                if os.path.exists(f + '.tmp'): os.remove(f + '.tmp')
            sys.exit('arquivo travado (feche o cliente); nada foi alterado')
        _, h2, _, chk = outfits.read(DAT, '800'); dat800.read(DAT)
        assert h2[2] == no and len(chk) == no
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    args = sys.argv[1:]
    main('--apply' in args, [int(x) for x in args if x.isdigit()])
