"""Undead Gladiator (10.98): outfit 306 (vazio no 8.00) e corpo slain undead gladiator (9823 -> 9824)
como itens novos no fim do otb/dat. Reaproveita port_monsters.py.
Uso: python port_undeadgladiator.py [--apply]   (backups *.bak-antes-undeadgladiator)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm

pm.OUTFITS = [306]
pm.CORPSES = [('undead gladiator', [9823, 9824])]
pm.BAK = '.bak-antes-undeadgladiator'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
