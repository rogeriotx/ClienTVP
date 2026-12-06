"""Corpo do Faceless Bane (The Dream Courts) a partir do client 12.61 (NewClient do Desktop).
Cadeia de decay e atributos do Canary 12.x (ids iguais aos do client 12.61): 30013 -> 30012 -> 30011 -> 30010.
Usado pelo boss Grorlam (data/scripts/actions/bosses/faceless_bone.lua), que usa a aparencia do Faceless Bane.
Uso: python port_facelesscorpse1261.py [--apply]   (backups *.bak-antes-facelesscorpse)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261 as pc
import port_monsters as pm, dat1098

CANARY_XML = r'C:/Users/roger/Desktop/Nova pasta/myproject-main/data/items/items.xml'
CHAIN = [30013, 30012, 30011, 30010]

dat1098.SRV = 'CANARY'
_otb_map = dat1098.otb_map
dat1098.otb_map = lambda path: {c: c for c in CHAIN} if path == 'CANARY' else _otb_map(path)
pm.XML98 = CANARY_XML
pm.OUTFITS = []
pm.CORPSES = [('faceless bane', CHAIN)]
pm.BAK = '.bak-antes-facelesscorpse'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
