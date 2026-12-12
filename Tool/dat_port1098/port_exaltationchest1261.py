"""Exaltation Chest (Tibia 12.x, id 37561) a partir do client 12.61, como item novo no fim do otb/dat 8.00.
Usado pela forja (SERVER_forge_opcode.lua): o item criado/alterado vai dentro do chest para a store inbox.
Atributos do Canary 12.x (ids iguais aos do client 12.61): container de 2 slots, 20 oz.
Uso: python port_exaltationchest1261.py [--apply]   (backups *.bak-antes-exaltationchest)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261 as pc  # noqa: F401  (aponta port_monsters para o dat/spr 12.61)
import port_monsters as pm, dat1098

CANARY_XML = r'C:/Users/roger/Desktop/Nova pasta/myproject-main/data/items/items.xml'
CHAIN = [37561]

dat1098.SRV = 'CANARY'
_otb_map = dat1098.otb_map
dat1098.otb_map = lambda path: {c: c for c in CHAIN} if path == 'CANARY' else _otb_map(path)
pm.XML98 = CANARY_XML
pm.OUTFITS = []
pm.ATTR_KEYS = ('Container', 'Pickupable')
pm.CORPSES = [('exaltation chest', CHAIN)]
pm.BAK = '.bak-antes-exaltationchest'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
