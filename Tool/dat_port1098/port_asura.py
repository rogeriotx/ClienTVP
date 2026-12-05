"""Asuras (10.98): cadeias de corpse da Dawnfire Asura (24643->24645-24647) e Midnight Asura (24644->24648-24650)
como itens novos. Outfit 150 ja existe no 8.00. Reaproveita port_monsters.py.
Uso: python port_asura.py [--apply]   (backups *.bak-antes-asura)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm

pm.OUTFITS = []
pm.CORPSES = [('dawnfire asura', [24643, 24645, 24646, 24647]),
              ('midnight asura', [24644, 24648, 24649, 24650])]
pm.BAK = '.bak-antes-asura'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
