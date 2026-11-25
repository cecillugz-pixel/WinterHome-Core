if isServer() and not isClient() then return end
require 'OptionScreens/MapSpawnSelect'
require 'OptionScreens/CoopMapSpawnSelect'
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
if S.spawnReady then return end
S.spawnReady=true

local originalGetRegions=MapSpawnSelect.getSpawnRegions
local originalMapClickNext=MapSpawnSelect.clickNext
local originalMapDefault=MapSpawnSelect.useDefaultSpawnRegion
local originalCoopClickNext=CoopMapSpawnSelect and CoopMapSpawnSelect.clickNext or nil

-- Track temporarily cleared local/vanilla safehouse respawn flags when a player
-- selects a non-safehouse option (WithPlayer1 death-point, town, or fixed spawn).
-- Restored when the character spawns alive (OnCreatePlayer) or returns to the menu.
local savedRespawnPrefs={}

local function append(regions, source)
    for _,region in ipairs(source or {}) do regions[#regions+1]=region end
end

local function boundsKey(h)
    return h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH()
end

local function currentUsername()
    return getClientUsername and getClientUsername() or ''
end

local function serverHasEngine()
    if S.engine() then return true end
    local c=MewrenSafehouseClient
    return type(c)=='table' and type(c.data)=='table' and c.data.serverEngine==true
end

local function policyAllowsRespawn(h, user)
    if h:getOwner()==user then return true end
    if S.engine() then
        return SafeHouse.whCanRespawn(user,h:getX(),h:getY(),h:getW(),h:getH())
    end
    local c=MewrenSafehouseClient
    if type(c)=='table' and type(c.data)=='table' and type(c.data.houses)=='table' then
        local bx,by,bw,bh=h:getX(),h:getY(),h:getW(),h:getH()
        for _,row in ipairs(c.data.houses) do
            if row.x==bx and row.y==by and row.w==bw and row.h==bh then
                return not row.policy or row.policy.allowRespawn~=false
            end
        end
    end
    return true
end

local function isCoopScreen(screen)
    if not screen then return false end
    if CoopMapSpawnSelect and (screen==CoopMapSpawnSelect.instance or screen.Type=='CoopMapSpawnSelect') then
        return true
    end
    return getSpecificPlayer and getSpecificPlayer(0)~=nil
end

local function restoreSavedVanillaPrefs(user, sendPacket)
    if not user or user=='' then return end
    local saved=savedRespawnPrefs[user]
    if not saved then return end
    savedRespawnPrefs[user]=nil
    if not SafeHouse or not SafeHouse.getSafehouseList then return end
    local houses=SafeHouse.getSafehouseList()
    for i=0,houses:size()-1 do
        local h=houses:get(i)
        if h and saved[boundsKey(h)] and (h:getOwner()==user or h:getPlayers():contains(user)) then
            h:setRespawnInSafehouse(true,user)
            if sendPacket and sendSafehouseChangeRespawn then
                sendSafehouseChangeRespawn(h,user,true)
            end
        end
    end
end

local function syncClientRespawnFlags(selected)
    if not isClient() then return end
    local user=currentUsername()
    if user=='' or not SafeHouse or not SafeHouse.getSafehouseList then return end
    local srvEngine=serverHasEngine()
    local cliEngine=S.engine()
    if srvEngine and cliEngine then return end

    local key=selected and type(selected.key)=='string' and selected.key or ''
    local choseSafehouse=(selected and selected._whVanillaSafehouse==true) or key:sub(1,10)=='WHSH:area:'
    if choseSafehouse and not srvEngine then
        restoreSavedVanillaPrefs(user, true)
        local target=SafeHouse.hasSafehouse and SafeHouse.hasSafehouse(user) or nil
        if target and not target:isRespawnInSafehouse(user) then
            target:setRespawnInSafehouse(true,user)
            if sendSafehouseChangeRespawn then
                sendSafehouseChangeRespawn(target,user,true)
            end
        end
        return
    end

    -- Without client agent:
    -- 1. Clear local isRespawnInSafehouse on all choices (when server has agent) or on
    --    non-safehouse choices (when server is vanilla) so client IsoWorld.init() never
    --    hijacks chunk preloading with swapped W/H or wrong first-house coordinates.
    -- 2. Without server agent: also send SafehouseChangeRespawnPacket(false) in FIFO
    --    order before CreatePlayerPacket so vanilla server CreatePlayerPacket honors
    --    the chosen death-point or town instead of forcing safehouse respawn.
    local houses=SafeHouse.getSafehouseList()
    local saved=savedRespawnPrefs[user] or {}
    local clearedAny=false
    for i=0,houses:size()-1 do
        local h=houses:get(i)
        if h and (h:getOwner()==user or h:getPlayers():contains(user)) and h:isRespawnInSafehouse(user) then
            saved[boundsKey(h)]=true
            clearedAny=true
            h:setRespawnInSafehouse(false,user)
            if not srvEngine and sendSafehouseChangeRespawn then
                sendSafehouseChangeRespawn(h,user,false)
            end
        end
    end
    if clearedAny then savedRespawnPrefs[user]=saved end
end

local function commitRegionSelection(selected)
    if not isClient() or not selected then return end
    local key=type(selected.key)=='string' and selected.key or nil
    local name=type(selected.name)=='string' and selected.name or nil
    syncClientRespawnFlags(selected)
    if serverHasEngine() then
        if key and (key:sub(1,10)=='WHSH:area:' or key=='WHSH:death' or key:sub(1,10)=='WithPlayer') then
            setSpawnRegion(key)
        elseif name and name~='' then
            -- Explicitly overwrite any stale WHSH:* region from a prior death.
            setSpawnRegion(name)
        end
    else
        if key and key~='' then
            setSpawnRegion(key)
        elseif name and name~='' then
            setSpawnRegion(name)
        end
    end
end

function MapSpawnSelect:getSpawnRegions()
    if not isClient() or (getCore and getCore():isChallenge()) then return originalGetRegions(self) end
    local user=currentUsername()
    -- Restore any temporarily cleared flags if user navigated Back from character creation.
    if not S.engine() then restoreSavedVanillaPrefs(user, not serverHasEngine()) end

    local regions={}
    -- Keep ordinary towns and fixed spawn selectable alongside safehouse/death options.
    append(regions, SpawnRegionMgr.getSpawnRegions())
    append(regions, self:getFixedSpawnRegion())

    if not serverHasEngine() then
        local shRegions=self:getSafehouseSpawnRegion()
        for _,region in ipairs(shRegions or {}) do
            if type(region)=='table' then region._whVanillaSafehouse=true end
            regions[#regions+1]=region
        end
    else
        -- On reconnect-while-dead (ordinary MapSpawnSelect, not CoopMapSpawnSelect),
        -- vanilla does not offer WithPlayer1. Expose persisted death location when available.
        if not isCoopScreen(self)
            and getServerOptions():getBoolean('PlayerRespawnWithSelf')
            and S.engine() and SafeHouse.whGetDeath then
            local death=SafeHouse.whGetDeath(user)
            if type(death)=='string' and death~='' then
                local dx,dy,dz=death:match('^(-?%d+),(-?%d+),(-?%d+)$')
                if dx then
                    regions[#regions+1]={
                        name=L.text('DeathSpawn'),
                        key='WHSH:death',
                        points={unemployed={{posX=tonumber(dx),posY=tonumber(dy),posZ=tonumber(dz)}}}
                    }
                end
            end
        end
        if getServerOptions():getBoolean('SafehouseAllowRespawn') then
            local houses=SafeHouse.getSafehouseList()
            for i=0,houses:size()-1 do
                local h=houses:get(i)
                if h and (h:getOwner()==user or h:getPlayers():contains(user))
                    and h:isRespawnInSafehouse(user)
                    and policyAllowsRespawn(h,user) then
                    local x=h:getX()+math.floor(h:getW()/2)
                    local y=h:getY()+math.floor(h:getH()/2)
                    regions[#regions+1]={
                        name=L.text(h:getOwner()==user and 'OwnedSpawn' or 'JoinedSpawn',h:getTitle()),
                        key='WHSH:area:'..h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH(),
                        points={unemployed={{posX=x,posY=y,posZ=0}}}
                    }
                end
            end
        end
    end
    return #regions>0 and regions or originalGetRegions(self)
end

function MapSpawnSelect:clickNext()
    local selected=self.selectedRegion
    if isClient() and selected then
        syncClientRespawnFlags(selected)
    end
    originalMapClickNext(self)
    commitRegionSelection(self.selectedRegion or selected)
end

if CoopMapSpawnSelect and originalCoopClickNext then
    function CoopMapSpawnSelect:clickNext()
        local selected=self.selectedRegion
        if isClient() and selected then
            syncClientRespawnFlags(selected)
        end
        originalCoopClickNext(self)
        commitRegionSelection(self.selectedRegion or selected)
    end
end

function MapSpawnSelect:useDefaultSpawnRegion()
    local selected=originalMapDefault(self)
    commitRegionSelection(selected)
    return selected
end

if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(playerIndex, player)
        if playerIndex~=0 or not isClient() then return end
        local p=player or (getSpecificPlayer and getSpecificPlayer(0))
        if not p or (p.isDead and p:isDead()) then return end
        local user=(p.getUsername and p:getUsername()) or currentUsername()
        if not S.engine() then
            restoreSavedVanillaPrefs(user, not serverHasEngine())
        elseif SafeHouse and SafeHouse.whClearDeath and user~='' then
            SafeHouse.whClearDeath(user)
        end
    end)
end
