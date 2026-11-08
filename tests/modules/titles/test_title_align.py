"""B42 native username tag prefix contract: preserve staff prefixes and restore cleanly."""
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
local function ev()return {Add=function()end}end
Events={OnTick=ev(),OnPreUIDraw=ev(),OnPostRender=ev(),OnDisconnect=ev(),OnCreatePlayer=ev(),OnGameStart=ev()}
Events.OnTick.Add=function(fn)tick=fn end
Events.OnPreUIDraw.Add=function()error('no custom UI title drawing allowed')end
Events.OnPostRender.Add=function()error('no world-space title drawing allowed')end
now=5000
getTimestampMs=function()return now end
getText=function(x)return x end
ColorInfo={new=function(r,g,b,a)
 return {r=r,g=g,b=b,a=a,getR=function(self)return self.r end,
 getG=function(self)return self.g end,getB=function(self)return self.b end,
 getA=function(self)return self.a end}
end}
local function player(id,tag,access,r,g,b)
 local p={id=id,tag=tag,access=access,shown=false,color=ColorInfo.new(r,g,b,1),writes=0}
 function p:getOnlineID()return self.id end
 function p:getTagPrefix()return self.tag end
 function p:setTagPrefix(v)self.tag=v;self.writes=self.writes+1 end
 function p:isShowTag()return self.shown end
 function p:setShowTag(v)self.shown=v end
 function p:getTagColor()return self.color end
 function p:setTagColor(v)self.color=v end
 function p:getAccessLevel()return self.access end
 function p:updateUsername()self.repaints=(self.repaints or 0)+1 end
 function p:isDead()return false end
 return p
end
normal=player(42,'','none',.7,.7,.7)
admin=player(43,'admin','admin',1,.12,.08)
getSpecificPlayer=function()return normal end
getOnlinePlayers=function()return {
 size=function()return 2 end,
 get=function(_,i)return i==0 and normal or admin end,
}end
H={displaysAt=4900,displays={serverTime=100,entries={
 ['42']={lines={{name='杀戮之王',rank=1,expiresAt=200}}},
 ['43']={lines={{name='生存大师',rank=2,expiresAt=200}}},
}}}
"""

CHECKS = r"""
assert(type(tick)=='function','native prefix event not registered')
tick()
assert(normal.tag=='[杀戮之王]','ordinary player native prefix wrong')
assert(admin.tag=='[生存大师] admin','must retain admin native label')
assert(normal.shown and admin.shown,'native tags must be enabled')
assert(math.abs(normal.color.r-1)<.001 and math.abs(normal.color.g-.84)<.001
 and math.abs(normal.color.b-.42)<.001, 'rank1 palette mismatch')
assert(math.abs(admin.color.r-1)<.001 and math.abs(admin.color.g-.12)<.001,
 'admin color must not be overwritten')
local writes=normal.writes+admin.writes
tick()
assert(writes==normal.writes+admin.writes,'no repeated writes per frame')
now=6100;tick()
assert(writes==normal.writes+admin.writes,'no redundant native updates')
-- A native role change between snapshots must not lose the new admin prefix.
admin.tag='moderator'
now=7200;tick()
assert(admin.tag=='[生存大师] moderator','external role prefix not preserved')
-- Revocation/unequip: return other player to its new original role label,
-- normal player to its prior color and showTag state.
H.displays.entries={}
now=8300;tick()
assert(normal.tag=='' and normal.shown==false,'ordinary native tag not restored')
assert(math.abs(normal.color.r-.7)<.001,'ordinary prior color not restored')
assert(admin.tag=='moderator' and admin.shown==false,'admin role must restore')
assert(math.abs(admin.color.g-.12)<.001,'admin prior color corrupted')
assert(normal.repaints>0 and admin.repaints>0,'native username not refreshed')
print('Native nameplate title: no independent renderer, rank color, role preservation and restore passed')
"""

if __name__ == "__main__":
    source = CLIENT.read_text(encoding="utf-8")
    assert "Events.OnTick.Add(scan)" in source
    assert "Events.OnPostRender.Add(draw)" not in source
    assert "Events.OnPreUIDraw.Add(draw)" not in source
    assert "setTagPrefix" in source and "setShowTag" in source
    assert "SpriteRenderer.instance" not in source and "IsoGameCharacter.getNameCoords" not in source
    run_lua(HARNESS + "\n" + source + "\n" + CHECKS)
