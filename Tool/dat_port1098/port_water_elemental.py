"""Massive Water Elemental: corpo "remains of a water elemental" 10.98 (10499->10500) como itens novos;
no 8.00 ele usava o pool 2016, que nao e container e perdia o loot.
Reaproveita port_monsters.py. Uso: python port_water_elemental.py [--apply]   (backups *.bak-antes-waterelem)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm

pm.OUTFITS = []
pm.CORPSES = [('water elemental', [10499, 10500])]
pm.BAK = '.bak-antes-waterelem'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
