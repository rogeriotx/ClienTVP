"""Sincroniza os ITENS (client 100..8016) do Tibia.dat/spr do old pbOT client com os do TVP.
O old client parou no dat de antes das mudancas de itens do TVP (potions, House, Ring XP, Tibia
Coin 8016...). Item com flag diferente quebra o protocolo (ex.: 7664 empilhavel no servidor e vazio
no old client -> "invalid id" ao abrir o inbox). Outfits, efeitos e misseis do old client ficam
como estao. Parte sempre dos backups *.bak-antes-tibiacoin (dat/spr originais do old client).

Sprites: id que existe nos dois .spr com os mesmos bytes fica igual; o resto e anexado no fim do
.spr do old client e o id e remapeado no item.
Uso: python port_oldclient_tail.py [--apply]   (backups *.bak-antes-tibiacoin)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800

TVP = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'things', '800'))
OLD = 'C:/Users/roger/Downloads/king-baiak(Otclient)/old_pbOT_Client/data/things/800'
LAST = 8016
BAK = '.bak-antes-tibiacoin'


def spr_table(spr):
    sig, count = struct.unpack_from('<II', spr, 0)
    return sig, count, struct.unpack_from('<%dI' % count, spr, 8)


def spr_blob(spr, table, sid):
    if sid == 0 or sid > len(table) or table[sid - 1] == 0:
        return None
    o = table[sid - 1]
    size = struct.unpack_from('<H', spr, o + 3)[0]
    return spr[o:o + 5 + size]


def main(apply):
    tdat, titems, thdr, _ = dat800.read(os.path.join(TVP, 'Tibia.dat'))
    for name in ('Tibia.dat', 'Tibia.spr'):
        f = os.path.join(OLD, name)
        if not os.path.exists(f + BAK):
            shutil.copy2(f, f + BAK)
    odat, oitems, ohdr, _ = dat800.read(os.path.join(OLD, 'Tibia.dat' + BAK))
    tspr = open(os.path.join(TVP, 'Tibia.spr'), 'rb').read()
    ospr = open(os.path.join(OLD, 'Tibia.spr' + BAK), 'rb').read()
    assert thdr[0] == ohdr[0], 'assinatura de dat diferente'
    assert thdr[1] >= LAST, 'dat do TVP nao tem o %d' % LAST
    assert ohdr[1] <= LAST
    def raw(d, it):
        return d[it['attr'][0]:it['group'][1]]
    # itens iguais (mesmos bytes, mesmos ids de sprite) ficam; o resto vem do TVP
    changed = [c for c in range(100, LAST + 1) if c > ohdr[1] or raw(odat, oitems[c]) != raw(tdat, titems[c])]
    _, tcount, ttab = spr_table(tspr)
    osig, ocount, otab = spr_table(ospr)

    remap, extra_blobs, kept = {0: 0}, [], 0
    for cid in changed:
        for sid in titems[cid]['sprites']:
            if sid in remap:
                continue
            blob = spr_blob(tspr, ttab, sid)
            if blob is None:
                remap[sid] = 0
            elif spr_blob(ospr, otab, sid) == blob:
                remap[sid] = sid; kept += 1
            else:
                remap[sid] = ocount + len(extra_blobs) + 1
                extra_blobs.append(blob)

    # blocos dos itens com os ids de sprite trocados (a lista de sprites e o fim do bloco)
    block = bytearray()
    for cid in range(100, LAST + 1):
        if cid not in changed:
            block += raw(odat, oitems[cid]); continue
        it = titems[cid]
        n = len(it['sprites'])
        b = bytearray(raw(tdat, it))
        struct.pack_into('<%dI' % n, b, len(b) - 4 * n, *[remap[s] for s in it['sprites']])
        block += b

    new_dat = bytearray(odat[:12]) + block + odat[oitems[ohdr[1]]['group'][1]:]
    struct.pack_into('<H', new_dat, 4, LAST)

    k = len(extra_blobs)
    body = ospr[8 + 4 * ocount:]
    tab = [o + 4 * k if o else 0 for o in otab]
    pos = 8 + 4 * (ocount + k) + len(body)
    extra = bytearray()
    for b in extra_blobs:
        tab.append(pos + len(extra)); extra += b
    new_spr = struct.pack('<II', osig, ocount + k) + struct.pack('<%dI' % len(tab), *tab) + body + extra

    print('old client: %d itens trocados/novos (%d..%d) | sprites: %d reaproveitadas, %d anexadas (%d..%d)'
          % (len(changed), changed[0], changed[-1], kept, k, ocount + 1, ocount + k))
    if apply:
        open(os.path.join(OLD, 'Tibia.dat'), 'wb').write(new_dat)
        open(os.path.join(OLD, 'Tibia.spr'), 'wb').write(new_spr)
        _, it2, hdr2, _ = dat800.read(os.path.join(OLD, 'Tibia.dat'))
        spr2 = open(os.path.join(OLD, 'Tibia.spr'), 'rb').read(); _, _, tab2 = spr_table(spr2)
        assert hdr2[1] == LAST and hdr2[2:] == ohdr[2:]
        for cid in range(100, LAST + 1):
            assert it2[cid]['flags'] == titems[cid]['flags'] and it2[cid]['ph'] == titems[cid]['ph']
            for a, b in zip(titems[cid]['sprites'], it2[cid]['sprites']):
                assert spr_blob(tspr, ttab, a) == spr_blob(spr2, tab2, b), (cid, a, b)
        _, _, _, oi = dat800.read(os.path.join(OLD, 'Tibia.dat' + BAK))
        assert open(os.path.join(OLD, 'Tibia.dat'), 'rb').read()[-(len(odat) - oi):] == odat[oi:], 'outfits mudaram'
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
