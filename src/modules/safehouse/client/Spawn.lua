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
    -- Do not let the vanilla safehouse/fixed-point priority hide other regions.
    append(regions, SpawnRegionMgr.getSpawnRegions())
    append(regions, self:getFixedSpawnRegion())

    if not S.engine() then
        -- Vanilla safehouse eligibility and spawn point; no custom Java required.
        append(regions, self:getSafehouseSpawnRegion())
    else
        -- Preserve the existing optional engine bridge for extra safehouses/death.
        local user=getClientUsername()
        local function add(name,key,x,y,z)
            regions[#regions+1]={name=name,key=key,points={unemployed={{posX=x,posY=y,posZ=z or 0}}}}
        end
        local death=SafeHouse.whGetDeath(user)
        if death and death~='' then
            local x,y,z=death:match('^(-?%d+),(-?%d+),(-?%d+)$')
            if x then add(L.text('DeathSpawn'),'WHSH:death',tonumber(x),tonumber(y),tonumber(z)) end
        end
        local houses=SafeHouse.getSafehouseList()
        for i=0,houses:size()-1 do
            local h=houses:get(i)
            if (h:getOwner()==user or h:getPlayers():contains(user))
                and h:isRespawnInSafehouse(user)
                and SafeHouse.whCanRespawn(user,h:getX(),h:getY(),h:getW(),h:getH()) then
                add(L.text(h:getOwner()==user and 'OwnedSpawn' or 'JoinedSpawn',h:getTitle()),
                    'WHSH:area:'..h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH(),
                    h:getX()+math.floor(h:getW()/2),h:getY()+math.floor(h:getH()/2),0)
            end
        end
    end
    return #regions>0 and regions or original(self)
end

-- MapSpawnSelect uses the region name; keep the existing bridge-specific key.
local clickNext=MapSpawnSelect.clickNext
function MapSpawnSelect:clickNext()
    clickNext(self)
    if isClient() and S.engine() and self.selectedRegion and self.selectedRegion.key then
        setSpawnRegion(self.selectedRegion.key)
    end
end

-- Do not override CoopMapSpawnSelect.fillList: vanilla appends respawn-with-self
-- (death location) and respawn-with-other-player options after MapSpawnSelect.
local defaultRegion=MapSpawnSelect.useDefaultSpawnRegion
function MapSpawnSelect:useDefaultSpawnRegion()
    local r=defaultRegion(self)
    if isClient() and S.engine() and r and r.key then setSpawnRegion(r.key) end
    return r
end

Events.OnPlayerDeath.Add(function(p)
    if p and S.engine() then
        SafeHouse.whSetDeath(p:getUsername(),math.floor(p:getX()),math.floor(p:getY()),math.floor(p:getZ()))
    end
end)
