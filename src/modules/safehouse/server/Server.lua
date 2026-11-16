if isClient() then return end
local S=require 'MewrenSafehouse/Shared'
local T=require 'MewrenActivity/MAC_Transport'
local H=require 'MewrenSafehouse/ServerCore'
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
    if not S.engine()then H.RefreshNative()end
    H.watchers[p]=true;H.Snapshot(p)
    if not policySent[p] then H.Policies(p);policySent[p]=true end
end
handlers.Close=function(p) H.watchers[p]=nil end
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
    h:addPlayer(name);h:setRespawnInSafehouse(m.allowRespawn,name)
    removeInvite(r.id);h:setLastVisited(getTimestampMs());m.renewedAt=h:getLastVisited();sync(h);H.Snapshot(p)
end
handlers.Decline=function(p,a)
    local _,key=H.Actor(p);local r=H.DB().invites[tostring(a.inviteId or '')]
    if not r or r.targetKey~=key then denied() end
    removeInvite(r.id);H.Save();H.Snapshot(p)
end
handlers.Remove=function(p,a,h)
    requireOwner(p,h);active(h);local target=S.name(a.target)
    if not target or target==h:getOwner() or not h:getPlayers():contains(target) then denied() end
    h:removePlayer(target);sync(h)
end
handlers.Leave=function(p,a,h)
    active(h);local name=H.Actor(p)
    if not name or h:getOwner()==name or not h:getPlayers():contains(name) then denied() end
    h:removePlayer(name);sync(h);H.Snapshot(p)
end
handlers.Policy=function(p,a,h)
    requireOwner(p,h);active(h)
    -- Same mutation-boundary validation as VCM.updateSpecifyVehicleUserPermission.
    if not S.isPermissionField(a.field) or type(a.value)~='boolean' then denied() end
    H.Meta(h)[a.field]=a.value;sync(h)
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
    end
    H.Snapshot(p)
end
handlers.Rename=function(p,a,h)
    requireOwner(p,h);active(h);local title=S.name(a.title,60);if not title then denied() end
    h:setTitle(title);sync(h)
end
handlers.Transfer=function(p,a,h)
    local old=requireOwner(p,h);active(h);local target=S.name(a.target)
    if a.confirm~=true or not target or target==old or not h:getPlayers():contains(target) then denied() end
    for _,other in pairs(H.byName[target] or {}) do if other:getOwner()==target then error('TransferRecipientOwned',0) end end
    local oldKey=Market.Const.PLAYER_KEY_PREFIX..old;local targetKey=Market.Const.PLAYER_KEY_PREFIX..target
    if not Market.HasExistingPlayerAccount(targetKey) then denied() end
    h:setOwner(target);h:removePlayer(target);h:addPlayer(old)
    if H.DB().primary[oldKey]==H.Id(h) then H.DB().primary[oldKey]=nil end
    H.DB().primary[targetKey]=H.Id(h)
    for id,r in pairs(H.DB().invites) do if r.house==H.Id(h) then removeInvite(id) end end
    sync(h);H.Snapshot(p)
end
handlers.Delete=function(p,a,h)
    requireOwner(p,h);active(h);if a.confirm~=true then denied() end
    -- Use the native release notification; no replacement safehouse is created.
    H.RemoveChat(h)
    SafeHouse.removeSafeHouse(h)
    if not T.isLocal() and INetworkPacket and PacketTypes and PacketTypes.PacketType.SafehouseRelease then INetworkPacket.sendToAll(PacketTypes.PacketType.SafehouseRelease,h) end
    H.Index(h,true)
    for key,id in pairs(H.DB().primary) do if id==H.Id(h) then H.DB().primary[key]=nil end end
    for id,r in pairs(H.DB().invites) do if r.house==H.Id(h) then removeInvite(id) end end
    H.Save();H.Push(h,true);H.Snapshot(p)
end
local transactions={PreviewSafehousePurchase=H.PreviewSafehousePurchase,BuySafehouse=H.BuySafehouse,ExpandSafehouse=H.ExpandSafehouse,RedrawSafehouse=H.RedrawSafehouse}
function H.Route(module,command,p,a)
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
    local mutation=transaction~=nil and command~='PreviewSafehousePurchase' or (handler and command~='State' and command~='Detail' and command~='Close')
    local token=S.name(a.opToken,96)
    if mutation and not token then return end
    recent[key]=recent[key] or {order={},seen={}};local cache=recent[key]
    if mutation and cache.seen[token] then H.Snapshot(p);return end
    H.mutating=true
    local ok,err=pcall(function()
        if mutation then
            -- Verify storage is writable before charging or editing native data.
            H.Save();cache.seen[token]=true;cache.order[#cache.order+1]=token
            if #cache.order>64 then cache.seen[table.remove(cache.order,1)]=nil end
        end
        if transaction then
            for _,field in ipairs({'x','y','w','h'}) do if not S.int(a[field],(field=='w' or field=='h') and 1 or -1000000,1000000) then denied() end end
            H.targetId=(command=='ExpandSafehouse' or command=='RedrawSafehouse') and a.houseId and a.houseId~='' and tostring(a.houseId) or nil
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
end
T.registerServer(S.Protocol.Module,H.Route,H.Init)
Events.OnClientCommand.Add(H.Route)
print('[MewrenSafehouse] r28 server command route registered')
Events.OnServerStarted.Add(H.Init)
if S.engine() then
    SafeHouse.whInit()
    Events.OnWinterHomePlayerLogin.Add(H.Login)
    Events.OnWinterHomeDeathProfile.Add(function(name,x,y,z)
        name=S.name(name)
        if not name or not S.int(x,-1000000,1000000) or not S.int(y,-1000000,1000000) or not S.int(z,-32,31) then return end
        local key=Market.Const.PLAYER_KEY_PREFIX..name
        local old=H.DB().deaths[key]
        if not old or old.x~=x or old.y~=y or old.z~=z then
            H.DB().deaths[key]={x=x,y=y,z=z,time=getTimestampMs()};H.Save()
        end
    end)
    Events.OnWinterHomeSafehouseMutation.Add(function(h,removed)
        if not H.db then return end
        if removed==true then H.RemoveChat(h) end
        H.Index(h,removed==true)
        if H.live and not H.mutating then H.Save();H.Push(h,removed==true) end
    end)
else
    print('[MewrenSafehouse] engine patch missing: advanced per-house engine controls unavailable; legacy purchase and expansion remain available')
end
Events.OnCharacterDeath.Add(H.Death)
-- Client lifecycle requests are never trusted as proof of a successful login.
return H
