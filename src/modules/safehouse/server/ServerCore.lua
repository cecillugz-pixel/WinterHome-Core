require 'MewrenTrading/server_runtime'
require 'MewrenTrading/economy_service'
local S=require 'MewrenSafehouse/Shared'
local Store=require 'WinterHome/WH_Store'
local T=require 'MewrenActivity/MAC_Transport'
local Market=YeseMarketServer
MewrenSafehouseServer=MewrenSafehouseServer or setmetatable({},{__index=Market})
local H=MewrenSafehouseServer
if rawget(H,'coreReady') then return H end
H.coreReady=true
H.byId={};H.byName={};H.relations={};H.watchers=setmetatable({},{__mode='k'})
local sessions=setmetatable({},{__mode='k'})
local function now() return getTimestampMs() end
local function db()
    if not H.db then H.db=Store.load('safehouses',{version=1,houses={},primary={},invites={},deaths={},nextInvite=1,nextHouse=1,revision=0}) end
    assert(H.db.version==1,'unsupported safehouse data version')
    return H.db
end
H.DB=db
H.ids=setmetatable({},{__mode='k'});H.idByBounds={}
local function boundsKey(h) return h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH() end
function H.Id(h)
    if H.ids[h] then return H.ids[h] end
    local d=db();local key=boundsKey(h);local id=H.idByBounds[key]
    if not id or not d.houses[id] or d.houses[id].deleted then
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
    H.SendToPlayer(p,'Message',{key=key,params=params or {}})
    if refresh then Market.SendPlayerState(p) end
end
function H.Meta(h)
    local d=db();local id=H.Id(h);local m=d.houses[id]
    if m.allowEnter==nil then
        local o=getServerOptions()
        m={allowEnter=o:getBoolean('SafehouseAllowTrepass'),allowLoot=o:getBoolean('SafehouseAllowLoot'),membersInvite=false,allowRespawn=o:getBoolean('SafehouseAllowRespawn')}
        d.houses[id]=m
    end
    if m.protectAnimals==nil then m.protectAnimals=true end
    -- Newly deployed permissions must not silently block existing r26 tenants.
    for _,field in ipairs({'memberBuild','memberUse','memberMove','memberFarm'}) do
        if m[field]==nil then m[field]=true end
    end
    m.bounds={x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH()};m.deleted=nil
    return m
end
function H.ApplyPolicy(h)
    if not S.engine() then return end
    local m=H.Meta(h)
    SafeHouse.whBind(H.Id(h),h:getX(),h:getY(),h:getW(),h:getH(),(m.allowEnter and 1 or 0)+(m.allowLoot and 2 or 0)+(m.allowRespawn and 4 or 0))
end
function H.Index(h,removed)
    local id=H.Id(h)
    local previous=db().houses[id] and db().houses[id].bounds
    if previous then H.idByBounds[previous.x..':'..previous.y..':'..previous.w..':'..previous.h]=nil end
    for _,name in ipairs(H.relations[id] or {}) do
        local bucket=H.byName[name]
        if bucket then
            bucket[id]=nil
            local empty=true;for _ in pairs(bucket) do empty=false;break end
            if empty then H.byName[name]=nil end
        end
    end
    H.relations[id]=nil;H.byId[id]=nil
    if removed then
        if db().houses[id] then db().houses[id].deleted=true end
        if S.engine() then SafeHouse.whRemovePolicy(id) end
        return
    end
    local members=S.list(h:getPlayers());local owner=tostring(h:getOwner())
    if not S.contains(members,owner) then members[#members+1]=owner end
    H.relations[id]=members;H.byId[id]=h;H.idByBounds[boundsKey(h)]=id
    for _,name in ipairs(members) do H.byName[name]=H.byName[name] or {};H.byName[name][id]=h end
    H.ApplyPolicy(h)
end
function H.IsMember(h,name) return h and (h:getOwner()==name or h:getPlayers():contains(name)) end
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
    -- Legacy multiple owners are never reassigned; purchase quota remains occupied.
    return only or native
end
function H.MarkPurchased(p,h)
    local _,key=H.Actor(p);if not key then error('invalid market identity') end
    db().primary[key]=H.Id(h);local m=H.Meta(h);m.purchasedAt=now();m.purchaseKey=key
    H.Index(h);H.Save();H.Push(h)
end
function H.HouseChanged(h) H.Index(h);H.Meta(h);H.Save();H.Push(h) end
function H.RemoveChat(h)
    if ChatServer and ChatServer.getInstance and S.engine() and SafeHouse.whChatId(h:getId())>=0 then
        ChatServer.getInstance():removeSafehouseChat(h:getId())
    end
end
function H.Public(h,name)
    local m=H.Meta(h);local hours=tonumber(getServerOptions():getOption('SafeHouseRemovalTime')) or 0
    local last=h:getLastVisited();local expiry=hours>0 and last+hours*3600000 or 0
    return {id=H.Id(h),name=h:getTitle(),owner=h:getOwner(),x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH(),area=h:getW()*h:getH(),
        role=h:getOwner()==name and 'owner' or H.IsMember(h,name) and 'member' or 'other',
        members=h:getPlayers():size()+(h:getPlayers():contains(h:getOwner()) and 0 or 1),created=h:getDatetimeCreated()>0 and h:getDatetimeCreated() or m.purchasedAt or 0,
        lastVisited=last,expires=expiry,expired=expiry>0 and now()>expiry,policy={protectAnimals=m.protectAnimals,allowEnter=m.allowEnter,allowLoot=m.allowLoot,membersInvite=m.membersInvite,allowRespawn=m.allowRespawn,
            memberBuild=m.memberBuild,memberUse=m.memberUse,memberMove=m.memberMove,memberFarm=m.memberFarm},
        relocationAvailable=h:getOwner()==name}
end
-- Without the optional bridge, native admin edits have no server Lua event.
-- Reconcile from the native authoritative list only on a requested snapshot,
-- never from a timer, frame hook, or client-supplied house data.
function H.RefreshNative()
    local seen={};local dirty=false;local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local h=list:get(i);local id=H.Id(h);seen[id]=true
        local b=db().houses[id] and db().houses[id].bounds
        if H.byId[id]~=h or not b or b.x~=h:getX() or b.y~=h:getY() or b.w~=h:getW() or b.h~=h:getH() then dirty=true end
        local names=S.list(h:getPlayers());if not S.contains(names,h:getOwner())then names[#names+1]=h:getOwner()end
        local old=H.relations[id] or {};if #old~=#names then dirty=true end
        for index,name in ipairs(names)do if old[index]~=name then dirty=true end end
        H.Index(h);H.Meta(h)
    end
    for id,h in pairs(H.byId)do if not seen[id]then H.Index(h,true);dirty=true end end
    if dirty then H.Save()end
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
    -- Embed only the owner's roster in State so a policy refresh cannot blank the member list.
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
    local row=H.Public(h,name);row.chatId=S.engine() and SafeHouse.whChatId(h:getId()) or -1;row.players=S.list(h:getPlayers());if not S.contains(row.players,h:getOwner()) then table.insert(row.players,1,h:getOwner()) end
    row.online={};local list=T.players();for i=0,list:size()-1 do row.online[list:get(i):getUsername()]=true end
    H.SendToPlayer(p,'Detail',row)
end
function H.Policies(p)
    local rows={};for id,h in pairs(H.byId) do rows[#rows+1]=H.Public(h,'') end
    H.SendToPlayer(p,'Policies',{houses=rows})
end
function H.Push(h,removed)
    db().revision=db().revision+1
    local row=not removed and H.Public(h,'') or nil
    -- A single small public delta is required for protection rules, not a repeated full roster broadcast.
    local delta={id=H.Id(h),removed=removed==true,house=row,revision=db().revision}
    if T.isLocal() then
        local players=T.players();for i=0,players:size()-1 do H.SendToPlayer(players:get(i),'Changed',delta)end
    else sendServerCommand(S.Protocol.Module,'Changed',delta)end
    for p,selected in pairs(H.watchers) do
        local name=H.Actor(p)
        if name and (not getPlayerFromUsername or getPlayerFromUsername(name)==p) then
            H.Snapshot(p)
            if not removed and selected==H.Id(h) and H.IsMember(h,name) then H.Detail(p,h) end
        else H.watchers[p]=nil end
    end
end
function H.Login(p)
    local name=H.Actor(p);if not name or sessions[p] then return end
    sessions[p]=true;local t=now();local changed=false
    for _,h in pairs(H.byName[name] or {}) do
        h:setLastVisited(t);H.Meta(h).renewedAt=t;changed=true
        if H.SyncChat then H.SyncChat(h) end
    end
    if changed then H.Save() end
    H.Policies(p);H.Snapshot(p)
end
function H.Death(p)
    local name,key=H.Actor(p);if not name then return end
    local x,y,z=math.floor(p:getX()),math.floor(p:getY()),math.floor(p:getZ())
    if z< -32 or z>31 then return end
    db().deaths[key]={x=x,y=y,z=z,time=now()};H.Save()
    if S.engine() then SafeHouse.whSetDeath(name,x,y,z) end
    H.SendToPlayer(p,'Death',db().deaths[key])
end
-- Recover/refund a debited relocation only when the previous plot is retained.
-- Persisted account before/after comparison prevents repeated refunds across boots.
-- Ambiguous wallet changes require manual review, never a guessed credit.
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
    if current==original then return true end -- payment never happened or already refunded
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

-- Recover interrupted native replacement before rebuilding the runtime indexes.
-- This is the source Journal.redrawn/Lifecycle.rebuild intent, adapted to the
-- original r26 single-house, real-owner save schema (no @MSH proxy registry).
function H.RecoverRedrawJournal()
    local d=db();local pending=d.redrawJournal
    if type(pending)~='table' then return end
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
                        if H.RestoreRelocationCredit(j) then pending[id]=nil end
                    end
                else
                    if H.RestoreRelocationCredit(j) then pending[id]=nil end
                end
                meta.bounds=j.old;meta.deleted=nil
            elseif new then
                local restored=fillNative(new,j.snapshot)
                -- Keep stable identity even if a setter fails; retry setup on next boot.
                meta.bounds=j.final;meta.deleted=nil
                if restored then pending[id]=nil end
            else
                local created=SafeHouse.addSafeHouse(j.old.x,j.old.y,j.old.w,j.old.h,owner)
                if created and fillNative(created,j.snapshot) then
                    meta.bounds=j.old;meta.deleted=nil
                    if H.RestoreRelocationCredit(j) then pending[id]=nil end
                else
                    print('[MewrenSafehouse][CRITICAL] cannot reconstruct redraw original native '..tostring(id))
                end
            end
        else
            print('[MewrenSafehouse][CRITICAL] malformed redraw recovery intent '..tostring(id))
        end
    end
end

function H.Init()
    S.ApplyConfig();db();H.byId={};H.byName={};H.relations={};H.idByBounds={};H.ids=setmetatable({},{__mode='k'})
    H.RecoverRedrawJournal()
    for id,m in pairs(db().houses) do
        local b=m.bounds
        if b and not m.deleted then H.idByBounds[b.x..':'..b.y..':'..b.w..':'..b.h]=id end
    end
    if S.engine() then SafeHouse.whInit() end
    local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local h=list:get(i);H.Index(h)
        local renewed=H.Meta(h).renewedAt
        if type(renewed)=='number' and renewed>h:getLastVisited() then h:setLastVisited(renewed) end
    end
    if S.engine() then
        local prefix=Market.Const.PLAYER_KEY_PREFIX
        for key,r in pairs(db().deaths) do
            if key:sub(1,#prefix)==prefix then SafeHouse.whSetDeath(key:sub(#prefix+1),r.x,r.y,r.z) end
        end
    end
    H.Save();H.live=true
    local players=T.players();for i=0,players:size()-1 do H.Login(players:get(i)) end
end
return H
