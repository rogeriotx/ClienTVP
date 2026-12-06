"""Loot do Faceless Bane (The Dream Courts) que nao existe no 8.00, a partir do client 12.61 (NewClient do Desktop).
Usado no loot do Grorlam (data/scripts/actions/bosses/faceless_bone.lua).
Ids de origem sao os do Canary 12.x (iguais aos ids do client 12.61). Atributos adaptados para a source 8.00
(sem imbuements/classification; enchanted pendulet sem a troca ao equipar e sem duracao).
Reaproveita port_corpses1261/port_monsters. Uso: python port_faceless1261.py [--apply]   (backups *.bak-antes-faceless)"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import port_corpses1261 as pc
import port_monsters as pm, dat1098

ITEMS = [  # (id canary/client 12.61, nome, cabecalho xml, atributos)
    (8082, 'underworld rod', ' article="an" name="underworld rod"', [
        ('description', 'No one knows which hell this unholy rod comes from.'), ('weight', '2900'),
        ('weaponType', 'wand'), ('shootType', 'death'), ('range', '3')]),
    (16120, 'violet crystal shard', ' article="a" name="violet crystal shard"', [('weight', '20')]),
    (16121, 'green crystal shard', ' article="a" name="green crystal shard"', [('weight', '20')]),
    (16126, 'red crystal fragment', ' article="a" name="red crystal fragment"', [('weight', '15')]),
    (16125, 'cyan crystal fragment', ' article="a" name="cyan crystal fragment"', [('weight', '15')]),
    (29430, 'ectoplasmic shield', ' article="an" name="ectoplasmic shield"', [
        ('weight', '5800'), ('defense', '37'), ('weaponType', 'shield'), ('skillclub', '3'), ('skillaxe', '3'),
        ('absorbpercentice', '7'), ('absorbpercentfire', '-3'), ('showattributes', '1')]),
    (28571, 'book backpack', ' article="a" name="book backpack"', [
        ('weight', '1800'), ('containerSize', '22'), ('slotType', 'backpack')]),
    (29431, 'spirit guide', ' article="a" name="spirit guide"', [
        ('weight', '1800'), ('defense', '17'), ('weaponType', 'shield'), ('magiclevelpoints', '4'),
        ('absorbpercentenergy', '6'), ('showattributes', '1')]),
    (30344, 'enchanted pendulet', ' article="an" name="enchanted pendulet"', [
        ('weight', '650'), ('slotType', 'necklace'), ('armor', '2'), ('skilldist', '3'),
        ('absorbpercentphysical', '5'), ('absorbpercentenergy', '18'), ('showattributes', '1')]),
]

dat1098.SRV = 'CANARY'
_otb_map = dat1098.otb_map
dat1098.otb_map = lambda path: {c: c for c, _, _, _ in ITEMS} if path == 'CANARY' else _otb_map(path)
pm.xml_items = lambda path: {c: (head, attrs) for c, _, head, attrs in ITEMS}
pm.ATTR_KEYS = ('Container', 'Stackable', 'ForceUse', 'NotMoveable', 'LyingCorpse', 'Pickupable')
pm.OUTFITS = []
pm.CORPSES = [(name, [c]) for c, name, _, _ in ITEMS]
pm.BAK = '.bak-antes-faceless'

if __name__ == '__main__':
    pm.main('--apply' in sys.argv)
