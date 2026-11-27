"""Land selection regressions, using the actual server helpers and a fake B42 meta grid."""
import ctypes
import ctypes.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
source = (ROOT / "src/modules/safehouse/server/Transactions.lua").read_text(encoding="utf-8")
for obsolete in ("MIN_PLAYER_BUILT_OBJECTS", "countPlayerBuiltObjects", "worldMapBuildingAllowed", "claimedAreaValid", "expansionAreaLoaded"):
    assert obsolete not in source, obsolete
helpers = source[source.index("local forbiddenRooms = {"):source.index("local function safehouseAllowsPlayer")]
lua_source = r"""
local H={}
local C={SAFEHOUSE_MIN_WIDTH=3,SAFEHOUSE_MIN_HEIGHT=3,SAFEHOUSE_MAX_WIDTH=100,SAFEHOUSE_MAX_HEIGHT=100}
local function positiveSandboxInt(v,fallback) return v or fallback end
local function rectanglesOverlap(ax,ay,aw,ah,bx,by,bw,bh)
    return ax<bx+bw and ax+aw>bx and ay<by+bh and ay+ah>by
end
local function list(items)
    local a=items or {}
    return {size=function() return #a end,get=function(_,i) return a[i+1] end,
        add=function(_,item) a[#a+1]=item end}
end
ArrayList={new=function() return list() end}
local function rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
local objects={}
local visited={}
local spawn=nil
local failure=false
MewrenSafehouse={BoundsContainSpawnPoint=function(x,y,w,h)
    return spawn and spawn[1]>=x and spawn[1]<x+w and spawn[2]>=y and spawn[2]<y+h
end}
local grid={
    isValidSquare=function(_,x,y) return x>=0 and y>=0 and x<1024 and y<1024 end,
    getCellData=function(_,cx,cy)
        visited[#visited+1]={cx,cy}
        if failure then error("simulated metadata failure") end
        return {getBuildingsIntersecting=function(_,x,y,w,h,includeOutside,out)
            assert(x>=cx*256 and x+w<=(cx+1)*256)
            assert(y>=cy*256 and y+h<=(cy+1)*256)
            for _,obj in ipairs(objects) do
                local b=obj.bounds
                if rectanglesOverlap(x,y,w,h,b.x,b.y,b.w,b.h) then out:add(obj) end
            end
        end}
    end
}
function getWorld() return {getMetaGrid=function() return grid end} end
local function building(b,labels,custom)
    local rooms={}
    for _,name in ipairs(labels) do local n=name;rooms[#rooms+1]={getName=function()return n end} end
    return {bounds=b,isUserDefined=function()return custom==true end,getRooms=function()return list(rooms)end}
end
""" + helpers + r"""
local f=rect(250,250,20,20)
assert(H.ValidateLand(f,nil)==nil and #visited==4,"cross-cell vacant land")
objects={building(rect(256,256,5,5),{"bedroom","garage","unknown_mod_room"})}
assert(H.ValidateLand(f,nil)==nil,"residential and unknown labels")
objects={building(rect(256,256,5,5),{"bedroom","PoliceGunStorage"})}
local k,p=H.ValidateLand(f,nil)
assert(k=="SafehouseForbiddenRoom" and p[1]=="PoliceGunStorage","exact case-insensitive blacklist")
objects={building(rect(256,256,5,5),{"gunstore"},true)}
assert(H.ValidateLand(f,nil)==nil,"user-defined buildings")
objects={building(rect(256,256,5,5),{"office"})}
assert(H.ValidateLand(f,rect(255,255,10,10))==nil,"existing restricted land grandfathered")
assert(H.ValidateLand(f,rect(255,255,2,2))=="SafehouseForbiddenRoom","new restricted land")
objects={}
spawn={252,252}
assert(H.ValidateLand(f,nil)=="SafehouseSpawnBuilding")
assert(H.ValidateLand(f,rect(250,250,5,5))==nil,"old spawn does not block expansion")
spawn=nil
assert(H.ValidateLand(rect(-1,0,5,5),nil)=="SafehouseInvalidArea")
failure=true
assert(H.ValidateLand(f,nil)=="SafehouseUnavailable")
failure=false
local old=rect(252,252,10,10)
local function inside(b,x,y) return x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h end
for _,b in ipairs({f,rect(250,250,10,10),rect(253,253,3,3),rect(270,270,4,4),old}) do
    local pieces=H.AddedLandRects(b,old)
    for x=245,275 do for y=245,275 do
        local count=0
        for _,r in ipairs(pieces) do if inside(r,x,y) then count=count+1 end end
        assert(count==((inside(b,x,y) and not inside(old,x,y)) and 1 or 0),"rectangle subtraction")
    end end
end
assert(landSizeError(rect(0,0,2,3))=="SafehouseTooNarrow")
assert(landSizeError(rect(0,0,3,101))=="SafehouseTooTall")

-- Exercise actual config reader and parser, without game I/O.
local config=nil
local reads,writes=0,0
local function splitLines(s)
    local lines={}
    for line in (s.."\n"):gmatch("(.-)\n") do lines[#lines+1]=line end
    return lines
end
function getFileReader(path,create)
    assert(path=="safehouse/SafehouseRoomTags.txt" and create==false)
    reads=reads+1
    if config==nil then return nil end
    local lines,index=splitLines(config),0
    return {readLine=function()index=index+1;return lines[index]end,close=function()end}
end
function fileExists(path) return config~=nil end
function getFileWriter(path,create,append)
    assert(config==nil and create and not append)
    writes=writes+1
    return {write=function(_,s)config=s end,close=function()end}
end
local ok,count=H.ReloadRoomTags(true,"startup")
assert(ok and count==286 and writes==1 and config:find("office = true",1,true),"seed exact defaults")
assert(not config:find("[^\32-\126\n\r\t]"),"generated config must be printable ASCII")
assert(config:find("# true = restricted; false = allowed.",1,true),"English configuration help")
config="office = false # allowed\nCustomTag = true\n"
ok,count=H.ReloadRoomTags(false,"admin")
assert(ok and count==286 and writes==1,"manual override")
objects={building(rect(256,256,5,5),{"office"})}
assert(H.ValidateLand(f,nil)==nil,"allow office")
objects={building(rect(256,256,5,5),{"CUSTOMTAG"})}
assert(H.ValidateLand(f,nil)=="SafehouseForbiddenRoom","new exact label")
local prevReads=reads
assert(H.ValidateLand(f,nil)=="SafehouseForbiddenRoom" and reads==prevReads,"cache only")
config="office = true\ncustomtag = false\nbroken"
assert(H.ReloadRoomTags(false,"admin")==false,"reject malformed")
assert(H.ValidateLand(f,nil)=="SafehouseForbiddenRoom","retain previous cache")
config="office = true\nOFFICE = false\n"
assert(H.ReloadRoomTags(false,"admin")==false,"reject duplicate")
config=nil
assert(H.ReloadRoomTags(false,"admin")==false and writes==1,"never recreate on reload")
assert(H.ValidateLand(f,nil)=="SafehouseForbiddenRoom","missing file retains cache")
config="office = true\ncustomtag = false\n"
assert(H.ReloadRoomTags(false,"admin")==true and H.ValidateLand(f,nil)==nil,"apply subsequent valid edit")
objects={building(rect(256,256,5,5),{"office"})}
assert(H.ValidateLand(f,nil)=="SafehouseForbiddenRoom","restore default restriction")
"""
# The client must translate all exact deny-list tags without changing server data.
import json
import re
room_tags = set(re.findall(r'^\s+([a-z0-9_]+) = "[^"]+",', helpers.split("local defaultRoomLabels=forbiddenRooms")[0], re.M))
room_prefix = "IGUI_MewrenSafehouse_RoomTag_"
for lang in ("CN", "CH"):
    translations = json.loads((ROOT / f"config/translations/42/shared/{lang}/IG_UI.json").read_text(encoding="utf-8"))
    assert {k[len(room_prefix):] for k in translations if k.startswith(room_prefix)} == room_tags
    assert all(re.search(r"[\u3400-\u9fff]", translations[room_prefix + tag]) for tag in room_tags)
    assert "%1" in translations["IGUI_MewrenSafehouse_SafehouseForbiddenRoom"]

localization = (ROOT / "src/modules/safehouse/shared/Localization.lua").read_text(encoding="utf-8")
lua_source += r"""
local localized = true
local prefix = "IGUI_MewrenSafehouse_"
function getTextOrNull(key, arg)
    if key == prefix.."RoomTag_policegunstorage" and localized then return "警用武器库" end
    if key == prefix.."SafehouseForbiddenRoom" then return "该区域包含 "..arg.."，不能圈选" end
    if key == prefix.."Other" then return "other:"..arg end
    return nil
end
local function loadLocalization()
""" + localization + r"""
end
local L = loadLocalization()
assert(L.text("SafehouseForbiddenRoom", "PoliceGunStorage") == "该区域包含 警用武器库，不能圈选")
assert(L.text("SafehouseForbiddenRoom", "unknown_room") == "该区域包含 unknown_room，不能圈选")
assert(L.text("Other", "x") == "other:x")
localized = false
assert(L.text("SafehouseForbiddenRoom", "PoliceGunStorage") == "该区域包含 PoliceGunStorage，不能圈选")
local originalGetTextOrNull = getTextOrNull
getText = function(key, arg) return originalGetTextOrNull(key, arg) or key end
getTextOrNull = nil
assert(L.text("SafehouseForbiddenRoom", "unknown_room") == "该区域包含 unknown_room，不能圈选")
"""


# Regression: expansion must use the server-synchronized x/y/w/h, not a client
# SafeHouse entity lookup. The custom WinterHome ID is not the native SafeHouse ID.
client_source = (ROOT / "src/modules/safehouse/client/Client.lua").read_text(encoding="utf-8")
helper_start = client_source.index("-- SAFEHOUSE_BOUNDS_HELPER_BEGIN") + len("-- SAFEHOUSE_BOUNDS_HELPER_BEGIN")
helper_end = client_source.index("-- SAFEHOUSE_BOUNDS_HELPER_END", helper_start)
bounds_helper = client_source[helper_start:helper_end]
window_source = (ROOT / "src/modules/safehouse/client/Window.lua").read_text(encoding="utf-8")
assert "local oldBounds=C.safehouseBounds(row)" in window_source
assert "local native=C.native(row)" not in window_source
assert "mode~='buy' and not oldBounds" in window_source

legacy_source = (ROOT / "src/modules/safehouse/client/LegacySelectorAPI.lua").read_text(encoding="utf-8")
player_safehouse = legacy_source[legacy_source.index("function YeseMarket.PlayerSafehouse(player)"):legacy_source.index("function YeseMarket.SafehouseBounds(safehouse)")]
assert "h:getId()==id" not in player_safehouse
assert "findSafehouseByBounds(x,y,w,h)" in player_safehouse

area_source = (ROOT / "src/modules/safehouse/client/AreaSelector.lua").read_text(encoding="utf-8")
selector_methods = area_source[area_source.index("function Selector:selection()"):area_source.index("function Selector:clearPurchasePreview()")]
lua_source += r"""
local C={}
""" + bounds_helper + r"""
local Selector={}
""" + selector_methods + r"""
local row={id="whsh_42",x=100,y=200,w=6,h=8}
local old=C.safehouseBounds(row)
assert(old and old.x==100 and old.y==200 and old.w==6 and old.h==8,
    "server snapshot bounds are usable without a native SafeHouse object")
local selector=setmetatable({
    mode="expand",oldBounds=old,
    dragRect=function() return rect(106,200,5,8) end
},{__index=Selector})
local final=selector:selection()
assert(final.x==100 and final.y==200 and final.w==11 and final.h==8,
    "expand selection unions the drag rectangle with the authoritative old bounds")
assert(selector:isValid(),"valid primary snapshot enables expansion")
local missing=setmetatable({mode="expand",oldBounds=nil,dragRect=function()return rect(106,200,5,8)end},{__index=Selector})
assert(not missing:isValid(),"missing bounds fail closed")
assert(C.safehouseBounds({x=100.5,y=200,w=6,h=8})==nil,"fractional x rejected")
assert(C.safehouseBounds({x=100,y=200,w=0,h=8})==nil,"zero width rejected")
assert(C.safehouseBounds({x=100,y=200,w=6,h=8})~=nil,"valid snapshot accepted")
""";

# New purchases publish the native object after the server records the claim.
native_sync = source[source.index("local function sendNativeSafehouseSync("):source.index("local function syncSafehouseChat(")]
native_add = source[source.index("local function addSafehouse("):source.index("local function boundsFullyContain(")]
buy = source[source.index("function H.BuySafehouse("):source.index("local function resizeInPlace(")]
server_source = (ROOT / "src/modules/safehouse/server/Server.lua").read_text(encoding="utf-8")
core_source = (ROOT / "src/modules/safehouse/server/ServerCore.lua").read_text(encoding="utf-8")
assert "purchased=purchased==true" in core_source
assert "command~='ResyncNative'" in server_source
resend = server_source[server_source.index("local nativeResyncRate="):server_source.index("handlers.Detail=")]
request = client_source[client_source.index("local lastPurchaseSyncRevision="):client_source.index("local function applyPolicy(")]
lua_source += r"""
do
    local T={isLocal=function()return false end}
    local house={getOwner=function()return 'owner'end}
    local player={}
    local sent,fallback=0,0
    local function packetType()return 17 end
    local function sendMarketSafehouseSync(h)
        assert(h==house);fallback=fallback+1;return true
    end
    INetworkPacket={
        sendToAll=function(packet,h) assert(packet==17 and h==house);sent=sent+1 end,
        send=function(p,packet,h) assert(p==player and packet==17 and h==house);sent=sent+1 end,
    }
""" + native_sync + r"""
    assert(sendNativeSafehouseSync(house) and sent==1 and fallback==0)
    assert(sendNativeSafehouseSync(house,player) and sent==2 and fallback==0)
    INetworkPacket.sendToAll=function()error('native failure')end
    assert(not sendNativeSafehouseSync(house) and fallback==0)
    assert(sendSafehouseSync(house) and fallback==1)
    INetworkPacket.send=nil
    assert(not sendNativeSafehouseSync(house,player))
    local H={live=true,SyncNativeHouse=function(h,p)assert(h==house and p==player);sent=sent+1;return true end}
    local handlers={}
    local clock=1000
    local function getTimestampMs()return clock end
""" + resend + r"""
    handlers.ResyncNative(player,{},nil)
    assert(sent==2)
    for i=1,5 do handlers.ResyncNative(player,{},house)end
    assert(sent==6,'bounded resend')
    clock=3000
    handlers.ResyncNative(player,{},house)
    assert(sent==7,'rate window reset')
    local requests=0
    local current=nil
    local C={safehouseBounds=function(row)return row.x==1 end,
        native=function()return current end,
        send=function(cmd,args)assert(cmd=='ResyncNative' and args.houseId=='whsh_1');requests=requests+1 end}
""" + request + r"""
    local row={id='whsh_1',owner='owner',x=1}
    requestPurchasedNative({id=row.id,house=row,revision=1})
    assert(requests==0,'ordinary change does not request creation')
    local delta={id=row.id,house=row,revision=2,purchased=true}
    current=house
    requestPurchasedNative(delta)
    assert(requests==0,'native object already present')
    current=nil;delta.revision=3
    requestPurchasedNative(delta)
    requestPurchasedNative(delta)
    assert(requests==1,'missing object requests native resend once')
    delta.revision=4;delta.removed=true
    requestPurchasedNative(delta)
    assert(requests==1,'removed objects never requested')
end
"""

lua_source += r"""
do
    local H={}
    local T={isLocal=function()return false end}
    local player={}
    local house={setTitle=function()end}
    local paid,refund,removed,committed,posted,broadcasts,resends,reply
    local function packetType()return 17 end
    local function cleanTitle()return "Residence" end
    local function resolveSafehousePurchaseCandidate(_,args)
        return {x=6316,y=5475,w=args.w,h=args.h,area=args.w*args.h,
            cost=args.w*args.h*4,pricing={tilePrice=4}}
    end
    local function sendMarketSafehouseSync()error("purchase must send the native object")end
    local function syncSafehouseChat()assert(committed)end
    function H.CommandArgs(args)return args end
    function H.PlayerName()return "owner" end
    function H.Pay(_,cost)paid=paid+cost;return true end
    function H.AddCoins(_,cost)refund=refund+cost end
    function H.MarkPurchased(p,h)assert(p==player and h==house);committed=true end
    function H.Id(h)assert(h==house);return "whsh_1" end
    function H.Reply(_,key)reply=key end
    function H.BroadcastStatsState()end
""" + native_sync + native_add + buy + r"""
    local function attempt(w,h,create,refresh,broadcast,resend,notify)
        paid,refund,removed,broadcasts,resends=0,0,0,0,0
        committed,posted,reply=false,false,nil
        SafeHouse={
            addSafeHouse=create,
            removeSafeHouse=function()removed=removed+1 end,
            updateSafehousePlayersConnected=refresh,
        }
        INetworkPacket={
            sendToAll=function(packet,native)
                assert(committed and packet==17 and native==house)
                broadcasts=broadcasts+1;return broadcast()
            end,
            send=function(p,packet,native)
                assert(committed and p==player and packet==17 and native==house)
                resends=resends+1;return resend()
            end,
        }
        function H.Push(native,deleted,purchased)
            assert(committed and native==house and not deleted and purchased)
            posted=true
            if notify then notify() end
        end
        H.BuySafehouse(player,{w=w,h=h})
        assert(paid==w*h*4 and removed==0)
    end
    local function makeHouse()return house end
    local function ok()end
    local function fail()error("simulated API error")end
    attempt(13,16,makeHouse,nil,ok,fail)
    assert(committed and posted and reply=="SafehouseBought" and refund==0 and broadcasts==1 and resends==0,
        "unavailable member refresh must still send the native house")
    attempt(16,17,makeHouse,fail,function()return false end,ok)
    assert(committed and posted and reply=="SafehouseBought" and refund==0 and broadcasts==1 and resends==1,
        "failed broadcast retries the native send to the buyer")
    attempt(16,17,makeHouse,ok,fail,fail,fail)
    assert(committed and posted and reply=="SafehouseBought" and refund==0 and broadcasts==1 and resends==1,
        "delivery failures must not revoke the committed purchase")
    for _,create in ipairs({ok,fail}) do
        attempt(13,16,create,ok,ok,ok)
        assert(not committed and not posted and reply=="SafehouseCreateFailed" and refund==832 and broadcasts==0 and resends==0,
            "actual native creation failures still refund the charge once")
    end
end
"""

def run():
    lib=ctypes.util.find_library("lua5.4") or ctypes.util.find_library("lua5.3")
    if not lib:
        raise RuntimeError("Lua runtime required")
    lua=ctypes.CDLL(lib)
    lua.luaL_newstate.restype=ctypes.c_void_p
    lua.luaL_openlibs.argtypes=[ctypes.c_void_p]
    lua.luaL_loadstring.argtypes=[ctypes.c_void_p,ctypes.c_char_p]
    lua.luaL_loadstring.restype=ctypes.c_int
    lua.lua_pcallk.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p]
    lua.lua_pcallk.restype=ctypes.c_int
    lua.lua_tolstring.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
    lua.lua_tolstring.restype=ctypes.c_char_p
    lua.lua_close.argtypes=[ctypes.c_void_p]
    state=lua.luaL_newstate()
    try:
        lua.luaL_openlibs(state)
        status=lua.luaL_loadstring(state,lua_source.encode())
        if status==0:
            status=lua.lua_pcallk(state,0,0,0,0,None)
        if status:
            raise AssertionError(lua.lua_tolstring(state,-1,None).decode())
    finally:
        lua.lua_close(state)
    print("safehouse land regression passed")

if __name__ == "__main__":
    run()
