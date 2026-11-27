if isClient() then return end
local S=require 'MewrenSafehouse/Shared'
local T=require 'MewrenActivity/MAC_Transport'
local H=require 'MewrenSafehouse/ServerCore'
local Audit=H.Audit
require 'MewrenSafehouse/Transactions'
require 'MewrenSafehouse/AnimalProtection'
require 'MewrenSafehouse/AnimalActions'
require 'MewrenSafehouse/Permissions'
local Market=YeseMarketServer
if rawget(H,'routerReady') then return end
H.routerReady=true
local recent={};local rate={};local stateLogged=setmetatable({},{__mode='k'})
local function denied() error('Denied',0) end
local function requireOwner(p,h)
    local name=H.Actor(p);if not name or not h or h:getOwner()~=name then denied() end
    return name
end
local function removeInvite(id) H.DB().invites[id]=nil end
local function sync(h)
    SafeHouse.updateSafehousePlayersConnected()
    if not H.SyncHouse(h) then error('SyncFailed',0) end
    H.SyncChat(h);H.Index(h);H.ApplyPolicy(h);H.Save();H.Push(h)
end
local function active(h)
    if not h then denied() end
    local hours=tonumber(getServerOptions():getOption('SafeHouseRemovalTime')) or 0
    if hours>0 and getTimestampMs()>h:getLastVisited()+hours*3600000 then denied() end
end
local handlers={}
local policySent=setmetatable({},{__mode='k'})
handlers.State=function(p)
    if not S.engine() then H.ReconcileNative('state') end
    H.watchers[p]=true;H.Snapshot(p)
    if not policySent[p] then H.Policies(p);policySent[p]=true end
end
handlers.Close=function(p) H.watchers[p]=nil end
local nativeResyncRate=setmetatable({},{__mode='k'})
handlers.ResyncNative=function(p,a,h)
    if not H.live or T.isLocal() or not h then return end
    -- The native packet already goes to every online client. Only resend the
    -- indexed, server-owned object to the requesting authenticated connection.
    local t=getTimestampMs()
    local r=nativeResyncRate[p]
    if not r or t-r.at>=2000 then r={at=t,count=0};nativeResyncRate[p]=r end
    if r.count>=4 then return end
    r.count=r.count+1
    if not H.SyncNativeHouse(h,p) then
        print('[MewrenSafehouse] native safehouse resend failed: '..H.Id(h))
    end
end
handlers.Detail=function(p,a,h) active(h);if not H.IsMember(h,H.Actor(p)) then denied() end;H.watchers[p]=H.Id(h);H.Detail(p,h) end
handlers.Invite=function(p,a,h)
    active(h);local name=H.Actor(p);local m=H.Meta(h)
    if not H.IsMember(h,name) or (h:getOwner()~=name and not m.membersInvite) then denied() end
    local target=S.name(a.target);if not target or target==name or H.IsMember(h,target) then denied() end
    local key=Market.Const.PLAYER_KEY_PREFIX..target
    if not Market.HasExistingPlayerAccount(key) then error('AccountMissing',0) end
    local d=H.DB()
    for _,r in pairs(d.invites) do if r.house==H.Id(h) and r.targetKey==key then H.Reply(p,'InvitePending');return end end
    local id=tostring(d.nextInvite);d.nextInvite=d.nextInvite+1
    d.invites[id]={id=id,house=H.Id(h),target=target,targetKey=key,inviter=name,created=getTimestampMs()}
    H.Save();H.Reply(p,'InviteSaved')
    local players=T.players();for i=0,players:size()-1 do local q=players:get(i);if q:getUsername()==target then H.Snapshot(q) end end
end
handlers.Accept=function(p,a)
    local name,key=H.Actor(p);local r=H.DB().invites[tostring(a.inviteId or '')]
    if not r or r.targetKey~=key or r.target~=name then denied() end
    local h=H.byId[r.house];active(h);local m=H.Meta(h)
    if not H.IsMember(h,r.inviter) or (h:getOwner()~=r.inviter and not m.membersInvite) then denied() end
    if H.IsMember(h,name) then removeInvite(r.id);H.Save();H.Snapshot(p);return end
    local prevLast=tonumber(h:getLastVisited()) or 0
    h:addPlayer(name);h:setRespawnInSafehouse(m.allowRespawn,name)
    removeInvite(r.id);local t=getTimestampMs();h:setLastVisited(t);m.renewedAt=t;m.lastVisited=t
    sync(h);H.Snapshot(p)
    Audit.safehouse('MEMBER_ADD',{
        houseId=H.Id(h),house=h,actor=name,target=name,source='invite_accept',
        prevLastVisited=prevLast,newLastVisited=t,note='inviter='..tostring(r.inviter),
    })
end
handlers.Decline=function(p,a)
    local _,key=H.Actor(p);local r=H.DB().invites[tostring(a.inviteId or '')]
    if not r or r.targetKey~=key then denied() end
    removeInvite(r.id);H.Save();H.Snapshot(p)
end
handlers.Remove=function(p,a,h)
    local actor=requireOwner(p,h);active(h);local target=S.name(a.target)
    if not target or target==h:getOwner() or not h:getPlayers():contains(target) then denied() end
    h:removePlayer(target);sync(h)
    Audit.safehouse('MEMBER_REMOVE',{houseId=H.Id(h),house=h,actor=actor,target=target,source='mod_ui'})
end
handlers.Leave=function(p,a,h)
    active(h);local name=H.Actor(p)
    if not name or h:getOwner()==name or not h:getPlayers():contains(name) then denied() end
    h:removePlayer(name);sync(h);H.Snapshot(p)
    Audit.safehouse('MEMBER_LEAVE',{houseId=H.Id(h),house=h,actor=name,target=name,source='mod_ui'})
end
handlers.Policy=function(p,a,h)
    local actor=requireOwner(p,h);active(h)
    -- Same mutation-boundary validation as VCM.updateSpecifyVehicleUserPermission.
    if not S.isPermissionField(a.field) or type(a.value)~='boolean' then denied() end
    local m=H.Meta(h);local prev=m[a.field]
    m[a.field]=a.value;sync(h)
    Audit.safehouse('POLICY',{houseId=H.Id(h),house=h,actor=actor,field=a.field,oldValue=prev,newValue=a.value,source='mod_ui'})
end
-- Native owner opt-in; no periodic scan, data is stored on the game's SafeHouse.
handlers.OwnerRespawn=function(p,a,h)
    local name=requireOwner(p,h);active(h)
    if type(a.value)~='boolean' then denied() end
    if not getServerOptions():getBoolean('SafehouseAllowRespawn') then error('SafehouseRespawnDisabled',0) end
    local previous=h:isRespawnInSafehouse(name)
    if previous~=a.value then
        h:setRespawnInSafehouse(a.value,name)
        if not H.SyncHouse(h) then
            h:setRespawnInSafehouse(previous,name)
            error('SyncFailed',0)
        end
        Audit.safehouse('RESPAWN_PREF',{houseId=H.Id(h),house=h,actor=name,target=name,oldValue=previous,newValue=a.value,source='mod_ui'})
    end
    H.Snapshot(p)
end
handlers.Rename=function(p,a,h)
    local actor=requireOwner(p,h);active(h);local title=S.name(a.title,60);if not title then denied() end
    local oldTitle=h:getTitle()
    h:setTitle(title);sync(h)
    Audit.safehouse('RENAME',{houseId=H.Id(h),house=h,actor=actor,oldTitle=oldTitle,newTitle=title,source='mod_ui'})
end
handlers.Transfer=function(p,a,h)
    local old=requireOwner(p,h);active(h);local target=S.name(a.target)
    if a.confirm~=true or not target or target==old or not h:getPlayers():contains(target) then denied() end
    if SafeHouse.getSafehouseByOwner and SafeHouse.getSafehouseByOwner(target) then error('TransferRecipientOwned',0) end
    for _,other in pairs(H.byName[target] or {}) do if other:getOwner()==target then error('TransferRecipientOwned',0) end end
    local targetKey=Market.Const.PLAYER_KEY_PREFIX..target
    if not Market.HasExistingPlayerAccount(targetKey) then denied() end
    local id=H.Id(h);local prevLast=tonumber(h:getLastVisited()) or 0;local t=getTimestampMs()
    -- Native setOwner already removes target from players without stripping playersRespawn.
    h:setOwner(target);h:addPlayer(old)
    h:setLastVisited(t);local m=H.Meta(h);m.renewedAt=t;m.lastVisited=t
    H.SyncPrimaryForHouse(id,old,target)
    sync(h);H.Snapshot(p)
    Audit.safehouse('TRANSFER',{
        houseId=id,house=h,actor=old,oldOwner=old,newOwner=target,source='mod_ui',
        prevLastVisited=prevLast,newLastVisited=t,
    })
end
handlers.Delete=function(p,a,h)
    local actor=requireOwner(p,h);active(h);if a.confirm~=true then denied() end
    local id=H.Id(h)
    -- Use the native release notification; no replacement safehouse is created.
    H.RemoveChat(h)
    SafeHouse.removeSafeHouse(h)
    if not T.isLocal() and INetworkPacket and PacketTypes and PacketTypes.PacketType.SafehouseRelease then INetworkPacket.sendToAll(PacketTypes.PacketType.SafehouseRelease,h) end
    H.CleanupRemovedHouse(id,h,'owner_delete',actor,'mod_ui')
    H.Save();H.Push(h,true);H.Snapshot(p)
end
local transactions={PreviewSafehousePurchase=H.PreviewSafehousePurchase,BuySafehouse=H.BuySafehouse,ExpandSafehouse=H.ExpandSafehouse,RedrawSafehouse=H.RedrawSafehouse,ShrinkSafehouse=H.ShrinkSafehouse}
function H.Route(module,command,p,a)
    -- Configuration is server-local, not a safehouse asset transaction.
    -- Do not invoke H.Save, ownership checks or client-supplied paths/values.
    if module==S.Protocol.Module and command=="ReloadRoomTags" then
        if not p or not Market.IsPlayerObject(p) then return end
        if T.isLocal() or not Market.IsFullAdmin(p) then
            H.SendToPlayer(p,"RoomTagsReloadResult",{key="RoomTagsAdminOnly"})
            return
        end
        if not H.live then
            H.SendToPlayer(p,"RoomTagsReloadResult",{key="RoomTagsReloadFailed"})
            return
        end
        local ok,count=H.ReloadRoomTags(false,p:getUsername())
        H.SendToPlayer(p,"RoomTagsReloadResult",{
            key=ok and "RoomTagsReloaded" or "RoomTagsReloadFailed",
            count=ok and count or nil})
        return
    end
    -- Event-driven login renewal on any authenticated client command (O(1) weak-table check).
    if H.live and p and not H._sessions[p] and not (p.isDead and p:isDead()) then
        H.Login(p,'client_command')
    end
    if module~=S.Protocol.Module then return end
    local valid,name,key=pcall(H.Actor,p)
    if not valid or not name then
        print('[MewrenSafehouse] market identity unavailable: '..tostring(valid and 'unresolved' or name))
        H.Reply(p,'IdentityUnavailable');return
    end
    if p:isDead() then return end
    if command=='State' and not stateLogged[p] then stateLogged[p]=true;print('[MewrenSafehouse] State request received for '..name)end
    a=type(a)=='table' and a or {}
    local t=getTimestampMs();local r=rate[key]
    if not r or t-r.at>1000 then r={at=t,count=0};rate[key]=r end
    r.count=r.count+1;if r.count>15 then return end
    local handler=handlers[command];local transaction=transactions[command]
    if not handler and not transaction then return end
    local mutation=transaction~=nil and command~='PreviewSafehousePurchase' or (handler and command~='State' and command~='Detail' and command~='Close' and command~='ResyncNative')
    local token=S.name(a.opToken,96)
    if mutation and not token then return end
    recent[key]=recent[key] or {order={},seen={}};local cache=recent[key]
    if mutation and cache.seen[token] then H.Snapshot(p);return end
    H.mutating=true
    H.transactionToken=transaction and mutation and token or nil
    local ok,err=pcall(function()
        if mutation then
            -- Verify storage is writable before charging or editing native data.
            H.Save();cache.seen[token]=true;cache.order[#cache.order+1]=token
            if #cache.order>64 then cache.seen[table.remove(cache.order,1)]=nil end
        end
        if transaction then
            for _,field in ipairs({'x','y','w','h'}) do if not S.int(a[field],(field=='w' or field=='h') and 1 or -1000000,1000000) then denied() end end
            H.targetId=(command=='ExpandSafehouse' or command=='RedrawSafehouse' or command=='ShrinkSafehouse') and a.houseId and a.houseId~='' and tostring(a.houseId) or nil
            transaction(p,a);H.targetId=nil;H.Snapshot(p)
        else
            handler(p,a,H.byId[tostring(a.houseId or '')])
        end
    end)
    H.targetId=nil;H.mutating=false
    if not ok then
        local key=tostring(err)
        if not key:match('^[A-Za-z][A-Za-z0-9_]*$') then
            print('[MewrenSafehouse] '..key);key='OperationFailed'
        end
        H.Reply(p,command=='State' and 'StateUnavailable' or key)
    end
    H.transactionToken=nil
end
T.registerServer(S.Protocol.Module,H.Route,H.Init)
Events.OnClientCommand.Add(H.Route)
print('[MewrenSafehouse] safehouse server command route registered')
Events.OnServerStarted.Add(H.Init)
if Events.EveryOneMinute then
    Events.EveryOneMinute.Add(function()
        if not H.live then return end
        H.CheckOnlineLogins('online_check')
        if not S.engine() then H.ReconcileNative('periodic_reconcile') end
    end)
end
if Events.OnServerStartSaving then
    Events.OnServerStartSaving.Add(H.FlushBeforeSave)
end
if S.engine() then
    SafeHouse.whInit()
    Events.OnWinterHomePlayerLogin.Add(function(p) H.Login(p,'engine_login') end)
    Events.OnWinterHomeDeathProfile.Add(function(name,x,y,z,isDead)
        name=S.name(name);if not name then return end
        local key=Market.Const.PLAYER_KEY_PREFIX..name
        -- EnginePatch v2 passes isDead=false to explicitly clear stale death profiles.
        if isDead==false then
            if H.DB().deaths[key] then H.DB().deaths[key]=nil;H.Save() end
            return
        end
        if not S.int(x,-1000000,1000000) or not S.int(y,-1000000,1000000) or not S.int(z,-32,31) then return end
        local old=H.DB().deaths[key]
        if not old or old.x~=x or old.y~=y or old.z~=z then
            H.DB().deaths[key]={x=x,y=y,z=z,time=getTimestampMs()};H.Save()
            Audit.respawn('DEATH',{user=name,deathPos=x..','..y..','..z,source='LoadPlayerProfile',engine=true})
        end
    end)
    Events.OnWinterHomeSafehouseMutation.Add(function(h,removed,reason,actor)
        if not H.db or not h then return end
        -- Controlled WinterHome transactions run their own index/save/audit at commit.
        if H.mutating then return end
        local id=H.Id(h)
        if removed==true then
            local why=type(reason)=='string' and reason~='' and reason or 'unknown_native_remove'
            H.CleanupRemovedHouse(id,h,why,type(actor)=='string' and actor or '-','engine_mutation')
            if H.live then H.Save();H.Push(h,true) end
            return
        end
        local m=H.DB().houses[id]
        local prevOwner=m and m.lastOwner
        local prevTitle=m and m.lastTitle
        local prevBounds=m and m.bounds
        local prevMembers=H.relations[id] or (m and m.lastMembers) or {}
        local wasIndexed=H.byId[id]~=nil
        local curOwner=tostring(h:getOwner() or '')
        local curTitle=tostring(h:getTitle() or '')
        local curBounds={x=h:getX(),y=h:getY(),w=h:getW(),h=h:getH()}
        local newMembers=S.list(h:getPlayers())
        if curOwner~='' and not S.contains(newMembers,curOwner) then newMembers[#newMembers+1]=curOwner end
        local src='engine_'..tostring(reason or 'mutation')
        local by=type(actor)=='string' and actor~='' and actor or '-'
        if not wasIndexed and reason=='created' then
            H.Index(h)
            H.SyncPrimaryForHouse(id,nil,curOwner)
            Audit.safehouse('CREATE',{houseId=id,house=h,actor=by~='-' and by or curOwner,source=src})
        else
            if prevOwner and prevOwner~='' and prevOwner~=curOwner then
                local prevLast=tonumber(h:getLastVisited()) or 0;local t=getTimestampMs()
                h:setLastVisited(t);H.Meta(h).renewedAt=t;H.Meta(h).lastVisited=t
                H.SyncPrimaryForHouse(id,prevOwner,curOwner)
                Audit.safehouse('TRANSFER',{
                    houseId=id,house=h,actor=by,oldOwner=prevOwner,newOwner=curOwner,source=src,
                    prevLastVisited=prevLast,newLastVisited=t,
                })
            end
            if reason=='addPlayer' or reason=='removePlayer' or reason=='setPlayers' then
                for _,member in ipairs(newMembers) do
                    if member~=curOwner and member~=prevOwner and not S.contains(prevMembers,member) then
                        Audit.safehouse('MEMBER_ADD',{houseId=id,house=h,actor=by,target=member,source=src})
                    end
                end
                for _,member in ipairs(prevMembers) do
                    if member~=curOwner and member~=prevOwner and not S.contains(newMembers,member) then
                        Audit.safehouse('MEMBER_REMOVE',{houseId=id,house=h,actor=by,target=member,source=src})
                    end
                end
            end
            if prevTitle and prevTitle~=curTitle then
                Audit.safehouse('RENAME',{houseId=id,house=h,actor=by,oldTitle=prevTitle,newTitle=curTitle,source=src})
            end
            if prevBounds and (prevBounds.x~=curBounds.x or prevBounds.y~=curBounds.y or prevBounds.w~=curBounds.w or prevBounds.h~=curBounds.h) then
                Audit.safehouse('RESIZE',{houseId=id,house=h,actor=by,oldBounds=prevBounds,newBounds=curBounds,source=src})
            end
            H.Index(h,false)
        end
        if H.live then H.Save();H.Push(h,false) end
    end)
    if Events.OnWinterHomeRespawnResolved then
        Events.OnWinterHomeRespawnResolved.Add(function(name,requested,mode,x,y,z,fallback)
            name=S.name(name);if not name then return end
            local key=Market.Const.PLAYER_KEY_PREFIX..name
            local prior=H.DB().deaths[key]
            local deathStr=prior and (tostring(prior.x)..','..tostring(prior.y)..','..tostring(prior.z)) or '-'
            if prior then H.DB().deaths[key]=nil;H.Save() end
            local _,inHouseId=H.FindHouseAt(math.floor(tonumber(x) or 0),math.floor(tonumber(y) or 0))
            Audit.respawn('RESPAWN_RESOLVED',{
                user=name,deathPos=deathStr,requestedRegion=requested or '-',
                resolvedMode=mode or '-',finalPos=tostring(x)..','..tostring(y)..','..tostring(z),
                inSafehouseId=inHouseId or '-',fallbackReason=(fallback and fallback~='') and fallback or '-',
                source='engine_create_player',engine=true,
            })
        end)
    end
else
    print('[MewrenSafehouse] engine patch not active: running Lua lifecycle renewal, reconciliation, and audit mode')
end
Events.OnCharacterDeath.Add(H.Death)
return H
