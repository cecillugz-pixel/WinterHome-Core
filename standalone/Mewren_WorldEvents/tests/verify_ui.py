#!/usr/bin/env python3
"""Mock PZ vanilla UI widgets to exercise panel initialization and actions."""
import ctypes as C
import ctypes.util
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
MOD=ROOT/'Contents/mods/Mewren_WorldEvents/42/media/lua'
lib=C.CDLL(ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3'))
lib.luaL_newstate.restype=C.c_void_p
lib.luaL_openlibs.argtypes=[C.c_void_p]
lib.luaL_loadstring.argtypes=[C.c_void_p,C.c_char_p]
lib.lua_pcallk.argtypes=[C.c_void_p,C.c_int,C.c_int,C.c_int,C.c_longlong,C.c_void_p]
lib.lua_tolstring.argtypes=[C.c_void_p,C.c_int,C.c_void_p];lib.lua_tolstring.restype=C.c_char_p
lib.lua_close.argtypes=[C.c_void_p]
L=lib.luaL_newstate();lib.luaL_openlibs(L)
try:
    script=r'''
package.path='__CLIENT__/?.lua;__SHARED__/?.lua;'..package.path
for _,n in ipairs({'ISUI/ISCollapsableWindow','ISUI/ISScrollingListBox','ISUI/ISButton','ISUI/ISTextEntryBox','ISUI/ISComboBox'}) do package.loaded[n]=true end
getText=function(k)return k end
local translatedNames={
 ['Base.Bandage']='绷带',
 ['Base.Hammer']='锤子',
 ['Base.Bag_DuffelBag']='旅行背包',
 ['Base.Military_Helmet_Defender-Black']='黑色战术头盔',
 ['LB.Bag_LegendaryBackpack_Black']='黑色传奇背包',
 ['MZ.ArmetHelm']='骑士头盔',
}
getItemNameFromFullType=function(fullType)return translatedNames[fullType] or fullType end
UIFont={Small=1}
local function widget(o)
  function o:initialise() if self.createChildren then self:createChildren() end end
  function o:drawText(...) end
  function o:drawRect(...) end
  function o:instantiate() end
  function o:addChild(c) self.children=self.children or {};self.children[#self.children+1]=c end
  function o:addToUIManager()self.added=true end
  function o:removeFromUIManager()self.removed=true end
  function o:setVisible(v) self.visible=v end
  function o:bringToTop() end
  function o:setResizable(v)self.resizable=v end
  return o
end
ISCollapsableWindow={}
function ISCollapsableWindow:derive(name)
  return setmetatable({type=name},{__index=self})
end
function ISCollapsableWindow:new(x,y,w,h)
  return widget(setmetatable({x=x,y=y,width=w,height=h},{__index=self}))
end
function ISCollapsableWindow.createChildren(self)end
function ISCollapsableWindow.render(self)end
ISButton={new=function(self,x,y,w,h,title,parent,method)
  local o=widget({title=title,action=method,x=x,y=y,width=w,height=h})
  function o:setTitle(value)self.title=value end
  return o
end}
ISTextEntryBox={new=function(self,value,x,y,w,h)
  local o=widget({value=value,x=x,y=y,width=w,height=h})
  function o:getText()return self.value end
  function o:setText(v)self.value=v end
  return o
end}
ISScrollingListBox={new=function(self,x,y,w,h)
  local o=widget({items={},selected=0,x=x,y=y,width=w,height=h})
  function o:clear()self.items={}end
  function o:addItem(text,item) self.items[#self.items+1]={text=text,item=item} end
  function o:setOnMouseDownFunction(target,cb)self.mouseDownTarget=target;self.mouseDown=cb end
  function o:setOnMouseDoubleClick(target,cb)self.doubleClickTarget=target;self.doubleClick=cb end
  return o
end}
ISComboBox={new=function(_,x,y,w,h,target,fn)
  local o=widget({x=x,y=y,width=w,height=h,target=target,onChange=fn,options={},selected=0})
  function o:addOption(label)
    self.options[#self.options+1]=label
    if self.selected==0 then self.selected=1 end
  end
  return o
end}
local fakeScripts={
  {id='Base.Bandage',name='Bandage',module='Base'},
  {id='Base.Hammer',name='Hammer',module='Base'},
  {id='Base.Military_Helmet_Defender-Black',name='Black Tactical Helmet',module='Base'},
  {id='LB.Bag_LegendaryBackpack_Black',name='Legendary Black Backpack',module='LB'},
  {id='MZ.ArmetHelm',name='Knight Helmet',module='MZ'}
}
for _,v in ipairs(fakeScripts) do
  function v:getFullName()return self.id end
  function v:getDisplayName()return self.name end
  function v:getModuleName()return self.module end
  function v:getObsolete()return false end
  function v:isHidden()return false end
end
getAllItems=function()return {size=function()return #fakeScripts end,get=function(_,i)return fakeScripts[i+1]end}end
getCore=function()return {getScreenWidth=function()return 1200 end,getScreenHeight=function()return 850 end}end
commands={}
WHWE_Client={player=function()return {getX=function()return 100 end,getY=function()return 200 end,getZ=function()return 0 end}end,
  sendAdmin=function(cmd,args)commands[#commands+1]={cmd=cmd,args=args} end}
local U=require 'WHWE_AdminUI'
local ui=U.open()
assert(ui and ui.width==1120 and ui.height==792)
assert(ui.uiScale>0.8 and ui.uiScale<1)
assert(#commands==1 and commands[1].cmd=='AdminRequest')
local presets={{id='preset_1',name='Default',loot={{item='Base.Bandage',count=3}}},
 {id='preset_2',name='Medical',loot={{item='Base.Hammer',count=2}}}}
ui:updateFromServer({enabled=false,intervalMinutes=120,lifetimeMinutes=30,
 points={{name='a',x=10,y=20,z=0}},presets=presets,
 bossEnabled=false,bossLifetimeMinutes=15,bossHudRadius=200,bossStartTime='20:30',
 bossPoints={{name='BossArena',x=900,y=901,z=0}},bossAdapterReady=true,
 bagItem='Base.Bag_DuffelBag',nextAt=200000,serverNow=100000})
assert(#ui.pointsList.items==1 and #ui.presetList.items==2 and #ui.testPresetList.items==2)
assert(#ui.lootList.items==1 and ui.lootList.items[1].text=='1. 绷带 x3')
ui:onToggle();ui.interval:setText('5');ui.lifetime:setText('2');ui:onSave()
assert(commands[#commands].cmd=='SaveSettings' and commands[#commands].args.intervalMinutes=='5')
ui.entryX:setText('12');ui.entryY:setText('13');ui.entryZ:setText('0');ui:onAddPoint()
assert(commands[#commands].cmd=='AddPoint' and commands[#commands].args.x=='12')
ui:onAddCurrent();assert(commands[#commands].args.x==100)
ui.pointsList.selected=1;ui:onRemovePoint();assert(commands[#commands].cmd=='RemovePoint')
ui:render();ui:onLootTab();assert(ui.page=='loot');ui:render()
ui.presetList.selected=2;ui:syncSelectedPreset()
assert(ui.presetName:getText()=='Medical' and ui.lootList.items[1].item.count==2 and ui.lootList.items[1].text=='1. 锤子 x2')
ui.presetName:setText('NewName');ui:onRenamePreset()
assert(commands[#commands].cmd=='RenamePreset' and commands[#commands].args.presetId=='preset_2')
-- Native registry picker must show all loaded modded items, including hyphenated IDs.
ui.count:setText('4')
ui:onChooseLootItem()
local picker=ui.itemPicker
assert(picker and #picker.records==5 and #picker.list.items==5)
assert(picker.list.items[1].text:find('Base.',1,true)==nil) -- no raw IDs in user-facing rows
picker.search:setText('战术头盔');picker:refreshResults()
assert(#picker.list.items==1 and picker.list.items[1].text=='黑色战术头盔')
assert(picker.list.items[1].item.id=='Base.Military_Helmet_Defender-Black')
picker.search:setText('Defender-Black');picker:refreshResults()
assert(#picker.list.items==1) -- raw ID remains searchable but hidden
picker.list.selected=1
picker:onConfirm()
assert(ui.itemPicker==nil and commands[#commands].cmd=='AddLoot')
assert(commands[#commands].args.item=='Base.Military_Helmet_Defender-Black' and commands[#commands].args.count=='4')
assert(ui.itemId:getText()=='黑色战术头盔') -- friendly name in edit box, original ID in network command
ui:onChooseBagItem()
picker=ui.itemPicker
picker.moduleFilter.selected=3 -- sorted modules: Base, LB, MZ
picker:onModuleChanged()
assert(#picker.list.items==1 and picker.list.items[1].item.id=='LB.Bag_LegendaryBackpack_Black')
picker:onDoublePick(picker.list.items[1].item)
assert(ui.bagId:getText()=='黑色传奇背包' and ui.itemPicker==nil)
ui:onSave()
assert(commands[#commands].cmd=='SaveSettings' and commands[#commands].args.bagItem=='LB.Bag_LegendaryBackpack_Black')
ui.itemId:setText('Base.Bandage');ui.count:setText('4');ui:onAddLoot()
assert(ui:resolvedItemField('loot')=='Base.Bandage') -- manual entry overrides a previous named selection
assert(commands[#commands].cmd=='AddLoot' and commands[#commands].args.count=='4' and commands[#commands].args.presetId=='preset_2')
ui.lootList.selected=1;ui:onRemoveLoot()
assert(commands[#commands].cmd=='RemoveLoot' and commands[#commands].args.presetId=='preset_2')
ui:onRemovePreset()
assert(commands[#commands].cmd=='RemovePreset' and commands[#commands].args.presetId=='preset_2')
ui.presetName:setText('Third');ui:onCreatePreset()
assert(commands[#commands].cmd=='CreatePreset' and commands[#commands].args.name=='Third')
ui.bagId:setText('Base.Bag_DuffelBag');ui:onSave()
assert(ui:resolvedItemField('bag')=='Base.Bag_DuffelBag') -- manual backup path
assert(commands[#commands].cmd=='SaveSettings' and commands[#commands].args.bagItem=='Base.Bag_DuffelBag')
ui:onTestTab();assert(ui.page=='test');ui:render()
ui:onForceHere()
assert(commands[#commands].cmd=='ForceEvent' and commands[#commands].args.kind=='airdrop' and not commands[#commands].args.presetId)
ui:onTestMode();assert(ui.testPresetMode=='selected')
ui.testPresetList.selected=2;ui:onForceHere()
assert(commands[#commands].cmd=='ForceEvent' and commands[#commands].args.presetId=='preset_2')
ui:onForceRandom()
assert(commands[#commands].cmd=='ForceEvent' and commands[#commands].args.mode=='random' and commands[#commands].args.presetId=='preset_2')
ui.testPointList.selected=1;ui:onForceSelected()
assert(commands[#commands].cmd=='ForceEvent' and commands[#commands].args.mode=='selected' and commands[#commands].args.index==1)
ui:onStop();assert(commands[#commands].cmd=='StopEvent' and commands[#commands].args.kind=='airdrop')
-- World Boss is a distinct top-level section, not a subtype of airdrop tests.
ui:onBossTab();assert(ui.page=='bossSites' and ui.section=='boss')
assert(ui.sitesTab.visible==false and ui.bossSitesTab.visible==true)
assert(#ui.bossPointsList.items==1 and #ui.bossTestPointList.items==1
  and #ui.privateBossPointsList.items==1)
assert(ui.bossTime:getText()=='20:30' and ui.bossRadius:getText()=='200',
  'server Beijing time / default HUD range must be visible')
ui:onBossToggle();ui.bossTime:setText('21:15')
ui.bossLifetime:setText('22');ui.bossRadius:setText('240')
ui:onSaveBoss()
assert(commands[#commands].cmd=='SaveBossSettings' and commands[#commands].args.lifetimeMinutes=='22'
    and commands[#commands].args.hudRadius=='240'
    and commands[#commands].args.startTime=='21:15' and commands[#commands].args.enabled)
ui.bossX:setText('801');ui.bossY:setText('802');ui.bossZ:setText('0')
ui:onAddBossPoint()
assert(commands[#commands].cmd=='AddBossPoint' and commands[#commands].args.x=='801')
ui:onAddBossCurrent()
assert(commands[#commands].cmd=='AddBossPoint' and commands[#commands].args.x==100)
ui.bossPointsList.selected=1;ui:onRemoveBossPoint()
assert(commands[#commands].cmd=='RemoveBossPoint' and commands[#commands].args.index==1)
ui:onBossTestTab();assert(ui.page=='bossTest')
assert(ui.testTab.visible==false and ui.bossTestTab.visible==true)
ui:onBossForceHere()
assert(commands[#commands].cmd=='ForceEvent' and commands[#commands].args.kind=='boss'
    and commands[#commands].args.mode=='here' and commands[#commands].args.presetId==nil)
ui:onBossForceRandom()
assert(commands[#commands].args.kind=='boss' and commands[#commands].args.mode=='random')
ui.bossTestPointList.selected=1;ui:onBossForceSelected()
assert(commands[#commands].args.kind=='boss' and commands[#commands].args.mode=='selected'
    and commands[#commands].args.index==1)
ui:onBossStop();assert(commands[#commands].cmd=='StopEvent' and commands[#commands].args.kind=='boss')
-- Private rehearsal is a third, independent tab with no reuse of the public summon action.
ui:onBossPrivateTab();assert(ui.page=='bossPrivate' and ui.section=='boss')
assert(ui.bossPrivateTab.visible==true and ui.bossTestTab.visible==true)
ui.privateTestNames:setText('alice,bob')
ui:onPrivateHere()
assert(commands[#commands].cmd=='StartPrivateBossTest' and commands[#commands].args.mode=='here'
  and commands[#commands].args.testers=='alice,bob' and commands[#commands].args.kind==nil)
ui:onPrivateRandom()
assert(commands[#commands].cmd=='StartPrivateBossTest' and commands[#commands].args.mode=='random')
ui.privateBossPointsList.selected=1;ui:onPrivateSelected()
assert(commands[#commands].cmd=='StartPrivateBossTest'
  and commands[#commands].args.mode=='selected' and commands[#commands].args.index==1)
ui:onPrivatePreview()
assert(commands[#commands].cmd=='PreviewPrivateBossSettlement')
ui:onPrivatePayout()
assert(commands[#commands].cmd=='PayoutPrivateBossTest' and commands[#commands].args.kind==nil)
ui:onPrivateStop()
assert(commands[#commands].cmd=='StopPrivateBossTest')
ui:onSelectAirdrop();assert(ui.selectedKind=='airdrop' and ui.page=='test')
assert(ui.bossTestTab.visible==false and ui.bossPrivateTab.visible==false and ui.sitesTab.visible==true)
ui:onRefresh();assert(commands[#commands].cmd=='AdminRequest')
ui:onSitesTab();assert(ui.page=='sites')
print('PASS: localized in-game names, hidden stable fullType, Chinese and ID search, presets, bags, vanilla UI controls')
'''.replace('__CLIENT__',str(MOD/'client')).replace('__SHARED__',str(MOD/'shared'))
    rc=lib.luaL_loadstring(L,script.encode())
    if rc==0:rc=lib.lua_pcallk(L,0,0,0,0,None)
    if rc:raise RuntimeError((lib.lua_tolstring(L,-1,None) or b'unknown').decode('utf-8','replace'))
finally:lib.lua_close(L)
