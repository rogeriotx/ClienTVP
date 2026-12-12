"""Corpses de bosses 12.x a partir do client 12.61 (NewClient do Desktop), como itens novos no fim do otb/dat 8.00:
Dragonking Zyrtarch ("slain dragon king") e The Pale Worm ("slain the pale worm").
Cadeia de decay e atributos do datapack global-11x (server id -> client 12.61 pelo items.otb dele, conferido
renderizando as sprites). O spr 12.61 e RGB sem alpha como o 8.00: sprites copiadas byte a byte.
Reaproveita port_monsters.py. Uso: python port_corpses1261.py [--apply]   (backups *.bak-antes-corpses1261)"""
import sys, os, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm, dat1098, port, outfits

DAT1261 = r'C:/Users/roger/Desktop/NewClient/Cliente/data/things/1261/Tibia.dat'
GLOBAL = r'C:/Users/roger/Desktop/game_market/global-11x-eb0eb5fe081c9f4ea2cbbec111282e20aac01590/data/items/'

dat1098.SRV = GLOBAL + 'items.otb'
dat1098.DAT = DAT1261
port.SPR1098 = DAT1261.replace('Tibia.dat', 'Tibia.spr')
pm.XML98 = GLOBAL + 'items.xml'


def raw_sprite(spr, sid):
    off = struct.unpack_from('<I', spr, 8 + (sid - 1) * 4)[0]
    if not off: return None
    return spr[off:off + 5 + struct.unpack_from('<H', spr, off + 3)[0]]


port.decode_rgba = raw_sprite
port.encode_rgb = lambda blob: blob
_read = outfits.read
outfits.read = lambda path, ver: (None, None, None, {}) if path == DAT1261 else _read(path, ver)

pm.OUTFITS = []
pm.CORPSES = [('dragonking zyrtarch', [27733, 27734, 27735]),
              ('the pale worm', [37428, 37427, 37426, 37425])]
pm.BAK = '.bak-antes-corpses1261'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
