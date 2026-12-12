"""Marca itens como pickupable no items.otb do servidor (flag 0x20) e no Tibia.dat (flag 17).
Sem isso o store inbox recusa o item (RETURNVALUE_CANNOTPICKUP) e a compra nao entrega nada.
Uso: python fix_pickupable.py [--apply]   (backups *.bak-antes-pickupable)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
from port2 import enc_attrs
from port_decor1261 import otb_escape as esc

OTB = 'X:/data/items/items.otb'
SIDS = [7646, 7647, 7648, 7649]          # beginner helmet, armor, legs, boots
OTB_PICKUPABLE, DAT_PICKUPABLE = 0x20, 17
BAK = '.bak-antes-pickupable'


def patch_otb(data, sids):
    out = bytearray(data[:4]); i = 4; depth = 0; done = {}
    while i < len(data):
        b = data[i]
        if b == 0xFE and depth == 1:
            j = i + 2; raw = bytearray()
            while data[j] != 0xFF:
                if data[j] == 0xFD: j += 1
                raw.append(data[j]); j += 1
            p = bytes(raw); k = 4; sid = cid = None
            while k < len(p):
                a = p[k]; ln = struct.unpack_from('<H', p, k + 1)[0]; v = p[k + 3:k + 3 + ln]; k += 3 + ln
                if a == 0x10: sid = struct.unpack('<H', v[:2])[0]
                if a == 0x11: cid = struct.unpack('<H', v[:2])[0]
            if sid in sids:
                flags = struct.unpack_from('<I', p, 0)[0] | OTB_PICKUPABLE
                out += b'\xfe' + bytes([data[i + 1]]) + esc(struct.pack('<I', flags) + p[4:]) + b'\xff'
                done[sid] = (cid, flags)
            else:
                out += data[i:j + 1]
            i = j + 1; continue
        if b == 0xFE: depth += 1; out += data[i:i + 2]; i += 2; continue
        if b == 0xFF: depth -= 1; out.append(b); i += 1; continue
        if b == 0xFD: out += data[i:i + 2]; i += 2; continue
        out.append(b); i += 1
    assert set(done) == set(sids), set(sids) - set(done)
    return bytes(out), done


def main(apply):
    new_otb, done = patch_otb(open(OTB, 'rb').read(), SIDS)
    dat, items, _, _ = dat800.read(port.DAT)
    out = bytearray(dat)
    for sid in sorted(done, key=lambda s: -done[s][0]):
        cid, flags = done[sid]; t = items[cid]
        f = dict(t['flags']); f[DAT_PICKUPABLE] = True
        a0, g0 = t['attr']
        out[a0:g0] = enc_attrs(f)
        print('%d (client %d): otb 0x%x, dat %s' % (sid, cid, flags, sorted(f)))
    if apply:
        for f in (OTB, port.DAT):
            if not os.path.exists(f + BAK): shutil.copy2(f, f + BAK)
        open(OTB, 'wb').write(new_otb); open(port.DAT, 'wb').write(out)
        _, it2, _, _ = dat800.read(port.DAT)
        assert all(DAT_PICKUPABLE in it2[done[s][0]]['flags'] for s in done)
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
