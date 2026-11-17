"""B42 honor plaque contract: native camera anchor, clipped frame, tier colors, no side emblems."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
CLIENT = ROOT / "src/modules/titles/client/WH_Overhead.lua"
SERVER = ROOT / "src/modules/titles/server/WH_ChatTitlesServer.lua"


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
local function ev() return {Add=function()end} end
Events={OnPostRender=ev(),OnPreUIDraw=ev(),OnDisconnect=ev(),OnCreatePlayer=ev(),OnGameStart=ev()}
Events.OnPostRender.Add=function(fn) renderFrame=fn end
Events.OnPreUIDraw.Add=function() error('old UI phase activated') end
UIFont={Small='small'}
calls={rect={},poly={},text={}}
SpriteRenderer={instance={
 renderRect=function(_,x,y,w,h,r,g,b,a)
  table.insert(calls.rect,{x=x,y=y,w=w,h=h,r=r,g=g,b=b,a=a})
 end,
 renderPoly=function(_,x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a)
  table.insert(calls.poly,{x1=x1,y1=y1,x2=x2,y2=y2,x3=x3,y3=y3,x4=x4,y4=y4})
 end
}}
Vector2={new=function()return {getX=function(self)return self.x end,getY=function(self)return self.y end}end}
IsoGameCharacter={getNameCoords=function(x,y,z,ox,oy,zoom,v)
 assert(ox==0 and oy==128 and zoom==1)
 v.x=300;v.y=100
end}
local player={}
function player:getOnlineID()return 42 end
function player:getUsername()return "Alice" end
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
getTextManager=function()return {
 getFontHeight=function()return 14 end,
 MeasureStringX=function()return 80 end,
 DrawStringCentre=function(_,font,x,y,label,r,g,b,a)
  assert(font=='small')
  table.insert(calls.text,{x=x,y=y,label=label,r=r,g=g,b=b,a=a})
 end,
}end
getText=function(x)return x end
H={titleRevision=1,serverNow=function()return 100 end,chatDefinitions={},chatTitles={Alice={
 name='生存大师',labelKey='IGUI_WH_title_survival2',
 board=BOARD,rank=RANK,expiresAt=200,color={r=1,g=0.8,b=0.3}
}}}
"""


def test(board, rank, expected_polygons):
    source = CLIENT.read_text(encoding="utf-8")
    harness = HARNESS.replace("BOARD", repr(board)).replace("RANK", str(rank))
    run_lua(harness + "\n" + source + r"""
renderFrame()
assert(#calls.text==4, 'one soft shadow plus two fine color glows and main text')
local fg = calls.text[#calls.text]
assert(fg.x==300 and fg.y==65, 'native coordinate must be text center')
assert(fg.label=='生存大师', 'icon must not rely on Unicode text glyph')
assert(#calls.poly==10, 'only five paired beveled layers; no side emblems')
local upper, lower = calls.poly[5], calls.poly[6]
assert(upper.x1+upper.x2==600, 'upper plate must be symmetric around name')
assert(lower.x3+lower.x4==600, 'lower plate must be symmetric around name')
assert(upper.y1==60 and lower.y3==84, 'font box + 5px top/bottom padding')
assert(#calls.rect == 3 + 3 * (4 - RANK), 'only interior trims and tier pips')
local expected = ({[1]={1,0.84,0.42},[2]={0.90,0.73,1},[3]={0.72,0.86,1}})[RANK]
assert(math.abs(fg.r-expected[1]) < 0.001 and math.abs(fg.g-expected[2]) < 0.001
    and math.abs(fg.b-expected[3]) < 0.001, 'tier palette must override old config color')
""".replace("RANK", str(rank)))


if __name__ == "__main__":
    test("kills", 1, 10)    # gold tier, 3 pips
    test("survival", 2, 10) # lilac tier, 2 pips
    test("guild", 3, 10)    # ice-blue tier, 1 pip
    code = CLIENT.read_text(encoding="utf-8")
    assert "Events.OnPostRender.Add(draw)" in code
    assert "Events.OnPreUIDraw.Add(draw)" not in code
    assert "IsoGameCharacter.getNameCoords" in code
    assert "ISUIElement:derive" not in code
    assert "TextDrawObject" not in code.replace("TextDrawObject's align flag", "")
    assert "board=t.board,rank=t.rank" in SERVER.read_text(encoding="utf-8")
    assert "local function emblem(" not in code
    assert "local lc, rc" not in code
    print("Refined title plaque: center, clipped layers, no side emblems, tier colors passed")
