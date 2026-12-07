"""Runas como no 10.98: tira a flag 8 (Charges) das runas no Tibia.dat 8.00 do TVP e do old client.

As runas ja sao Stackable (flag 5) no dat e no items.otb do servidor; no 10.98 elas tem so
Stackable + MultiUse + Pickupable, sem a flag de cargas. Nao mexe em sprites nem no grupo de
frames: so remove o byte do atributo 8 de cada runa.

Uso: python runes_stackable.py            (simula)
     python runes_stackable.py --apply    (grava, com backup .bak-antes-runasstack)
"""
import re, shutil, struct, sys

import dat800, dat1098

ITEMS_XML = 'X:/data/items/items.xml'
OTB = 'X:/data/items/items.otb'
DATS = [
    dat800.DAT,
    'C:/Users/roger/Downloads/king-baiak(Otclient)/old_pbOT_Client/data/things/800/Tibia.dat',
]
CHARGES_FLAG = 8
BAK = '.bak-antes-runasstack'


def rune_server_ids():
    xml = open(ITEMS_XML, encoding='utf-8', errors='replace').read()
    ids = []
    for m in re.finditer(r'<item\s+id="(\d+)"[^>]*>(.*?)</item>', xml, re.S):
        if re.search(r'key="type"\s+value="rune"', m.group(2)):
            ids.append(int(m.group(1)))
    return ids


def strip_flag(d, a0, g0, flag):
    """Reescreve o span de atributos [a0, g0) sem o atributo 'flag' (sem payload no 8.00)."""
    out = bytearray(); i = a0; removed = False
    while True:
        a = d[i]
        if a == 255:
            out.append(a); i += 1; break
        start = i; i += 1
        if a in dat800.RAW_U16: i += 2
        elif a in dat800.RAW_U16x2: i += 4
        elif a == 34: ln = struct.unpack_from('<H', d, i + 6)[0]; i += 8 + ln + 4
        elif a == 39: i += 16
        if a == flag:
            removed = True
            continue
        out += d[start:i]
    assert i == g0, 'span de atributos inesperado'
    return bytes(out), removed


def patch(path, client_ids, apply):
    d, items, hdr, end = dat800.read(path)
    pieces = []; pos = 0; changed = []
    for cid in sorted(client_ids):
        it = items.get(cid)
        if not it or CHARGES_FLAG not in it['flags']:
            continue
        a0, g0 = it['attr']
        new_attr, removed = strip_flag(d, a0, g0, CHARGES_FLAG)
        if removed:
            pieces.append(d[pos:a0]); pieces.append(new_attr); pos = g0; changed.append(cid)
    pieces.append(d[pos:])
    out = b''.join(pieces)
    # confere: mesmo numero de itens e flags iguais, menos a 8 nas runas
    open(path + '.tmp', 'wb').write(out)
    _, items2, hdr2, _ = dat800.read(path + '.tmp')
    assert hdr2 == hdr, 'cabecalho mudou'
    for cid, it in items.items():
        f1 = dict(it['flags']); f2 = items2[cid]['flags']
        if cid in changed:
            f1.pop(CHARGES_FLAG, None)
        assert f1 == f2, 'flags diferentes no item %d' % cid
        assert it['sprites'] == items2[cid]['sprites'], 'sprites diferentes no item %d' % cid
    import os
    os.remove(path + '.tmp')
    print('%s: %d runas sem a flag 8 (%d bytes -> %d)' % (path, len(changed), len(d), len(out)))
    if apply and changed:
        shutil.copy2(path, path + BAK)
        open(path, 'wb').write(out)
        print('  gravado (backup %s)' % (path + BAK))


def main(apply):
    s2c = dat1098.otb_map(OTB)
    sids = rune_server_ids()
    cids = [s2c[s] for s in sids if s in s2c]
    print('%d runas no items.xml, %d com client id' % (len(sids), len(cids)))
    for path in DATS:
        patch(path, cids, apply)


if __name__ == '__main__':
    main('--apply' in sys.argv)
