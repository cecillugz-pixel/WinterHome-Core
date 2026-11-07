-- Adapter only: retain the uploaded Jeeves damage/action gates and resolve
-- permissions through the existing market account and native SafeHouse roster.
local S=require 'MewrenSafehouse/Shared'
local L=require 'MewrenSafehouse/Localization'
MewrenSafehouseAnimalProtection=MewrenSafehouseAnimalProtection or {}
local A=MewrenSafehouseAnimalProtection
if A.loaded then return A end
A.loaded=true
local rows,byBounds={},{}
local function key(x,y,w,h)return x..':'..y..':'..w..':'..h end
local function houseKey(h)return key(h:getX(),h:getY(),h:getW(),h:getH())end
function A.tryGet(fn, default)
    local ok, result = pcall(fn)
    if ok and result ~= nil then return result end
    return default
end
function A.update(row,removed,id)
    id=id or row and row.id
    if not id then return end
    local old=rows[id];if old then byBounds[old]=nil;rows[id]=nil end
    if removed or not row then return end
    local k=key(row.x,row.y,row.w,row.h);rows[id]=k
    byBounds[k]=not row.policy or row.policy.protectAnimals~=false
end
function A.replace(list)
    rows={};byBounds={}
    for _,row in ipairs(list or {})do A.update(row)end
end
local function enabled(h)
    local H=MewrenSafehouseServer
    if not (isClient and isClient()) and H then return H.Meta(h).protectAnimals~=false end
    return byBounds[houseKey(h)]~=false
end
local function name(player)
    if not player then return nil end
    local H=MewrenSafehouseServer
    if not (isClient and isClient()) and H then return H.Actor(player) end
    return YeseMarket and YeseMarket.PlayerName and YeseMarket.PlayerName(player) or player:getUsername()
end
local function at(square)
    return square and SafeHouse.getSafeHouse(square) or nil
end
function A.active()return true end
function A.blockingHouse(player,square,right)
    local h=at(square)
    if not h or not enabled(h) then return nil end
    local username=name(player)
    if username and (h:getOwner()==username or h:getPlayers():contains(username)) then return nil end
    return h
end
function A.isAnimalDamageProtectionEnabled()return true end
function A.isClaimableAnimal(animal)return instanceof(animal,'IsoAnimal') end
function A.getAnimalOwner(animal)
    local h=animal and at(animal:getCurrentSquare())
    return h and enabled(h) and h:getOwner() or nil
end
function A.canAnimal(animal,player,capability)
    return not A.blockingHouse(player,animal and animal:getCurrentSquare(),'animal')
end
function A.halo(player,resource,owner)
    if HaloTextHelper and HaloTextHelper.addBadText then
        HaloTextHelper.addBadText(player,L.text('AnimalProtected'))
    end
end
local JC=A
local lastHalo=0
function A.refuse(player, right)
    if not player or not isClient() or not player:isLocalPlayer() then return end
    local now = getTimestampMs()
    if now - lastHalo < 2000 then return end
    lastHalo = now
    JC.halo(player, "UI_JeevesClaims_AccessNoRight_" .. right)
end
require 'MewrenSafehouse/AnimalDamageGates'
return A
