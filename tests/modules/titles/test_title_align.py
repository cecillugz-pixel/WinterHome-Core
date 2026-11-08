"""B42 black-gold plaque: camera-synced UI layer, unchanged colors and geometry."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"
SERVER = ROOT / "src/modules/titles/server/WH_Display.lua"


def run_lua(source):
    so = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if not so:
        raise AssertionError("Lua library unavailable: tests must not silently skip")
    lua = ctypes.CDLL(so)
    lua.luaL_newstate.restype = ctypes.c_void_p
    lua.luaL_openlibs.argtypes = [ctypes.c_void_p]
    lua.luaL_loadstring.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
    lua.luaL_loadstring.restype = ctypes.c_int
    lua.lua_pcallk.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_int,
                               ctypes.c_int, ctypes.c_longlong, ctypes.c_void_p]
    lua.lua_pcallk.restype = ctypes.c_int
    lua.lua_tolstring.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
    lua.lua_tolstring.restype = ctypes.c_char_p
    lua.lua_close.argtypes = [ctypes.c_void_p]
    st = lua.luaL_newstate()
    try:
        lua.luaL_openlibs(st)
        status = lua.luaL_loadstring(st, source.encode("utf-8"))
        if status == 0:
            status = lua.lua_pcallk(st, 0, -1, 0, 0, None)
        if status:
            ptr = lua.lua_tolstring(st, -1, None)
            raise AssertionError(ptr.decode("utf-8", errors="replace") if ptr else str(status))
    finally:
        lua.lua_close(st)


HARNESS = r"""
isServer=function()return false end
isClient=function()return true end
package.preload['WinterHome/WH_HonorClient']=function()return H end
local function event() return {Add=function()end} end
Events={OnGameStart=event(),OnCreatePlayer=event(),OnDisconnect=event(),
 OnPostRender=event(),OnPreUIDraw=event()}
Events.OnGameStart.Add=function(fn) createLayer=fn end
Events.OnPostRender.Add=function()error('World render forbidden') end
Events.OnPreUIDraw.Add=function()error('Global UI hook forbidden; use UIElement') end
ISUIElement={}
function ISUIElement:derive(name)
 local cls={}; cls.__index=cls
 return setmetatable(cls,{__index=self})
end
function ISUIElement:new(x,y,w,h)
 return setmetatable({x=x,y=y,width=w,height=h},self)
end
function ISUIElement:initialise()end
function ISUIElement:addToUIManager()
 nativeLayer=self
end
function ISUIElement:setVisible(v)self.visible=v end
function ISUIElement:render()end
function ISUIElement:removeFromUIManager()end
package.preload['ISUI/ISUIElement']=function()return ISUIElement end
UIFont={Small='small'}
calls={rect={},poly={},text={}}
SpriteRenderer={instance={
 renderRect=function(_,x,y,w,h,r,g,b,a)
  table.insert(calls.rect,{x=x,y=y,w=w,h=h,r=r,g=g,b=b,a=a})
 end,
 renderPoly=function(_,x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a)
  table.insert(calls.poly,{x1=x1,y1=y1,x2=x2,y2=y2,x3=x3,y3=y3,x4=x4,y4=y})
 end
}}
cameraZoom=1
cameraOffX=700
cameraOffY=22
viewportLeft=0
viewportTop=0
IsoCamera={
 -- The visible camera frame and the live update intentionally disagree:
 -- live offsets can already belong to the next tick while the UI draws.
 frameState={playerIndex=0,OffX=700,OffY=22,frameCount=100},
 getOffX=function(index)assert(index==0)return cameraOffX+180 end,
 getOffY=function(index)assert(index==0)return cameraOffY-110 end,
}
IsoUtils={
 XToScreen=function(x,y,z,index)assert(index==0)return x*100 end,
 YToScreen=function(x,y,z,index)assert(index==0)return y*25 end
}
Core={getTileScale=function()return 2 end}
getCore=function()return {getZoom=function(_,index)
 assert(index==0)return cameraZoom
end}end
getPlayerScreenLeft=function(index)assert(index==0)return viewportLeft end
getPlayerScreenTop=function(index)assert(index==0)return viewportTop end
local player={}
function player:getOnlineID()return 42 end
function player:getPlayerNum()return 0 end
function player:getX()return 10 end
function player:getY()return 10 end
function player:getZ()return 0 end
function player:getOffsetX()return 0 end
function player:getOffsetY()return 0 end
function player:getUserNameHeight()return 15 end
function player:isDead()return false end
function player:getCurrentSquare()return {getCanSee=function(_,index)return index==0 end}end
local remote={}
function remote:getOnlineID()return 43 end
function remote:getPlayerNum()return 0 end
function remote:getX()return 12 end
function remote:getY()return 11 end
function remote:getZ()return 0 end
function remote:getOffsetX()return 0 end
function remote:getOffsetY()return 0 end
function remote:getUserNameHeight()return 15 end
function remote:isDead()return false end
function remote:getCurrentSquare()return {
 getCanSee=function(_,index) return index==0 end
}end
local viewer=player
getSpecificPlayer=function()return viewer end
getOnlinePlayers=function()
 return {size=function()return 2 end,
  get=function(_,i) return i==0 and player or remote end}
end
nowMs=5000
getTimestampMs=function()return nowMs end
measureCount=0
getTextManager=function()return {
 getFontHeight=function()return 14 end,
 MeasureStringX=function(_,font,text)measureCount=measureCount+1;return 80 end,
 DrawStringCentre=function(_,font,x,y,label,r,g,b,a)
  assert(font=='small')
  table.insert(calls.text,{x=x,y=y,label=label,r=r,g=g,b=b,a=a})
 end,
}end
getText=function(x)return x end
H={displaysAt=4900,displays={serverTime=100,entries={
 ['42']={lines={{name='生存大师',board=BOARD,rank=RANK,expiresAt=200}}},
}}}
"""

def test(board, rank):
    source = CLIENT.read_text(encoding="utf-8")
    harness = HARNESS.replace("BOARD", repr(board)).replace("RANK", str(rank))
    run_lua(harness + "\n" + source + r"""
createLayer()
assert(nativeLayer and nativeLayer.visible, 'UI layer missing')
nativeLayer:render()
assert(#calls.text==4, 'one shadow, two color glows and main title')
local fg=calls.text[#calls.text]
assert(fg.x==300 and fg.y==65, 'camera name-anchor mismatch')
assert(fg.label=='生存大师')
assert(#calls.poly==10, 'five paired beveled layers')
local upper,lower=calls.poly[5],calls.poly[6]
assert(upper.x1+upper.x2==600 and lower.x3+lower.x4==600,'plate center mismatch')
assert(upper.y1==60 and lower.y3==84,'plaque height/padding changed')
assert(#calls.rect==3+3*(4-RANK),'tier pips/trim changed')
local expected=({[1]={1,.84,.42},[2]={.90,.73,1},[3]={.72,.86,1}})[RANK]
assert(math.abs(fg.r-expected[1])<.001 and math.abs(fg.g-expected[2])<.001
 and math.abs(fg.b-expected[3])<.001,'tier colors changed')
local oldMeasurements=measureCount
nativeLayer:render()
assert(measureCount==oldMeasurements, 'text width was remeasured without changes')
""".replace("RANK", str(rank)))

def test_zoom_camera_and_remote():
    source = CLIENT.read_text(encoding="utf-8")
    run_lua(HARNESS.replace("BOARD","'kills'").replace("RANK","1") + "\n" + source + r"""
createLayer()
for _,v in ipairs({
 {zoom=.5, offX=680, offY=10, left=0, top=0},
 {zoom=.75,offX=685, offY=15, left=0, top=0},
 {zoom=1,  offX=700, offY=22, left=0, top=0},
 {zoom=1.25,offX=715, offY=30, left=15, top=30},
 {zoom=1.5,offX=725, offY=44, left=15, top=30},
 {zoom=2,  offX=740, offY=56, left=15, top=30},
}) do
 cameraZoom,cameraOffX,cameraOffY=v.zoom,v.offX,v.offY
 IsoCamera.frameState.OffX, IsoCamera.frameState.OffY=v.offX,v.offY
 IsoCamera.frameState.frameCount=IsoCamera.frameState.frameCount+1
 viewportLeft,viewportTop=v.left,v.top
 calls={rect={},poly={},text={}}
 nativeLayer:render()
 local fg=calls.text[#calls.text]
 local x=(1000-v.offX)/v.zoom+v.left
 local y=(250-v.offY-128)/v.zoom+v.top-35
 assert(math.abs(fg.x-x)<.001 and math.abs(fg.y-y)<.001,
 'UI label must follow rendered frame state, not next-tick live camera')
 assert(#calls.poly==10,'all zoom scales retain full background')
 local upper=calls.poly[5]
 assert(math.abs(upper.x2-upper.x1-94)<.001,'plate must stay fixed-size')
 assert(math.abs(upper.x1+upper.x2-2*x)<.001,'plaque must stay centered')
end
-- Deliberately move the LIVE camera independently of the rendered frame.
-- The old source would jitter because it reads the mutated live offset.
local frozen=IsoCamera.frameState.OffX
cameraOffX=cameraOffX+210
cameraOffY=cameraOffY-90
calls={rect={},poly={},text={}}
nativeLayer:render()
local frozenTitle=calls.text[#calls.text]
assert(math.abs(frozenTitle.x-((1000-frozen)/cameraZoom+viewportLeft))<.001,
 'live camera update leaked into render-frame anchor')
-- Fallback must work on a build where Java frameState fields are unavailable.
IsoCamera.frameState=nil
cameraOffX,cameraOffY=700,22
calls={rect={},poly={},text={}}
nativeLayer:render()
local fallback=calls.text[#calls.text]
assert(math.abs(fallback.x-((1000-880)/cameraZoom+viewportLeft))<.001,
 'camera fallback must not break the title renderer')
IsoCamera.frameState={playerIndex=0,OffX=700,OffY=22,frameCount=110}
cameraOffX,cameraOffY=700,22
-- Simulate a newly received server display snapshot visible to two clients.
H.displays={serverTime=100,entries={
 ['42']={lines={{name='生存大师',board='kills',rank=1,expiresAt=200}}},
 ['43']={lines={{name='传说幸存者',board='survival',rank=2,expiresAt=200}}},
}}
calls={rect={},poly={},text={}}
viewer=player
nativeLayer:render()
assert(#calls.text==8,'viewer must see its own and nearby remote title')
viewer=remote
calls={rect={},poly={},text={}}
nativeLayer:render()
assert(#calls.text==8,'the other viewer must see both players and titles')
-- Packet gone -> no titles; there is no residual native tag / hidden engine state.
H.displaysAt=-3000 -- 8000ms older than 7500ms display freshness window
calls={rect={},poly={},text={}}
nativeLayer:render()
assert(#calls.text==0,'stale titles must disappear')
print('PASS: six zoom levels, frame-state mismatch isolation, two-way multiplayer, stale packet')
""")

if __name__ == "__main__":
    test("kills",1)
    test("survival",2)
    test("guild",3)
    test_zoom_camera_and_remote()
    code = CLIENT.read_text(encoding="utf-8")
    assert "ISUIElement:derive" in code
    assert "Events.OnPostRender.Add(draw)" not in code
    assert "Events.OnPreUIDraw.Add(draw)" not in code
    assert "IsoUtils.XToScreen" in code
    assert "IsoCamera.getOffX" in code
    assert "frameState.OffX" in code and "frameState.OffY" in code
    assert "IsoGameCharacter.getNameCoords" not in code
    assert "board=t.board,rank=t.rank" in SERVER.read_text(encoding="utf-8")
    assert "local function emblem(" not in code
    assert "local lc, rc" not in code
    print("Camera-synchronized black-gold title: native UI layer, cached metrics and multiplayer passed")
