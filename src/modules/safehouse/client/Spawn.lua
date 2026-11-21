if isServer() and not isClient() then return end
require 'OptionScreens/MapSpawnSelect'
require 'OptionScreens/CoopMapSpawnSelect'
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
if S.spawnReady then return end
S.spawnReady=true

local original=MapSpawnSelect.getSpawnRegions
local function append(regions, source)
    for _,region in ipairs(source or {}) do regions[#regions+1]=region end
end

function MapSpawnSelect:getSpawnRegions()
    if not isClient() or getCore():isChallenge() then return original(self) end
    local regions={}
    -- Keep ordinary regions selectable instead of letting vanilla safehouse priority hide them.
    append(regions, SpawnRegionMgr.getSpawnRegions())
    append(regions, self:getFixedSpawnRegion())

    if not S.engine() then
        append(regions, self:getSafehouseSpawnRegion())
    elseif getServerOptions():getBoolean('SafehouseAllowRespawn') then
        -- Only add eligible safehouses. CoopMapSpawnSelect already supplies the
        -- vanilla "WithPlayer" death-position choice; never duplicate it here.
        local user=getClientUsername()
        local houses=SafeHouse.getSafehouseList()
        for i=0,houses:size()-1 do
            local h=houses:get(i)
            if (h:getOwner()==user or h:getPlayers():contains(user))
                and h:isRespawnInSafehouse(user)
                and SafeHouse.whCanRespawn(user,h:getX(),h:getY(),h:getW(),h:getH()) then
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
    return #regions>0 and regions or original(self)
end

-- Vanilla CoopMapSpawnSelect:clickNext already uses selectedRegion.key or name.
-- Only ordinary MapSpawnSelect needs this bridge for custom safehouse keys;
-- vanilla regions keep the original spawn-selection path and its own reset.
local clickNext=MapSpawnSelect.clickNext
function MapSpawnSelect:clickNext()
    clickNext(self)
    local selected=self.selectedRegion
    if isClient() and S.engine() and selected and selected.key
        and selected.key:sub(1,10)=='WHSH:area:' then
        setSpawnRegion(selected.key)
    end
end

local defaultRegion=MapSpawnSelect.useDefaultSpawnRegion
function MapSpawnSelect:useDefaultSpawnRegion()
    local selected=defaultRegion(self)
    if isClient() and S.engine() and selected and selected.key
        and selected.key:sub(1,10)=='WHSH:area:' then
        setSpawnRegion(selected.key)
    end
    return selected
end
