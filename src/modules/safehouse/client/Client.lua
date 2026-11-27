if isServer() and not isClient() then return end
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
local T=require 'MewrenActivity/MAC_Transport'
local Animals=require 'MewrenSafehouse/AnimalProtection'
require 'MewrenSafehouse/AnimalActions'
require 'MewrenSafehouse/LegacySelectorAPI'
MewrenSafehouseClient=MewrenSafehouseClient or {data={houses={},invites={}},details={},rows={}}
local C=MewrenSafehouseClient
if C.ready then return C end
C.ready=true
local sequence=0
function C.send(command,args,onResult)
    local p=getSpecificPlayer(0);if not p or p:isDead() then return false end
    args=args or {};sequence=sequence+1
    args.opToken=tostring(getTimestampMs())..':'..sequence
    if onResult then C.landResult={token=args.opToken,callback=onResult} end
    if command=='State' then C.stateRequestedAt=getTimestampMs();C.stateTimedOut=false end
    local checkLocalMove=not onResult and command=='RedrawSafehouse' and T.isLocal()
    if checkLocalMove then C.localRelocationResult=nil;C.localRelocationPending=true end
    local ok,result=pcall(function()
        if T.isLocal() then require 'MewrenSafehouse/Server' end
        return T.send(p,S.Protocol.Module,command,args)
    end)
    if checkLocalMove then C.localRelocationPending=false end
    if not ok or result==false then
        if onResult and C.landResult and C.landResult.token==args.opToken then C.landResult=nil end
        C.syncError='StateUnavailable'
        print('[MewrenSafehouse] client command failed '..tostring(command)..': '..tostring(result))
        C.refresh();return false
    end
    if command=='State' and not C.requestLogged then
        C.requestLogged=true;print('[MewrenSafehouse] r25 State request sent; transport='..(T.isLocal() and 'local' or 'native'))
    end
    -- In SP replies are synchronous; transport success is not a successful
    -- native relocation. Keep the selector open on server-side refusal.
    if checkLocalMove then return C.localRelocationResult=='SafehouseRedrawn' end
    return true
end
S.ClientAPI.SendMarketCommand=C.send
function C.row(id) for _,r in ipairs(C.data.houses or {}) do if r.id==id then return r end end end
-- SAFEHOUSE_BOUNDS_HELPER_BEGIN
local function exactSafehouseBound(value,minimum,maximum)
    local n=tonumber(value)
    if n==nil or n~=n or n==math.huge or n==-math.huge
        or n~=math.floor(n) or n<minimum or n>maximum then return nil end
    return n
end
local function safehouseBoundsFromRow(row)
    if type(row)~='table' then return nil end
    local bounds={
        x=exactSafehouseBound(row.x,-1000000,1000000),
        y=exactSafehouseBound(row.y,-1000000,1000000),
        w=exactSafehouseBound(row.w,1,1000000),
        h=exactSafehouseBound(row.h,1,1000000),
    }
    if bounds.x==nil or bounds.y==nil or bounds.w==nil or bounds.h==nil then return nil end
    return bounds
end
C.safehouseBounds=safehouseBoundsFromRow
-- SAFEHOUSE_BOUNDS_HELPER_END
function C.native(row)
    if not row then return nil end
    return SafeHouse.getSafeHouse(row.x,row.y,row.w,row.h)
end
-- Only a committed purchase delta can request a missing native object.
-- Native packet processing remains the sole creator; no client-side claim.
local lastPurchaseSyncRevision=0
local function requestPurchasedNative(a)
    if a.purchased~=true or a.removed or T.isLocal() then return end
    local revision=tonumber(a.revision)
    local row=a.house
    if not revision or revision<=lastPurchaseSyncRevision or not row
        or type(a.id)~='string' or a.id~=row.id or not C.safehouseBounds(row) then return end
    lastPurchaseSyncRevision=revision
    local native=C.native(row)
    if native and native:getOwner()==row.owner then return end
    C.send('ResyncNative',{houseId=a.id})
end
local function applyPolicy(row)
    if row then Animals.update(row) end
    if row and row.policy and S.engine() then
        local p=row.policy
        SafeHouse.whBind(row.id,row.x,row.y,row.w,row.h,(p.allowEnter and 1 or 0)+(p.allowLoot and 2 or 0)+(p.allowRespawn and 4 or 0))
    end
end
function C.open()
    require 'MewrenSafehouse/Window'
    if not C.window then
        C.window=MewrenSafehouseWindow:new()
        C.window:initialise();C.window:instantiate()
    end
    C.window:addToUIManager();C.window:setVisible(true);C.window:bringToTop();C.send('State')
    if C.window.page=='manage' and C.window.selected then C.send('Detail',{houseId=C.window.selected}) end
end
-- Report the actual gate instead of presenting an unexplained disabled button.
function C.purchaseBlockReason()
    -- Purchase follows the sandbox switch in both local and network games.
    if S.ClientAPI.SafehousePurchaseEnabled() then return nil end
    return 'PurchaseDisabled'
end
function C.syncMessage()
    if C.syncError then return C.text(C.syncError) end
    if C.stateRequestedAt and (not C.receivedAt or C.receivedAt<C.stateRequestedAt) and getTimestampMs()-C.stateRequestedAt>=8000 then
        if not C.stateTimedOut then
            C.stateTimedOut=true;print('[MewrenSafehouse] no State reply; check matching server log and mod version')
        end
        return C.text('StateUnavailable')
    end
end
function C.refresh()
    if C.window and C.window:getIsVisible() then C.window:refresh() end
end
local function receive(module,command,a)
    if module~=S.Protocol.Module or type(a)~='table' then return end
    if command=='State' then
        if type(a.houses)~='table' or type(a.invites)~='table' or type(a.username)~='string' then
            C.syncError='StateUnavailable';print('[MewrenSafehouse] invalid State reply');C.refresh();return
        end
        if C.syncError and C.message==C.text(C.syncError) then C.message=nil end
        C.syncError=nil
        if not C.stateLogged then C.stateLogged=true;print('[MewrenSafehouse] State received; houses='..#a.houses..' primary='..tostring(a.primary))end
        a.serverEngine=a.engine==true;a.clientEngine=S.engine()==true
        a.engine=a.serverEngine and a.clientEngine;C.data=a;C.receivedAt=getTimestampMs();for k,v in pairs(a.config or {}) do S.Config[k]=v end
        S.ClientAPI.ServerSandboxConfigReceived=true
        for _,r in ipairs(a.houses or {}) do applyPolicy(r) end
        C.refresh()
    elseif command=='Detail' then
        -- State is the policy authority; Detail supplies the private roster.
        local row=C.row(a.id)
        if row and row.policy then a.policy=S.copy(row.policy) end
        C.details[a.id]=a
        if S.engine() and type(a.chatId)=='number' and a.chatId>=0 then SafeHouse.whSelectChat(a.chatId) end
        C.refresh()
    elseif command=='Policies' then Animals.replace(a.houses);for _,r in ipairs(a.houses or {}) do applyPolicy(r) end
    elseif command=='Changed' then
        requestPurchasedNative(a)
        if a.removed then
            C.details[a.id]=nil
            Animals.update(nil,true,a.id)
            if S.engine() then SafeHouse.whRemovePolicy(a.id) end
        elseif a.house then
            applyPolicy(a.house)
            -- The public change has no members; retain the private roster while
            -- updating policies optimistically until the authoritative State/Detail.
            local detail=C.details[a.id]
            if detail then
                if a.house.policy then detail.policy=S.copy(a.house.policy) end
                detail.name=a.house.name or detail.name
                detail.x=a.house.x or detail.x;detail.y=a.house.y or detail.y
                detail.w=a.house.w or detail.w;detail.h=a.house.h or detail.h
            end
            for _,row in ipairs(C.data.houses or {}) do
                if row.id==a.id then
                    for _,field in ipairs({'x','y','w','h','area','name','lastVisited','expires','expired'}) do
                        if a.house[field]~=nil then row[field]=a.house[field] end
                    end
                    if a.house.policy then row.policy=S.copy(a.house.policy) end
                end
            end
        end
        C.refresh()
    elseif command=='SafehousePurchasePreview' then S.ClientAPI.ApplySafehousePurchasePreview(a)
    elseif command=='SafehouseSync' then S.ClientAPI.ApplySafehouseSync(a)
    elseif command=='Death' then
        local p=getSpecificPlayer(0);if p and S.engine() then SafeHouse.whSetDeath(p:getUsername(),a.x,a.y,a.z) end
    elseif command=='status' and a.error=='local_runtime_unavailable' then
        C.syncError='StateUnavailable';C.refresh()
    elseif command=='RoomTagsReloadResult' then
        if a.key=='RoomTagsReloaded' then
            C.roomTagsStatus=C.text(a.key,tostring(a.count or 0))
        elseif a.key=='RoomTagsAdminOnly' or a.key=='RoomTagsReloadFailed' then
            C.roomTagsStatus=C.text(a.key)
        end
        C.refresh()
    elseif command=='Message' then
        if C.localRelocationPending then C.localRelocationResult=a.key end
        if a.key=='StateUnavailable' or a.key=='IdentityUnavailable' then C.syncError=a.key end
        C.message=C.text(a.key,unpack(a.params or {}));C.refresh()
        local pending=C.landResult
        if pending and a.opToken==pending.token then C.landResult=nil;pending.callback(a.key,C.message) end
    end
end
T.registerClient(S.Protocol.Module,receive)
Events.OnServerCommand.Add(receive)
C.text=L.text
local initialPlayer
local function initialState()
    local p=getSpecificPlayer(0)
    if p and p~=initialPlayer and not p:isDead() then
        initialPlayer=p
        if S.engine() and SafeHouse and SafeHouse.whClearDeath then
            SafeHouse.whClearDeath(p:getUsername())
        end
        C.send('State')
    end
end
Events.OnCreatePlayer.Add(initialState)
Events.OnGameStart.Add(initialState)

return C
