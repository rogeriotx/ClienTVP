"""Weak Spot (The Pale Worm): no Tibia o monstro usa um item como aparencia (typeex 37452 do global-11x,
client 12.61 32726: pedaco do verme saindo do chao, 2x2, 4 quadros). Vira item novo no fim do otb/dat 8.00
e o weak spot.xml passa a usar <look typeex="..."/>. Reaproveita port_corpses1261 (dat/spr 12.61).
Uso: python port_weakspot1261.py [--apply]   (backups *.bak-antes-weakspot)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261  # noqa: F401  (aponta port_monsters para o 12.61)
import port_monsters as pm

_xml_items = pm.xml_items
def xml_items(path):
    out = _xml_items(path)
    out.setdefault(37452, (' article="a" name="weak spot"', []))  # o global nao tem entrada no items.xml
    return out
pm.xml_items = xml_items

pm.OUTFITS = []
pm.CORPSES = [('weak spot', [37452])]
pm.BAK = '.bak-antes-weakspot'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
