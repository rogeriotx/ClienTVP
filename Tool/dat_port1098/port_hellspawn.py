"""Hellspawn do Hellgrave (10.98): outfit 322 (vazio no 8.00) + cadeia de corpses 9923-9926 como itens novos.
Reaproveita port_monsters.py. Uso: python port_hellspawn.py [--apply]   (backups *.bak-antes-hellspawn)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm

pm.OUTFITS = [322]
pm.CORPSES = [('hellspawn', [9923, 9924, 9925, 9926])]
pm.BAK = '.bak-antes-hellspawn'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
