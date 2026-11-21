#!/usr/bin/env python3
"""Lua compile + server native-API mock integration. Not a running-game test."""
import ctypes as C
import ctypes.util
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
MOD=ROOT/'Contents/mods/Mewren_WorldEvents/42'
paths=sorted((MOD/'media/lua').rglob('*.lua'))
so=ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
if not so: raise SystemExit('Lua 5.3+ shared library needed')
lib=C.CDLL(so)
lib.luaL_newstate.restype=C.c_void_p
lib.luaL_openlibs.argtypes=[C.c_void_p]
lib.luaL_loadfilex.argtypes=[C.c_void_p,C.c_char_p,C.c_char_p]
lib.luaL_loadstring.argtypes=[C.c_void_p,C.c_char_p]
lib.lua_pcallk.argtypes=[C.c_void_p,C.c_int,C.c_int,C.c_int,C.c_longlong,C.c_void_p]
lib.lua_tolstring.argtypes=[C.c_void_p,C.c_int,C.c_void_p];lib.lua_tolstring.restype=C.c_char_p
lib.lua_settop.argtypes=[C.c_void_p,C.c_int]
lib.lua_close.argtypes=[C.c_void_p]
state=lib.luaL_newstate();lib.luaL_openlibs(state)
def run(src):
    rc=lib.luaL_loadstring(state,src.encode())
    if rc==0: rc=lib.lua_pcallk(state,0,0,0,0,None)
    if rc:
        msg=lib.lua_tolstring(state,-1,None)
        raise AssertionError((msg or b'unknown Lua error').decode('utf-8','replace'))
    lib.lua_settop(state,0)
try:
    for path in paths:
        if lib.luaL_loadfilex(state,str(path).encode(),None):
            raise AssertionError('Lua syntax invalid '+str(path)+': '+lib.lua_tolstring(state,-1,None).decode())
        lib.lua_settop(state,0)
    print('PASS: Lua 5.3/5.4 syntax',len(paths),'files')
    run(r'''

package.path = '__SHARED__/?.lua;__SERVER__/?.lua;__CLIENT__/?.lua;' .. package.path
now=6000000000
getTimestampMs=function() return now end
isServer=function() return true end
isClient=function() return false end
local function event()
  local handlers={}
  return {Add=function(fn) handlers[#handlers+1]=fn end,Fire=function(...) for _,h in ipairs(handlers) do h(...) end end}
end
Events={OnInitGlobalModData=event(),OnServerStarted=event(),EveryOneMinute=event(),LoadChunk=event(),OnObjectAboutToBeRemoved=event(),OnClientCommand=event()}
ModData={store={}}
ModData.getOrCreate=function(key) ModData.store[key]=ModData.store[key] or {};return ModData.store[key] end
packets={}
local players={{name='admin'},{name='member'}}
getOnlinePlayers=function() return {size=function() return #players end,get=function(_,n)return players[n+1] end} end
sendServerCommand=function(p,m,c,a) packets[#packets+1]={who=p,module=m,command=c,args=a} end
ZombRand=function(max) return 0 end
local squares={}
local function arr(items) return {size=function()return #items end,get=function(_,n)return items[n+1]end} end
local cell={}
function cell:getGridSquare(x,y,z) return squares[x..','..y..','..z] end
getCell=function()return cell end
function addSquare(x,y,z)
  local sq={x=x,y=y,z=z,world={}}
  function sq:getX()return self.x end
  function sq:getY()return self.y end
  function sq:getZ()return self.z end
  function sq:isFree()return not self.occupied end
  function sq:isBlockedTo(other)return other.blocked == true end
  function sq:getWorldObjects()return arr(self.world)end
  function sq:AddWorldInventoryItem(item,xoff,yoff,zoff,forced)
    assert(item.getItemContainer and item:getItemContainer(),'must use a real backpack')
    assert(xoff==0.5 and yoff==0.5 and zoff==0 and forced==false)
    local obj={item=item}
    function obj:getItem()return self.item end
    function obj:setIgnoreRemoveSandbox(v) self.ignoreSandbox=v end
    function obj:setExtendedPlacement(v)self.extendedPlacement=v end
    function obj:transmitCompleteItemToClients()self.synced=true end
    self.world[#self.world+1]=obj
    function item:getWorldItem()return obj end
    return item
  end
  squares[x..','..y..','..z]=sq
  return sq
end
InventoryItemFactory=nil -- Regression: this Java class is absent from the B42 Lua globals.
nextItemId=1000
instanceItem=function(id)
  if id~='Base.Bag_DuffelBag' and id~='LB.Bag_LegendaryBackpack_Black' then return nil end
  local c={items={}}
  function c:getItems()return arr(self.items)end
  function c:AddItem(full)
    if not string.match(full,'^Base%.') then return nil end
    nextItemId=nextItemId+1
    local child={kind=full,uid=nextItemId}
    function child:getFullType()return self.kind end
    function child:getID()return self.uid end
    self.items[#self.items+1]=child
    return child
  end
  local item={id=id,data={}}
  function item:getItemContainer() return c end
  function item:getModData() return self.data end
  item.inventory=c
  return item
end
getScriptManager=function()return {FindItem=function(_,t) if string.match(t,'^Base%.') or string.match(t,'^LB%.')then return {} end end} end
local C=require 'WHWE_Config'
-- Simulate a saved v0.2.4 configuration; legacy fixed loot migrates to one preset.
ModData.store[C.saveKey]={settings={airdrop={enabled=false,intervalMinutes=120,lifetimeMinutes=30,
    bagItem='Base.Bag_DuffelBag',loot={{item='Base.Bandage',count=6}}}}}
ModData.store[C.saveKey].settings.boss={enabled=false,lifetimeMinutes=15,hudRadius=100,points={}}
local Server=require 'WHWE_Server'
Server.tick()
local store=ModData.store[C.saveKey]
assert(store and #store.settings.airdrop.presets==1)
assert(store.settings.boss.hudRadius==200 and store.settings.boss.startMinute==1230,
    'legacy 100 tile Boss default must migrate to 200 and preserve 20:30 Beijing start')
local firstId=store.settings.airdrop.presets[1].id
assert(store.settings.airdrop.presets[1].loot[1].count==6,'migration lost old loot')
local admin={getAccessLevel=function()return 'admin'end,getX=function()return 200.5 end,getY=function()return 300.5 end,getZ=function()return 0 end,getCurrentSquare=function()return cell:getGridSquare(200,300,0) end}
local user={getAccessLevel=function()return 'none'end,getX=function()return 200 end,getY=function()return 300 end,getZ=function()return 0 end}
assert(Server.adminAction(user,'CreatePreset',{name='CHEAT'},false)==false)
for i=1,10 do assert(Server.adminAction(admin,'AddPoint',{x=200+i*10,y=300,z=0,name='Location'..i},false)==true) end
assert(#store.points==10)
assert(Server.adminAction(admin,'CreatePreset',{name='Medical'},false)==true)
local medId=store.settings.airdrop.presets[2].id
assert(Server.adminAction(admin,'CreatePreset',{name='Tools'},false)==true)
local toolsId=store.settings.airdrop.presets[3].id
assert(medId~=toolsId and medId~=firstId)
assert(Server.adminAction(admin,'AddLoot',{presetId=medId,item='Base.Bandage',count=4},false)==true)
assert(Server.adminAction(admin,'AddLoot',{presetId=medId,item='Base.Military_Helmet_Defender-Black',count=1},false)==true, 'modded hyphenated ItemID must work')
assert(Server.adminAction(admin,'RemoveLoot',{presetId=medId,index=2},false)==true, 'cleanup test-only loot before full scenario')
assert(Server.adminAction(admin,'SaveSettings',{enabled=false,intervalMinutes=120,lifetimeMinutes=30,bagItem='LB.Bag_LegendaryBackpack_Black'},false)==true, 'modded backpack must be accepted')
assert(Server.adminAction(admin,'SaveSettings',{enabled=false,intervalMinutes=120,lifetimeMinutes=30,bagItem='Base.Bag_DuffelBag'},false)==true)
assert(Server.adminAction(admin,'AddLoot',{presetId=medId,item='Base.Hammer',count=2},false)==true)
assert(Server.adminAction(admin,'AddLoot',{presetId=toolsId,item='Base.Hammer',count=1},false)==true)
assert(Server.adminAction(admin,'RenamePreset',{presetId=medId,name='Medical Supplies'},false)==true)
assert(store.settings.airdrop.presets[2].name=='Medical Supplies')
assert(Server.adminAction(admin,'AddLoot',{presetId='invalid',item='Base.Hammer',count=100},false)==false)
assert(Server.adminAction(admin,'AddLoot',{presetId=toolsId,item='Base.Hammer',count=7},false)==true)
assert(store.settings.airdrop.presets[2].loot[2].count==2)
assert(store.settings.airdrop.presets[3].loot[1].count==7)
assert(Server.adminAction(admin,'SaveSettings',{enabled=true,intervalMinutes=3,lifetimeMinutes=2,bagItem='Base.Bag_DuffelBag'},false)==true)
assert(InventoryItemFactory==nil, 'regression test must run WITHOUT the unavailable Java class')
assert(Server.adminAction(admin,'SaveSettings',{enabled=true,intervalMinutes=3,lifetimeMinutes=2,bagItem='Base.Hammer'},false)==false)
-- A manual test must not postpone the configured automatic due time.
local originalDue=store.nextAt.airdrop
local earlySquare=addSquare(200,300,0)
now=now+20000
assert(Server.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=medId},false)==true)
assert(store.nextAt.airdrop==originalDue,'manual test changed automatic schedule')
assert(Server.endEvent('airdrop','admin')==true)
assert(store.nextAt.airdrop==originalDue,'manual end changed future automatic schedule')
-- A failed manual test at a loaded tile must not announce an event or leave an arrow.
local startedCount = 0
for _,pkt in ipairs(packets) do if pkt.command=='Started' then startedCount=startedCount+1 end end
local originalFactory=instanceItem
instanceItem=function(id) return nil end
assert(Server.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=medId},false)==false)
assert(store.active.airdrop==nil, 'failed spawn cannot stay active')
local afterFail=0
for _,pkt in ipairs(packets) do if pkt.command=='Started' then afterFail=afterFail+1 end end
assert(afterFail==startedCount, 'failed spawn must not broadcast Started')
instanceItem=nil
local success, code=Server.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=medId},false)
assert(success==false and code=='native_instance_item_unavailable', 'missing vanilla constructor must report its name')
assert(store.active.airdrop==nil, 'failed vanilla constructor must not leave active event')
instanceItem=originalFactory
assert(#earlySquare.world==1,'manual reward should remain in world')
now=now-20000
-- Automatic event: uniformly chosen preset, same 10-point coordinate pool.
ZombRand=function(max) return max-1 end
now=now+180100
Server.tick()
local first=store.active.airdrop
assert(first and first.phase=='pending' and first.x and first.y)
assert(first.presetId==toolsId and first.presetName=='Tools','automatic preset selection incorrect')
assert(#first.loot==1 and first.loot[1].count==7)
-- Edits to the preset after launch must not retroactively alter the pending event.
assert(Server.adminAction(admin,'AddLoot',{presetId=toolsId,item='Base.Hammer',count=12},false)==true)
assert(first.loot[1].count==7,'active event loot must be snapshotted')
local sq=addSquare(first.x,first.y,0)
Server.tick()
assert(store.active.airdrop.phase=='spawned')
assert(#sq.world==1 and #sq.world[1].item.inventory.items==7)
assert(sq.world[1].item.data.WHWE_airdropEventId==first.id)
assert(sq.world[1].ignoreSandbox==true and sq.world[1].extendedPlacement==false and sq.world[1].synced)
Server.tick();assert(#sq.world==1,'same event retry must not duplicate')
WHWE_Server.loaded=nil;package.loaded['WHWE_Server']=nil;WHWE_Server=nil
local Again=require 'WHWE_Server'
Again.tick();assert(#sq.world==1,'restart must not duplicate an active bag')
assert(Again.endEvent('airdrop','admin')==true and #sq.world==1)
-- Manual event: explicitly choose Medical with fixed quantities, no random ranges.
local here=addSquare(200,300,0)
assert(Again.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=medId},false)==true)
local manual=store.active.airdrop
assert(manual.presetId==medId and #manual.loot==2 and #here.world==1)
assert(#here.world[1].item.inventory.items==6)
assert(Again.endEvent('airdrop')==true and #here.world==1)
-- Random manual trigger uses the same uniform selection; forced preset must exist.
assert(Again.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId='missing'},false)==false)
assert(Again.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here'},false)==true)
assert(store.active.airdrop.presetId==toolsId)
assert(Again.endEvent('airdrop')==true)
-- Same fixed coordinate can host another reward without removing the previous one.
assert(Again.startEvent('airdrop',{x=sq.x,y=sq.y,z=sq.z},firstId)==true)
assert(#sq.world==2 and sq.world[2].item~=sq.world[1].item)
assert(#sq.world[2].item.inventory.items==6)
assert(Again.endEvent('airdrop')==true and #sq.world==2)
-- Picking up the active bag immediately ends THIS event and broadcasts to all.
assert(Again.startEvent('airdrop',{x=sq.x,y=sq.y,z=sq.z},firstId)==true)
local claimed=store.active.airdrop
assert(claimed and claimed.phase=='spawned' and #sq.world==3)
local countEnded=0
for _,pkt in ipairs(packets) do if pkt.command=='Ended' then countEnded=countEnded+1 end end
Events.OnObjectAboutToBeRemoved.Fire(sq.world[1]) -- old reward is NOT the active event
assert(store.active.airdrop==claimed, 'old bag cannot claim a new event')
local originalLookup=cell.getGridSquare
cell.getGridSquare=function(self,x,y,z)
  if x==sq.x and y==sq.y and z==sq.z then return nil end
  return originalLookup(self,x,y,z)
end
assert(Again.checkAirdropClaimed()==false and store.active.airdrop==claimed,'unloaded spawned square is not evidence of pickup')
cell.getGridSquare=originalLookup
Events.OnObjectAboutToBeRemoved.Fire({getItem=function() return nil end})
assert(store.active.airdrop==claimed, 'unrelated world object cannot claim')
Events.OnObjectAboutToBeRemoved.Fire(sq.world[3])
assert(store.active.airdrop==nil, 'picking active reward must end public event')
assert(#sq.world==3, 'event ending must not delete or move the bag itself')
local claimedEnd=0
for _,pkt in ipairs(packets) do
    if pkt.command=='Ended' and pkt.args.reason=='claimed' and pkt.args.event.id==claimed.id then claimedEnd=claimedEnd+1 end
end
assert(claimedEnd==#players,'claim must be broadcast to all connected players')
Events.OnObjectAboutToBeRemoved.Fire(sq.world[3])
local afterDuplicate=0
for _,pkt in ipairs(packets) do if pkt.command=='Ended' then afterDuplicate=afterDuplicate+1 end end
assert(afterDuplicate==countEnded+#players,'duplicate remove event must not end twice')
sq.world={sq.world[1],sq.world[2]} -- game removes reward after about-to-remove hook
-- Claim when the contents of the active bag change, without taking the bag.
local function makeHereEvent(preset)
  assert(Again.startEvent('airdrop',{x=sq.x,y=sq.y,z=sq.z},preset)==true)
  local event=store.active.airdrop
  assert(event.phase=='spawned' and type(event.lootSignature)=='string')
  local worldBag=sq.world[#sq.world].item
  assert(worldBag.data.WHWE_airdropOriginalContents==event.lootSignature)
  return event,worldBag
end
local untouched,untouchedBag=makeHereEvent(firstId)
assert(Again.checkAirdropClaimed()==false and store.active.airdrop==untouched,
  'opening bag without item transfer does not claim it')
table.remove(untouchedBag.inventory.items,1)
assert(Again.checkAirdropClaimed()==true and store.active.airdrop==nil,
  'taking only one item from bag must end marker')
assert(untouchedBag:getWorldItem(), 'partial loot never deletes or reclaims bag')
local added,addedBag=makeHereEvent(firstId)
addedBag.inventory:AddItem('Base.Hammer')
Again.tick()
assert(store.active.airdrop==nil,'putting an item into the bag must end marker')
local swapped,swappedBag=makeHereEvent(firstId)
local removed=table.remove(swappedBag.inventory.items,1)
swappedBag.inventory:AddItem(removed:getFullType())
assert(#swappedBag.inventory.items==6,'same-count swap scenario')
Again.tick()
assert(store.active.airdrop==nil,'same-kind replacement with different item ID must count as touched')
-- Loaded, unchanged bag stays active across ticks and a simulated restart.
local saved,savedBag=makeHereEvent(firstId)
Again.tick();assert(store.active.airdrop==saved)
WHWE_Server.loaded=nil;package.loaded['WHWE_Server']=nil;WHWE_Server=nil
Again=require 'WHWE_Server'
Again.tick();assert(store.active.airdrop==saved,'restart cannot falsely claim untouched bag')
-- Upgrade from v0.2.9: a bag with no snapshot gets baseline only when
-- its contents still match the original event's fixed loot list.
local legacy,legacyBag=saved,savedBag
legacy.lootSignature=nil;legacyBag.data.WHWE_airdropOriginalContents=nil
assert(Again.checkAirdropClaimed()==false and type(legacy.lootSignature)=='string')
table.remove(legacyBag.inventory.items,1)
assert(Again.checkAirdropClaimed()==true and store.active.airdrop==nil,
  'legacy bag: next partial loot must finish marker')
local legacyUsed,legacyUsedBag=makeHereEvent(firstId)
legacyUsed.lootSignature=nil;legacyUsedBag.data.WHWE_airdropOriginalContents=nil
table.remove(legacyUsedBag.inventory.items,1)
assert(Again.checkAirdropClaimed()==true and store.active.airdrop==nil,
  'legacy bag already looted at upgrade must finish marker')
-- Never infer looting merely from temporarily unloaded square.
local unloaded,unloadedBag=makeHereEvent(firstId)
local oldGet=cell.getGridSquare
cell.getGridSquare=function(self,x,y,z)
  if x==sq.x and y==sq.y and z==sq.z then return nil end
  return oldGet(self,x,y,z)
end
table.remove(unloadedBag.inventory.items,1)
assert(Again.checkAirdropClaimed()==false and store.active.airdrop==unloaded)
cell.getGridSquare=oldGet
assert(Again.checkAirdropClaimed()==true and store.active.airdrop==nil)
-- Old backpacks do not end a new session, even when old contents are changed.
local current,currentBag=makeHereEvent(firstId)
table.remove(untouchedBag.inventory.items,1)
Again.tick();assert(store.active.airdrop==current)
assert(Again.endEvent('airdrop','admin')==true)
-- Deleting a plan affects future events only. New events use remaining presets.
assert(Again.adminAction(admin,'RemovePreset',{presetId=toolsId},false)==true)
assert(#store.settings.airdrop.presets==2)
assert(Again.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=toolsId},false)==false)
assert(Again.adminAction(admin,'RemoveLoot',{presetId=medId,index=2},false)==true)
assert(#store.settings.airdrop.presets[2].loot==1)
-- Never regenerate a collected bag in the same event.
assert(Again.adminAction(admin,'ForceEvent',{kind='airdrop',mode='here',presetId=medId},false)==true)
here.world={}
Again.tick();assert(#here.world==0)
assert(store.active.airdrop==nil, 'missing backpack must end the marker even without removal callback')
assert(Again.endEvent('airdrop')==false)
-- A temporarily unloaded square is not proof of a claim.
assert(Again.startEvent('airdrop',{x=7777,y=7777,z=0},firstId)==true)
assert(store.active.airdrop.phase=='pending')
local never=store.active.airdrop
assert(Again.checkAirdropClaimed()==false and store.active.airdrop==never)
assert(Again.endEvent('airdrop')==true)
-- Unloaded/expired chunk: no reward; chunk-loaded callback creates exactly one.
assert(Again.startEvent('airdrop',{x=4444,y=5555,z=0,name='Remote'},firstId)==true)
assert(store.active.airdrop.phase=='pending')
now=now+500000;Again.tick();assert(store.active.airdrop==nil)
local far=addSquare(4444,5555,0);Again.tick();assert(#far.world==0)
assert(Again.startEvent('airdrop',{x=9100,y=9100,z=0},medId)==true)
local loaded=addSquare(9100,9100,0)
Events.LoadChunk.Fire({wx=910,wy=910})
assert(store.active.airdrop.phase=='spawned' and #loaded.world==1)
assert(Again.endEvent('airdrop')==true and #loaded.world==1)
-- Boss remains an external adapter, unaffected by loot-preset changes.
assert(Again.adminAction(admin,'ForceEvent',{kind='boss',mode='here'},false)==false)
local bossCount=0
Again.registerBossAdapter(function(e,square)bossCount=bossCount+1;return true,'external-1' end)
assert(Again.adminAction(admin,'ForceEvent',{kind='boss',mode='here'},false)==true and bossCount==1)
local bossId=store.active.boss.id
assert(Again.bossDefeated(bossId)==true)
-- The Tyrant adapter owns entity calls only. WorldEvents owns clock and cleanup.
WHWE_Server=nil;package.loaded['WHWE_Server']=nil
Events.OnServerStarted=event()
Events.OnTick=event()
-- A fresh simulated server boot must not retain old Lua event callbacks.
Events.LoadChunk=event()
local World=require 'WHWE_Server'
local death, spawns, removals, notices, noticeArgs = nil, {}, {}, {}, {}
local failSpawn, canRemove = false, false
local bossX, positionReads = 8000, 0
RE2TyrantBoss={
    RegisterWorldBossDeathHandler=function(handler) death=handler;return true end,
    SpawnWorldBoss=function(x,y,z,id,exact)
        spawns[#spawns+1]={x=x,y=y,z=z,id=id,exact=exact}
        if failSpawn then return nil,'tyrant-outfit-unavailable' end
        return {
            isDead=function() return false end,
            getCurrentSquare=function() return true end,
            getModData=function() return {RE2TyrantBoss=true, WHZI_worldBossEventId=id, RE2TyrantAssignedPID='tyrant-'..id} end,
            getX=function() positionReads=positionReads+1; return bossX end,
            getY=function() return y end,
            getZ=function() return z end,
        },'tyrant-'..id
    end,
    RemoveWorldBoss=function(id,pid)
        assert(pid=='tyrant-'..id)
        removals[#removals+1]=id
        return canRemove,'boss-not-loaded'
    end,
}
MewrenMegaphoneServer={BroadcastLocalizedSystem=function(key,params)
    notices[#notices+1]=key
    noticeArgs[#noticeArgs+1]=params
    return true
end}
local midnight, day = 864000000-28800000, 86400000
local warningAt, startAt = (21*60+5)*60000, (21*60+15)*60000
now=midnight+warningAt
World.tick();assert(#notices==0 and type(death)=='function','automatic Boss must default off')
assert(store.settings.boss and store.settings.boss.enabled==false)
assert(World.adminAction(admin,'AddBossPoint',{x=8000,y=8001,z=0,name='Tyrant Arena'},false))
assert(#store.settings.boss.points==1 and store.settings.boss.points[1].name=='Tyrant Arena')
assert(#store.points==10,'Boss arenas must not change airdrop coordinates')
assert(not World.adminAction(user,'AddBossPoint',{x=999,y=999,z=0,name='Unauthorized'},false))
assert(not World.adminAction(admin,'AddBossPoint',{x=8000,y=8001,z=0,name='Duplicate'},false))
assert(not World.adminAction(admin,'SaveBossSettings',{enabled=true,startTime='21:15',lifetimeMinutes=0,hudRadius=200},false))
for _,badTime in ipairs({'21:60','24:00','9:15','21:15:00','21:15 ','-1:00',''}) do
    local ok,reason=World.adminAction(admin,'SaveBossSettings',{
        enabled=true,startTime=badTime,lifetimeMinutes=15,hudRadius=200},false)
    assert(not ok and reason=='invalid_boss_start_time', 'invalid Beijing clock accepted: '..badTime)
end
assert(store.settings.boss.startMinute==1230 and store.settings.boss.enabled==false,
    'failed save must not mutate Boss settings')
assert(World.adminAction(admin,'SaveBossSettings',{
    enabled=true,startTime='21:15',lifetimeMinutes=15,hudRadius=200},false))
assert(store.settings.boss.enabled and store.settings.boss.lifetimeMinutes==15
    and store.settings.boss.hudRadius==200 and store.settings.boss.startMinute==1275)
World.tick();World.tick()
assert(#notices==1 and notices[1]=='IGUI_WHWE_BroadcastBossWarning')
assert(noticeArgs[1] and noticeArgs[1][1]=='21:15','warning must announce the configured Beijing time')
now=midnight+startAt+1000
World.tick()
local scheduled=store.active.boss
assert(scheduled and scheduled.phase=='pending' and #spawns==0)
assert(scheduled.starts==midnight+startAt and scheduled.expires==scheduled.starts+900000)
assert(notices[#notices]=='IGUI_WHWE_BroadcastBossRally')
local pendingBoard, pendingStarted, pendingStartedCount, pendingHudCount
pendingStartedCount,pendingHudCount=0,0
for _,packet in ipairs(packets) do
    if packet.command=='Started' and packet.args.event and packet.args.event.id==scheduled.id then
        assert(packet.args.event.phase=='pending')
        pendingStarted=packet.args.event
        pendingStartedCount=pendingStartedCount+1
    elseif packet.command=='BossHud' and packet.args.id==scheduled.id then
        assert(packet.args.phase=='pending' and not packet.args.finished)
        pendingBoard=packet.args
        pendingHudCount=pendingHudCount+1
    end
end
assert(pendingStarted and pendingStartedCount>=2 and pendingBoard and pendingHudCount>=2,
    'the live pending Boss must publish global map state and countdown HUD before any chunk loads')
assert(pendingBoard.expires==scheduled.expires and pendingBoard.starts==scheduled.starts
    and pendingBoard.hudRadius==200 and pendingBoard.hasScores==false)
assert(not death(scheduled.id,'tyrant-'..scheduled.id,now))
-- A fresh player entering the server while the arena is unloaded still receives
-- the active map marker and the original countdown, not a new event clock.
local late={getAccessLevel=function()return 'none'end,getUsername=function()return 'late'end}
assert(World.adminAction(late,'Request',{},false))
local seenMap,seenHud=false,false
for _,packet in ipairs(packets) do
    if packet.who==late and packet.command=='State' then
        for _,eventState in ipairs(packet.args.active or {}) do
            if eventState.id==scheduled.id and eventState.phase=='pending' then seenMap=true end
        end
    elseif packet.who==late and packet.command=='BossHud' then
        seenHud=packet.args.id==scheduled.id and packet.args.phase=='pending'
            and packet.args.expires==scheduled.expires
    end
end
assert(seenMap and seenHud,'late joiners must receive pending Boss location and countdown')
-- Wrong chunk does not materialize; the matching chunk does so at once, without
-- waiting for the once-per-minute scheduler or extending the countdown.
Events.LoadChunk.Fire({wx=801,wy=800})
assert(scheduled.phase=='pending' and #spawns==0)
addSquare(8000,8001,0)
now=now+25000
Events.LoadChunk.Fire({wx=800,wy=800})
assert(scheduled.phase=='spawned' and #spawns==1 and spawns[1].x==8000)
assert(scheduled.starts==midnight+startAt and scheduled.expires==scheduled.starts+900000,
    'loaded chunk must not reset the Boss event clock')
Events.LoadChunk.Fire({wx=800,wy=800})
World.tick()
assert(#spawns==1,'loaded chunk and minute tick must never duplicate the same Boss')
assert(notices[#notices]=='IGUI_WHWE_BroadcastBossStarted')
assert(not death(scheduled.id,'wrong-pid',now))
local moveAt=now+10000
bossX=8200
now=moveAt-1
Events.OnTick.Fire(); assert(positionReads==0 and scheduled.bossX==nil)
now=moveAt
Events.OnTick.Fire();Events.OnTick.Fire()
assert(positionReads==1 and scheduled.bossX==8200 and scheduled.x==8000)
assert(packets[#packets].command=='BossPosition' and packets[#packets].args.x==8200)

local function lastFor(player, command)
    for i=#packets,1,-1 do
        local packet=packets[i]
        if packet.who==player and packet.command==command then return packet.args end
    end
end
local contestants={}
for i=1,22 do
    local id='char'..i
    local p={getUsername=function() return id end, getDisplayName=function() return 'Player '..i end}
    contestants[i]=p
    players[#players+1]=p
    assert(World.recordBossDamage(scheduled.id,scheduled.externalId,p,130-i))
end
local under={getUsername=function()return 'under'end,
    getDisplayName=function()return 'Under Threshold'end}
players[#players+1]=under
assert(World.recordBossDamage(scheduled.id,scheduled.externalId,under,19))
assert(not World.recordBossDamage(scheduled.id,'wrong-pid',contestants[12],1000))
assert(not World.recordBossDamage(scheduled.id,scheduled.externalId,contestants[12],-1))
assert(not World.adminAction(admin,'RecordBossDamage',{eventId=scheduled.id,damage=10000},false))
local function ownBoard()
    assert(World.adminAction(contestants[12],'Request',{},false))
    return assert(lastFor(contestants[12],'BossHud'))
end
assert(not ownBoard().hasScores)
-- The wall-clock five-second leaderboard gate must work even without game-minute ticks.
local hudBefore=0
for _,packet in ipairs(packets) do
    if packet.command=='BossHud' and packet.args.id==scheduled.id then hudBefore=hudBefore+1 end
end
now=now+4999
Events.OnTick.Fire()
local hudEarly=0
for _,packet in ipairs(packets) do
    if packet.command=='BossHud' and packet.args.id==scheduled.id then hudEarly=hudEarly+1 end
end
assert(hudEarly==hudBefore,'Boss rankings must not broadcast before five seconds')
now=now+1
Events.OnTick.Fire()
local liveBoard=assert(lastFor(contestants[12],'BossHud'))
assert(liveBoard.serverNow==now,'OnTick must refresh ranking at five seconds')
assert(#liveBoard.rows==10 and liveBoard.rows[10].rank==10 and liveBoard.rows[11]==nil)
assert(store.active.boss.scores.totals.char12.damage==118,'score must persist in active session')
assert(liveBoard.rows[1].damage==129,'server must rank by true HP')
assert(liveBoard.hudRadius==200)
assert(liveBoard.selfScore.rank==12 and liveBoard.selfScore.damage==118)
assert(liveBoard.rows[1].key==nil and liveBoard.selfScore.key==nil)
assert(not World.notifyBossReward(contestants[12],scheduled.id,'coins +300'))
-- Native Core coin balance and real Gunsmith recipePages receipt contract.
local bank={}
YeseMarketServer={
    PlayerKey=function(p)return 'account:'..p:getUsername()end,
    PlayerData=function(p)
        local name=p:getUsername()
        bank[name]=bank[name] or {coins=0}
        return bank[name]
    end,
    CoinRoom=function(p)return 100000-YeseMarketServer.PlayerData(p).coins end,
    AddCoins=function(p,amount)
        local row=YeseMarketServer.PlayerData(p)
        row.coins=row.coins+amount
        return row.coins
    end,
    RecordPlayerFlow=function()end, SendPlayerState=function()end,
}
WHG_R1Service={
    account=function(p)
        local data=YeseMarketServer.PlayerData(p)
        data.winterHomeGunsmith=data.winterHomeGunsmith or
            {recipePages=0,rewardReceipts={},revision=0}
        return data.winterHomeGunsmith
    end,
    grantRecipePages=function(p,amount,receipt)
        local gs=WHG_R1Service.account(p)
        if gs.rewardReceipts[receipt] then return true end
        gs.recipePages=gs.recipePages+amount
        gs.rewardReceipts[receipt]=true
        gs.revision=gs.revision+1
        return true
    end,
}
local function pagesOf(name)
    local data=bank[name]
    return data and data.winterHomeGunsmith
        and data.winterHomeGunsmith.recipePages or 0
end
-- Simulate an eligible player dropping offline just before settlement.
for i=#players,1,-1 do
    if players[i]==contestants[11] then table.remove(players,i) end
end
assert(death(scheduled.id,scheduled.externalId,now))
assert(not store.active.boss and #removals==0)
local finalBoard=ownBoard()
assert(finalBoard.finished and finalBoard.x==8200 and finalBoard.expires==midnight+startAt+900000)
Events.OnTick.Fire(); assert(positionReads==1)
assert(#finalBoard.rows==10 and finalBoard.selfScore.rank==12)
assert(#store.bossHistory>0 and store.bossHistory[#store.bossHistory].reason=='defeated')
assert(store.bossHistory[#store.bossHistory].settlement.char12.rank==12)
assert(store.bossHistory[#store.bossHistory].settlement.char12.status=='paid')
assert(bank.char1.coins==1400 and pagesOf('char1')==9)
assert(bank.char2.coins==1300 and pagesOf('char2')==8)
assert(bank.char3.coins==1200 and pagesOf('char3')==7)
assert(bank.char4.coins==1100 and pagesOf('char4')==6)
assert(bank.char5.coins==1000 and pagesOf('char5')==5)
assert(bank.char6.coins==900 and pagesOf('char6')==4)
assert(bank.char10.coins==500 and pagesOf('char10')==4)
assert(bank.char11==nil,'offline player must stay pending')
assert(store.bossHistory[#store.bossHistory].settlement.under.status=='below_minimum')
assert(bank.under==nil and not store.bossRewardDays.under)
assert(World.adminAction(contestants[11],'Request',{},false))
assert(bank.char11.coins==400 and pagesOf('char11')==3,'offline delivery')
assert(bank.char12.coins==400 and pagesOf('char12')==3)
assert(bank.char20.coins==400 and pagesOf('char20')==3)
assert(bank.char21.coins==400 and pagesOf('char21')==3)
assert(bank.char22.coins==400 and pagesOf('char22')==3)
assert(finalBoard.minRewardDamage==20 and store.bossRewardDays.char1)
assert(not World.recordBossDamage(scheduled.id,scheduled.externalId,contestants[12],400))
local receipt12=assert(lastFor(contestants[12],'BossReward'))
assert(receipt12.coins==400 and receipt12.pages==3 and receipt12.rank==12)
assert(receipt12.materials==nil)
local account12=store.bossHistory[#store.bossHistory].settlement.char12
assert(account12.popupConfirmed==false)
assert(not World.adminAction(contestants[12],'AckBossReward',{id='fake'},false))
assert(World.adminAction(contestants[12],'Request',{},false))
assert(bank.char12.coins==400 and pagesOf('char12')==3,'resend does not double-credit')
local receiptsBefore=0
for _,packet in ipairs(packets) do
    if packet.who==contestants[12] and packet.command=='BossReward'
        and packet.args.id==scheduled.id then receiptsBefore=receiptsBefore+1 end
end
assert(receiptsBefore>=2,'unconfirmed currency popup should be resent on each Request')
assert(World.adminAction(contestants[12],'AckBossReward',{id=scheduled.id},false))
assert(account12.popupConfirmed==true)
assert(World.adminAction(contestants[12],'Request',{},false))
local receiptsAfter=0
for _,packet in ipairs(packets) do
    if packet.who==contestants[12] and packet.command=='BossReward'
        and packet.args.id==scheduled.id then receiptsAfter=receiptsAfter+1 end
end
assert(receiptsAfter==receiptsBefore,'confirmed popup must not be resent')
-- Render the real panel using native-shaped test doubles and a skewed local clock.
local drawn, hudPanel = {}, nil
ISPanel={}
function ISPanel:derive()
    local class={}
    class.__index=class
    function class:new(x,y,w,h) return setmetatable({x=x,y=y,width=w,height=h},class) end
    function class:initialise() end
    function class:instantiate() self.javaObject={setConsumeMouseEvents=function(_,v) assert(v==false) end} end
    function class:setWantMouseEvents(v) assert(v==false) end
    function class:addToUIManager() hudPanel=self end
    function class:removeFromUIManager() hudPanel=nil end
    function class:setX(v) self.x=v end
    function class:setY(v) self.y=v end
    function class:setWidth(v) self.width=v end
    function class:setHeight(v) self.height=v end
    function class:drawRect() end
    function class:drawRectBorder() end
    function class:drawText(t,x,y)
        assert(y+10<=self.height)
        drawn[#drawn+1]=t
    end
    class.drawTextRight=class.drawText
    return class
end
package.preload['ISUI/ISPanel']=function() return ISPanel end
UIFont={Small='small'}
getCore=function() return {getScreenWidth=function()return 1280 end,getScreenHeight=function()return 720 end} end
getTextManager=function() return {getFontHeight=function()return 12 end,MeasureStringX=function(_,_,t)return #t*7 end} end
getText=function(k,p) return p and (k..' '..tostring(p)) or k end
local clientTime=1000
getTimestampMs=function() return clientTime end
local near=true
getSpecificPlayer=function()
    return {getX=function() return near and 8200 or 0 end, getY=function()return 8001 end}
end
local hud=require 'WHWE_BossHUD'
hud.receive(pendingBoard)
hud.tick();assert(hudPanel and hudPanel.board.phase=='pending')
hudPanel:prerender()
local preRender=table.concat(drawn,'|')
assert(preRender:find('IGUI_WHWE_BossHUD_Pending',1,true)
    and preRender:find('IGUI_WHWE_BossHUD_AwaitingArrival',1,true)
    and preRender:find('IGUI_WHWE_BossHUD_HideAt 21:30',1,true),
    'pending battle HUD must show its countdown and waiting-for-spawn state')
drawn={}
hud.receive(finalBoard)
hud.tick();assert(hudPanel and hudPanel.board.finished)
hudPanel:prerender()
local rendered=table.concat(drawn,'|')
assert(rendered:find('Player 10',1,true) and not rendered:find('Player 11',1,true))
assert(rendered:find('6,450',1,true),'HUD must show true HP times fifty')
assert(rendered:find('IGUI_WHWE_BossHUD_MinRewardDamage',1,true)
    and rendered:find('1,000',1,true),'HUD reward threshold should show 1,000')
assert(rendered:find('IGUI_WHWE_BossHUD_Rank 12',1,true))
assert(rendered:find('IGUI_WHWE_BossHUD_HideAt 21:30',1,true))
near=false
hud.tick();assert(not hudPanel)
local shownReceipt
package.preload['WHWE_RewardPopup']=function()
    return {show=function(data) shownReceipt=data end,reset=function()end}
end
hud.reward({id=scheduled.id,rank=12,coins=400,pages=3})
assert(shownReceipt and shownReceipt.coins==400 and shownReceipt.pages==3)
hud.tick();assert(not hudPanel,'currency payout should show modal, not a transient toast')
near=true
clientTime=clientTime+6000
hud.tick();assert(hudPanel and hudPanel.board)
clientTime=1000+finalBoard.expires-finalBoard.serverNow
hud.tick();assert(not hudPanel)
hud.reset()
getTimestampMs=function() return now end
World.tick();assert(#spawns==1,'same local slot cannot start twice')

failSpawn=true
local started, reason=World.adminAction(admin,'ForceEvent',{kind='boss',mode='selected',index=1},false)
assert(not started and reason=='tyrant-outfit-unavailable' and not store.active.boss)
failSpawn=false
assert(World.adminAction(admin,'ForceEvent',{kind='boss',mode='selected',index=1},false))
local expired=store.active.boss
now=expired.expires
assert(death(expired.id,expired.externalId,now))
assert(not store.active.boss and #removals==1 and store.bossCleanup[expired.id])
assert(store.bossHistory[#store.bossHistory].reason=='expired')
assert(notices[#notices]=='IGUI_WHWE_BroadcastBossExpired')
now=now+59999;World.tick();assert(#removals==1)
canRemove=true
now=now+1;World.tick()
assert(#removals==2 and not store.bossCleanup[expired.id])

now=midnight+day+startAt+60000
World.tick();assert(not store.active.boss,'late startup cannot replay a missed slot')
assert(World.adminAction(admin,'ForceEvent',{kind='boss',mode='selected',index=1},false))
local persisted=store.active.boss
WHWE_Server=nil;package.loaded['WHWE_Server']=nil
Events.OnServerStarted=event()
Events.LoadChunk=event()
require 'WHWE_Server'
Events.OnServerStarted.Fire()
assert(not store.active.boss and removals[#removals]==persisted.id)
assert(store.bossHistory[#store.bossHistory].reason=='restart')
assert(notices[#notices]=='IGUI_WHWE_BroadcastBossStopped')
-- A start shortly after midnight must warn on the previous Beijing calendar day.
local reloaded=require 'WHWE_Server'
assert(reloaded.adminAction(admin,'SaveBossSettings',{
    enabled=true,startTime='00:05',lifetimeMinutes=15,hudRadius=200},false))
local spawnsBeforeMidnight=#spawns
now=midnight+day+(23*60+55)*60000
reloaded.tick()
assert(notices[#notices]=='IGUI_WHWE_BroadcastBossWarning'
    and noticeArgs[#noticeArgs][1]=='00:05','midnight-crossing warning must use next day start')
assert(#spawns==spawnsBeforeMidnight,'warning must not spawn Boss')
now=midnight+2*day+5*60000+1000
reloaded.tick()
assert(store.active.boss and store.active.boss.phase=='spawned'
    and store.active.boss.starts==midnight+2*day+5*60000
    and #spawns==spawnsBeforeMidnight+1,'midnight clock did not auto-spawn the actual Tyrant')
assert(reloaded.endEvent('boss','admin'))
-- A cancelled/unloaded Boss must never spawn after its original event expiry.
now=now+1000
assert(reloaded.startEvent('boss',{x=9300,y=9300,z=0,name='Unloaded'},nil,true))
local abandoned=store.active.boss
assert(abandoned and abandoned.phase=='pending')
local beforeExpiry=#spawns
now=abandoned.expires
addSquare(9300,9300,0)
Events.LoadChunk.Fire({wx=930,wy=930})
assert(not store.active.boss and #spawns==beforeExpiry,
    'expired pending Boss must clear the event and never appear belatedly')
-- Integrated PRIVATE Boss rehearsal, built on the same real Tyrant adapter.
local privateDamage
RE2TyrantBoss.RegisterWorldBossDamageHandler=function(handler) privateDamage=handler;return true end
WHWE_Server=nil;package.loaded['WHWE_Server']=nil
Events.OnServerStarted=event()
Events.LoadChunk=event()
Events.OnTick=event()
local Private=require 'WHWE_Server'
Events.OnServerStarted.Fire()
assert(type(privateDamage)=='function','effective-damage hook must be registered')
local adminP={getAccessLevel=function() return 'admin' end,
    getUsername=function()return 'test-admin'end,getDisplayName=function()return 'Tester Admin'end,
    getX=function()return 9600 end,getY=function()return 9600 end,getZ=function()return 0 end,
    getCurrentSquare=function()return cell:getGridSquare(9600,9600,0)end}
local alice={getAccessLevel=function()return 'none'end,getUsername=function()return 'alice'end,
    getDisplayName=function()return 'Alice'end,
    getX=function()return 9601 end,getY=function()return 9601 end}
local outsiderX,outsiderY=12000,12000
local outsider={getAccessLevel=function()return 'none'end,getUsername=function()return 'outsider'end,
    getDisplayName=function()return 'Outsider'end,
    getX=function()return outsiderX end,getY=function()return outsiderY end}
for i=#players,1,-1 do players[i]=nil end
players[1],players[2],players[3]=adminP,alice,outsider
assert(Private.adminAction(adminP,'SaveBossSettings',{
    enabled=false,startTime='20:30',lifetimeMinutes=15,hudRadius=200},false))
assert(Private.adminAction(adminP,'AddBossPoint',{x=9600,y=9600,z=0,name='PrivateArena'},false))
local eventPackets, noticesBefore=#packets,#notices
local permitted={mode='selected',index=2}
local denied,why=Private.adminAction(outsider,'StartBossRewardTrial',permitted,false)
assert(not denied and why=='permission_denied','only admins start tests')
-- Unlisted players can stand right beside the arena; there is no roster
-- and no 500-tile 'spectator nearby' rejection.
outsiderX,outsiderY=9602,9602
assert(Private.adminAction(adminP,'StartBossRewardTrial',permitted,false))
local privateEvent=assert(store.active.bossRewardTrial)
assert(privateEvent.rewardTrial and privateEvent.phase=='pending')
assert(privateEvent.participants==nil and privateEvent.participantNames==nil)
assert(#notices==noticesBefore and not store.active.boss,
    'reward trial must not call the megaphone or occupy the official Boss event')
local startedFor,receivedHUD={},{}
for n=eventPackets+1,#packets do
    local packet=packets[n]
    if packet.command=='Started' and packet.args.event
       and packet.args.event.id==privateEvent.id then
        startedFor[packet.who:getUsername()]=true
    elseif packet.command=='BossHud' and packet.args.id==privateEvent.id then
        receivedHUD[packet.who:getUsername()]=packet.args
    end
end
assert(startedFor['test-admin'] and startedFor.alice and startedFor.outsider,
    'all players must see trial event map/arrow status, not a roster')
assert(receivedHUD['test-admin'] and receivedHUD.alice and receivedHUD.outsider,
    'all players must receive trial HUD snapshots')
assert(receivedHUD.outsider.rewardTrial and receivedHUD.outsider.phase=='pending')
-- A player joining late must also receive the world event and HUD.
local rejoin={getUsername=function()return 'newcomer'end,getAccessLevel=function()return 'none'end}
assert(Private.adminAction(rejoin,'Request',{},false))
local latestState,latestHUD
for n=#packets,1,-1 do
    local packet=packets[n]
    if packet.who==rejoin and packet.command=='State' then latestState=packet.args end
    if packet.who==rejoin and packet.command=='BossHud' then latestHUD=packet.args end
end
assert(latestHUD and latestHUD.id==privateEvent.id)
local hasTrial=false
for _,eventState in ipairs(latestState.active) do
    if eventState.id==privateEvent.id then hasTrial=true end
end
assert(hasTrial,'late joiner needs no explicit roster')
addSquare(9600,9600,0)
Events.LoadChunk.Fire({wx=960,wy=960})
assert(privateEvent.phase=='spawned' and privateEvent.externalId
    and spawns[#spawns].id==privateEvent.id)
local countSpawn=#spawns
Events.LoadChunk.Fire({wx=960,wy=960})
assert(#spawns==countSpawn,'duplicate Tyrant from repeated private chunk loaded')
local pEnd=privateEvent.expires
assert(privateDamage(privateEvent.id,privateEvent.externalId,alice,35))
assert(privateDamage(privateEvent.id,privateEvent.externalId,adminP,10))
assert(privateDamage(privateEvent.id,privateEvent.externalId,outsider,21))
-- Real, repeatable rank-prize trial with no daily-claim consumption.
now=now+6000
Private.tick()
assert(#notices==noticesBefore)
local privateRank
for n=#packets,1,-1 do
    local packet=packets[n]
    if packet.who==alice and packet.command=='BossHud'
        and packet.args.id==privateEvent.id then
        privateRank=packet.args
        break
    end
end
assert(privateRank and privateRank.selfScore.rank==1 and privateRank.selfScore.damage==35)
assert(privateRank.rows[2].damage==21 and privateRank.rows[2].name=='Outsider')
assert(privateRank.minRewardDamage==20)
assert(not Private.adminAction(adminP,'PreviewPrivateBossSettlement',{},false))
assert(not Private.adminAction(adminP,'PayoutPrivateBossTest',{},false))
-- The reward trial uses the same Gunsmith receipt API on a fresh Core account.
local trialBank={}
YeseMarketServer={
    PlayerKey=function(p)return 'character:'..p:getUsername()end,
    PlayerData=function(p)
        local key=p:getUsername()
        trialBank[key]=trialBank[key] or {coins=0}
        return trialBank[key]
    end,
    CoinRoom=function()return 100000 end,
    AddCoins=function(p,amount)
        local row=YeseMarketServer.PlayerData(p)
        row.coins=row.coins+amount
        return row.coins
    end,
    RecordPlayerFlow=function()end,
    SendPlayerState=function()end,
}
local function trialPages(name)
    local data=trialBank[name]
    return data and data.winterHomeGunsmith and data.winterHomeGunsmith.recipePages or 0
end
local officialDays={}
for key,value in pairs(store.bossRewardDays) do officialDays[key]=value end
assert(death(privateEvent.id,privateEvent.externalId,now))
assert(not store.active.bossRewardTrial and #notices==noticesBefore)
assert(store.lastBossRewardTrialResult.id==privateEvent.id
    and store.lastBossRewardTrialResult.expires==pEnd)
assert(trialBank.alice.coins==1400 and trialPages('alice')==9,
    'rank 1 test must credit both currencies')
assert(trialBank.outsider.coins==1300 and trialPages('outsider')==8,
    'rank 2 test must credit both currencies')
assert(not trialBank['test-admin'] and trialPages('test-admin')==0,
    '10 true HP below 1,000 displayed damage must not pay')
assert(store.bossHistory[#store.bossHistory].settlement.alice.status=='paid')
assert(store.bossHistory[#store.bossHistory].settlement['test-admin'].status=='below_minimum')
assert(not store.bossRewardDays.alice and not store.bossRewardDays.outsider and not store.bossRewardDays['test-admin'])
for key,value in pairs(officialDays) do assert(store.bossRewardDays[key]==value) end
local paidCount=0
for _,packet in ipairs(packets) do
    if packet.command=='BossReward' and packet.args.id==privateEvent.id then
        if packet.who==alice then
            assert(packet.args.coins==1400 and packet.args.pages==9 and packet.args.materials==nil)
        elseif packet.who==outsider then
            assert(packet.args.coins==1300 and packet.args.pages==8 and packet.args.materials==nil)
        else
            error('ineligible reward recipient')
        end
        paidCount=paidCount+1
    end
end
assert(paidCount==2)
assert(Private.adminAction(alice,'Request',{},false))
assert(trialBank.alice.coins==1400 and trialPages('alice')==9,
    'one trial must never pay twice after a client Request')
-- A second real test session on the same day must pay AGAIN.
assert(Private.adminAction(adminP,'StartBossRewardTrial',permitted,false))
local repeatTrial=assert(store.active.bossRewardTrial)
if repeatTrial.phase=='pending' then Events.LoadChunk.Fire({wx=960,wy=960}) end
assert(repeatTrial.phase=='spawned')
assert(privateDamage(repeatTrial.id,repeatTrial.externalId,alice,35))
assert(death(repeatTrial.id,repeatTrial.externalId,now))
assert(trialBank.alice.coins==2800 and trialPages('alice')==18,
    'repeatable test must credit both currencies without public daily quota')
assert(not store.bossRewardDays.alice)
-- Other players can approach an active trial; they must not cancel it.
now=now+1000
assert(Private.adminAction(adminP,'StartBossRewardTrial',permitted,false))
local another=assert(store.active.bossRewardTrial)
assert(another.phase=='spawned')
outsiderX,outsiderY=9605,9605
Events.OnTick.Fire()
assert(store.active.bossRewardTrial==another and #notices==noticesBefore)
assert(Private.adminAction(adminP,'StopBossRewardTrial',{},false))
assert(not store.active.bossRewardTrial)
outsiderX,outsiderY=12000,12000
-- A rehearsal may start before the official slot, which takes priority at its start.
local currentMinute=math.floor(((now+28800000)%day)/60000)
local futureMinute=(currentMinute+15)%1440
local slotText=string.format('%02d:%02d',math.floor(futureMinute/60),futureMinute%60)
assert(Private.adminAction(adminP,'SaveBossSettings',{enabled=true,
    startTime=slotText,lifetimeMinutes=15,hudRadius=200},false))
local occupied=addSquare(9600,9600,0)
function occupied:isFree() error("the test entry must not check for occupancy") end
assert(Private.adminAction(adminP,'StartBossRewardTrial',{mode='here'},false))
local exact=assert(store.active.bossRewardTrial)
assert(exact.phase=='spawned' and exact.x==occupied.x and exact.y==occupied.y)
assert(spawns[#spawns].exact==true)
local localNow=now+28800000
local minuteStart=localNow-localNow%60000
now=minuteStart+15*60000-28800000
Private.tick()
assert(not store.active.bossRewardTrial and store.active.boss, 'scheduled boss preempts rehearsal at the slot')
print('PASS: open-participation REAL boss reward trials, global map/HUD, unlisted player payout, no megaphone or daily-claim use')
print('PASS: Tyrant adapter, Beijing clock, pending map/HUD/megaphone before chunk load, immediate exactly-once spawn, fixed expiry')
print('PASS: any bag-content transfer or pickup ends only matching marker, item-ID swap, no-touch, legacy upgrade, unloaded tile, restart, all previous scenarios')
'''.replace('__SHARED__',str(MOD/'media/lua/shared')).replace('__SERVER__',str(MOD/'media/lua/server')).replace('__CLIENT__',str(MOD/'media/lua/client')))
finally:
    lib.lua_close(state)
