if isServer() and not isClient() then return end
require 'OptionScreens/MapSpawnSelect'
require 'OptionScreens/CoopMapSpawnSelect'
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
if S.spawnReady then return end
S.spawnReady=true
local original=MapSpawnSelect.getSpawnRegions
function MapSpawnSelect:getSpawnRegions()
    if not isClient() or not S.engine() then return original(self) end
    local regions={}
    -- B42.21's client and server both preferred a single safehouse over this list.
    for _,r in ipairs(SpawnRegionMgr.getSpawnRegions() or {}) do regions[#regions+1]=r end
    if #regions==0 then for _,r in ipairs(self:getFixedSpawnRegion() or {}) do regions[#regions+1]=r end end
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
        if SafeHouse.whCanRespawn(user,h:getX(),h:getY(),h:getW(),h:getH()) then
            add(L.text(h:getOwner()==user and 'OwnedSpawn' or 'JoinedSpawn',h:getTitle()),
                'WHSH:area:'..h:getX()..':'..h:getY()..':'..h:getW()..':'..h:getH(),h:getX()+math.floor(h:getW()/2),h:getY()+math.floor(h:getH()/2),0)
        end
    end
    return regions
end
local clickNext=MapSpawnSelect.clickNext
function MapSpawnSelect:clickNext()
    clickNext(self)
    if isClient() and self.selectedRegion and self.selectedRegion.key then setSpawnRegion(self.selectedRegion.key) end
end
local coopFill=CoopMapSpawnSelect.fillList
function CoopMapSpawnSelect:fillList()
    if isClient() and S.engine() then return MapSpawnSelect.fillList(self) end
    return coopFill(self)
end
local defaultRegion=MapSpawnSelect.useDefaultSpawnRegion
function MapSpawnSelect:useDefaultSpawnRegion()
    local r=defaultRegion(self)
    if isClient() and r then setSpawnRegion(r.key or r.name) end
    return r
end
-- A local death hint is for display only; the server resolves its own recorded position.
Events.OnPlayerDeath.Add(function(p)
    if p and S.engine() then SafeHouse.whSetDeath(p:getUsername(),math.floor(p:getX()),math.floor(p:getY()),math.floor(p:getZ())) end
end)
