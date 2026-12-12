"""Outfit 1122 (Gazer/Ripper/Burster Spectre, The Dream Courts) a partir do client 12.61 (NewClient do Desktop).
O outfit esta vazio no 8.00 e e trocado no lugar pelo do 12.61 (sprites RGB copiadas byte a byte).
Usado pelas invocacoes do Grorlam (data/scripts/actions/bosses/faceless_bone.lua).
Reaproveita port_corpses1261/port_monsters. Uso: python port_spectre1261.py [--apply]   (backups *.bak-antes-spectre)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261 as pc
import port_monsters as pm, outfits

outfits.read = pc._read  # aqui precisamos dos outfits do 12.61
pm.OUTFITS = [1122]
pm.CORPSES = []
pm.BAK = '.bak-antes-spectre'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
