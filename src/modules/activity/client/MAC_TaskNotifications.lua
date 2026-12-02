-- One task notification registry. Renderers only read this cache; no network,
-- file access, read acknowledgements or reward mutations happen while drawing.
local Rewards=require "MewrenActivity/MAC_TaskRewardState"
MAC_TaskNotifications=MAC_TaskNotifications or {}
local N=MAC_TaskNotifications
if N.loaded then return N end
N.loaded=true
local sources,order={},{}
local playerRef,lastTick=nil,nil
local interval=15000
function N.register(section,request)
    assert(type(section)=="string" and type(request)=="function","notification source required")
    if not sources[section] then order[#order+1]=section end
    sources[section]={request=request,count=0,unread=false,due=0,synced=false,attempts=0}
end
function N.update(section,snapshot)
    local source=sources[section]
    if not source or type(snapshot)~="table" then return end
    if section=="main" and (snapshot.configured==false or snapshot.enabled==false or snapshot.error=="mainline_empty") then
        source.count=0;source.unread=false;source.seq=tonumber(snapshot.seq);source.synced=true;source.attempts=0;source.due=nil;return
    end
    if snapshot.error then return end
    local day=tonumber(snapshot.day)
    local seq=tonumber(snapshot.seq)
    if source.day and day and day<source.day then return end
    if source.seq and seq and (not day or day==source.day) and seq<source.seq then return end
    if day and day~=source.day then source.seq=nil;source.day=day end
    if seq then source.seq=seq end
    local count=snapshot.claimableCount
    if type(count)~="number" then count=Rewards.count(section,snapshot) end
    source.count=count==count and math.max(0,math.min(100000,math.floor(count))) or 0
    source.unread=snapshot.unread==true
    source.synced=true;source.attempts=0;source.due=nil
end
function N.hasRewards(section)
    if section then return sources[section]~=nil and (sources[section].count>0 or sources[section].unread==true) end
    for _,source in pairs(sources) do if source.count>0 or source.unread==true then return true end end
    return false
end
function N.reset()
    playerRef=nil;lastTick=nil
    for _,source in pairs(sources) do source.count=0;source.unread=false;source.day=nil;source.seq=nil;source.due=nil;source.synced=false;source.attempts=0 end
end
local function tick()
    local player=getSpecificPlayer and getSpecificPlayer(0)
    if not player then if playerRef then N.reset() end;return end
    local now=getTimestampMs()
    if player~=playerRef then
        N.reset();playerRef=player
        for i,section in ipairs(order) do sources[section].due=now+(i-1)*750 end
    end
    if lastTick and now>=lastTick and now-lastTick<250 then return end
    if lastTick and now<lastTick then
        for _,source in pairs(sources) do if source.due then source.due=now end end
    end
    lastTick=now
    for _,section in ipairs(order) do
        local source=sources[section]
        if not source.synced and source.due and now>=source.due then
            -- Bounded initial retry only until first valid snapshot; 0 polling afterwards.
            source.attempts=(source.attempts or 0)+1
            source.due=source.attempts<6 and (now+10000) or nil
            source.request()
        end
    end
end
Events.OnTick.Add(tick)
if Events.OnDisconnect then Events.OnDisconnect.Add(N.reset) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(N.reset) end
if Events.OnCreatePlayer then Events.OnCreatePlayer.Add(function(index)if index==0 then N.reset() end end) end
return N
