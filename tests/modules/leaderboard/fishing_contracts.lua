-- Actual leaderboard server loaded with engine-only doubles.
local root = ROOT .. "/src/modules/leaderboard/"
local shared = dofile(root .. "shared/MewrenLeaderboard_Shared.lua")
local snapshot, now = nil, 1000
local disk = "M|schema|3\nP|Alice|0|0|0|0|0|0|0|0|0||130\nP|Zero|0|0|0|0|0|0|0|0|0||0\n"
local function event()
    local e={}
    e.Add=function(fn) e.fn=fn end
    return e
end
Events=setmetatable({}, {__index=function(t,k) local e=event();rawset(t,k,e);return e end})
isClient=function() return false end
isServer=function() return true end
getTimestamp=function() return now end
getFileReader=function()
    local lines={}
    for line in disk:gmatch("[^\n]+") do lines[#lines+1]=line end
    local i=0
    return {readLine=function() i=i+1;return lines[i] end,close=function() end}
end
getFileWriter=function(_,_,append)
    return {write=function(_,s) disk=append and disk..s or s end,close=function() end}
end
sendServerCommand=function(_,module,command,args)
    assert(module==shared.MODULE and command=="snapshot")
    snapshot=args
end
shared.Guild={BoardFor=function() return {rows={}} end}
local W={week=function() return 1 end,snapshot=function() return {} end,honor=function() return {} end}
W.isTitleAdmin=function(p) return p:getAccessLevel()=="admin" end
local upstream=require
require=function(path)
    if path=="MewrenLeaderboard_Shared" or path=="MewrenLeaderboard_Guild" then return shared end
    if path=="MewrenLeaderboard_KillTracker" then return {new=function() return {} end} end
    if path=="WinterHome/WH_Progress" then return W end
    if path=="WinterHome/WH_Effects" then return {} end
    if path=="MewrenActivity/MAC_KillRouter" then return {subscribe=function() end} end
    return upstream(path)
end
local function player(name,level)
    return {getUsername=function() return name end,getAccessLevel=function() return level or "" end}
end
local function fish(ft,pounds,cm,md)
    md=md or {fishing_FishSize=cm}
    return {getFullType=function() return ft end,getModData=function() return md end,
        getActualWeight=function() return pounds end},md
end
local alice,bob,admin=player("Alice"),player("Bob"),player("Admin","admin")
local function request(p)
    now=now+3
    Events.OnClientCommand.fn(shared.MODULE,"requestSnapshot",p,{})
    return snapshot.fishingBoards
end
local function boot()
    dofile(root.."server/MewrenLeaderboard_Server.lua")
    return shared.Server
end
local S=boot()
local source=assert(S.RegisterFishSource("test"))
assert(S.RegisterFishSource("test")==source and S.RegisterFishSource("other")==nil)
local a,md=fish("Base.Catfish",4.4,90)
assert(source(alice,a) and not source(alice,a))
assert(source(alice,fish("Base.Trout",2.2,50)))
assert(source(bob,fish("Base.Catfish",6.6,110)))
assert(not source(admin,fish("Base.Catfish",22,200)))
assert(not source(alice,fish("Base.Catfish",0/0,70)))
assert(not source(alice,fish("Base.Catfish",2.2,0)))
Events.OnClientCommand.fn(shared.MODULE,"RecordFishCatch",alice,{weight=99999})
local b=request(alice)
assert(b.fishing.rows[1].username=="Alice" and b.fishing.rows[1].value==130)
assert(#b.fishing.rows==2)
assert(b.fishWeight.rows[1].username=="Bob" and b.fishWeight.rows[1].value==3000)
assert(b.fishCount.selfRow.value==2 and b.fishTotalWeight.selfRow.value==3000)
assert(b.fishSpecies.rows[1].fullType=="Base.Catfish" and b.fishSpecies.rows[1].username=="Bob")
assert(S.GetFishSpeciesRecords()["Base.Catfish"].weightKg==3)
S.SaveNow()
assert(disk:find("fishTotalCount",1,true))
S=boot();source=assert(S.RegisterFishSource("test"))
local copy=fish("Base.Catfish",4.4,90,md)
assert(not source(alice,copy),"persistent duplicate fish")
b=request(alice)
assert(b.fishing.selfRow.value==130 and b.fishCount.selfRow.value==2)
assert(b.fishTotalWeight.selfRow.value==3000)
assert(S.GetFishSpeciesRecords()["Base.Catfish"].username=="Bob")
assert(S.GetFishSpeciesRecord("Base.Catfish").username=="Bob" and S.GetFishSpeciesRecord("Base.Catfish").weightKg==3)
assert(S.GetFishSpeciesRecord("Base.NonExistent")==nil)
print("Fishing leaderboard: migration, five boards, exclusion, dedup and reload passed")
