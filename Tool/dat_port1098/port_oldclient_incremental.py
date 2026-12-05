"""Leva para o Tibia.dat/spr do old pbOT client o que o TVP tem e o old nao, partindo do dat ATUAL do old.

Diferente do port_oldclient_tail.py (que reconstroi os itens a partir do backup *.bak-antes-tibiacoin),
este nao desfaz nada do que ja foi feito no old depois (outfits novos/alterados, mounts etc.):
  * itens: os que nao existem no old (id > ultimo item do old) e os que tem atributos, geometria ou
    imagens diferentes do TVP (comparando os bytes das sprites, nao os ids);
  * outfits: os que estao vazios no old e tem sprite no TVP (ex.: 322 hellspawn).
Sprites: id que existe nos dois .spr com os mesmos bytes fica igual; o resto e anexado no fim do .spr do old.
Uso: python port_oldclient_incremental.py [--apply] [--bak SUFIXO]   (padrao: .bak-antes-incremental)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, outfits

TVP = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'things', '800'))
OLD = 'C:/Users/roger/Downloads/king-baiak(Otclient)/old_pbOT_Client/data/things/800'


def spr_table(spr):
    sig, count = struct.unpack_from('<II', spr, 0)
    return sig, count, struct.unpack_from('<%dI' % count, spr, 8)


def spr_blob(spr, table, sid):
    if sid == 0 or sid > len(table) or table[sid - 1] == 0:
        return None
    o = table[sid - 1]
    size = struct.unpack_from('<H', spr, o + 3)[0]
    return spr[o:o + 5 + size]


def filled(o):
    return any(s for g in o['groups'] for s in g['spr'])


def main(apply, bak):
    tdat, thdr, titem_end, tout = outfits.read(os.path.join(TVP, 'Tibia.dat'), '800')
    _, titems, _, _ = dat800.read(os.path.join(TVP, 'Tibia.dat'))
    odat, ohdr, oitem_end, oout = outfits.read(os.path.join(OLD, 'Tibia.dat'), '800')
    _, oitems, _, _ = dat800.read(os.path.join(OLD, 'Tibia.dat'))
    tspr = open(os.path.join(TVP, 'Tibia.spr'), 'rb').read()
    ospr = open(os.path.join(OLD, 'Tibia.spr'), 'rb').read()
    _, _, ttab = spr_table(tspr)
    osig, ocount, otab = spr_table(ospr)
    assert thdr[0] == ohdr[0], 'assinatura de dat diferente'
    assert thdr[1] >= ohdr[1], 'old client tem mais itens que o TVP'
    last = thdr[1]

    def item_sig(d, it, spr, tab):
        return (d[it['attr'][0]:it['attr'][1]], d[it['group'][0]:it['group'][1] - 4 * len(it['sprites'])],
                [spr_blob(spr, tab, s) for s in it['sprites']])

    changed = [c for c in range(100, last + 1)
               if c > ohdr[1] or item_sig(tdat, titems[c], tspr, ttab) != item_sig(odat, oitems[c], ospr, otab)]
    new_outfits = [o for o in sorted(tout) if filled(tout[o]) and (o not in oout or not filled(oout[o]))]
    assert all(o in oout for o in new_outfits), 'outfit novo alem do fim do old: nao suportado'

    remap, extra_blobs, kept = {0: 0}, [], 0

    def add(sid):
        nonlocal kept
        if sid not in remap:
            blob = spr_blob(tspr, ttab, sid)
            if blob is None:
                remap[sid] = 0
            elif spr_blob(ospr, otab, sid) == blob:
                remap[sid] = sid; kept += 1
            else:
                remap[sid] = ocount + len(extra_blobs) + 1
                extra_blobs.append(blob)
        return remap[sid]

    # itens
    block = bytearray()
    for cid in range(100, last + 1):
        if cid not in changed:
            it = oitems[cid]
            block += odat[it['attr'][0]:it['group'][1]]
            continue
        it = titems[cid]
        n = len(it['sprites'])
        b = bytearray(tdat[it['attr'][0]:it['group'][1]])
        struct.pack_into('<%dI' % n, b, len(b) - 4 * n, *[add(s) for s in it['sprites']])
        block += b

    # outfits: os do old, com os vazios trocados pelos do TVP
    out_block = bytearray()
    for oid in range(1, ohdr[2] + 1):
        a, b = oout[oid]['span']
        if oid not in new_outfits:
            out_block += odat[a:b]
            continue
        t = tout[oid]
        out_block += t['raw_attr'] + bytes([len(t['groups'])])
        for g in t['groups']:
            out_block += outfits.write_group(dict(g, spr=[add(s) for s in g['spr']]))

    tail = odat[oout[ohdr[2]]['span'][1]:]  # efeitos e misseis do old
    new_dat = bytearray(odat[:12]) + block + out_block + tail
    struct.pack_into('<H', new_dat, 4, last)

    k = len(extra_blobs)
    body = ospr[8 + 4 * ocount:]
    tab = [o + 4 * k if o else 0 for o in otab]
    pos = 8 + 4 * (ocount + k) + len(body)
    extra = bytearray()
    for blob in extra_blobs:
        tab.append(pos + len(extra)); extra += blob
    new_spr = struct.pack('<II', osig, ocount + k) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    print('itens: %d trocados/novos %s | outfits: %s | sprites: %d reaproveitadas, %d anexadas (%d..%d)'
          % (len(changed), (changed[0], changed[-1]) if changed else '', new_outfits, kept, k, ocount + 1, ocount + k))
    print('itens:', changed)
    if not apply:
        return

    for name in ('Tibia.dat', 'Tibia.spr'):
        f = os.path.join(OLD, name)
        if not os.path.exists(f + bak):
            shutil.copy2(f, f + bak)
    for name, data in (('Tibia.dat', new_dat), ('Tibia.spr', new_spr)):
        tmp = os.path.join(OLD, name + '.tmp')
        open(tmp, 'wb').write(data)
        os.replace(tmp, os.path.join(OLD, name))

    # relê e confere
    d2, h2, _, o2 = outfits.read(os.path.join(OLD, 'Tibia.dat'), '800')
    _, i2, _, _ = dat800.read(os.path.join(OLD, 'Tibia.dat'))
    spr2 = open(os.path.join(OLD, 'Tibia.spr'), 'rb').read(); _, _, tab2 = spr_table(spr2)
    assert h2[1] == last and h2[2:] == ohdr[2:]
    for cid in range(100, last + 1):
        ref = (tdat, titems[cid], tspr, ttab) if cid in changed else (odat, oitems[cid], ospr, otab)
        assert item_sig(d2, i2[cid], spr2, tab2) == item_sig(*ref), cid
    for oid in range(1, ohdr[2] + 1):
        if oid in new_outfits:
            assert [spr_blob(spr2, tab2, s) for g in o2[oid]['groups'] for s in g['spr']] == \
                   [spr_blob(tspr, ttab, s) for g in tout[oid]['groups'] for s in g['spr']], oid
        else:
            a, b = oout[oid]['span']; c, e = o2[oid]['span']
            assert odat[a:b] == d2[c:e], oid
    print('gravado e relido OK (backups *%s)' % bak)


if __name__ == '__main__':
    bak = '.bak-antes-incremental'
    if '--bak' in sys.argv:
        bak = sys.argv[sys.argv.index('--bak') + 1]
    main('--apply' in sys.argv, bak)
