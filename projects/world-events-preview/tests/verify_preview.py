#!/usr/bin/env python3
"""Lua compile + native-API mock smoke tests; this is NOT an in-game test."""
import ctypes as C
import ctypes.util
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
MOD=ROOT/'Contents/mods/Mewren_WorldEvents/42'
paths=sorted((MOD/'media/lua').rglob('*.lua'))
so=ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
if not so:raise SystemExit('Lua 5.3+ required for syntax verification')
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
def check(code,source=False):
    if source:rc=lib.luaL_loadfilex(state,str(code).encode(),None)
    else:rc=lib.luaL_loadstring(state,code.encode())
    if rc==0:rc=lib.lua_pcallk(state,0,0,0,0,None)
    if rc:
        message=lib.lua_tolstring(state,-1,None)
        raise AssertionError((message or b'unknown Lua error').decode('utf-8','replace'))
    lib.lua_settop(state,0)
try:
    for path in paths:
        rc=lib.luaL_loadfilex(state,str(path).encode(),None)
        if rc:
            raise AssertionError('Syntax failure '+str(path)+': '+lib.lua_tolstring(state,-1,None).decode())
        lib.lua_settop(state,0)
    print('PASS: Lua syntax,',len(paths),'files')
    mock= r'''
package.path = '__SHARED__/?.lua;__SERVER__/?.lua;__CLIENT__/?.lua;' .. package.path
now = 5000000000
getTimestampMs=function() return now end
isClient=function() return false end
isServer=function() return true end
Event = function() local handlers = {}; return {Add=function(fn) handlers[#handlers+1] = fn end,Fire=function(...) for _,fn in ipairs(handlers) do fn(...) end end} end
Events={ OnInitGlobalModData=Event(),OnServerStarted=Event(),EveryOneMinute=Event(),OnClientCommand=Event(),OnServerCommand=Event(),OnGameStart=Event(),OnCreatePlayer=Event(),OnFillWorldObjectContextMenu=Event() }
ModData={ store={} }
function ModData.getOrCreate(key) ModData.store[key]=ModData.store[key] or {}; return ModData.store[key] end
packets={}
local clients = {{name='admin'},{name='user'}}
getOnlinePlayers=function() return {size=function() return #clients end,get=function(_,i) return clients[i+1] end} end
sendServerCommand=function(player,module,command,args) packets[#packets+1]={player=player,module=module,command=command,args=args} end
cell={ squares={} }
getCell=function() return {getGridSquare=function(_,x,y,z) return cell.squares[x..':'..y..':'..z] end} end
local function collection(items)
  return {size=function() return #items end,get=function(_,i) return items[i+1] end}
end
function setSquare(x,y,z)
  local key=x..':'..y..':'..z
  local square={objects={}}
  function square:getWorldObjects() return collection(self.objects) end
  function square:AddWorldInventoryItem(item)
    local world={item=item}; world.getItem=function(w) return w.item end
    world.removeFromWorld=function(w) w.removed=true end
    world.removeFromSquare=function(w)
      for i=#self.objects,1,-1 do if self.objects[i]==w then table.remove(self.objects,i) end end
    end
    self.objects[#self.objects+1]=world
    return world
  end
  cell.squares[key]=square
  return square
end
InventoryItemFactory={}
function InventoryItemFactory.CreateItem(itemType)
  if type(itemType)~='string' or itemType:sub(1,5) ~= 'Base.' then return nil end
  local item = {type=itemType,modData={},inventory={items={}}}
  item.getModData = function(self) return self.modData end
  item.inventory.AddItem = function(self,entry) self.items[#self.items+1]=entry end
  item.getItemContainer = function(self) if itemType=='Base.Bag_DuffelBag' then return self.inventory end end
  return item
end
ZombRand=function(max) return 0 end
local S=require 'WHWE_Server'
local C=require 'WHWE_Config'
local ok,reason=S.startEvent('airdrop')
assert(ok==false and reason=='no_points_configured')
local square=setSquare(100,200,0)
ok,reason=S.startEvent('airdrop',{x=100,y=200,z=0,name='Test'})
assert(ok==true and #square.objects==1)
local id=ModData.store[C.saveKey].active.airdrop.id
assert(ModData.store[C.saveKey].active.airdrop.phase=='spawned')
S.tick();assert(#square.objects==1,'duplicate item after tick')
assert(#packets>=4,'expected start and updated broadcast to two players')
assert(S.startEvent('airdrop',{x=100,y=200,z=0})==false,'duplicate active event')
assert(S.endEvent('airdrop','admin')==true)
S.tick();assert(#square.objects==0,'cleanup should remove tagged world bag')
assert(#ModData.store[C.saveKey].deferred==0,'cleanup queue should clear')
local begin=now
local ok2,id2=S.startEvent('airdrop',{x=901,y=902,z=0,name='Remote'})
assert(ok2 and ModData.store[C.saveKey].active.airdrop.phase=='pending','unloaded chunk should stay pending')
S.tick();assert(ModData.store[C.saveKey].active.airdrop.phase=='pending')
local far=setSquare(901,902,0)
S.tick();assert(#far.objects==1 and ModData.store[C.saveKey].active.airdrop.phase=='spawned')
now=now+3600000
S.tick();assert(ModData.store[C.saveKey].active.airdrop==nil,'expired event should end')
assert(#far.objects==0,'expired object should clean in loaded area')
assert(S.startEvent('boss',{x=100,y=200,z=0})==false,'boss without adapter must refuse')
local spawned=0
S.registerBossAdapter(function(e,sq) spawned=spawned+1;return true,'boss-external-1' end)
assert(S.startEvent('boss',{x=100,y=200,z=0})==true)
assert(spawned==1)
local bossId=ModData.store[C.saveKey].active.boss.id
assert(S.bossDefeated('wrong')==false)
assert(S.bossDefeated(bossId)==true)
local noPrivileges={getAccessLevel=function() return 'None' end,getX=function() return 100 end,getY=function() return 200 end,getZ=function() return 0 end}
Events.OnClientCommand.Fire(C.module,'ForceHere',noPrivileges,{})
assert(ModData.store[C.saveKey].active.airdrop==nil,'unprivileged clients cannot trigger')
local admin={getAccessLevel=function() return 'Admin' end,getX=function() return 100 end,getY=function() return 200 end,getZ=function() return 0 end}
Events.OnClientCommand.Fire(C.module,'ForceHere',admin,{})
assert(ModData.store[C.saveKey].active.airdrop~=nil)
Events.OnClientCommand.Fire(C.module,'Stop',admin,{kind='airdrop'})
assert(ModData.store[C.saveKey].active.airdrop==nil)
print('PASS: server schedule, pending materialization, dedup, expiration, cleanup, boss adapter, authorization')
'''.replace('__SHARED__',str(MOD/'media/lua/shared')).replace('__SERVER__',str(MOD/'media/lua/server')).replace('__CLIENT__',str(MOD/'media/lua/client'))
    check(mock)
finally:
    lib.lua_close(state)
