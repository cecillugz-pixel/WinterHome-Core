require 'MewrenTrading/server_runtime'
require 'MewrenTrading/economy_service'
local S=require 'MewrenSafehouse/Shared'
local Store=require 'WinterHome/WH_Store'
local T=require 'MewrenActivity/MAC_Transport'
local Audit=require 'MewrenSafehouse/Audit'
local Market=YeseMarketServer
MewrenSafehouseServer=MewrenSafehouseServer or setmetatable({},{__index=Market})
local H=MewrenSafehouseServer
if rawget(H,'coreReady') then return H end
H.coreReady=true
H.Audit=Audit
H.byId={};H.byName={};H.relations={};H.lastState={};H.watchers=setmetatable({},{__mode='k'})
local sessions=setmetatable({},{__mode='k'})
H._sessions=sessions
local function now() return getTimestampMs() end
local function db()
    if not H.db then H.db=Store.load('safehouses',{version=1,houses={},primary={},invites={},nextInvite=1,nextHouse=1,revision=0}) end
    assert(H.db.version==1,'unsupported safehouse data version')
    H.db.houses=H.db.houses or {};H.db.primary=H.db.primary or {};H.db.invites=H.db.invites or {}
    return H.db
end
H.DB=db
H.ids=setmetatable({},{__mode='k'});H.idByBounds={}
local function boundsKey(h) return h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH() end
local function removalHours()
    local o=getServerOptions and getServerOptions()
    return o and (tonumber(o:getOption('SafeHouseRemovalTime')) or 0) or 0
end
local function removalDurationMs()
    local hours=removalHours()
    return hours>0 and (hours*3600000) or 0
end
local function isTableEmpty(t)
    if type(t)~='table' then return true end
    for _ in pairs(t) do return false end
    return true
end
local function memberRoster(h)
    local members=S.list(h:getPlayers())
    local owner=tostring(h:getOwner() or '')
    if owner~='' and not S.contains(members,owner) then members[#members+1]=owner end
    return members,owner
end
-- Read-only ID lookup that never allocates a new ID or mutates db().houses.
function H.LookupId(h)
    if not h then return nil end
    if H.ids[h] then return H.ids[h] end
    local id=H.idByBounds[boundsKey(h)]
    if id and H.db and H.db.houses[id] then return id end
    return nil
end
function H.Id(h)
    if H.ids[h] then return H.ids[h] end
    local d=db();local key=boundsKey(h);local id=H.idByBounds[key]
    if not id or not d.houses[id] then
        id='whsh_'..tostring(d.nextHouse or 1);d.nextHouse=(d.nextHouse or 1)+1
        d.houses[id]={};H.idByBounds[key]=id
    end
    H.ids[h]=id;return id
end
function H.Save() Store.save('safehouses',db()) end
function H.Actor(p)
    if not Market.IsPlayerObject(p) then return nil end
    local name,key=Market.PlayerName(p),Market.PlayerKey(p)
    if type(name)~='string' or name=='' or type(key)~='string' or key=='' then return nil end
    return name,key
end
function H.SendToPlayer(p,command,args)
    if p then T.reply(p,S.Protocol.Module,command,args or {}) end
end
function H.Reply(p,key,params,refresh)
    H.SendToPlayer(p,'Message',{key=key,params=params or {},opToken=H.transactionToken})
    if refresh then Market.SendPlayerState(p) end
end
function H.Meta(h)
    local d=db();local id=H.Id(h);local m=d.houses[id]
    if type(m)~='table' or m.allowEnter==nil then
        local o=getServerOptions()
        local prev=type(m)=='table' and m or {}
        local allowLoot=prev.allowLoot;if allowLoot==nil then allowLoot=o:getBoolean('SafehouseAllowLoot') end
        local allowRespawn=prev.allowRespawn;if allowRespawn==nil then allowRespawn=o:getBoolean('SafehouseAllowRespawn') end
        m={allowEnter=o:getBoolean('SafehouseAllowTrepass'),allowLoot=allowLoot,membersInvite=prev.membersInvite==true,allowRespawn=allowRespawn}
        if prev.purchasedAt then m.purchasedAt=prev.purchasedAt end
        if prev.purchaseKey then m.purchaseKey=prev.purchaseKey end
        d.houses[id]=m
    end
    for _,field in ipairs({'memberBuild','memberUse','memberMove','memberFarm'}) do
        if m[field]==nil then m[field]=true end
    end
    m.bounds={x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH()}
    return m
end
-- In-memory snapshot for audit diffs; never persisted to safehouses_*.json.
local function updateLastState(id,h)
    if not id or not h then return end
    local members,owner=memberRoster(h)
    H.lastState[id]={
        owner=owner,
        title=tostring(h:getTitle() or ''),
        members=members,
        bounds={x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH()},
    }
end
function H.ApplyPolicy(h)
    if not S.engine() then return end
    local m=H.Meta(h)
    SafeHouse.whBind(H.Id(h),h:getX(),h:getY(),h:getW(),h:getH(),(m.allowEnter and 1 or 0)+(m.allowLoot and 2 or 0)+(m.allowRespawn and 4 or 0))
end
function H.SyncPrimaryForHouse(id,oldOwner,newOwner)
    local d=db();local prefix=Market.Const.PLAYER_KEY_PREFIX
    if type(oldOwner)=='string' and oldOwner~='' and oldOwner~=newOwner then
        local oldKey=prefix..oldOwner
        if d.primary[oldKey]==id then d.primary[oldKey]=nil end
    end
    if type(newOwner)=='string' and newOwner~='' then
        local newKey=prefix..newOwner
        local cur=d.primary[newKey]
        if not cur or not H.byId[cur] or H.byId[cur]:getOwner()~=newOwner then
            d.primary[newKey]=id
        end
    end
    if oldOwner and newOwner and oldOwner~=newOwner then
        for invId,r in pairs(d.invites or {}) do
            if r.house==id then d.invites[invId]=nil end
        end
    end
end
-- Hard-delete removed/expired safehouse state (no tombstones); idempotent on duplicate events.
-- Sync vanilla ChatServer for custom safehouse operations that bypass native packet handlers.
-- Uses ONLY vanilla ChatServer API (no whChatId/whSelectChat/ChatManager hooks).
function H.SyncVanillaChat(h,removed)
    if T.isLocal() or not h then return end
    if SafeHouse and SafeHouse.whSyncVanillaChat then
        pcall(SafeHouse.whSyncVanillaChat,h,removed==true)
        return
    end
    if not ChatServer or not ChatServer.getInstance then return end
    if ChatServer.isInited and not ChatServer.isInited() then return end
    pcall(function()
        local server=ChatServer.getInstance()
        if not server then return end
        local hid=h:getId()
        if removed then
            if server.removeSafehouseChat then server:removeSafehouseChat(hid) end
        else
            if server.createSafehouseChat then pcall(function() server:createSafehouseChat(hid) end) end
            if server.syncSafehouseChatMembers then server:syncSafehouseChatMembers(hid,h:getOwner(),h:getPlayers()) end
        end
    end)
end
function H.CleanupRemovedHouse(id,h,reason,actor,source)
    if not id then return false end
    local d=db();local m=d.houses[id]
    local st=H.lastState[id]
    local existed=(m~=nil) or (H.byId[id]~=nil) or (H.relations[id]~=nil)
    if not existed then return false end
    local snapshotBounds=(st and st.bounds) or (m and m.bounds) or nil
    local snapshotOwner=(st and st.owner) or nil
    local snapshotTitle=(st and st.title) or nil
    if h then H.ids[h]=nil end
    if snapshotBounds then
        local bk=snapshotBounds.x..':'..snapshotBounds.y..':'..snapshotBounds.w..':'..snapshotBounds.h
        if H.idByBounds[bk]==id then H.idByBounds[bk]=nil end
    end
    if h then
        local bk=boundsKey(h)
        if H.idByBounds[bk]==id then H.idByBounds[bk]=nil end
    end
    for _,name in ipairs(H.relations[id] or {}) do
        local bucket=H.byName[name]
        if bucket then
            bucket[id]=nil
            if isTableEmpty(bucket) then H.byName[name]=nil end
        end
    end
    H.relations[id]=nil;H.byId[id]=nil;H.lastState[id]=nil
    d.houses[id]=nil
    for key,pid in pairs(d.primary or {}) do
        if pid==id then d.primary[key]=nil end
    end
    for invId,r in pairs(d.invites or {}) do
        if r.house==id then d.invites[invId]=nil end
    end
    if h then H.SyncVanillaChat(h,true) end
    if S.engine() then SafeHouse.whRemovePolicy(id) end
    Audit.safehouse('DELETE',{
        houseId=id,house=h,title=snapshotTitle,bounds=snapshotBounds,owner=snapshotOwner,
        actor=actor or '-',source=source or 'system',reason=reason or 'unknown',
    })
    return true
end
function H.Index(h,removed)
    if removed then
        local id=H.LookupId(h)
        if id then H.CleanupRemovedHouse(id,h,'removed','-','index') end
        return
    end
    local id=H.Id(h)
    local previous=db().houses[id] and db().houses[id].bounds
    if previous then
        local pbk=previous.x..':'..previous.y..':'..previous.w..':'..previous.h
        if H.idByBounds[pbk]==id then H.idByBounds[pbk]=nil end
    end
    for _,name in ipairs(H.relations[id] or {}) do
        local bucket=H.byName[name]
        if bucket then
            bucket[id]=nil
            if isTableEmpty(bucket) then H.byName[name]=nil end
        end
    end
    H.relations[id]=nil;H.byId[id]=nil
    local members=memberRoster(h)
    H.relations[id]=members;H.byId[id]=h;H.idByBounds[boundsKey(h)]=id
    for _,name in ipairs(members) do H.byName[name]=H.byName[name] or {};H.byName[name][id]=h end
    H.ApplyPolicy(h)
    updateLastState(id,h)
end
function H.IsMember(h,name) return h and (h:getOwner()==name or h:getPlayers():contains(name)) end
function H.IsExpired(h,t)
    if not h then return true end
    local durationMs=removalDurationMs()
    if durationMs<=0 then return false end
    local last=tonumber(h:getLastVisited()) or 0
    return (t or now())>last+durationMs
end
-- Read-only respawn eligibility query for KeepGear (Core owns safehouse policy, not respawn execution).
function H.CanRespawnInSafehouse(username,h)
    if type(username)~='string' or username=='' or not h then return false end
    local o=getServerOptions and getServerOptions()
    if o and not o:getBoolean('SafehouseAllowRespawn') then return false end
    if H.IsExpired(h) then return false end
    if not H.IsMember(h,username) then return false end
    if not h:isRespawnInSafehouse(username) then return false end
    if h:getOwner()==username then return true end
    local id=H.LookupId(h)
    local m=id and H.db and H.db.houses[id] or nil
    if m and m.allowRespawn==false then return false end
    return true
end
function H.GetRespawnEligibleSafehouses(username)
    local out={}
    if type(username)~='string' or username=='' then return out end
    for id,h in pairs(H.byName[username] or {}) do
        if H.CanRespawnInSafehouse(username,h) then
            out[#out+1]={
                id=id,house=h,title=h:getTitle(),owner=h:getOwner(),
                x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH(),
            }
        end
    end
    table.sort(out,function(a,b) return a.id<b.id end)
    return out
end
function H.OwnedHouse(p)
    local name,key=H.Actor(p);if not name then return nil end
    if H.targetId then
        local target=H.byId[H.targetId]
        if target and target:getOwner()==name and (not SafeHouse.getSafeHouse or SafeHouse.getSafeHouse(target:getX(),target:getY(),target:getW(),target:getH())==target) then return target end
        return nil
    end
    local native=SafeHouse.getSafehouseByOwner and SafeHouse.getSafehouseByOwner(name)
    if SafeHouse.getSafehouseByOwner and not native then return nil end
    local primary=db().primary[key];local only,count=nil,0
    for id,h in pairs(H.byName[name] or {}) do
        if h:getOwner()==name then
            if primary==id then return h end
            only=h;count=count+1
        end
    end
    return only or native
end
function H.MarkPurchased(p,h)
    local name,key=H.Actor(p);if not key then error('invalid market identity') end
    db().primary[key]=H.Id(h);local m=H.Meta(h);local t=now()
    m.purchasedAt=t;m.purchaseKey=key
    H.Index(h);H.Save()
end
function H.HouseChanged(h) H.Index(h);H.Meta(h);H.Save();H.Push(h) end
function H.Public(h,name)
    local m=H.Meta(h);local hours=removalHours()
    local last=h:getLastVisited();local expiry=hours>0 and last+hours*3600000 or 0
    return {id=H.Id(h),name=h:getTitle(),owner=h:getOwner(),x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH(),area=h:getW()*h:getH(),
        role=h:getOwner()==name and 'owner' or H.IsMember(h,name) and 'member' or 'other',
        members=h:getPlayers():size()+(h:getPlayers():contains(h:getOwner()) and 0 or 1),created=h:getDatetimeCreated()>0 and h:getDatetimeCreated() or m.purchasedAt or 0,
        lastVisited=last,expires=expiry,expired=expiry>0 and now()>expiry,policy={allowEnter=m.allowEnter,allowLoot=m.allowLoot,membersInvite=m.membersInvite,allowRespawn=m.allowRespawn,
            memberBuild=m.memberBuild,memberUse=m.memberUse,memberMove=m.memberMove,memberFarm=m.memberFarm},
        relocationAvailable=h:getOwner()==name}
end
function H.Snapshot(p)
    S.ApplyConfig()
    local name,key=H.Actor(p);if not name then return end
    local rows={};for _,h in pairs(H.byName[name] or {}) do rows[#rows+1]=H.Public(h,name) end
    table.sort(rows,function(a,b)return a.id<b.id end)
    local primary=db().primary[key]
    if not primary or not H.byId[primary] or H.byId[primary]:getOwner()~=name then
        local only,count=nil,0
        for _,r in ipairs(rows) do if r.role=='owner' then only=r.id;count=count+1 end end
        primary=count==1 and only or nil
    end
    local invites={}
    for _,v in pairs(db().invites) do
        if v.targetKey==key and H.byId[v.house] then
            local h=H.byId[v.house];local m=H.Meta(h)
            if not H.IsMember(h,name) and H.IsMember(h,v.inviter) and (h:getOwner()==v.inviter or m.membersInvite) then
                invites[#invites+1]={id=v.id,house=v.house,title=h:getTitle(),owner=h:getOwner(),inviter=v.inviter,created=v.created}
            end
        end
    end
    for _,row in ipairs(rows) do
        if row.id==primary and row.role=='owner' then
            local native=H.byId[primary]
            if native then
                row.selfRespawn=native:isRespawnInSafehouse(name)
                row.players=S.list(native:getPlayers())
                if not S.contains(row.players,native:getOwner()) then table.insert(row.players,1,native:getOwner()) end
            end
        end
    end
    H.SendToPlayer(p,'State',{houses=rows,primary=primary or '',invites=invites,serverTime=now(),revision=db().revision,config=S.copy(S.Config),engine=S.engine(),username=name,safehouseRespawnEnabled=getServerOptions():getBoolean('SafehouseAllowRespawn'),
        buildPolicyKey='BuildPolicy'})
end
function H.Detail(p,h)
    local name=H.Actor(p);if not name or not H.IsMember(h,name) then return end
    local row=H.Public(h,name);row.players=S.list(h:getPlayers());if not S.contains(row.players,h:getOwner()) then table.insert(row.players,1,h:getOwner()) end
    row.online={};local list=T.players();for i=0,list:size()-1 do row.online[list:get(i):getUsername()]=true end
    H.SendToPlayer(p,'Detail',row)
end
function H.Policies(p)
    local rows={};for id,h in pairs(H.byId) do rows[#rows+1]=H.Public(h,'') end
    H.SendToPlayer(p,'Policies',{houses=rows})
end
-- Never call H.Id(h) when removed==true; caller passes the captured id before CleanupRemovedHouse.
function H.Push(h,removed,purchased,explicitId)
    local id=explicitId
    if not id then if removed then id=H.LookupId(h) else id=H.Id(h) end end
    if not id then return end
    db().revision=(db().revision or 0)+1
    local row=not removed and H.Public(h,'') or nil
    local delta={id=id,removed=removed==true,purchased=purchased==true,house=row,revision=db().revision}
    if T.isLocal() then
        local players=T.players();for i=0,players:size()-1 do H.SendToPlayer(players:get(i),'Changed',delta)end
    else sendServerCommand(S.Protocol.Module,'Changed',delta)end
    for p,selected in pairs(H.watchers) do
        local name=H.Actor(p)
        if name and (not getPlayerFromUsername or getPlayerFromUsername(name)==p) then
            H.Snapshot(p)
            if not removed and selected==id and H.IsMember(h,name) then H.Detail(p,h) end
        else H.watchers[p]=nil end
    end
end
function H.FindHouseAt(x,y)
    local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h and x>=h:getX() and x<h:getX()+h:getW() and y>=h:getY() and y<h:getY()+h:getH() then
            return h,H.LookupId(h) or H.Id(h)
        end
    end
    return nil,nil
end
-- Login renewal: iterate ONLY H.byName[name], update native setLastVisited() for non-expired houses.
-- Zero safehouses_*.json saves, zero full safehouse scans, zero chat sync, zero renew audit spam.
function H.Login(p,source)
    if not H.live then return false end
    local name=H.Actor(p)
    if not name or p:isDead() or sessions[p] then return false end
    sessions[p]=true
    local t=now();local durationMs=removalDurationMs()
    for id,h in pairs(H.byName[name] or {}) do
        if h and (h:getOwner()==name or h:getPlayers():contains(name)) then
            local prevLast=tonumber(h:getLastVisited()) or 0
            if durationMs<=0 or t<=prevLast+durationMs then
                h:setLastVisited(t)
            end
        end
    end
    H.Policies(p);H.Snapshot(p)
    return true
end
function H.RestoreRelocationCredit(j)
    local cost=tonumber(j and j.cost) or 0
    if cost<=0 then return true end
    if type(j.payerKey)~='string' or type(j.walletBefore)~='number' or not Market.PlayerDataByKey then
        print('[MewrenSafehouse][CRITICAL] relocation credit lacks account identity/baseline')
        return false
    end
    local wallet=Market.PlayerDataByKey(j.payerKey)
    local current=wallet and tonumber(wallet.coins)
    if not current then return false end
    local original=j.walletBefore
    if current==original then return true end
    if current~=original-cost then
        print('[MewrenSafehouse][CRITICAL] relocation wallet mismatch, manual reconciliation required: '..tostring(j.payerKey))
        return false
    end
    wallet.coins=original
    if not Market.Transmit then
        wallet.coins=current
        print('[MewrenSafehouse][CRITICAL] market persistence unavailable for relocation refund')
        return false
    end
    local ok,err=pcall(Market.Transmit,j.payerKey)
    if not ok then
        wallet.coins=current
        print('[MewrenSafehouse][CRITICAL] failed to persist relocation refund: '..tostring(err))
        return false
    end
    return true
end

function H.RecoverRedrawJournal()
    local d=db();local pending=d.redrawJournal
    if type(pending)~='table' then return false end
    local changed=false
    local function findNative(b,owner)
        if type(b)~='table' then return nil end
        local list=SafeHouse.getSafehouseList()
        for i=0,list:size()-1 do
            local h=list:get(i)
            if h:getX()==b.x and h:getY()==b.y and h:getW()==b.w and h:getH()==b.h and h:getOwner()==owner then return h end
        end
    end
    local function absent(h)
        local list=SafeHouse.getSafehouseList()
        for i=0,list:size()-1 do if list:get(i)==h then return false end end
        return true
    end
    local function fillNative(h,snap)
        local ok,err=pcall(function()
            h:setTitle(snap.title)
            local members=h:getPlayers()
            for _,name in ipairs(snap.players or {}) do
                if name~=snap.owner and not members:contains(name) then h:addPlayer(name) end
            end
            local respawn=h:getPlayersRespawn()
            for _,name in ipairs(snap.playersRespawn or {}) do
                if not respawn:contains(name) then h:setRespawnInSafehouse(true,name) end
            end
            if h.setHitPoints and snap.hitPoints then h:setHitPoints(snap.hitPoints) end
            if h.setLastVisited and snap.lastVisited then h:setLastVisited(snap.lastVisited) end
            if h.setDatetimeCreated and snap.created then h:setDatetimeCreated(snap.created) end
        end)
        if not ok then print('[MewrenSafehouse][CRITICAL] redraw recovery native setup: '..tostring(err)) end
        return ok
    end
    for id,j in pairs(pending) do
        local meta=d.houses[id]
        if type(j)=='table' and type(j.snapshot)=='table' and type(meta)=='table' then
            local owner=j.snapshot.owner
            local old=findNative(j.old,owner)
            local new=findNative(j.final,owner)
            if old then
                if new and new~=old then
                    local ok=pcall(SafeHouse.removeSafeHouse,new)
                    if not ok or not absent(new) then
                        print('[MewrenSafehouse][CRITICAL] cannot remove abandoned redraw native '..tostring(id))
                    else
                        if H.RestoreRelocationCredit(j) then pending[id]=nil;changed=true end
                    end
                else
                    if H.RestoreRelocationCredit(j) then pending[id]=nil;changed=true end
                end
                meta.bounds=j.old;meta.deleted=nil;changed=true
            elseif new then
                local restored=fillNative(new,j.snapshot)
                meta.bounds=j.final;meta.deleted=nil;changed=true
                if restored then pending[id]=nil end
            else
                local created=SafeHouse.addSafeHouse(j.old.x,j.old.y,j.old.w,j.old.h,owner)
                if created and fillNative(created,j.snapshot) then
                    meta.bounds=j.old;meta.deleted=nil;changed=true
                    if H.RestoreRelocationCredit(j) then pending[id]=nil end
                else
                    print('[MewrenSafehouse][CRITICAL] cannot reconstruct redraw original native '..tostring(id))
                end
            end
        else
            print('[MewrenSafehouse][CRITICAL] malformed redraw recovery intent '..tostring(id))
        end
    end
    return changed
end

-- Safe one-time handoff of legacy Core deaths to KeepGear; deletes d.deaths only after confirmed handoff.
function H.HandoffLegacyDeaths()
    if not H.db or type(H.db.deaths)~='table' then return false end
    if isTableEmpty(H.db.deaths) then
        H.db.deaths=nil
        return true
    end
    local kg=WHKeepGearRespawn
    if type(kg)=='table' and type(kg.importLegacyDeaths)=='function' then
        local ok,imported=pcall(kg.importLegacyDeaths,H.db.deaths,Market.Const.PLAYER_KEY_PREFIX)
        if ok and imported==true then
            H.db.deaths=nil
            return true
        end
        print('[MewrenSafehouse][WARN] KeepGear legacy death import did not confirm; retaining legacy deaths until next boot')
        return false
    end
    print('[MewrenSafehouse][WARN] WHKeepGearRespawn unavailable during startup; retaining legacy deaths for handoff')
    return false
end

local LEGACY_HOUSE_FIELDS={'renewedAt','lastVisited','lastOwner','lastTitle','lastMembers','protectAnimals','deleted','deletedAt','deleteReason'}

function H.Init()
    if H.initialized then return end
    H.initialized=true
    if not H.roomTagsInitialized then
        H.roomTagsInitialized=true
        if H.ReloadRoomTags then H.ReloadRoomTags(true,'startup') end
    end
    if not T.isLocal() and not S.engine() then
        H.engineError=true
        print('[MewrenSafehouse][CRITICAL] Required WinterHomeSafehouseAgent is missing or incompatible; server-side safehouse protection is NOT active!')
    end
    S.ApplyConfig();local d=db()
    local dirty=false
    H.byId={};H.byName={};H.relations={};H.lastState={};H.idByBounds={};H.ids=setmetatable({},{__mode='k'})
    if H.RecoverRedrawJournal() then dirty=true end
    local protectedIds={}
    if type(d.redrawJournal)=='table' then
        for id in pairs(d.redrawJournal) do protectedIds[id]=true end
    end
    for id,m in pairs(d.houses) do
        if type(m)=='table' and m.bounds and not m.deleted then
            H.idByBounds[m.bounds.x..':'..m.bounds.y..':'..m.bounds.w..':'..m.bounds.h]=id
        end
    end
    if S.engine() then SafeHouse.whInit() end
    local list=SafeHouse.getSafehouseList();local seen={};local t=now();local durationMs=removalDurationMs()
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h then
            local existingId=H.LookupId(h)
            local id=H.Id(h);seen[id]=true
            if not existingId then dirty=true end
            local rawMeta=d.houses[id]
            local renewed=tonumber(type(rawMeta)=='table' and rawMeta.renewedAt) or 0
            local m=H.Meta(h)
            -- Crash-safe upgrade handoff: apply valid non-expired legacy renewedAt to native SafeHouse,
            -- but retain m.renewedAt until a subsequent boot observes nativeLast >= renewed from map_meta.bin.
            local nativeLast=tonumber(h:getLastVisited()) or 0
            local keepRenewed=false
            if renewed>nativeLast and (durationMs<=0 or t<=renewed+durationMs) then
                h:setLastVisited(renewed)
                m.renewedAt=renewed
                keepRenewed=true
            end
            for _,field in ipairs(LEGACY_HOUSE_FIELDS) do
                if not (keepRenewed and field=='renewedAt') and m[field]~=nil then
                    m[field]=nil;dirty=true
                end
            end
            H.Index(h)
        end
    end
    -- Hard-delete tombstones and orphan metadata rows whose native safehouses no longer exist,
    -- while preserving any entry still referenced by an unrecovered redrawJournal.
    local orphansCleaned=0
    local toClean={}
    for id,m in pairs(d.houses) do
        if not seen[id] and not protectedIds[id] then
            toClean[#toClean+1]=id
        end
    end
    for _,id in ipairs(toClean) do
        orphansCleaned=orphansCleaned+1
        dirty=true
        local m=d.houses[id]
        local wasTombstone=type(m)=='table' and m.deleted==true
        H.CleanupRemovedHouse(id,nil,wasTombstone and 'legacy_tombstone_purge' or 'missing_on_startup','-','startup_reconcile')
    end
    -- Clean stale primary mappings whose target house is gone or changed owner while offline.
    local prefix=Market.Const.PLAYER_KEY_PREFIX
    for key,pid in pairs(d.primary or {}) do
        local h=H.byId[pid]
        local ownerName=(key:sub(1,#prefix)==prefix) and key:sub(#prefix+1) or nil
        if not h or (ownerName and h:getOwner()~=ownerName) then
            d.primary[key]=nil;dirty=true
        end
    end
    -- Clean orphan invites whose target house no longer exists.
    for invId,r in pairs(d.invites) do
        if not r or not H.byId[r.house] then
            d.invites[invId]=nil;dirty=true
        end
    end
    -- Handoff legacy deaths to KeepGear (only removes d.deaths once confirmed).
    if H.HandoffLegacyDeaths() then dirty=true end
    if dirty then H.Save() end
    H.live=true
    local o=getServerOptions and getServerOptions()
    Audit.safehouse('ENGINE_STATUS',{
        source='startup',
        engine=S.engine(),
        engineVersion=S.engineVersion(),
        removalHours=removalHours(),
        allowRespawn=o and o:getBoolean('SafehouseAllowRespawn') or false,
        houses=list:size(),
        zombiesCleaned=orphansCleaned,
    })
    -- Single startup pass for any players already connected before H.Init() ran (no periodic polling).
    local players=T.players()
    if players then
        for i=0,players:size()-1 do
            local p=players:get(i)
            if p and not sessions[p] and not p:isDead() then
                H.Login(p,'startup_online')
            end
        end
    end
end
return H
