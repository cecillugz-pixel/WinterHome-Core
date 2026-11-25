"""Native world NPC regression; GPU and multiplayer transactions need game tests."""
from pathlib import Path
import sys, re
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua
script=(ROOT/'assets/npc/42/scripts/WinterHome_NPCMannequins.txt').read_text(encoding='utf-8')
assert len(re.findall(r'\boutfit\s*=\s*none\s*,',script))==540
assert len(re.findall(r'\boutfit\s*=',script))==540
server=(ROOT/'src/modules/npc/server/StationaryServer.lua').read_text(encoding='utf-8')
assert 'Anchor.Tag(object).appearanceFormat==Anchor.APPEARANCE_FORMAT' in server
assert 'not object and d.worldCarrierVersion==Anchor.VERSION' in server
run_lua('ROOT = '+repr(str(ROOT))+'\n'+Path(__file__).with_name('world_presentation.lua').read_text(encoding='utf-8'))
