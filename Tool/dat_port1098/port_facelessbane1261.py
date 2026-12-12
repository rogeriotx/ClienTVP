"""Outfit 1119 (Faceless Bane, The Dream Courts) a partir do client 12.61 (NewClient do Desktop).
O outfit esta vazio no 8.00 e e trocado no lugar pelo do 12.61. Usado pelo boss Grorlam
(data/scripts/actions/bosses/faceless_bone.lua). Uso: python port_facelessbane1261.py [--apply]   (backups *.bak-antes-facelessbane)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261 as pc
import port_monsters as pm, outfits

outfits.read = pc._read
pm.OUTFITS = [1119]
pm.CORPSES = []
pm.BAK = '.bak-antes-facelessbane'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
