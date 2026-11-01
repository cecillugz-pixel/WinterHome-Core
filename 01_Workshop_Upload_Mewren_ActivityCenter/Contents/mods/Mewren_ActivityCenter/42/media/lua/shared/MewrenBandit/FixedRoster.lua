-- Server-authored presentation/ownership, independent of interest snapshots.
-- Contains no story progress, accounts, capabilities, or player data.
local Identity=require "MewrenBandit/CarrierIdentity"
local R={KEY="MewrenNPCFixedRoster_v1",entries={},native={},online={},posts={},slots={},retired={}}
local function tile(x,y,z)return math.floor(x)..":"..math.floor(y)..":"..math.floor(z) end
function R.Set(data)
    if type(data)~="table" or type(data.entries)~="table" then return end
    R.data=data;R.entries={};R.native={};R.online={};R.posts={};R.slots={};R.retired=data.retired or {}
    for _,e in ipairs(data.entries) do
        if Identity.IsService(e.id) and type(e.position)=="table" and type(e.brain)=="table" then
            R.entries[e.id]=e
            for _,id in ipairs(e.carrierIDs or {}) do R.native[Identity.IDKey(id)]=e end
            if e.bodyID and e.bodyID~=0 then R.native[Identity.IDKey(e.bodyID)]=e end
            if type(e.bodyOnlineID)=="number" and e.bodyOnlineID>=0 then R.online[e.bodyOnlineID]=e end
            if e.carrierSlot then R.slots[e.carrierSlot]=e end
            local p=e.position;local key=tile(p.x,p.y,p.z)
            R.posts[key]=R.posts[key] or {};R.posts[key][#R.posts[key]+1]=e
        end
    end
end
function R.At(body)
    local rows=R.posts[tile(body:getX(),body:getY(),body:getZ())]
    local best,dist
    for _,e in ipairs(rows or {}) do
        local p=e.position;local d=(body:getX()-p.x)^2+(body:getY()-p.y)^2
        if not best or d<dist or (d==dist and e.id<best.id) then best=e;dist=d end
    end
    return best
end
function R.Body(body)
    if not body or not body.getPersistentOutfitID then return end
    local id=Identity.IDKey(MCBanditUtils.GetZombieID(body))
    if R.retired[id] then return end
    local e=R.native[id]
    if e and Identity.IDKey(e.bodyID)==id then return e end
    local tag=Identity.Tag(body)
    if tag and R.entries[tag.id] then
        local candidate=R.entries[tag.id]
        if candidate.bodyID and Identity.IDKey(candidate.bodyID)==id then return candidate end
    end
    -- The server may identify an actor by its online ID before ModData arrives,
    -- but never by mere proximity or an outfit name left on a pooled zombie.
    local onlineID=body:getOnlineID()
    local candidate=onlineID and onlineID>=0 and R.online[onlineID]
    if candidate and candidate.bodyID and Identity.IDKey(candidate.bodyID)==id then return candidate end
end
local provisional=setmetatable({},{__mode="k"})
function R.Provisional(body)
    local slot=Identity.CarrierSlot(body)
    if not slot or (R.data and not R.slots[slot]) then return end
    -- Once the authoritative roster is known, a slot alone cannot prove
    -- identity. Wait for the exact native/online mapping instead.
    if R.data then return end
    if body.isPersistentOutfitInit and not body:isPersistentOutfitInit() then return end
    local brain=provisional[body]
    if brain then return brain end
    brain={id=MCBanditUtils.GetZombieID(body),cid=999,key="casino.npc.pending."..tostring(slot),
        female=body:isFemale(),skin=1,hairType=1,hairColor=1,beardType=1,health=2.6,fullname="",
        clothing={Shirt="Base.Shirt_FormalWhite",Pants="Base.Trousers_Suit",Shoes="Base.Shoes_Black"},tint={},
        tasks={},personality={},hostile=false,hostileP=false,permanent=true,stationary=true,
        servicePost={x=body:getX(),y=body:getY(),z=body:getZ()},servicePending=true,
        program={name="CasinoGuard",stage="Main"},programFallback="CasinoGuard",
        weapons={melee="Base.BareHands",primary={bulletsLeft=0,magCount=0},secondary={bulletsLeft=0,magCount=0}}}
    provisional[body]=brain;return brain
end
function R.Request()if isClient() then ModData.request(R.KEY) end end
function R.Publish(epoch,entries,retired,token)
    if isClient() or R.token==token then return end
    local data=ModData.getOrCreate(R.KEY)
    data.epoch=epoch;data.entries=entries;data.retired=retired
    R.Set(data);R.token=token;ModData.transmit(R.KEY)
end
Events.OnInitGlobalModData.Add(function()
    if isClient() then R.data=nil;R.entries={};R.native={};R.online={};R.posts={};R.slots={};R.retired={};R.Request() end
end)
Events.OnReceiveGlobalModData.Add(function(key,data)
    if not isClient() then return end
    if key==R.KEY then
        R.Set(data)
        local N=MewrenNPC
        if N and N.Client then N.Client.nextSync=0 end
    end
    if key==R.KEY or (type(key)=="string" and key:find("^MewrenNPCBandits_BanditC")) then
        -- Newly received service brains are consumed by the existing
        -- per-actor Bandits update, not a global list scan.
    end
end)
Events.OnGameStart.Add(R.Request)
return R
