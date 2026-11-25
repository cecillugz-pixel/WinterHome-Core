"""Static registration and pure Lua optional-pose contract, not engine rendering."""
from pathlib import Path
import sys, json, re, xml.etree.ElementTree as ET
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/"tests/modules/titles"))
from test_title_align import run_lua
p=ROOT/"assets/npc/42"
s=(p/"scripts/WinterHome_NPCMannequins.txt").read_text()
names=re.findall(r"mannequin\s+(\w+)",s)
assert len(names)==440 and len(set(names))==440
for xml in (p/"AnimSets/mannequin").rglob("*.xml"):
    root=ET.parse(xml).getroot()
    assert root.findtext("m_Name")==xml.stem
    assert root.findtext("m_Conditions/m_StringValue")==xml.stem
    assert s.count("pose = "+xml.stem+",")==10
assert len(list((p/"AnimSets/mannequin").rglob("*.xml")))==78
run_lua("ROOT = "+repr(str(ROOT))+"\n"+r'''
local names={}
function getScriptManager() return {getAllMannequinScripts=function() return {size=function()return #names end,get=function(_,i)return {getName=function()return names[i+1] end}end} end} end
local fuu=false
function getActivatedMods() return {contains=function(_,id)return fuu and id=="FuusRoleplayPosesB42" end} end
local P=dofile(ROOT.."/src/modules/npc/shared/WorldPoses.lua")
assert(#P.Catalog()==10)
assert(P.Resolve(nil,"Male01")=="WinterHome_Male01")
assert(P.Resolve("sit_ground","Female05")=="WinterHome_Female05_sit_ground")
assert(P.Resolve("arms_crossed","Male01")=="WinterHome_Male01")
assert(not P.ValidEdit("arms_crossed",nil) and P.ValidEdit("arms_crossed","arms_crossed"))
assert(not P.ValidEdit("arbitrary",nil))
fuu=true
for _,sex in ipairs({"Male","Female"})do for i=1,5 do
 local skin=sex..string.format("%02d",i)
 names[#names+1]="WinterHome_"..skin.."_arms_crossed"
 names[#names+1]="DL_"..skin.."_HoldRifle"
end end
P.Reset()
assert(P.Resolve("arms_crossed","Male01")=="WinterHome_Male01_arms_crossed")
assert(P.Resolve("hold_rifle","Female03")=="DL_Female03_HoldRifle")
assert(#P.Catalog()==12)
print("NPC pose registry contract passed")
''')
