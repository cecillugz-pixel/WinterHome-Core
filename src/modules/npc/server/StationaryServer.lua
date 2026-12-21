if isClient() then return end
local N=require "MewrenBandit/API"
local Anchor=require "MewrenBandit/StationaryAnchor"
local Carrier=require "MewrenBandit/WorldCarrier"
local Poses=require "MewrenBandit/WorldPoses"
local Identity=require "MewrenBandit/SavedCarrier"
local Library=require "MewrenBandit/StoryLibrary"
N.Server=N.Server or {tickets={},nextTick=0}
local S=N.Server
local function postKey(x,y,z)return math.floor(x)..":"..math.floor(y)..":"..math.floor(z)end
local function pose(body)return {x=body:getX(),y=body:getY(),z=body:getZ()}end
local function send(player,cmd,data)
    data=data or {};data.epoch=S.epoch
    if isServer() then sendServerCommand(player,N.MODULE,cmd,data)
    elseif N.Client then N.Client.Receive(cmd,data,player) end
end
S.Send=send
function S.Init()
    if S.db then return end
    -- Preserve the complete existing service/story/appearance schema and IDs in flat ModStorage.
    local WH_Storage = require "Core/WH_Storage"
    local loaded, srcTag, err = WH_Storage.loadDomainTable("character", "npc_services", "MewrenBanditServices_v1", function()
        return { entries = {}, serial = 0, carriers = {}, worldRemovedPosts = {} }
    end)
    if err or type(loaded) ~= "table" then
        error("npc_services_load_failed: " .. tostring(err))
    end
    S.db = loaded
    if srcTag == "legacy_gmd" then
        WH_Storage.saveDomainTable("character", "npc_services", S.db)
    end
    if not S._saveHooked and Events and Events.OnSave then
        S._saveHooked = true
        Events.OnSave.Add(function()
            if S.db then WH_Storage.saveDomainTable("character", "npc_services", S.db) end
        end)
    end
    S.db.entries=S.db.entries or {};S.db.serial=S.db.serial or 0
    S.db.carriers=S.db.carriers or {}
    S.db.worldRemovedPosts=S.db.worldRemovedPosts or {};S.worldRetry={}
    S.anchors={};S.presentation={};S.retiredCarriers={};S.retiredLegacy={};S.retirementPosts={};S.epoch=getRandomUUID()
    S.snapshotTokens={};S.retireIDs={};S.legacyIDs={};S.mapCatalog=nil
    S.Library=Library;Library.Load()
    for id,record in pairs(S.db.carriers) do
        if record.owned==true and Identity.IsService(record.key) then
            S.retiredCarriers[id]=true
            local native=Identity.Normalize(id)
            if native~=0 then S.retireIDs[native]=record.key end
        end
    end
    for key,d in pairs(S.db.entries) do
        local p=d.position
        local ix,iy,iz=math.floor(p.x),math.floor(p.y),math.floor(p.z)
        local col=S.retirementPosts[ix];if not col then col={};S.retirementPosts[ix]=col end
        local lvl=col[iy];if not lvl then lvl={};col[iy]=lvl end
        local rows=lvl[iz];if not rows then rows={};lvl[iz]=rows end
        rows[key]=true
        if d.carrierIdentityVersion~=Identity.VERSION and d.carrierOutfitID then
            S.retiredLegacy[Identity.IDKey(d.carrierOutfitID)]=key
            local native=Identity.Normalize(d.carrierOutfitID)
            if native~=0 then S.legacyIDs[native]=key end
        end
    end
    require("MewrenBandit/CasinoStorySetup").BindExisting()
    print("[WinterHomeNPC] STATIONARY_SERVER_LOADED version="..N.VERSION
        .." carrier=world-mannequin nativeProtection=public-zone savedServices=preserved")
end
function S.EffectiveStory(d)
    if not d then return end
    if d.storyKey then return S.Library and S.Library.Get(d.storyKey) end
    return d.story
end
function S.Actor(id)
    local d=S.db and S.db.entries[id];if not d then return end
    local body=S.anchors[id]
    if not body or body.definition~=d then body=Anchor.New(d);S.anchors[id]=body end
    if body:getSquare() then return body end
end
function S.Body(id)
    local body=S.Actor(id)
    if body then return body,S.FindBrain(id) end
end
function S.IsLoaded(body)return body and body.stationaryAnchor and body:getSquare()~=nil or false end
function S.FindBrain(id)
    local d=S.db and S.db.entries[id];if not d then return end
    local b=S.presentation[id]
    if not b then
        b={id=id,key=id,fullname=N.Localize(d.name),serviceDefinitionRevision=d.lease,
            serviceAppearanceRevision=d.appearanceRevision or 0,servicePost=N.Copy(d.position),
            serviceDirection=Anchor.DirectionID(d),
            appearance=N.Copy(d.appearance),female=d.female==true,stationary=true}
        S.presentation[id]=b
    end
    return b
end
-- Only first migration/creation may allocate a missing carrier. Once a
-- definition is bound, a missing/duplicate marker never triggers a respawn.
function S.EnsureWorld(d)
    local object,status,square=Anchor.Find(d)
    if status=="unloaded" or status=="duplicate" then return nil,status end
    if not object and d.worldCarrierVersion==Anchor.VERSION then return nil,"missing" end
    if not Anchor.ValidDirection(d.direction) then
        Anchor.FixDirection(d,Anchor.DirectionID(d,object));S.presentation[d.id]=nil
    end
    if object and Anchor.Tag(object).revision==(d.appearanceRevision or 0)
        and (Anchor.Tag(object).pose or Poses.default)==Poses.Effective(d.pose)
        and Anchor.Tag(object).appearanceFormat==Anchor.APPEARANCE_FORMAT then
        d.worldCarrierVersion=Anchor.VERSION
        S.worldRetry[d.id]=nil
        -- Native rotate sends its own object-change packet only when direction differs.
        Carrier.ApplyDirection(d,object)
        return object
    end
    local now=getTimestampMs()
    if now<(S.worldRetry[d.id] or 0) then return nil,"pending" end
    local ok,result=pcall(Carrier.Place,d,square,object)
    if not ok then
        S.worldRetry[d.id]=now+N.Stationary.retryMS
        print("[WinterHomeNPC] WORLD_CARRIER_FAILED service="..d.id.." reason="..tostring(result))
        return nil,"error"
    end
    d.worldCarrierVersion=Anchor.VERSION;S.worldRetry[d.id]=nil
    print("[WinterHomeNPC] WORLD_CARRIER_PLACED service="..d.id)
    return result
end
function S.ApplyDefinition(d,brain)
    S.presentation[d.id]=nil;S.worldRetry[d.id]=nil
    S.EnsureWorld(d)
    return S.Actor(d.id)~=nil
end
function S.Spawn(d)
    S.presentation[d.id]=nil;S.EnsureWorld(d)
    return S.Actor(d.id)
end
-- Explicit admin relocation: both exact tiles must be loaded so no deferred
-- deletion or world scan is needed. Place before committing the definition.
function S.Move(d,position)
    local pos=N.Position(position)
    if not pos or pos.x~=math.floor(pos.x) or pos.y~=math.floor(pos.y) then return false,"move_invalid_position" end
    local old=d.position
    if postKey(old.x,old.y,old.z)==postKey(pos.x,pos.y,pos.z) then return true,nil,false end
    pos.x=pos.x+.5;pos.y=pos.y+.5
    local previous,oldStatus=Anchor.Find(d)
    if oldStatus=="unloaded" then return false,"move_load_both" end
    if oldStatus=="duplicate" then return false,"move_conflict" end
    local candidate={}
    for k,v in pairs(d) do candidate[k]=v end
    candidate.position=pos
    -- Keep the original facing even for an unmigrated legacy definition.
    local direction=Anchor.DirectionID(d,previous)
    candidate.direction=direction
    local target,targetStatus,square=Anchor.Find(candidate)
    if targetStatus=="unloaded" then return false,"move_load_both" end
    if target or targetStatus=="duplicate" then return false,"move_conflict" end
    local ok,object=pcall(Carrier.Place,candidate,square,previous)
    if not ok or not object then
        print("[WinterHomeNPC] WORLD_CARRIER_MOVE_FAILED service="..d.id.." reason="..tostring(object))
        return false,"service_error"
    end
    d.position=pos;Anchor.FixDirection(d,direction);d.lease=d.lease+1
    d.worldCarrierVersion=Anchor.VERSION
    S.anchors[d.id]=nil;S.presentation[d.id]=nil;S.worldRetry[d.id]=nil
    S.InvalidateMapMarkers()
    return true,nil,true
end
-- Map locations are saved service definitions, independent of loaded carriers.
-- Cache the compact public catalog until an administrator changes it.
function S.InvalidateMapMarkers() S.mapCatalog=nil end
function S.MapCatalog()
    if S.mapCatalog then return S.mapCatalog end
    local rows={}
    for id,d in pairs(S.db.entries) do
        local p=d.position
        if type(id)=="string" and type(d.name)=="string" and type(p)=="table"
            and type(p.x)=="number" and type(p.y)=="number" and type(p.z)=="number" then
            rows[#rows+1]={id=id,name=d.name,position={x=p.x,y=p.y,z=p.z}}
        end
    end
    table.sort(rows,function(a,b)return a.id<b.id end)
    local tokens={}
    for _,row in ipairs(rows) do
        local p=row.position
        tokens[#tokens+1]=#row.id..":"..row.id..#row.name..":"..row.name..":"..p.x..":"..p.y..":"..p.z
    end
    S.mapCatalog={rows=rows,token=table.concat(tokens,"\n")}
    return S.mapCatalog
end
function S.Snapshot(player,force)
    S.Init();local rows,tokens={},{}
    for id,d in pairs(S.db.entries) do
        local body=S.Body(id)
        if (body or N.Admin(player)) and N.Near(player,d.position,N.Config.interestRadius) then
            local actions={}
            for _,a in ipairs(d.actions or {}) do
                if require("MewrenBandit/CasinoStoryAccess").visible(player,d,a.id) then
                    actions[#actions+1]={id=a.id,label=a.label,ready=body~=nil and N.Services[a.service]~=nil}
                end
            end
            rows[#rows+1]={d=d,body=body,actions=actions}
            local fields={id,tostring(d.lease),tostring(d.name),tostring(d.appearanceRevision or 0),
                Anchor.DirectionID(d),tostring(body~=nil),tostring(d.female),
                tostring(d.position.x),tostring(d.position.y),tostring(d.position.z)}
            for _,a in ipairs(actions) do fields[#fields+1]=a.id..":"..tostring(a.ready)..":"..tostring(a.label) end
            tokens[#tokens+1]=table.concat(fields,"|")
        end
    end
    table.sort(tokens);local token=table.concat(tokens,"\n")
    local playerID=isServer() and player:getOnlineID() or player:getPlayerNum()
    local username=player:getUsername();local previous=S.snapshotTokens[playerID]
    local map=S.MapCatalog()
    local mapChanged=force or not previous or previous.username~=username or previous.mapToken~=map.token
    if not mapChanged and previous.token==token then return end
    -- Numeric online IDs bound the cache; no long-lived player userdata keys.
    S.snapshotTokens[playerID]={username=username,token=token,mapToken=map.token}
    local entries={}
    for _,row in ipairs(rows) do
        local d=row.d
        entries[#entries+1]={id=d.id,name=d.name,position=N.Copy(d.position),lease=d.lease,
            actions=row.actions,appearance=N.Copy(d.appearance),female=d.female==true,
            appearanceRevision=d.appearanceRevision or 0,pose=d.pose or Poses.default,direction=Anchor.DirectionID(d),
            logicalReady=row.body~=nil,brain=S.FindBrain(d.id)}
    end
    table.sort(entries,function(a,b)return a.id<b.id end)
    local payload={entries=entries,renderProtocol=N.Stationary.protocol,
        retiredCarriers=S.retiredCarriers,retiredLegacy=S.retiredLegacy}
    if mapChanged then payload.mapMarkers=map.rows end
    send(player,"snapshot",payload)
end
local function revoke(id)
    for token,g in pairs(S.tickets) do if g.id==id then S.tickets[token]=nil end end
end
local function remove(id)
    local d=S.db.entries[id]
    if d then
        S.db.worldRemovedPosts[id]=N.Copy(d.position)
        local object,status=Anchor.Find(d)
        if object then
            local ok,removed=pcall(Carrier.Remove,object)
            if ok and removed then S.db.worldRemovedPosts[id]=nil end
        elseif status=="missing" then S.db.worldRemovedPosts[id]=nil end
    end
    S.db.removedServices=S.db.removedServices or {};S.db.removedServices[id]=true
    S.db.entries[id]=nil;S.anchors[id]=nil;S.presentation[id]=nil;S.worldRetry[id]=nil;revoke(id)
    if d then S.InvalidateMapMarkers() end
    if S.Story then S.Story.Invalidate(id) end
end
S.Remove=remove

-- Service authorization resolves the exact native carrier, not an assumed tile.
function S.Authorize(player,id,action,token)
    S.Init()
    local d=S.db.entries[id];local g=type(token)=="string" and S.tickets[token]
    if not d or not g or g.id~=id or g.action~=action or g.user~=player:getUsername()
        or g.online~=player:getOnlineID() or g.lease~=d.lease or getTimestampMs()>g.expires then return nil end
    local body=S.Body(id)
    if not body or not N.Near(player,pose(body),N.Config.interactRadius) then return nil end
    for _,a in ipairs(d.actions) do if a.id==action and require("MewrenBandit/CasinoStoryAccess").allowed(player,d,action) then return {npc=d,action=a,body=body} end end
end

local Story=require "MewrenBandit/StoryServer"
S.Story=Story
-- Keep the legacy fourth argument slot for callers; interaction never rotates NPCs.
function S.OpenService(player,id,action,_face,lease,request,session)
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
    if command=="sync" then S.Snapshot(player,true);return end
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
        if Story.Open(player,d,args.request) then return end
        send(player,"dialogue",{id=d.id,name=d.name,lease=d.lease,dialogue=d.dialogue or P.DefaultText(),portrait=d.portrait or P.default,actions=actions,request=args.request})
        return
    end
    if command=="open" then
        local ok,why=S.OpenService(player,args.id,args.action,nil,args.lease,args.request)
        if not ok then send(player,"result",{reason=why}) end
        return
    end
    if command~="admin" then return end
    if not N.Admin(player) then send(player,"result",{reason="admin_required"});return end
    return require("MewrenBandit/AdminServer").Command(player,args)
end


function S.Tick()
    local now=getTimestampMs();if now<S.nextTick then return end
    S.nextTick=now+1000;S.Init();Story.Tick()
    if not S.oldPostsChecked then
        S.oldPostsChecked=true
        -- One startup check of saved posts handles props loaded before Lua's
        -- LoadGridsquare notification. No surrounding squares/world lists.
        for id in pairs(S.db.entries) do
            local square=Anchor.Square(S.db.entries[id].position)
            if square then S.RetirePost(square) end
        end
    end
    for token,g in pairs(S.tickets) do if g.expires<now then S.tickets[token]=nil end end
    if now<(S.nextSnapshots or 0) then return end
    S.nextSnapshots=now+5000
    -- Existing bounded NPC list only; no map or character sweep.
    for id,pos in pairs(S.db.worldRemovedPosts) do
        local object,status=Anchor.Find({id=id,position=pos})
        if object then
            local ok,removed=pcall(Carrier.Remove,object)
            if ok and removed then S.db.worldRemovedPosts[id]=nil end
        elseif status=="missing" then S.db.worldRemovedPosts[id]=nil end
    end
    for _,d in pairs(S.db.entries) do S.EnsureWorld(d) end
    if isServer() then
        local players=getOnlinePlayers()
        for i=0,players:size()-1 do S.Snapshot(players:get(i)) end
    else
        for i=0,getNumActivePlayers()-1 do local p=getSpecificPlayer(i);if p then S.Snapshot(p) end end
    end
end
-- Historical NPCs also used a tagged mannequin. Preserve that migration using
-- only saved post load events and an exact service tag; never sweep map props.
function S.RetirePost(square)
    if not square then return end
    if not S.db then S.Init() end
    local col=S.retirementPosts[square:getX()]
    if not col then return end
    local lvl=col[square:getY()]
    if not lvl then return end
    local rows=lvl[square:getZ()]
    if not rows then return end
    local objects=square:getObjects()
    for i=objects:size()-1,0,-1 do
        local object=objects:get(i)
        if instanceof(object,"IsoMannequin") and (not object.hasModData or object:hasModData()) then
            local md=object:getModData();local tag=md and md.MewrenNPC
            if type(tag)=="table" and Identity.IsService(tag.id) and rows[tag.id]
                and tag.engine~="bandits-42.21" then
                square:transmitRemoveItemFromSquare(object)
                print("[WinterHomeNPC] LEGACY_PROP_RETIRED service="..tag.id)
            end
        end
    end
end
-- One-time migration through the engine's per-object notification, never a scan.
-- Only the dedicated persisted registry or an exact tagged legacy identity proves
-- ownership. A coordinate, outfit name, skin or stale generic brain does not.
function S.RetireLegacy(body)
    if not body or not instanceof(body,"IsoZombie") or not body:getSquare() then return end
    S.Init()
    local id=Identity.GetID(body)
    if id==0 then return end
    -- Only saved NPC identity maps are retained. Ordinary zombies allocate no
    -- cache rows, ModData markers or ownership records on their update event.
    local dedicated=S.retireIDs[id]
    local legacyKey=S.legacyIDs[id]
    if not dedicated and not legacyKey then return end
    local tag=Identity.Tag(body)
    local legacy=tag and tag.id==legacyKey
    if not dedicated and not legacy then return end
    body:getEmitter():stopAll();body:removeFromWorld();body:removeFromSquare()
    print("[WinterHomeNPC] LEGACY_CARRIER_RETIRED id="..tostring(id)
        .." service="..tostring(tag and tag.id or dedicated))
end
Events.OnClientCommand.Add(S.Command)
local okRt, rt = pcall(require, "Core/WH_Runtime")
if okRt and type(rt) == "table" and type(rt.registerTask) == "function" then
    if type(rt.onStartupRetry) == "function" then
        rt.onStartupRetry(function() return rt.registerTask("mewren_bandit_npc", 1000, S.Tick) end)
    else
        rt.registerTask("mewren_bandit_npc", 1000, S.Tick)
    end
else
    Events.OnTick.Add(S.Tick)
end
return S
