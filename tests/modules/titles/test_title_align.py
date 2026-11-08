"""Title overlay contract: preserve stable world-render name anchor and symmetric box."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"
SERVER = ROOT / "src/modules/titles/server/WH_Display.lua"

def run_lua(source):
    so = ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if not so:
        raise AssertionError("Lua library unavailable: cannot skip title rendering tests")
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

HARNESS = """
isServer=function()return false end
isClient=function()return true end
package.preload['WinterHome/WH_HonorClient']=function()return H end
local function ev() return {Add=function()end} end
Events={OnPostRender=ev(),OnPreUIDraw=ev(),OnDisconnect=ev(),OnCreatePlayer=ev(),OnGameStart=ev()}
Events.OnPostRender.Add=function(fn) renderFrame=fn end
Events.OnPreUIDraw.Add=function() error('old UI phase activated') end
UIFont={Small='small'}
calls={}
TextDrawObject={new=function()
 local o={}
 function o:setDefaultFont(f) assert(f=='small') end
 function o:setDefaultColors() end
 function o:setOutlineColors() end
 function o:setHorizontalAlign(a)assert(a=='center');o.align=a end
 function o:setDrawBackground(v)assert(v==false) end
 function o:ReadString(s)o.value=s end
 function o:getWidth()return 80 end
 function o:getHeight()return 18 end
 function o:Draw(x,y,outline)assert(outline and o.align=='center');calls.text={x=x,y=y,value=o.value}end
 return o
end}
SpriteRenderer={instance={renderRect=function(_,x,y,w,h,r,g,b,a)
 calls.rect={x=x,y=y,w=w,h=h}
end}}
Vector2={new=function()return {getX=function(self)return self.x end,getY=function(self)return self.y end}end}
IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128 and zoom==1)
 v.x=300;v.y=100
end}
local player={}
function player:getOnlineID()return 42 end
function player:getX()return 10 end
function player:getY()return 10 end
function player:getZ()return 0 end
function player:getOffsetX()return 0 end
function player:getOffsetY()return 0 end
function player:getUserNameHeight()return 15 end
function player:isDead()return false end
getSpecificPlayer=function()return player end
getOnlinePlayers=function()return nil end
getTimestampMs=function()return 5000 end
getCore=function()return {getZoom=function()return 1 end}end
getTextManager=function()return {getFontHeight=function()return 14 end,MeasureStringX=function()return 80 end,DrawStringCentre=function()error('fallback')end}end
getText=function(x)return x end
H={displaysAt=4900,displays={serverTime=100,entries={['42']={lines={{
 name='生存大师',labelKey='IGUI_WH_title_survival2',
 board='survival',rank=2,expiresAt=200,color={r=1,g=0.8,b=0.3}
}}}}}}
"""

def test(board, expected):
    source = CLIENT.read_text(encoding="utf-8")
    harness = HARNESS.replace("board='survival'", "board='" + board + "'")
    run_lua(harness + "\n" + source + """
renderFrame()
assert(calls.text.x==300 and calls.text.y==61)
assert(calls.rect.x==257 and calls.rect.y==59)
assert(calls.rect.w==86 and calls.rect.h==21)
assert(calls.rect.x+calls.rect.w/2==calls.text.x)
assert(calls.text.value==EXPECTED)
""".replace("EXPECTED", "'" + expected + " 生存大师'"))

if __name__ == "__main__":
    for group, symbol in [("kills","▲"),("survival","★"),("guild","◆")]:
        test(group, symbol)
    code = CLIENT.read_text(encoding="utf-8")
    assert "Events.OnPostRender.Add(draw)" in code
    assert "Events.OnPreUIDraw.Add(draw)" not in code
    assert "ISUIElement:derive" not in code
    assert "rec.text:Draw(x, y, true)" in code
    assert "board=t.board,rank=t.rank" in SERVER.read_text(encoding="utf-8")
    print("Title alignment and emblems: 6 checks passed")
