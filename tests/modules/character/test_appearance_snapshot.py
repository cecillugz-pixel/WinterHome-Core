"""Exercise production capture/preview and retry logic without removed Last Stand APIs.

Lua doubles expose B42.22.2 JAR public methods only. This is a data/API contract
test, not proof that the native renderer draws correctly in a running game.
"""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'tests/modules/titles'))
from test_title_align import run_lua

HARNESS=r'''
unpack=table.unpack
local function list(rows)
 return {size=function()return #rows end,get=function(_,i)return rows[i+1]end,
 add=function(_,v)rows[#rows+1]=v end}
end
local function color(r,g,b)
 return {getRedFloat=function()return r end,getGreenFloat=function()return g end,getBlueFloat=function()return b end}
end
ImmutableColor={new=color}
BloodBodyPartType={MAX=2,ToIndex=function(i)return i end,FromIndex=function(i)return i end}
local hf={'BodyHairIndex','SkinTextureIndex','HairModel','BeardModel','NonAttachedHair'}
local hc={'SkinColor','HairColor','BeardColor','NaturalHairColor','NaturalBeardColor'}
local it={'ItemType','ClothingItemName','AlternateModelName','Hue','BaseTexture','TextureChoice','Decal'}
local function visual(human)
 local o={values={},colors={},parts={},bodies=list({})}
 for _,f in ipairs(human and hf or it)do
  o['get'..f]=function(self)return self.values[f]end
  o['set'..f]=function(self,v)self.values[f]=v end
 end
 for _,f in ipairs(human and hc or {'Tint'})do
  o['get'..f]=function(self)return self.colors[f]end
  o['set'..f]=function(self,v)self.colors[f]=v end
 end
 for _,f in ipairs({'Blood','Dirt','Hole','BasicPatch','DenimPatch','LeatherPatch'})do
  o['get'..f]=function(self,p)return self.parts[f..p] or 0 end
  o['set'..f]=function(self,p,v)self.parts[f..p]=v or 1 end
 end
 o.getSkinTexture=function()return 'MaleBody01' end
 o.setSkinTextureName=function(self,v)self.skinName=v end
 o.getClothingItem=function()return {}end
 o.getBodyVisuals=function(self)return self.bodies end
 -- B42.22 has no getLastStandString/loadLastStandString/createLastStandItem.
 return o
end
ItemVisual={new=function()return visual(false)end}
SurvivorDesc={new=function(register)
 assert(register==false,'preview must not register a world survivor')
 local o={human=visual(true),worn={}}
 function o:setFemale(v)self.female=v end
 function o:getHumanVisual()return self.human end
 function o:setWornItem(loc,item)self.worn[loc]=item end
 return o
end}
instanceItem=function(fullType)
 local o={fullType=fullType,visual=visual(false)}
 function o:getVisual()return self.visual end
 function o:getFullType()return self.fullType end
 function o:getName()return 'Jacket' end
 function o:setName(v)self.name=v end
 function o:setCondition(v)self.condition=v end
 function o:getCondition()return 8 end
 function o:getWetness()return 0 end
 function o:setWetness(v)self.wetness=v end
 return o
end
local human=visual(true)
human.values={BodyHairIndex=1,SkinTextureIndex=2,HairModel='Bob',BeardModel='',NonAttachedHair='Bob'}
for i,f in ipairs(hc)do human.colors[f]=color(i/10,.4,.5)end
human.parts.Blood0=.7
local overlay=visual(false);overlay.values={ItemType='Base.Bandage',ClothingItemName='Bandage',Hue=.1,BaseTexture=1,TextureChoice=2}
human.bodies:add(overlay)
local jacket=instanceItem('Base.Jacket')
jacket.visual.values={ItemType='Base.Jacket',ClothingItemName='Jacket',Hue=.25,BaseTexture=2,TextureChoice=3,Decal='Badge'}
jacket.visual.colors.Tint=color(.2,.3,.4)
jacket.visual.parts.Dirt1=.6
local player={}
function player:getUsername()return 'Alice'end
function player:getHumanVisual()return human end
function player:isFemale()return true end
function player:getWornItems()return list({{getItem=function()return jacket end,getLocation=function()return 'Jacket'end}})end
local D=assert(load([==[SOURCE]==]))()
-- Native collection with weapons at arbitrary positions, non-weapons and duplicates.
function instanceof(item,kind)return kind=='HandWeapon' and item.weapon==true end
local gun=instanceItem('Base.Pistol');gun.weapon=true
local blade=instanceItem('Base.Katana');blade.weapon=true
local bottle=instanceItem('Base.WaterBottle')
local attached={gun,bottle,blade,gun}
function player:getAttachedItems()
 return {size=function()return #attached end,getItemByIndex=function(_,i)return attached[i+1]end}
end
local weapons=D.attachedWeapons(player)
assert(#weapons==2 and weapons[1]==gun and weapons[2]==blade)
assert(D.attachedWeapons({})==nil,'unknown must not masquerade as empty')
local data=assert(D.capture(player))
assert(#data.weapons==2 and data.weapons[1].fullType=='Base.Pistol' and data.weapons[2].fullType=='Base.Katana')
assert(D.preview(data):getAttachedItems():size()==2)
local legacy=D.preview({});assert(legacy:getAttachedItems()==nil)
attached={bottle};assert(#D.attachedWeapons(player)==0 and #D.capture(player).weapons==0)
assert(data.human.schema==2 and data.human.values.HairModel=='Bob')
local function primitive(t)
 for k,v in pairs(t)do
  assert(type(k)=='number' or type(k)=='string')
  if type(v)=='table'then primitive(v)else assert(type(v)=='number' or type(v)=='string' or type(v)=='boolean')end
 end
end
primitive(data)
local p=D.preview(data);assert(p.previewDescriptor,p.previewError)
local d=p.previewDescriptor
assert(d.female and d.human.values.SkinTextureIndex==2 and d.human.values.HairModel=='Bob')
assert(d.human.colors.HairColor:getRedFloat()==.2 and d.human.parts.Blood0==.7)
assert(d.human.bodies:size()==1 and d.human.bodies:get(0).values.ClothingItemName=='Bandage')
local item=d.worn.Jacket
assert(item~=jacket and item.visual~=jacket.visual)
assert(item.visual.values.TextureChoice==3 and item.visual.parts.Dirt1==.6)
assert(item.visual.colors.Tint:getGreenFloat()==.3)
item.visual.values.TextureChoice=99
assert(jacket.visual.values.TextureChoice==3 and overlay.values.ClothingItemName=='Bandage')
data.female=false;assert(D.preview(data).previewDescriptor.female==false)
data.human={lastStand='legacy'}
data.appearanceSchema=nil
local old=D.preview(data)
assert(not old.previewDescriptor and old.previewError=='historical_snapshot_without_b42_appearance')
assert(old:getWornItems():size()==1,'legacy equipment must still display')
data.human={schema=2,values={},colors={}}
assert(not D.preview(data).previewDescriptor,'must not substitute a random default character')
local missing=setmetatable({},{__index=function()error('missing Java method')end})
assert(D.call(missing,'removedAPI')==nil,'guard Java method lookup itself')
print('PASS: B42 primitive appearance, gender, colors, clothes, overlays, detached copies and old saves')
'''

PANEL=r'''
Events={}
ISPanel={derive=function(self)return setmetatable({},{__index=self})end,update=function()end,getIsVisible=function()return true end}
MewrenCharacterPanel={warnOnce=function()end}
local snapshot={signature='unchanged'}
local scans=0
local E={scan=function()scans=scans+1;return snapshot end}
local dependencies={['ISUI/ISPanel']=ISPanel,['ISUI/ISUI3DModel']={},['ISUI/ISToolTipInv']={},
 ['MewrenCharacterPanel/MCP_Core']=MewrenCharacterPanel,['MewrenCharacterPanel/MCP_Equipment']=E,
 ['MewrenCharacterPanel/MCP_Actions']={},['MewrenCharacterPanel/MCP_Theme']={colors={}}}
for path,value in pairs(dependencies)do package.preload[path]=function()return value end end
local Panel=assert(load([==[SOURCE]==]))()
local subject={}
local fail=true;local calls=0
local avatar={setVisible=function(self,v)self.visible=v end,
 setCharacter=function()calls=calls+1;if fail then error('not ready')end end,
 setSurvivorDesc=function(self,d)assert(d=='desc')end}
local p=setmetatable({owner={getSubject=function()return subject end,getIsVisible=function()return true end},avatar=avatar,presentation={}},{__index=Panel})
p:refresh(true);assert(not p.modelReady and not avatar.visible)
fail=false;p:refresh(false);assert(p.modelReady and avatar.visible and calls==2,'retry unchanged equipment after bind failure')
snapshot={signature='unchanged',weaponSignature='gun',weapons={{name='gun'}}}
p:refresh(false);assert(calls==2 and #p:weaponEntries()==1,'weapon change must not rebind avatar')
snapshot={signature='unchanged',weaponSignature='',weapons={}}
p:refresh(false);assert(calls==2 and #p:weaponEntries()==0,'weapon removal must update readout')
p.owner.readOnly=true;subject.previewError='missing snapshot';p:refresh(true)
assert(not p.modelReady and p.modelError=='missing snapshot')
subject.previewDescriptor='desc';p:refresh(false);assert(p.modelReady and avatar.visible)
local before=scans
for i=1,200 do p:update() end
assert(scans==before,'idle update must never rescan')
p.owner.readOnly=false
snapshot={signature='unchanged',weaponSignature='gun',weapons={{name='gun'}}}
p:refreshNow(true);assert(scans==before+1 and #p:weaponEntries()==1,'open must populate weapons synchronously')
snapshot={signature='unchanged',weaponSignature='',weapons={}}
p.needsRefresh=true;p:update();assert(scans==before+2 and #p:weaponEntries()==0,'change event must refresh once')
p:update();assert(scans==before+2,'change must be consumed')
print('PASS: model bind retry, remote descriptor, synchronous weapons and idle/change scans')
'''

if __name__=='__main__':
    run_lua(HARNESS.replace('SOURCE',(ROOT/'src/modules/character/shared/MCP_ProfileData.lua').read_text()))
    run_lua(PANEL.replace('SOURCE',(ROOT/'src/modules/character/client/MCP_EquipmentPanel.lua').read_text()))
