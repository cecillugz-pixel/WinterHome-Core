#!/usr/bin/env python3
"""Exercise the actual B42 reward modal against minimal native UI stubs."""
import ctypes as C
import ctypes.util
from pathlib import Path

root=Path(__file__).resolve().parents[1]
mod=root/'Contents/mods/Mewren_WorldEvents/42/media/lua'
so=ctypes.util.find_library('lua5.4') or ctypes.util.find_library('lua5.3')
if not so: raise SystemExit('Lua 5.3+ shared library needed')
lib=C.CDLL(so)
lib.luaL_newstate.restype=C.c_void_p
lib.luaL_openlibs.argtypes=[C.c_void_p]
lib.luaL_loadstring.argtypes=[C.c_void_p,C.c_char_p]
lib.lua_pcallk.argtypes=[C.c_void_p,C.c_int,C.c_int,C.c_int,C.c_longlong,C.c_void_p]
lib.lua_tolstring.argtypes=[C.c_void_p,C.c_int,C.c_void_p]
lib.lua_tolstring.restype=C.c_char_p
lib.lua_close.argtypes=[C.c_void_p]
state=lib.luaL_newstate()
lib.luaL_openlibs(state)
source=r"""
package.path=__PATH__..';'..package.path
local screens,removed,images,acks={},0,{},{}
UIFont={Small='small',Medium='medium',Large='large'}
getText=function(key,value) return key..(value and (' '..value) or '') end
getCore=function()
    return {getScreenWidth=function() return 1280 end,
        getScreenHeight=function() return 720 end}
end
getTexture=function(path)
    images[#images+1]=path
    return {path=path}
end
ISPanel={}
function ISPanel:derive()
    local class=setmetatable({},{__index=self})
    class.__index=class
    return class
end
function ISPanel.new(self,x,y,w,h)
    return setmetatable({x=x,y=y,width=w,height=h,children={}}, {__index=self})
end
function ISPanel:initialise() end
function ISPanel:instantiate() end
function ISPanel:addChild(x) self.children[#self.children+1]=x end
function ISPanel:addToUIManager() screens[#screens+1]=self end
function ISPanel:removeFromUIManager() removed=removed+1 end
function ISPanel:drawRect() end
function ISPanel:drawRectBorder() end
function ISPanel:drawTextureScaled() end
function ISPanel:drawText() end
function ISPanel:drawTextCentre() end
ISButton={}
function ISButton:new(x,y,w,h,label,target,callback)
    return setmetatable({text=label,target=target,callback=callback}, {__index=self})
end
function ISButton:initialise() end
function ISButton:instantiate() end
package.preload['ISUI/ISPanel']=function()return ISPanel end
package.preload['ISUI/ISButton']=function()return ISButton end
package.preload['WHWE_Config']=function()return {module='Mewren_WorldEvents'} end
isClient=function()return true end
getSpecificPlayer=function()return {id='local'} end
sendClientCommand=function(player,module,command,args)
    acks[#acks+1]={module=module,command=command,args=args}
end
local popup=require 'WHWE_RewardPopup'
popup.show({id='boss-a',rank=1,coins=1400,pages=9})
assert(#screens==1 and screens[1].data.rank==1)
screens[1]:prerender()
assert(#images==2 and images[1]:find('Journal_Coin.png',1,true))
assert(images[2]:find('Symbols/pages.png',1,true))
popup.show({id='boss-a',rank=1,coins=1400,pages=9})
assert(#screens==1,'duplicate network receipt must not open two windows')
popup.show({id='boss-b',rank=21,coins=400,pages=2,trial=true})
assert(#screens==1,'second reward must queue until the first is confirmed')
screens[1].confirmButton.callback(screens[1].confirmButton.target)
assert(#screens==2 and screens[2].data.rank==21)
assert(#acks==1 and acks[1].command=='AckBossReward'
    and acks[1].args.id=='boss-a')
screens[2].confirmButton.callback(screens[2].confirmButton.target)
assert(acks[2].args.id=='boss-b')
assert(removed==2)
popup.reset()
popup.show({id='boss-a',rank=1,coins=1400,pages=9})
assert(#screens==3,'receipt must be showable again after reconnect before server ack')
popup.reset()
assert(removed==3)
print('PASS: real popup assets, both currency amounts, queue, duplicate suppression, ack and reconnect')
"""
source=source.replace('__PATH__', "'"+str(mod / 'client' / '?.lua').replace('\\','/')+"'")
try:
    rc=lib.luaL_loadstring(state,source.encode())
    if rc==0:rc=lib.lua_pcallk(state,0,0,0,0,None)
    if rc:
        msg=lib.lua_tolstring(state,-1,None)
        raise AssertionError((msg or b'unknown Lua error').decode('utf-8','replace'))
finally:
    lib.lua_close(state)
