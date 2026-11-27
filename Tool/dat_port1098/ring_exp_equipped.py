"""Ring of Experience (7671) com versao equipada, igual ao death ring (6300 -> 6301).
Acrescenta no fim do items.otb do servidor o item 8034, que usa o sprite do death ring equipado
(client 6300) e copia os flags do 6301. O Tibia.dat do cliente nao muda.
Uso: python ring_exp_equipped.py [--apply]   (backup *.bak-antes-ringexp)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat1098

OTB = 'X:/data/items/items.otb'
NEW_SID, COPY_FROM = 8034, 6301


def esc(b):
    out = bytearray()
    for x in b:
        if x in (0xFD, 0xFE, 0xFF): out.append(0xFD)
        out.append(x)
    return bytes(out)


def main(apply):
    data = open(OTB, 'rb').read()
    root = dat1098.parse_nodes(data, 4)
    src = None; sids = []
    for n in root[2]:
        p = bytes(n[1]); j = 4; sid = None; attrs = []
        while j < len(p):
            a = p[j]; ln = struct.unpack_from('<H', p, j + 1)[0]; v = p[j + 3:j + 3 + ln]; j += 3 + ln
            if a == 0x10: sid = struct.unpack('<H', v[:2])[0]
            attrs.append((a, v))
        sids.append(sid)
        if sid == COPY_FROM: src = (n[0], p[:4], attrs)
    assert NEW_SID not in sids, 'ja aplicado'
    assert max(sids) == NEW_SID - 1, max(sids)
    group, flags, attrs = src
    props = flags + b''.join(struct.pack('<BH', a, len(v)) + (struct.pack('<H', NEW_SID) if a == 0x10 else v)
                             for a, v in attrs)
    node = b'\xfe' + bytes([group]) + esc(props) + b'\xff'
    assert data[-1] == 0xFF
    new = data[:-1] + node + data[-1:]
    print('no novo: server %d, client %d, flags %s' % (NEW_SID, struct.unpack('<H', dict(attrs)[0x11][:2])[0], flags.hex()))
    if apply:
        if not os.path.exists(OTB + '.bak-antes-ringexp'): shutil.copy2(OTB, OTB + '.bak-antes-ringexp')
        open(OTB, 'wb').write(new)
        chk = dat1098.otb_map(OTB)
        assert chk[NEW_SID] == 6300 and chk[7671] == 6299 and len(chk) == len(sids) + 1
        print('gravado; otb tem %d itens' % len(chk))


if __name__ == '__main__':
    main('--apply' in sys.argv)
