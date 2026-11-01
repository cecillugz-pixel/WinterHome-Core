if isClient() then return end
local N=require "MewrenBandit/API"
require "MewrenBandit/CasinoGuard"
require "MewrenBandit/Vendor/BanditSave"
local Native=require "MewrenBandit/Vendor/BanditServerSpawner"
local FixedPost=require "MewrenBandit/FixedPost"
local Appearance=require "MewrenBandit/Appearance"
local Identity=require "MewrenBandit/CarrierIdentity"
local StoryLibrary=require "MewrenBandit/StoryLibrary"
N.Server=N.Server or {tickets={},nextTick=0}
local S=N.Server
MCBanditCustom=MCBanditCustom or {}
local profiles={}
function MCBanditCustom.GetById(id) return profiles[id] end
function MCBanditCustom.ClanGet(id) return {spawn={friendly=true}} end
function S.Init()
    if S.db then return end
    S.db=ModData.getOrCreate("MewrenBanditServices_v1")
    S.db.entries=S.db.entries or {}
    S.db.serial=S.db.serial or 0
    S.db.carriers=S.db.carriers or {}
    S.liveBodies={};S.recoveryBlocked={}
    -- One-shot settling only for a post that was actually loaded; never a
    -- perpetual global zombie/area sweep.
    S.pendingPostLoads={};S.bootPostsQueued=false
    S.pendingSpawns={};S.readyNotices={}
    -- This authoritative definition outlives any one zombie/carrier or chunk.
    -- Existing saves predate generations; their original body is generation 1.
    for _,d in pairs(S.db.entries) do
        if d.spawnAttempted and not d.carrierGeneration then d.carrierGeneration=1 end
    end
    S.missingSince={}
    S.Library=StoryLibrary
    StoryLibrary.Load()
    S.epoch=getRandomUUID()
    require("MewrenBandit/CasinoStorySetup").BindExisting()
    print("[MewrenBandit] FIXED_SERVER_LOADED version="..N.VERSION.." persistentDefinition=true verifiedAppearance=true")
end
local function send(player,cmd,data)
    data=data or {};data.epoch=S.epoch
    if isServer() then sendServerCommand(player,N.MODULE,cmd,data)
    elseif N.Client then N.Client.Receive(cmd,data,player) end
end
S.Send=send
-- For linked NPCs, the bundled JSON is authoritative; never fall back to stale saved text.
function S.EffectiveStory(d)
    if not d then return nil end
    if d.storyKey then return S.Library and S.Library.Get(d.storyKey) end
    return d.story
end
local function pose(body) return {x=body:getX(),y=body:getY(),z=body:getZ()} end
function S.FindBrain(key)
    local d=S.db and S.db.entries and S.db.entries[key]
    local id=d and d.carrierOutfitID
    local cluster=id and GetMCBanditClusterData(id)
    local current=cluster and cluster[id]
    if type(current)=="table" and current.key==key then return current end
    for c=0,MCBanditClusterCount-1 do
        for _,brain in pairs(MCBanditClusters[c] or {}) do
            if type(brain)=="table" and brain.key==key then return brain end
        end
    end
end
function S.IsLoaded(body)
    if not body or body:isDead() then return false end
    local square=body:getSquare()
    local moving=square and square:getMovingObjects()
    -- Membership is local to this actor's square. ArrayList.contains on the
    -- whole cell would still be O(all zombies), even on a cache hit.
    return moving and moving:contains(body) or false
end
function S.Actor(id)
    local cached=S.liveBodies[id]
    -- An actor is indexed on its own create/update/load callback. Looking up
    -- an NPC must NOT walk the entire global zombie list on every snapshot.
    if S.IsLoaded(cached)
        and Identity.Owner(S.db,cached)==id then return cached end
    S.liveBodies[id]=nil
end
function S.Body(id)
    local body=S.Actor(id);local brain=S.FindBrain(id)
    if body and brain and FixedPost.Bound(body,brain) then return body,brain end
end
local function nearPost(body,p)
    return p and math.abs(body:getX()-p.x)<0.75 and math.abs(body:getY()-p.y)<0.75
        and math.abs(body:getZ()-p.z)<0.5
end
local function postKey(x,y,z)
    return math.floor(x)..":"..math.floor(y)..":"..math.floor(z)
end
function S.IndexPosts()
    S.recoveryPosts={};S.reservedPosts={}
    local function index(d,p)
        if not p then return end
        for x=math.floor(p.x-0.75),math.floor(p.x+0.75) do
            for y=math.floor(p.y-0.75),math.floor(p.y+0.75) do
                local key=postKey(x,y,p.z)
                S.recoveryPosts[key]=S.recoveryPosts[key] or {}
                S.recoveryPosts[key][d.id]=d
            end
        end
    end
    for _,d in pairs(S.db.entries) do
        index(d,d.position)
        local p=d.position;local key=postKey(p.x,p.y,p.z)
        S.reservedPosts[key]=S.reservedPosts[key] or {}
        S.reservedPosts[key][#S.reservedPosts[key]+1]=d
        local brain=S.FindBrain(d.id)
        if brain then index(d,brain.restorePoint) end
    end
end
function S.ReservedOwner(body)
    -- Kept as an adapter for existing combat code; position is NEVER proof
    -- that a zombie belongs to a service.
    return Identity.Owner(S.db,body)
end
function S.RecoverAt(body)
    -- Only a provably owned streamed carrier may enter recovery.
    local id=Identity.Owner(S.db,body)
    local d=id and S.db.entries[id]
    if d then S.Recover(d,S.Single(body)) end
end
function S.Single(body)
    return {size=function()return 1 end,get=function(_,i)return i==0 and body or nil end}
end
local function carrierKey(body)
    return Identity.Owner(S.db,body)
end
local function removeCarrier(body)
    if not body or body:isDead() then return end
    if isServer() and body:getOnlineID()>=0 then
        -- Removing a duplicate must not delete the service's roster/UI entry.
        sendServerCommand(N.MODULE,"carrierRemoved",{epoch=S.epoch,bodyOnlineID=body:getOnlineID(),
            bodyID=MCBanditUtils.GetZombieID(body)})
    end
    body:getEmitter():stopAll()
    body:removeFromWorld()
    body:removeFromSquare()
end
S.DiscardCarrier=removeCarrier
local function profile(d)
    local outfit=d.appearance or Appearance.Default()
    return {cid=999,general={cid=999,bid=d.id,
        female=(outfit.schema==2 and outfit.female==true) or (outfit.schema~=2 and d.female==true),
        skin=1,hairType=1,hairColor=1,beardType=1,health=9,strength=7,endurance=7},
        clothing=Appearance.Copy(outfit.clothing),tint=Appearance.Copy(outfit.tint),weapons={},ammo={}}
end
local function ensureCarrierIdentity(body,d)
    if d.carrierIdentityVersion==Identity.VERSION and d.nativeCarrierRawID then
        if MCBanditUtils.GetZombieID(body)~=MCBanditUtils.NormalizeID(d.nativeCarrierRawID) then
            body:setPersistentOutfitID(d.nativeCarrierRawID,true)
        end
        return Identity.Record(S.db,d,d.nativeCarrierRawID)
    end
    local old=d.carrierOutfitID
    if not d.legacyCarrierOutfitID then d.legacyCarrierOutfitID=old end
    local outfit=Identity.Slot(S.db,d)
    -- A dedicated outfit/seed cannot be assigned to a different service, even
    -- after its slot is reused following an explicit administrator deletion.
    for attempt=1,32 do
        body:dressInPersistentOutfit(outfit)
        local raw=body:getPersistentOutfitID();local id=MCBanditUtils.GetZombieID(body)
        local known=S.db.carriers[Identity.IDKey(id)]
        local cluster=GetMCBanditClusterData(id);local existing=cluster and cluster[id]
        if id~=0 and (not known or known.key==d.id) and (not existing or existing.key==d.id) then
            return Identity.Record(S.db,d,raw)
        end
    end
    error("could not allocate collision-free dedicated NPC identity: "..d.id)
end
-- Reclaim the SAME native actor after streaming, including when all Lua data
-- was lost. Dedicated native IDs, unlike generic outfit IDs, prove ownership.
function S.Recover(d,list)
    local brain=S.FindBrain(d.id)
    local candidates,legacy={},{}
    local legacyID=d.legacyCarrierOutfitID or d.carrierOutfitID or (brain and brain.id)
    for i=0,list:size()-1 do
        local body=list:get(i)
        if instanceof(body,"IsoZombie") and not body:isDead()
            and not Identity.IsRetired(S.db,body) then
            local key=carrierKey(body)
            if key==d.id then
                candidates[#candidates+1]=body
            -- Never adopt an anonymous zombie merely because it is on an NPC post.
            elseif not key and legacyID and legacyID~=0
                and d.carrierIdentityVersion~=Identity.VERSION
                and brain and brain.id==legacyID
                and MCBanditUtils.GetZombieID(body)==legacyID
                and (nearPost(body,d.position) or nearPost(body,brain.restorePoint)) then
                legacy[#legacy+1]=body
            end
        end
    end
    S.recoveryBlocked[d.id]=nil
    if #candidates==0 and #legacy==1 then
        for _,other in pairs(S.db.entries) do
            if other.id~=d.id and nearPost(legacy[1],other.position) then S.recoveryBlocked[d.id]=true;return end
        end
        candidates[1]=legacy[1]
    elseif #candidates==0 and #legacy>1 then
        S.recoveryBlocked[d.id]=true
        print("[MewrenBandit] ambiguous legacy carriers; preserving actors for review: "..d.id)
        return
    end
    for _,candidate in ipairs(candidates) do FixedPost.Hold(candidate) end
    if #candidates==0 then S.liveBodies[d.id]=nil;return end
    local body=candidates[1]
    local canonical=S.liveBodies[d.id]
    for _,candidate in ipairs(candidates) do
        if candidate==canonical then body=candidate;break end
        local tag,best=Identity.Tag(candidate),Identity.Tag(body)
        local generation=tag and tonumber(tag.generation) or 0
        local bestGeneration=best and tonumber(best.generation) or 0
        local function distance(actor)
            return (actor:getX()-d.position.x)^2+(actor:getY()-d.position.y)^2+(actor:getZ()-d.position.z)^2
        end
        if generation>bestGeneration or (generation==bestGeneration and distance(candidate)<distance(body)) then body=candidate end
    end
    local previousID=MCBanditUtils.GetZombieID(body)
    local id=ensureCarrierIdentity(body,d)
    local cluster=GetMCBanditClusterData(id)
    if not cluster or (cluster[id] and cluster[id]~=brain and cluster[id].key~=d.id) then return end
    local oldId=brain and brain.id
    local md=body:getModData()
    local changed=not brain or oldId~=id or previousID~=id or md.brain~=brain
        or not body:getVariableBoolean("Bandit") or not md.MewrenNPC
    if not brain then
        brain=Native.MakeBrain(id,profile(d),{spawn={friendly=true}},
            {program="CasinoGuard",stage="Main",key=d.id,permanent=true,loyal=true,
             hostile=false,hostileP=false,voice=1,fullname=N.Localize(d.name),pid=0},
            d.position.x,d.position.y,d.position.z,body:isFemale())
    end
    if oldId and oldId~=id then
        local old=GetMCBanditClusterData(oldId)
        if old and old[oldId]==brain then old[oldId]=nil end
    end
    brain.id=id;cluster[id]=brain
    d.carrierOutfitID=id
    d.carrierGeneration=d.carrierGeneration or 1
    brain.serviceCarrierGeneration=d.carrierGeneration
    brain.serviceIdentityVersion=Identity.VERSION;brain.serviceCarrierSlot=d.carrierSlot
    md.MewrenNPC={id=d.id,engine="bandits-42.21",generation=d.carrierGeneration}
    if S.ApplyDefinition(d,brain) then changed=true end
    if changed then
        -- A streamed carrier may retain Lua data while losing its native
        -- human model/animation state. Force the full existing takeover path,
        -- including revision-0 default appearances, on this same body.
        Appearance.Invalidate(body)
        md.brain=nil
    end
    FixedPost.Apply(body,brain)
    S.liveBodies[d.id]=body
    local ready=FixedPost.Ready(body,brain)
    if not ready then
        if S.readyNotices[d.id]~="pending" then
            S.readyNotices[d.id]="pending"
            print("[MewrenBandit] NPC_VISUAL_PENDING service="..d.id.." actor=present; holding same actor")
        end
        return body,brain
    end
    local pending=S.pendingSpawns[d.id]
    if pending then
        print("[MewrenBandit] "..(pending.repair and "PERMANENT_REBUILT" or "NPC_READY").." service="..d.id
            .." id="..tostring(id).." livingAppearance=verified behavior=fixed")
        S.pendingSpawns[d.id]=nil
    end
    S.readyNotices[d.id]="ready"
    -- A service has one current brain as well as one physical actor. Saved
    -- stale cluster rows must not win a later FindBrain lookup after restart.
    for c=0,MCBanditClusterCount-1 do
        local rows=MCBanditClusters[c];local pruned=false
        for key,other in pairs(rows or {}) do
            if other~=brain and type(other)=="table" and other.key==d.id then rows[key]=nil;pruned=true end
        end
        if pruned then TransmitMCBanditClusterExpicit(c) end
    end
    -- Retire only positively owned duplicates, and only after the canonical
    -- actor has been successfully restored. Never leave two physical carriers.
    for _,duplicate in ipairs(candidates) do
        if duplicate~=body then removeCarrier(duplicate) end
    end
    if changed then
        brain.restorePoint={x=body:getX(),y=body:getY(),z=body:getZ()}
        TransmitMCBanditCluster(id)
        if oldId and oldId~=id then TransmitMCBanditCluster(oldId) end
        print("[MewrenBandit] RESTORED service="..d.id.." id="..tostring(id))
    end
    return body,brain
end
function S.Spawn(d)
    -- Creation is only for a new saved definition. A missing streamed body is
    -- not proof of destruction and must never allocate a replacement actor.
    if d.spawnAttempted or d.carrierOutfitID or S.FindBrain(d.id) then return end
    local cell=getCell();if not cell then return end
    local square=cell:getGridSquare(math.floor(d.position.x),math.floor(d.position.y),d.position.z)
    if not square then return end
    local localBodies=square.getMovingObjects and square:getMovingObjects()
    if localBodies and S.Recover(d,localBodies) or S.recoveryBlocked[d.id] then return end
    if not square:isFree(false) then return end

    S.spawnRetryAt=S.spawnRetryAt or {}
    if getTimestampMs()<(S.spawnRetryAt[d.id] or 0) then return end
    local outfit=Identity.Slot(S.db,d)
    profiles[d.id]=profile(d)
    S.allocating=true
    local ok,body=pcall(Native.SpawnIndividual,d.position,{bid=d.id,program="CasinoGuard",stage="Prepare",key=d.id,
        permanent=true,loyal=true,hostile=false,hostileP=false,voice=1,fullname=N.Localize(d.name),pid=0,
        carrierOutfit=outfit})
    S.allocating=false
    profiles[d.id]=nil
    if not ok then
        S.spawnRetryAt[d.id]=getTimestampMs()+10000
        error(body)
    end
    if not body then
        S.spawnRetryAt[d.id]=getTimestampMs()+10000
        print("[MewrenBandit] carrier unavailable, will retry: "..d.id)
        return
    end
    -- Find the brain belonging to the NEW body specifically: a stale brain
    -- with the same service key may still exist in a saved cluster.
    local newId=MCBanditUtils.GetZombieID(body)
    local newCluster=GetMCBanditClusterData(newId)
    local brain=newCluster and newCluster[newId]
    if not brain or brain.key~=d.id then
        removeCarrier(body)
        S.spawnRetryAt[d.id]=getTimestampMs()+10000
        error("native carrier has no matching Bandits brain: "..d.id)
    end
    Identity.Record(S.db,d,body:getPersistentOutfitID())
    d.spawnAttempted=true
    S.rosterDirty=true
    S.pendingSpawns[d.id]={repair=false}
    d.carrierGeneration=d.carrierGeneration or 1
    d.carrierOutfitID=brain.id
    brain.serviceCarrierGeneration=d.carrierGeneration
    brain.serviceIdentityVersion=Identity.VERSION;brain.serviceCarrierSlot=d.carrierSlot
    S.spawnRetryAt[d.id]=nil
    FixedPost.Configure(brain,d.position,d.name);Appearance.Configure(brain,d)
    body:getModData().MewrenNPC={id=d.id,engine="bandits-42.21",generation=d.carrierGeneration}
    if not brain.serviceAppearance then body:getModData().MCServiceAppearanceRevision=brain.serviceAppearanceRevision end
    MCBanditCompatibility.SurpressZombieSounds(body)
    body:setUseless(true)
    FixedPost.Apply(body,brain)
    local current=S.liveBodies[d.id]
    if not S.IsLoaded(current) then S.liveBodies[d.id]=body end
    -- Resolve only this NPC post after allocation; no global zombie-list scan.
    local atPost=square.getMovingObjects and square:getMovingObjects()
    if atPost then S.Recover(d,atPost) end
    TransmitMCBanditCluster(brain.id)
end
function S.ApplyDefinition(d,brain)
    local changed=FixedPost.Configure(brain,d.position,d.name)
    if Appearance.Configure(brain,d) then changed=true end
    if changed then S.rosterDirty=true end
    return changed
end
function S.FacePlayer(d,player)
    if d.faceOnUse==false then return end
    local pos=pose(player)
    if (pos.x-d.position.x)^2+(pos.y-d.position.y)^2<=0.0001 then return end
    d.facing={x=pos.x,y=pos.y,z=math.floor(pos.z)}
    d.facingRevision=(d.facingRevision or 0)+1
    S.rosterDirty=true
    local body,brain=S.Body(d.id)
    if brain then
        Appearance.Configure(brain,d)
        if body then FixedPost.Apply(body,brain) end
        TransmitMCBanditCluster(brain.id)
    end
end
local presentationFields={"id","cid","key","female","skin","health","hairType","hairColor","beardType",
    "fullname","clothing","tint","serviceAppearance","serviceAppearanceRevision","serviceDefinitionRevision",
    "serviceFaceOnUse","serviceFacing","serviceFacingRevision","servicePost","servicePostVersion",
    "serviceCarrierGeneration","serviceIdentityVersion","serviceCarrierSlot","permanent","stationary"}
function S.Presentation(d,brain)
    S.presentation=S.presentation or {}
    local token=table.concat({tostring(brain.id),tostring(d.lease),tostring(d.appearanceRevision or 0),
        tostring(d.facingRevision or 0),tostring(d.carrierGeneration or 1),tostring(brain.serviceIdentityVersion),tostring(d.carrierSlot)},":")
    local cached=S.presentation[d.id]
    if cached and cached.token==token then return cached.brain end
    local value={}
    for _,field in ipairs(presentationFields) do value[field]=N.Copy(brain[field]) end
    value.tasks={};value.personality={};value.hostile=false;value.hostileP=false
    value.program={name="CasinoGuard",stage="Main"};value.programFallback="CasinoGuard"
    value.weapons={melee="Base.BareHands",primary={bulletsLeft=0,magCount=0},secondary={bulletsLeft=0,magCount=0}}
    S.presentation[d.id]={token=token,brain=value}
    return value
end
function S.PublishRoster()
    local now=getTimestampMs()
    if not S.rosterDirty and now<(S.nextRosterAt or 0) then return end
    S.nextRosterAt=now+500;S.rosterDirty=false
    local entries,tokens,retired={},{},{}
    for id,d in pairs(S.db.entries) do
        Identity.Slot(S.db,d)
        local brain=S.FindBrain(id)
        if not brain then
            brain=Native.MakeBrain(d.carrierOutfitID or 0,profile(d),{spawn={friendly=true}},
                {program="CasinoGuard",stage="Main",key=id,permanent=true,loyal=true,hostile=false,hostileP=false,
                 voice=1,fullname=N.Localize(d.name),pid=0},d.position.x,d.position.y,d.position.z,d.female==true)
            S.ApplyDefinition(d,brain)
        end
        local actor=S.Actor(id);local ids={}
        for native,record in pairs(S.db.carriers) do
            if record.key==id and record.owned and not record.retired then ids[#ids+1]=tonumber(native) end
        end
        table.sort(ids)
        entries[#entries+1]={id=id,name=d.name,position=N.Copy(d.position),lease=d.lease,
            carrierSlot=d.carrierSlot,bodyID=brain.id,bodyOnlineID=actor and actor:getOnlineID(),
            carrierIdentityVersion=d.carrierIdentityVersion,carrierIDs=ids,brain=S.Presentation(d,brain)}
        tokens[#tokens+1]=table.concat({id,tostring(d.lease),tostring(brain.id),tostring(d.carrierSlot),
            tostring(d.appearanceRevision or 0),tostring(d.facingRevision or 0),tostring(d.carrierGeneration or 0),
            tostring(actor and actor:getOnlineID()),tostring(d.position.x),tostring(d.position.y),tostring(d.position.z),
            table.concat(ids,",")},":")
    end
    for id,record in pairs(S.db.carriers) do
        if record.retired or not S.db.entries[record.key] then
            retired[id]=true;tokens[#tokens+1]="removed:"..id
        end
    end
    table.sort(tokens);table.sort(entries,function(a,b)return a.id<b.id end)
    N.FixedRoster.Publish(S.epoch,entries,retired,S.epoch..":"..table.concat(tokens,"|"))
end
function S.Snapshot(player)
    S.Init();S.PublishRoster();local entries={}
    for id,d in pairs(S.db.entries) do
        local body,brain=S.Body(id)
        local position=body and pose(body) or d.position
        if (body or N.Admin(player)) and N.Near(player,position,N.Config.interestRadius) then
            local actions={}
            for _,a in ipairs(d.actions) do if require("MewrenBandit/CasinoStoryAccess").visible(player,d,a.id) then actions[#actions+1]={id=a.id,label=a.label,ready=body~=nil and N.Services[a.service]~=nil} end end
            entries[#entries+1]={id=id,name=d.name,position=position,lease=d.lease,bodyID=brain and brain.id,
                bodyOnlineID=body and body:getOnlineID(),actions=actions,carrierIdentityVersion=d.carrierIdentityVersion,
                generation=d.carrierGeneration,brain=brain and S.Presentation(d,brain)}
        end
    end
    table.sort(entries,function(a,b) return a.id<b.id end)
    send(player,"snapshot",{entries=entries})
end
local function revoke(id)
    for key,g in pairs(S.tickets) do if g.id==id then S.tickets[key]=nil end end
end
function S.Authorize(player,id,action,token)
    S.Init()
    local d=S.db.entries[id];local g=type(token)=="string" and S.tickets[token]
    if not d or not g or g.id~=id or g.action~=action or g.user~=player:getUsername()
        or g.online~=player:getOnlineID() or g.lease~=d.lease or getTimestampMs()>g.expires then return nil end
    local body=S.Body(id)
    if not body or not N.Near(player,pose(body),N.Config.interactRadius) then return nil end
    for _,a in ipairs(d.actions) do if a.id==action and require("MewrenBandit/CasinoStoryAccess").allowed(player,d,action) then return {npc=d,action=a,body=body} end end
end
local function remove(id)
    S.db.removedServices=S.db.removedServices or {}
    S.db.removedServices[id]=true
    local body,brain=S.Actor(id),S.FindBrain(id)
    if body then
        local bodyID=brain and brain.id or MCBanditUtils.GetZombieID(body)
        if isServer() then sendServerCommand(N.MODULE,"remove",{bodyID=bodyID,bodyOnlineID=body:getOnlineID()})
        elseif N.Client then N.Client.Receive("remove",{bodyID=bodyID,bodyOnlineID=body:getOnlineID()}) end
        body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare()
    end
    brain=brain or S.FindBrain(id)
    if brain then
        local cluster=GetMCBanditClusterData(brain.id);cluster[brain.id]=nil;TransmitMCBanditCluster(brain.id)
    end
    -- Retained for save compatibility only. Outfit IDs are not proof of NPC
    -- identity; cleanup uses the service key, never this numeric list alone.
    if brain then
        S.db.retired=S.db.retired or {};S.db.retired[tostring(brain.id)]=true
    end
    S.db.entries[id]=nil;revoke(id)
    S.rosterDirty=true;S.pendingSpawns[id]=nil;S.readyNotices[id]=nil
    S.reservedPosts=nil;S.recoveryPosts=nil
    S.liveBodies[id]=nil
    if S.presentation then S.presentation[id]=nil end
    if S.Story then S.Story.Invalidate(id) end
    if S.spawnRetryAt then S.spawnRetryAt[id]=nil end
    if S.missingSince then S.missingSince[id]=nil end
end
S.Remove=remove
local Story=require "MewrenBandit/StoryServer"
S.Story=Story
function S.OpenService(player,id,action,face,lease,request,session)
    local d=S.db.entries[id];local body=d and S.Body(d.id)
    if not body or not N.Near(player,pose(body),N.Config.interactRadius) then return false,"too_far" end
    if lease and lease~=d.lease then return false,"stale_dialogue" end
    if not require("MewrenBandit/CasinoStoryAccess").allowed(player,d,action) then return false,"service_unavailable" end
    for _,a in ipairs(d.actions) do
        local service=N.Services[a.service]
        if a.id==action and service then
            local ok,result=pcall(service.onOpen,player,d,a)
            if not ok then
                print("[MewrenBandit] service open failed service="..tostring(a.service).." reason="..tostring(result))
                return false,"service_error"
            end
            if type(result)~="table" then return false,"service_error" end
            if face then S.FacePlayer(d,player) end
            local token=getRandomUUID()
            for key,g in pairs(S.tickets) do
                if g.user==player:getUsername() and g.id==d.id and g.action==a.id then S.tickets[key]=nil end
            end
            S.tickets[token]={user=player:getUsername(),online=player:getOnlineID(),id=d.id,action=a.id,lease=d.lease,expires=getTimestampMs()+N.Config.ticketMS}
            Story.sessions[player]=nil
            send(player,"open",{id=d.id,action=a.id,ticket=token,lease=d.lease,view=result.view,data=result.data,request=request,session=session})
            require("MewrenBandit/CasinoStoryAccess").opened(player,d,action)
            return true
        end
    end
    return false,"service_error"
end
function S.Command(module,command,player,args)
    if module~=N.MODULE or not player or type(args)~="table" then return end
    S.Init()
    if (command=="dialogue" or command=="open") and args.request~=nil
        and (type(args.request)~="number" or args.request~=math.floor(args.request) or args.request<1 or args.request>2147483647) then return end
    if command=="sync" then S.Snapshot(player);return end
    if command=="story" then
        local ok,err=pcall(Story.Command,player,args)
        if not ok then
            print("[MewrenNPC/Story] request failed: "..tostring(err))
            local session=Story.sessions[player];Story.sessions[player]=nil
            send(player,"storyClosed",{id=session and session.id or args.id,session=session and session.token or args.session,message=N.Text("IGUI_MewrenBandit_StoryServiceException")})
        end
        return
    end
    if command=="casinoStorySetup" then require("MewrenBandit/CasinoStorySetup").Place(player,args);return end
    if command=="dialogue" then
        local d=S.db.entries[args.id];local body=d and S.Body(d.id)
        if not body or not N.Near(player,pose(body),N.Config.interactRadius) then send(player,"result",{reason="too_far"});return end
        local P=require "MewrenBandit/Presentation";local actions={}
        for _,a in ipairs(d.actions)do actions[#actions+1]={id=a.id,label=a.label,ready=N.Services[a.service]~=nil}end
        local started,why=Story.StartInteraction(player,d)
        if not started then send(player,"result",{reason=why or "storage_error"});return end
        S.FacePlayer(d,player)
        if Story.Open(player,d,args.request) then return end
        send(player,"dialogue",{id=d.id,name=d.name,lease=d.lease,dialogue=d.dialogue or P.DefaultText(),portrait=d.portrait or P.default,actions=actions,request=args.request})
        return
    end
    if command=="open" then
        local ok,why=S.OpenService(player,args.id,args.action,args.face==true,args.lease,args.request)
        if not ok then send(player,"result",{reason=why}) end
        return
    end
    if command~="admin" then return end
    if not N.Admin(player) then send(player,"result",{reason="admin_required"});return end
    return require("MewrenBandit/AdminServer").Command(player,args)
end
-- Streamed services retain their saved identity. Loading a post only rebinds
-- an existing actor; it never authorizes allocation of a replacement.
-- Keep a positively identified NPC harmless while its saved brain is being
-- restored. Shared by normal zombie updates and permanent recovery checks.
function S.HoldCarrier(body)
    FixedPost.Hold(body)
end
function S.Tick()
    if getTimestampMs()<S.nextTick then return end
    S.nextTick=getTimestampMs()+1000;S.Init();Story.Tick()
    local now=getTimestampMs()
    local cell=getCell()
    if not S.reservedPosts then S.IndexPosts() end
    if not S.bootPostsQueued then
        -- Server startup can load the NPC square before this Lua module.
        -- Queue one settle per already-loaded saved post, once per restart.
        S.bootPostsQueued=true
        for _,d in pairs(S.db.entries) do
            if cell and cell:getGridSquare(math.floor(d.position.x),math.floor(d.position.y),d.position.z) then
                S.pendingPostLoads[d.id]=now+8000
            end
        end
    end
    for _,d in pairs(S.db.entries) do
        if not d.spawnAttempted then
            local ok,why=pcall(S.Spawn,d)
            if not ok then print("[MewrenBandit] initial spawn failed: "..tostring(why)) end
        end
        local due=S.pendingPostLoads[d.id]
        if due and now>=due then
            S.pendingPostLoads[d.id]=nil
            local square=cell and cell:getGridSquare(math.floor(d.position.x),math.floor(d.position.y),d.position.z)
            if square then
                local moving=square.getMovingObjects and square:getMovingObjects()
                if moving then
                    local ok,why=pcall(S.Recover,d,moving)
                    if not ok then print("[MewrenBandit] post rebind failed: "..tostring(why)) end
                end

            end
        end
        local brain=S.FindBrain(d.id)
        if brain and S.ApplyDefinition(d,brain) then TransmitMCBanditCluster(brain.id) end
    end
    S.PublishRoster()
    for token,g in pairs(S.tickets) do if g.expires<getTimestampMs() then S.tickets[token]=nil end end
    if isServer() then
        local players=getOnlinePlayers();for i=0,players:size()-1 do S.Snapshot(players:get(i)) end
    else
        for i=0,getNumActivePlayers()-1 do local p=getSpecificPlayer(i);if p then S.Snapshot(p) end end
    end
end
-- Ownership is proven by a dedicated native ID or an explicit legacy service tag.
function S.Cleanup(body)
    -- LoadGridsquare supplies all moving objects, including players/animals.
    -- Only zombie carriers and the original tagged mannequin migration belong
    -- to this lifecycle; never apply carrier methods to another entity type.
    if not body or (not instanceof(body,"IsoZombie") and not instanceof(body,"IsoMannequin")) then return end
    S.Init()
    if Identity.IsRetired(S.db,body) then
        -- Directly discard this retired generation when it streams back in.
        -- No surrounding-zombie/corpse sweep and no second native ID reuse.
        removeCarrier(body)
        return
    end
    local md=body:getModData();local tag=md and md.MewrenNPC
    local serviceKey=carrierKey(body)
    if serviceKey and S.db.entries[serviceKey] and not body:isDead() then
        S.liveBodies[serviceKey]=S.liveBodies[serviceKey] or body
    end
    if S.allocating and not serviceKey then return end
    if not serviceKey and instanceof(body,"IsoZombie") then serviceKey=S.ReservedOwner(body) end
    if serviceKey and S.db.entries[serviceKey] then FixedPost.Hold(body) end
    local removedKey=serviceKey or (type(tag)=="table" and tag.engine=="bandits-42.21"
        and Identity.IsService(tag.id) and tag.id)
    local removed=removedKey and S.db.removedServices and S.db.removedServices[removedKey]
    local brain=instanceof(body,"IsoZombie") and N.Brain(body)
    -- An older incarnation may be the ONLY loaded carrier. Recover/elect first;
    -- generation alone must never delete the last available NPC.
    if removed or (tag and tag.engine~="bandits-42.21") then
        if instanceof(body,"IsoMannequin") and body:getSquare() then body:getSquare():transmitRemoveItemFromSquare(body)
        else removeCarrier(body) end
    elseif instanceof(body,"IsoZombie") then
        local d=serviceKey and S.db.entries[serviceKey]
        local canonical=d and S.liveBodies[d.id]
        if canonical and canonical~=body and not canonical:isDead()
            and S.IsLoaded(canonical) and carrierKey(canonical)==d.id
            and FixedPost.Ready(canonical,S.FindBrain(d.id)) then
            removeCarrier(body);return
        end
        -- On a dedicated server the carrier may load before its Bandits brain
        -- is ready. A tagged NPC may already have moved beyond the saved post;
        -- restore by its exact persisted service key, not only proximity.
        if d and (not brain or brain.key~=d.id or not md.MewrenNPC
            or not body:getVariableBoolean("Bandit") or d.carrierIdentityVersion~=Identity.VERSION) then
            S.recoveryNext=S.recoveryNext or {}
            local now=getTimestampMs()
            if now>=(S.recoveryNext[d.id] or 0) then
                S.recoveryNext[d.id]=now+1500
                local ok,why=pcall(S.Recover,d,S.Single(body))
                if not ok then print("[MewrenBandit] tagged recovery failed: "..tostring(why)) end
                if not S.IsLoaded(body) then return end
            end
            brain=N.Brain(body)
            if not brain or brain.key~=d.id then
                -- Do not let an identified NPC execute native zombie AI while
                -- its authority/identity is temporarily unavailable.
                S.HoldCarrier(body)
                return
            end
        end
        -- An outfit-ID collision alone cannot turn an unrelated zombie into
        -- an NPC. RecoverAt performs the existing unambiguous post adoption.
        if brain and not serviceKey then brain=nil end
        if not brain then S.RecoverAt(body);brain=N.Brain(body);serviceKey=carrierKey(body) end
        if brain and serviceKey==brain.key and S.db.entries[brain.key] then
            local d=S.db.entries[brain.key]
            d.carrierGeneration=d.carrierGeneration or 1
            md.MewrenNPC={id=brain.key,engine="bandits-42.21",generation=d.carrierGeneration}
            if S.ApplyDefinition(d,brain) then TransmitMCBanditCluster(brain.id) end
            FixedPost.Apply(body,brain)
        end
    end
end
function S.OnLoadSquare(square)
    -- The engine already notifies us about loaded squares. Ignore everything
    -- except exact saved service posts, instead of sweeping their contents.
    S.Init()
    if not S.reservedPosts then S.IndexPosts() end
    local rows=S.reservedPosts[postKey(square:getX(),square:getY(),square:getZ())]
    if not rows then return end
    for _,d in ipairs(rows) do
        if S.db.entries[d.id]==d then S.pendingPostLoads[d.id]=getTimestampMs()+8000 end
    end
    local moving=square.getMovingObjects and square:getMovingObjects()
    if moving then for i=moving:size()-1,0,-1 do S.Cleanup(moving:get(i)) end end
end
Events.OnClientCommand.Add(S.Command)
Events.OnTick.Add(S.Tick)
Events.OnZombieUpdate.Add(S.Cleanup)
if Events.OnZombieCreate then Events.OnZombieCreate.Add(S.Cleanup) end
Events.LoadGridsquare.Add(S.OnLoadSquare)
return S
