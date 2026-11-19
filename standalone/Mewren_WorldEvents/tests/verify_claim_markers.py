#!/usr/bin/env python3
"""Mock vanilla client map-marker events and verify per-event removal.
This is not a B42 game runtime test.
"""
import ctypes
import ctypes.util
from pathlib import Path
root=Path(__file__).resolve().parents[1]/'Contents/mods/Mewren_WorldEvents/42/media/lua'
lib=ctypes.CDLL(ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3'))
lib.luaL_newstate.restype=ctypes.c_void_p
lib.luaL_openlibs.argtypes=[ctypes.c_void_p]
lib.luaL_loadstring.argtypes=[ctypes.c_void_p,ctypes.c_char_p]
lib.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p]
lib.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
lib.lua_tolstring.restype=ctypes.c_char_p
lib.lua_close.argtypes=[ctypes.c_void_p]
L=lib.luaL_newstate();lib.luaL_openlibs(L)
try:
    src=r'''
package.path='__CLIENT__/?.lua;__SHARED__/?.lua;'..package.path
local function event() return {Add=function()end} end
Events={OnServerCommand=event(),OnCreatePlayer=event(),OnGameStart=event(),OnFillWorldObjectContextMenu=event()}
isClient=function() return true end
isServer=function() return false end
getSpecificPlayer=function() return {getAccessLevel=function()return 'admin'end} end
getText=function(s)return s end
sendClientCommand=function()end
local currentMarkers={};local createdMarkers={};local arrows={}
local markersAPI={}
function markersAPI:addGridSquareMarker(x,y,...)
 local o={x=x,y=y,removed=false,setBlink=function(self,v)self.blink=v end}
 currentMarkers[#currentMarkers+1]=o;createdMarkers[#createdMarkers+1]=o
 return o
end
function markersAPI:removeMarker(o)
 o.removed=true
 for i=#currentMarkers,1,-1 do if currentMarkers[i]==o then table.remove(currentMarkers,i) end end
end
ISWorldMap_instance={mapAPI={getMarkersAPI=function()return markersAPI end}}
getWorldMarkers=function()return {
 addDirectionArrow=function(_,player,x,y,z)
   local o={x=x,y=y,z=z,removed=false,remove=function(self)self.removed=true end}
   arrows[#arrows+1]=o
   return o
 end
}end
getWorldMarkers=getWorldMarkers
WHWE_AdminUI={instance={data={}}}
local M=require 'WHWE_Client'
local c=require 'WHWE_Config'
local air={id='test-air',kind='airdrop',name='Airdrop',x=12,y=34,z=0}
local boss={id='test-boss',kind='boss',name='Boss',x=56,y=78,z=0}
WHWE_AdminUI.instance.data.airdrop=air
WHWE_AdminUI.instance.data.boss=boss
M.onServerCommand(c.module,'State',{active={air,boss}})
assert(#currentMarkers==2 and #arrows==2)
-- Late Ended for another ID must not touch active markers.
M.onServerCommand(c.module,'Ended',{event={id='unrelated',kind='airdrop',name='X',x=12,y=34},reason='claimed'})
assert(#currentMarkers==2)
local oldAirArrow=arrows[1]
local oldAirMarker=currentMarkers[1]
local oldBossArrow=arrows[2]
M.onServerCommand(c.module,'BossPosition',{id='unrelated',x=200,y=250,z=1})
assert(#arrows==2)
M.onServerCommand(c.module,'BossPosition',{id=boss.id,x=200,y=250,z=1})
assert(#currentMarkers==2 and currentMarkers[1]==oldAirMarker and not oldAirArrow.removed)
assert(currentMarkers[2].x==200 and currentMarkers[2].y==250 and oldBossArrow.removed)
assert(arrows[3].x==200 and arrows[3].z==1 and boss.x==56)
M.onServerCommand(c.module,'Ended',{event=air,reason='claimed'})
assert(#currentMarkers==1 and currentMarkers[1].x==200,'airdrop marker removed; boss remains')
assert(oldAirArrow.removed,'airdrop direction arrow must be removed')
assert(WHWE_AdminUI.instance.data.airdrop==nil and WHWE_AdminUI.instance.data.boss==boss, 'admin readout cleared')
M.onServerCommand(c.module,'Ended',{event=air,reason='claimed'})
assert(#currentMarkers==1,'duplicate end does not remove boss')
-- Authoritative State when rejoining must never resurrect claimed markers.
M.onServerCommand(c.module,'State',{active={}})
assert(#currentMarkers==0,'empty server state removes all map markers')
assert(arrows[#arrows].removed,'empty state removes remaining arrows')
print('PASS: collected-airdrop world-map marker, arrow and admin status removal; boss preserved; event ID guard; reconnect empty state')
'''.replace('__CLIENT__',str(root/'client')).replace('__SHARED__',str(root/'shared'))
    rc=lib.luaL_loadstring(L,src.encode())
    if rc==0: rc=lib.lua_pcallk(L,0,0,0,0,None)
    if rc: raise RuntimeError((lib.lua_tolstring(L,-1,None) or b'unknown').decode('utf-8','replace'))
finally: lib.lua_close(L)
