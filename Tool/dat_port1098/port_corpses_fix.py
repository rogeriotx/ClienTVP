"""Corpses que os monstros do pbOT apontavam com id do 10.98 (inexistente no 8.00) + outfits vazios no 8.00:
werebadger, gozzler (313), nightmare scion (321), nightstalker (320), souleater (corpo do Fantasma do Riacho Molhado).
Reaproveita port_monsters.py. Uso: python port_corpses_fix.py [--apply]   (backups *.bak-antes-corpsesfix)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_monsters as pm

pm.OUTFITS = [313, 321, 320]
pm.CORPSES = [('werebadger', [24723, 24727, 24728, 24729]),
              ('gozzler', [9938, 9935, 9936, 9937]),
              ('nightmare scion', [9919, 9920, 9921, 9922]),
              ('nightstalker', [9915, 9916, 9917, 9918]),
              ('souleater', [12632, 12633, 12634])]
pm.BAK = '.bak-antes-corpsesfix'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
