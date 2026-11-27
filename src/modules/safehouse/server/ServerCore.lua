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
H.byId={};H.byName={};H.relations={};H.watchers=setmetatable({},{__mode='k'})
local sessions=setmetatable({},{__mode='k'})
H._sessions=sessions
local function now() return getTimestampMs() end
local function db()
    if not H.db then H.db=Store.load('safehouses',{version=1,houses={},primary={},invites={},deaths={},nextInvite=1,nextHouse=1,revision=0}) end
    assert(H.db.version==1,'unsupported safehouse data version')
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
local function sameStringList(a,b)
    a=a or {};b=b or {}
    if #a~=#b then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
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
    H.SendToPlayer(p,'Message',{key=key,params=params or {},opToken=H.transactionToken})
    if refresh then Market.SendPlayerState(p) end
end
function H.Meta(h)
    local d=db();local id=H.Id(h);local m=d.houses[id]
    if type(m)~='table' or m.allowEnter==nil then
        local o=getServerOptions()
        local prev=type(m)=='table' and m or {}
        m={allowEnter=o:getBoolean('SafehouseAllowTrepass'),allowLoot=o:getBoolean('SafehouseAllowLoot'),membersInvite=false,allowRespawn=o:getBoolean('SafehouseAllowRespawn')}
        if prev.purchasedAt then m.purchasedAt=prev.purchasedAt end
        if prev.purchaseKey then m.purchaseKey=prev.purchaseKey end
        if prev.renewedAt then m.renewedAt=prev.renewedAt end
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
function H.SyncMetaSnapshot(h)
    if not h then return nil end
    local m=H.Meta(h)
    local members,owner=memberRoster(h)
    m.lastOwner=owner
    m.lastTitle=tostring(h:getTitle() or '')
    m.lastMembers=members
    local lv=tonumber(h:getLastVisited()) or 0
    if lv>0 then m.lastVisited=lv end
    return m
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
        for invId,r in pairs(d.invites) do
            if r.house==id then d.invites[invId]=nil end
        end
    end
end
function H.CleanupRemovedHouse(id,h,reason,actor,source)
    local d=db();local m=d.houses[id]
    local snapshotBounds=m and m.bounds or nil
    local snapshotOwner=m and m.lastOwner or nil
    local snapshotTitle=m and m.lastTitle or nil
    if h then
        H.RemoveChat(h)
        H.ids[h]=nil
    end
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
    H.relations[id]=nil;H.byId[id]=nil
    if m then
        m.deleted=true
        m.deletedAt=now()
        m.deleteReason=reason or 'unknown'
    end
    for key,pid in pairs(d.primary) do
        if pid==id then d.primary[key]=nil end
    end
    for invId,r in pairs(d.invites) do
        if r.house==id then d.invites[invId]=nil end
    end
    if S.engine() then SafeHouse.whRemovePolicy(id) end
    Audit.safehouse('DELETE',{
        houseId=id,house=h,title=snapshotTitle,bounds=snapshotBounds,owner=snapshotOwner,
        actor=actor or '-',source=source or 'system',reason=reason or 'unknown',
    })
end
function H.Index(h,removed)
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
    if removed then
        if db().houses[id] then db().houses[id].deleted=true end
        if S.engine() then SafeHouse.whRemovePolicy(id) end
        return
    end
    local members=memberRoster(h)
    H.relations[id]=members;H.byId[id]=h;H.idByBounds[boundsKey(h)]=id
    for _,name in ipairs(members) do H.byName[name]=H.byName[name] or {};H.byName[name][id]=h end
    H.ApplyPolicy(h)
    H.SyncMetaSnapshot(h)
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
    local name,key=H.Actor(p);if not key then error('invalid market identity') end
    db().primary[key]=H.Id(h);local m=H.Meta(h);local t=now()
    m.purchasedAt=t;m.purchaseKey=key;m.renewedAt=math.max(tonumber(h:getLastVisited()) or 0,t)
    H.Index(h);H.Save();H.Push(h,false,true)
end
function H.HouseChanged(h) H.Index(h);H.Meta(h);H.Save();H.Push(h) end
function H.RemoveChat(h)
    if ChatServer and ChatServer.getInstance and S.engine() and SafeHouse.whChatId(h:getId())>=0 then
        ChatServer.getInstance():removeSafehouseChat(h:getId())
    end
end
function H.Public(h,name)
    local m=H.Meta(h);local hours=removalHours()
    local last=h:getLastVisited();local expiry=hours>0 and last+hours*3600000 or 0
    return {id=H.Id(h),name=h:getTitle(),owner=h:getOwner(),x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH(),area=h:getW()*h:getH(),
        role=h:getOwner()==name and 'owner' or H.IsMember(h,name) and 'member' or 'other',
        members=h:getPlayers():size()+(h:getPlayers():contains(h:getOwner()) and 0 or 1),created=h:getDatetimeCreated()>0 and h:getDatetimeCreated() or m.purchasedAt or 0,
        lastVisited=last,expires=expiry,expired=expiry>0 and now()>expiry,policy={protectAnimals=m.protectAnimals,allowEnter=m.allowEnter,allowLoot=m.allowLoot,membersInvite=m.membersInvite,allowRespawn=m.allowRespawn,
            memberBuild=m.memberBuild,memberUse=m.memberUse,memberMove=m.memberMove,memberFarm=m.memberFarm},
        relocationAvailable=h:getOwner()==name}
end
-- Reconcile WinterHome state from the authoritative native SafeHouse list.
-- Detects external/admin creation, ownership transfer, membership/bounds/title edits,
-- and removal/expiry without relying on client-supplied data or per-tick scans.
function H.ReconcileNative(source)
    if not H.db then return false end
    source=source or 'reconcile'
    local seen={};local dirty=false;local list=SafeHouse.getSafehouseList();local t=now();local durationMs=removalDurationMs()
    for i=0,list:size()-1 do
        local h=list:get(i)
        local wasIndexed=H.ids[h]~=nil and H.byId[H.ids[h]]==h
        local id=H.Id(h);seen[id]=true
        local m=db().houses[id]
        local prevBounds=m and m.bounds
        local prevOwner=m and m.lastOwner
        local prevTitle=m and m.lastTitle
        local prevMembers=H.relations[id] or (m and m.lastMembers) or {}
        local newMembers,curOwner=memberRoster(h)
        local curTitle=tostring(h:getTitle() or '')
        local curBounds={x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH()}
        local boundsChanged=(not prevBounds) or prevBounds.x~=curBounds.x or prevBounds.y~=curBounds.y or prevBounds.w~=curBounds.w or prevBounds.h~=curBounds.h
        local ownerChanged=prevOwner~=nil and prevOwner~='' and prevOwner~=curOwner
        local titleChanged=prevTitle~=nil and prevTitle~=curTitle
        local membersChanged=not sameStringList(prevMembers,newMembers)
        if not wasIndexed and not H.byId[id] then
            dirty=true
            H.Index(h)
            H.SyncPrimaryForHouse(id,nil,curOwner)
            local meta=H.Meta(h)
            local lv=tonumber(h:getLastVisited()) or 0
            if lv>0 and lv>(tonumber(meta.renewedAt) or 0) then meta.renewedAt=lv end
            Audit.safehouse('CREATE',{houseId=id,house=h,actor=curOwner,source='native_or_admin',note=source})
        else
            if ownerChanged then
                dirty=true
                local prevLast=tonumber(h:getLastVisited()) or 0
                -- Renew on external/admin ownership transfer so inherited old timestamps cannot prematurely expire.
                if durationMs<=0 or t<=prevLast+durationMs then
                    h:setLastVisited(t)
                    H.Meta(h).renewedAt=t
                end
                H.SyncPrimaryForHouse(id,prevOwner,curOwner)
                Audit.safehouse('TRANSFER',{
                    houseId=id,house=h,oldOwner=prevOwner,newOwner=curOwner,actor='-',
                    source='native_or_admin',prevLastVisited=prevLast,newLastVisited=h:getLastVisited(),note=source,
                })
            end
            if membersChanged then
                dirty=true
                for _,member in ipairs(newMembers) do
                    if member~=curOwner and member~=prevOwner and not S.contains(prevMembers,member) then
                        Audit.safehouse('MEMBER_ADD',{houseId=id,house=h,target=member,actor='-',source='native_or_admin'})
                    end
                end
                for _,member in ipairs(prevMembers) do
                    if member~=curOwner and member~=prevOwner and not S.contains(newMembers,member) then
                        Audit.safehouse('MEMBER_REMOVE',{houseId=id,house=h,target=member,actor='-',source='native_or_admin'})
                    end
                end
            end
            if boundsChanged then
                dirty=true
                Audit.safehouse('RESIZE',{houseId=id,house=h,oldBounds=prevBounds,newBounds=curBounds,actor='-',source='native_or_admin'})
            end
            if titleChanged then
                dirty=true
                Audit.safehouse('RENAME',{houseId=id,house=h,oldTitle=prevTitle,newTitle=curTitle,actor='-',source='native_or_admin'})
            end
            -- Keep metadata renewedAt aligned when vanilla physical visits advance lastVisited.
            local nativeLast=tonumber(h:getLastVisited()) or 0
            local meta=H.Meta(h)
            if nativeLast>(tonumber(meta.renewedAt) or 0) then
                meta.renewedAt=nativeLast
                meta.lastVisited=nativeLast
            end
            if dirty or H.byId[id]~=h then
                H.Index(h)
            end
        end
    end
    local missing={}
    for id,h in pairs(H.byId) do
        if not seen[id] then missing[#missing+1]={id=id,h=h} end
    end
    for _,item in ipairs(missing) do
        dirty=true
        local m=db().houses[item.id]
        local lastKnown=math.max(tonumber(item.h and item.h:getLastVisited()) or 0,tonumber(m and m.lastVisited) or 0,tonumber(m and m.renewedAt) or 0)
        local reason=(durationMs>0 and lastKnown>0 and t>lastKnown+durationMs) and 'expired_inferred' or 'unknown_external_removal'
        H.CleanupRemovedHouse(item.id,item.h,reason,'-','native_reconcile_'..source)
    end
    if dirty then H.Save() end
    return dirty
end
H.RefreshNative=H.ReconcileNative
function H.FlushBeforeSave()
    if not H.live or not H.db then return end
    if not S.engine() then H.ReconcileNative('before_save') end
    local list=SafeHouse.getSafehouseList();local changed=false
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h then
            local m=H.Meta(h)
            local nativeLast=tonumber(h:getLastVisited()) or 0
            local renewed=tonumber(m.renewedAt) or 0
            if renewed>nativeLast then
                h:setLastVisited(renewed)
                m.lastVisited=renewed
            elseif nativeLast>renewed then
                m.renewedAt=nativeLast
                m.lastVisited=nativeLast
                changed=true
            end
        end
    end
    if changed then H.Save() end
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
function H.Push(h,removed,purchased)
    db().revision=db().revision+1
    local row=not removed and H.Public(h,'') or nil
    -- A single small public delta is required for protection rules, not a repeated full roster broadcast.
    local delta={id=H.Id(h),removed=removed==true,purchased=purchased==true,house=row,revision=db().revision}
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
function H.FindHouseAt(x,y)
    local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h and x>=h:getX() and x<h:getX()+h:getW() and y>=h:getY() and y<h:getY()+h:getH() then
            return h,H.Id(h)
        end
    end
    return nil,nil
end
function H.Login(p,source)
    if not H.live then return false end
    local name,key=H.Actor(p)
    if not name or p:isDead() or sessions[p] then return false end
    sessions[p]=true
    if not S.engine() then H.ReconcileNative('login') end
    local d=db();local changed=false
    -- Clear consumed death state once the character is alive in world, and record
    -- observed post-death spawn coordinates for diagnostics even without EnginePatch.
    local priorDeath=d.deaths[key]
    if priorDeath then
        local sx,sy,sz=math.floor(tonumber(p:getX()) or 0),math.floor(tonumber(p:getY()) or 0),math.floor(tonumber(p:getZ()) or 0)
        local _,inHouseId=H.FindHouseAt(sx,sy)
        Audit.respawn('RESPAWN_OBSERVED',{
            user=name,
            deathPos=tostring(priorDeath.x)..','..tostring(priorDeath.y)..','..tostring(priorDeath.z),
            finalPos=tostring(sx)..','..tostring(sy)..','..tostring(sz),
            inSafehouseId=inHouseId or '-',
            source=source or (S.engine() and 'engine_login' or 'lua_login'),
            engine=S.engine(),
        })
        d.deaths[key]=nil;changed=true
        if S.engine() and SafeHouse.whClearDeath then SafeHouse.whClearDeath(name) end
    end
    local t=now();local durationMs=removalDurationMs()
    local list=SafeHouse.getSafehouseList()
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h and (h:getOwner()==name or h:getPlayers():contains(name)) then
            local id=H.Id(h)
            if H.byId[id]~=h then H.Index(h) end
            local prevLast=tonumber(h:getLastVisited()) or 0
            -- Renew every valid safehouse belonging to this exact character username.
            -- Never revive a safehouse whose SafeHouseRemovalTime already elapsed.
            if durationMs<=0 or t<=prevLast+durationMs then
                h:setLastVisited(t)
                local m=H.Meta(h)
                m.renewedAt=t;m.lastVisited=t;changed=true
                if H.SyncChat then H.SyncChat(h) end
                Audit.safehouse('RENEW',{
                    houseId=id,house=h,actor=name,
                    source=source or (S.engine() and 'engine_login' or 'lua_login'),
                    role=h:getOwner()==name and 'owner' or 'member',
                    prevLastVisited=prevLast,newLastVisited=t,
                    expiresAt=durationMs>0 and (t+durationMs) or 0,
                })
            end
        end
    end
    if changed then H.Save() end
    H.Policies(p);H.Snapshot(p)
    return true
end
function H.CheckOnlineLogins(source)
    if not H.live then return end
    local players=T.players()
    if not players then return end
    for i=0,players:size()-1 do
        local p=players:get(i)
        if p and not sessions[p] and not p:isDead() then
            H.Login(p,source or 'online_check')
        end
    end
end
function H.Death(p)
    local name,key=H.Actor(p);if not name then return end
    local x,y,z=math.floor(p:getX()),math.floor(p:getY()),math.floor(p:getZ())
    if z< -32 or z>31 then return end
    db().deaths[key]={x=x,y=y,z=z,time=now()};H.Save()
    if S.engine() then SafeHouse.whSetDeath(name,x,y,z) end
    H.SendToPlayer(p,'Death',db().deaths[key])
    Audit.respawn('DEATH',{
        user=name,deathPos=x..','..y..','..z,source='OnCharacterDeath',engine=S.engine(),
    })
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
    if not H.roomTagsInitialized then
        H.roomTagsInitialized=true
        if H.ReloadRoomTags then H.ReloadRoomTags(true,"startup") end
    end
    S.ApplyConfig();local d=db()
    H.byId={};H.byName={};H.relations={};H.idByBounds={};H.ids=setmetatable({},{__mode='k'})
    H.RecoverRedrawJournal()
    for id,m in pairs(d.houses) do
        local b=m.bounds
        if b and not m.deleted then H.idByBounds[b.x..':'..b.y..':'..b.w..':'..b.h]=id end
    end
    if S.engine() then SafeHouse.whInit() end
    local list=SafeHouse.getSafehouseList();local seen={}
    for i=0,list:size()-1 do
        local h=list:get(i)
        if h then
            local id=H.Id(h);seen[id]=true
            H.Index(h)
            local m=H.Meta(h)
            local nativeLast=tonumber(h:getLastVisited()) or 0
            local renewed=tonumber(m.renewedAt) or 0
            if renewed>nativeLast then
                h:setLastVisited(renewed)
                m.lastVisited=renewed
            elseif nativeLast>renewed then
                m.renewedAt=nativeLast
                m.lastVisited=nativeLast
            end
        end
    end
    -- Clean zombie metadata rows whose native safehouses no longer exist on startup,
    -- so stale bounds can never collide with a future purchase at the same coordinates.
    local zombiesCleaned=0
    for id,m in pairs(d.houses) do
        if type(m)=='table' and not m.deleted and not seen[id] then
            zombiesCleaned=zombiesCleaned+1
            H.CleanupRemovedHouse(id,nil,'missing_on_startup','-','startup_reconcile')
        end
    end
    -- Clean stale primary mappings whose target house is gone or changed owner while offline.
    local prefix=Market.Const.PLAYER_KEY_PREFIX
    for key,pid in pairs(d.primary) do
        local h=H.byId[pid]
        local ownerName=(key:sub(1,#prefix)==prefix) and key:sub(#prefix+1) or nil
        if not h or (ownerName and h:getOwner()~=ownerName) then
            d.primary[key]=nil
        end
    end
    if S.engine() then
        for key,r in pairs(d.deaths) do
            if key:sub(1,#prefix)==prefix and type(r)=='table' and type(r.x)=='number' and type(r.y)=='number' and type(r.z)=='number' then
                SafeHouse.whSetDeath(key:sub(#prefix+1),r.x,r.y,r.z)
            end
        end
    end
    H.Save();H.live=true
    local o=getServerOptions and getServerOptions()
    Audit.safehouse('ENGINE_STATUS',{
        source='startup',
        engine=S.engine(),
        engineVersion=S.engineVersion(),
        removalHours=removalHours(),
        allowRespawn=o and o:getBoolean('SafehouseAllowRespawn') or false,
        respawnWithSelf=o and o:getBoolean('PlayerRespawnWithSelf') or false,
        houses=list:size(),
        zombiesCleaned=zombiesCleaned,
    })
    H.CheckOnlineLogins('startup_online')
end
return H
