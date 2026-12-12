"""Port 6: pose montada andando (8 frames) do 10.98 para os outfits de player do Tibia.dat 8.00.
No 8.00 o grupo Moving tem 2 frames; montado, a montaria tem 8 e o client estica os 2 do personagem
(1-4 frame 1, 5-8 frame 2): o corpo pula 2 px no meio do passo ("quicando").
- Moving vira 8 frames. z1 (montado) = sprites do 10.98; z0 (a pe) = frames 8.0 [0,0,1,1,0,0,1,1],
  que com 8 frames por sqm da o mesmo ritmo de pernas de antes (2 frames + GameFasterAnimations).
- So troca se o formato bater (w,h,layers,px,py,pz) e o outfit for o mesmo: forma da pose a pe parada
  (Idle z0, camada base, 4 direcoes) >= 90% igual a do 10.98. Outfit com arte propria (mage/summoner
  130/133/138/141 customizados) fica. O Idle z1 tambem vem do 10.98, para parado e andando montado
  terem os mesmos tons (no 8.00 a pose montada tinha cores levemente diferentes, e 138/141 trocadas).
- Sprites iguais aos ja existentes no outfit sao reaproveitados.
- Mapeamento explicito alvo:fonte (ex.: 138:141 141:138, no pbOT o 138 e o summoner e o 141 a mage,
  trocados em relacao ao Tibia): a pose a pe tem arte propria, entao a checagem passa a ser a forma da
  pose montada parada (Idle z1, camada base) >= 85% igual a da fonte no 10.98.
  Mage/summoner: python -I port_mounted.py --apply 130:130 133:133 138:141 141:138
Uso: python -I port_mounted.py [--apply] [looktype | alvo:fonte ...]   (backups *.bak-antes-montado; com alvo:fonte *.bak-antes-montado-mapeado)"""
import struct, sys, os, re, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port, outfits
from port_mounts import pixels_800, pixels_98

DAT, SPR = port.DAT, port.SPR
XML = 'X:/data/XML/outfits.xml'
BAK = '.bak-antes-montado'
SAME = 0.90  # fracao minima de pixels ocupados em comum na pose a pe parada (camada base)
Z0_PATTERN = [0, 0, 1, 1, 0, 0, 1, 1]


def idx(g, f, z, y, x, l, h, w):
    return ((((((f * g['pz'] + z) * g['py'] + y) * g['px'] + x) * g['layers'] + l) * g['h'] + h) * g['w'] + w)


def z_sprites(g, z, f=0):
    out = []
    for y in range(g['py']):
        for x in range(g['px']):
            for l in range(g['layers']):
                for h in range(g['h']):
                    for w in range(g['w']):
                        out.append(g['spr'][idx(g, f, z, y, x, l, h, w)])
    return out


def main(apply, only, source=None):
    source = source or {}
    dat, _, (sig, ni, no, ne, nm), _ = dat800.read(DAT)
    _, _, _, o8 = outfits.read(DAT, '800'); _, _, _, o98 = outfits.read(dat1098.DAT, '1098')
    spr = open(SPR, 'rb').read(); ssig, scount = struct.unpack_from('<II', spr, 0)
    spr98 = open(port.SPR1098, 'rb').read()
    looks = only or sorted(source) or sorted({int(x) for x in re.findall(r'looktype="(\d+)"', open(XML, encoding='latin-1').read())})

    new_sprites = []; enc = {}
    def add_sprite(sid98, index):
        if sid98 == 0: return 0
        if sid98 not in enc:
            px = pixels_98(spr98, sid98)
            hit = index.get(frozenset(px.items()))
            if hit: enc[sid98] = hit
            else:
                blob = port.encode_rgb(port.decode_rgba(spr98, sid98))
                if blob is None: enc[sid98] = 0
                else: new_sprites.append(blob); enc[sid98] = scount + len(new_sprites)
        return enc[sid98]

    replace = {}; report = []
    for lt in looks:
        a, b = o8.get(lt), o98.get(source.get(lt, lt))
        if not a: report.append('%4d: nao existe no 8.00' % lt); continue
        if not b: report.append('%4d: nao existe no 10.98, mantido' % lt); continue
        ga = {g['type']: g for g in a['groups']}; gb = {g['type']: g for g in b['groups']}
        if 0 not in ga or 1 not in ga or 0 not in gb or 1 not in gb:
            report.append('%4d: sem grupos Idle+Moving, mantido' % lt); continue
        ia, ma, ib, mb = ga[0], ga[1], gb[0], gb[1]
        dims = lambda g: (g['w'], g['h'], g['layers'], g['px'], g['py'], g['pz'])
        if dims(ma) != dims(mb) or dims(ia) != dims(ib) or ma['pz'] < 2:
            report.append('%4d: formato diferente %s x %s, mantido' % (lt, dims(ma), dims(mb))); continue
        if ma['ph'] >= 8:
            report.append('%4d: ja tem %d frames, mantido' % (lt, ma['ph'])); continue
        if mb['ph'] != 8 or ma['ph'] != 2:
            report.append('%4d: frames 8.00=%d 10.98=%d, mantido' % (lt, ma['ph'], mb['ph'])); continue
        def shape(g, pix, sp, z):
            out = set()
            for x in range(g['px']):
                for h in range(g['h']):
                    for w in range(g['w']):
                        out |= {(x, h, w, p) for p in pix(sp, g['spr'][idx(g, 0, z, 0, x, 0, h, w)])}
            return out
        z = 1 if lt in source else 0
        p, q = shape(ia, pixels_800, spr, z), shape(ib, pixels_98, spr98, z)
        sim = len(p & q) / max(1, len(p | q))
        if sim < (0.85 if z else SAME):
            report.append('%4d: pose %s so %.0f%% igual ao 10.98, mantido' % (lt, 'montada' if z else 'a pe', sim * 100)); continue

        index = {}
        for g in a['groups']:
            for s in g['spr']:
                if s: index.setdefault(frozenset(pixels_800(spr, s).items()), s)
        g = dict(ma, ph=8, anim=mb['anim'], spr=[0] * (len(ma['spr']) // ma['ph'] * 8))
        for f in range(8):
            for y in range(g['py']):
                for x in range(g['px']):
                    for l in range(g['layers']):
                        for h in range(g['h']):
                            for w in range(g['w']):
                                g['spr'][idx(g, f, 0, y, x, l, h, w)] = ma['spr'][idx(ma, Z0_PATTERN[f], 0, y, x, l, h, w)]
                                for z in range(1, g['pz']):
                                    g['spr'][idx(g, f, z, y, x, l, h, w)] = add_sprite(mb['spr'][idx(mb, f, z, y, x, l, h, w)], index)
        gi = dict(ia, spr=list(ia['spr']))
        for f in range(ia['ph']):
            for y in range(gi['py']):
                for x in range(gi['px']):
                    for l in range(gi['layers']):
                        for h in range(gi['h']):
                            for w in range(gi['w']):
                                for z in range(1, gi['pz']):
                                    gi['spr'][idx(gi, f, z, y, x, l, h, w)] = add_sprite(ib['spr'][idx(ib, min(f, ib['ph'] - 1), z, y, x, l, h, w)], index)
        body = bytearray(a['raw_attr']) + bytes([len(a['groups'])])
        for grp in a['groups']:
            body += outfits.write_group(g if grp is ma else gi if grp is ia else grp)
        replace[lt] = body
        report.append('%4d: ATUALIZADO <- 10.98 %d (pose %s %.0f%% igual)' % (lt, source.get(lt, lt), 'montada' if z else 'a pe', sim * 100))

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
        for lt in replace: assert {g['type']: g for g in chk[lt]['groups']}[1]['ph'] == 8
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    args = sys.argv[1:]
    src = dict(tuple(map(int, x.split(':'))) for x in args if ':' in x)
    if src: BAK = '.bak-antes-montado-mapeado'
    main('--apply' in args, [int(x) for x in args if x.isdigit()], src)
