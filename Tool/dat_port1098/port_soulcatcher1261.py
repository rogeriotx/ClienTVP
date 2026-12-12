"""Soulcatcher (Dragonking Zyrtarch, Forgotten Knowledge) a partir do client 12.61: item novo no fim do
otb/dat 8.00 com a aparencia original do Soulcatcher (global 12009), usado como typeex do monstro.
Reaproveita port_corpses1261 (dat/spr 12.61). Uso: python port_soulcatcher1261.py [--apply]  (backups *.bak-antes-soulcatcher)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261  # noqa: F401  (aponta port_monsters para o 12.61)
import port_monsters as pm

pm.OUTFITS = []
pm.CORPSES = [('soulcatcher', [12009])]
pm.BAK = '.bak-antes-soulcatcher'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
