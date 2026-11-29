"""Coloca a Tibia Coin (server 8039 / client 8016) no market nativo, categoria "Tibia Coins" (23).
- Tibia.dat: flag Market (34) no client 8016: categoria 23, tradeAs/showAs 8016, nome "tibia coin".
- items.otb (servidor): wareId (0x2D) = 8016 no item 8039; sem wareId o servidor ignora o item no market.
Uso: python market_tibiacoin.py [--apply]   (backups *.bak-antes-markettc)"""
import struct, sys, os, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dat800, dat1098, port
from port_potions import otb_node, otb_escape, OTB_MOVEABLE, OTB_PICKUPABLE, OTB_STACKABLE

OTB = 'X:/data/items/items.otb'
DAT = port.DAT
SID, CID, CATEGORY, NAME = 8039, 8016, 23, b'tibia coin'
ITEM_ATTR_WAREID = 0x2D
BAK = '.bak-antes-markettc'


def main(apply):
    dat = open(DAT, 'rb').read()
    _, items, hdr, _ = dat800.read(DAT)
    it = items[CID]
    assert 34 not in it['flags'], 'dat ja tem a flag Market no %d' % CID
    a0, a1 = it['attr']                      # bloco de atributos, termina em 0xFF
    assert dat[a1 - 1] == 0xFF
    market = struct.pack('<HHHH', CATEGORY, CID, CID, len(NAME)) + NAME + struct.pack('<HH', 0, 0)
    new_dat = dat[:a1 - 1] + bytes([34]) + market + dat[a1 - 1:]

    otb = open(OTB, 'rb').read()
    old_node = otb_node(SID, CID, OTB_MOVEABLE | OTB_PICKUPABLE | OTB_STACKABLE)
    assert otb.count(old_node) == 1, 'no do %d nao encontrado como gravado pelo port_tibiacoin' % SID
    props = struct.pack('<I', OTB_MOVEABLE | OTB_PICKUPABLE | OTB_STACKABLE)
    props += struct.pack('<BHH', 0x10, 2, SID) + struct.pack('<BHH', 0x11, 2, CID)
    props += struct.pack('<BH', 0x20, 16) + b'\x00' * 16
    props += struct.pack('<BHH', ITEM_ATTR_WAREID, 2, CID)
    new_node = b'\xfe\x00' + otb_escape(props) + b'\xff'
    new_otb = otb.replace(old_node, new_node)

    print('dat: +Market cat %d tradeAs %d "%s" | otb: %d wareId %d' % (CATEGORY, CID, NAME.decode(), SID, CID))
    if apply:
        for f in (DAT, OTB):
            if not os.path.exists(f + BAK): shutil.copy2(f, f + BAK)
        open(DAT, 'wb').write(new_dat); open(OTB, 'wb').write(new_otb)
        _, it2, hdr2, _ = dat800.read(DAT)
        assert hdr2 == hdr and 34 in it2[CID]['flags'] and it2[CID]['ph'] == 12
        print('gravado e relido OK (backups *%s)' % BAK)


if __name__ == '__main__':
    main('--apply' in sys.argv)
