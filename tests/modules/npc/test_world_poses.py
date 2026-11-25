"""Single-Core static pose resource and pure Lua registry regression."""
from pathlib import Path
import sys, json, re, hashlib, xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua
p=ROOT/'assets/npc/42'
s=(p/'scripts/WinterHome_NPCMannequins.txt').read_text(encoding='utf-8')
names=re.findall(r'\bmannequin\s+(WinterHome_\w+)',s)
assert len(names)==540 and len(set(names))==540
manifest=json.loads((ROOT/'docs/maintenance/NPC_WORLD_POSES_0943_RESOURCES.json').read_text(encoding='utf-8'))
assert len(manifest['binary_assets'])==44
for row in manifest['binary_assets']:
    f=ROOT/row['target'];b=f.read_bytes();assert len(b)==row['bytes'] and hashlib.sha256(b).hexdigest()==row['sha256'],f
clips={f.stem for f in (p/'anims_X').rglob('*') if f.is_file()}
xmls=list((p/'AnimSets/mannequin').rglob('*.xml'));assert len(xmls)==98
for xml in xmls:
    node=ET.parse(xml).getroot();assert node.findtext('m_Name')==xml.stem
    assert node.findtext('m_Conditions/m_StringValue')==xml.stem
    assert s.count('pose = '+xml.stem+',')==10
    clip=node.findtext('m_AnimName')
    if clip.startswith(('BobRPA_','TTRP_')) or clip in ('Zombie_DeadAgainstWall','Zombie_DeadToCrawl'):assert clip in clips,clip
registry=(ROOT/'src/modules/npc/shared/WorldPoses.lua').read_text(encoding='utf-8')
assert 'getActivatedMods' not in registry and 'getAllMannequinScripts' not in registry and 'DL_' not in registry
run_lua('ROOT = '+repr(str(ROOT))+'\n'+r'''
local P=dofile(ROOT.."/src/modules/npc/shared/WorldPoses.lua")
assert(#P.Catalog()==54)
assert(P.Resolve(nil,"Male01")=="WinterHome_Male01")
assert(P.Resolve("arms_crossed","Male01")=="WinterHome_Male01_arms_crossed")
assert(P.Resolve("hold_rifle","Female03")=="WinterHome_Female03_hold_rifle")
assert(P.ValidEdit("chair1",nil) and not P.ValidEdit("invalid",nil))
assert(P.Effective("invalid")==P.default)
print("Single-Core NPC pose registry contract passed")
''')
