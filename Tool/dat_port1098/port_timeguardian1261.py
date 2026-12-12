"""The Time Guardian (Forgotten Knowledge) a partir do client 12.61, como itens novos no fim do otb/dat 8.00:
  * lost time (global 26397): corpo/aparencia do monstro Lost Time; o jogador usa o item no Time Waster
    para remove-lo, entao vai com MultiUse (usar com) e Pickupable;
  * time waster (global 27631): aparencia do monstro Time Waster (typeex);
  * remains of time guardian (global 27753 -> 27754): corpo do The Time Guardian.
Reaproveita port_corpses1261 (dat/spr 12.61). Uso: python port_timeguardian1261.py [--apply]  (backups *.bak-antes-timeguardian)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261  # noqa: F401  (aponta port_monsters para o 12.61)
import port_monsters as pm

pm.ATTR_KEYS = ('Container', 'ForceUse', 'MultiUse', 'NotMoveable', 'Pickupable', 'LyingCorpse')
pm.OUTFITS = []
pm.CORPSES = [('lost time', [26397]),
              ('time waster', [27631]),
              ('time guardian', [27753, 27754])]
pm.BAK = '.bak-antes-timeguardian'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
