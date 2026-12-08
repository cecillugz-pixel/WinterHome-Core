-- Adapter only: retain the uploaded Jeeves damage/action gates and resolve
-- permissions through authoritative MewrenAH animal asset ownership (when present)
-- with fallback to native SafeHouse area policy for unclaimed animals.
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
local function animalSquare(animal)
    if not animal then return nil end
    local sq = A.tryGet(function() return animal:getCurrentSquare() end, nil)
    if sq then return sq end
    local hutch = A.tryGet(function() return animal.getHutch and animal:getHutch() end, nil)
    if hutch then return A.tryGet(function() return hutch:getSquare() end, nil) end
    return nil
end
local function at(square)
    return square and SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(square) or nil
end
local function ahAssets()
    return MewrenAH and MewrenAH.Assets or nil
end
local function ahOwnerOf(animal)
    local assets = ahAssets()
    if not assets or not animal then return nil end
    if not (isClient and isClient()) and type(assets.ownerOf) == "function" then
        return A.tryGet(function() return assets.ownerOf(animal) end, nil)
    end
    if type(assets.getOwner) == "function" then
        return A.tryGet(function() return assets.getOwner(animal) end, nil)
    end
    return nil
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

-- Decoupled ownership resolution:
-- 1. If MewrenAH is active and the animal is claimed, its authoritative AH owner ALWAYS governs
--    (even outside any safehouse, or inside someone else's safehouse).
-- 2. For unclaimed animals (or when MewrenAH is not installed), retain safehouse area protection.
local function ahServerStatus(animal)
    local assets = ahAssets()
    if not assets or (isClient and isClient()) or type(assets.classifyOwnership) ~= "function" then
        return nil, nil
    end
    local ok, st, proj = pcall(assets.classifyOwnership, animal)
    if not ok then return "UNKNOWN", nil end
    return st, proj
end

function A.getAnimalOwner(animal)
    if not animal then return nil end
    local st, proj = ahServerStatus(animal)
    if st == "CLAIMED" and proj and proj.owner then return proj.owner end
    if st == "UNKNOWN" or st == "CONFLICT" or st == "STALE" then
        -- Fail-closed: archive unready or ownership conflict must NOT fall through as open-season wild animal!
        return (proj and proj.owner) or "__PROTECTED__"
    end
    local ahOwner = ahOwnerOf(animal)
    if ahOwner and ahOwner ~= "" then return ahOwner end
    local h = at(animalSquare(animal))
    return h and enabled(h) and h:getOwner() or nil
end

-- Decoupled capability check:
-- * AH UNKNOWN / CONFLICT / STALE: fail-closed (full admin only) so damage gates never bypass during unready/conflict.
-- * Claimed AH animal: enforced by AH authority (owner/full-admin for damage/kill; trusted/owner for care).
-- * Unclaimed animal: enforced by native safehouse protectAnimals policy.
function A.canAnimal(animal,player,capability)
    if not animal or not player then return true end
    local assets = ahAssets()
    local st, proj = ahServerStatus(animal)
    if st == "UNKNOWN" or st == "CONFLICT" or st == "STALE" then
        if assets and type(assets.isFullAdmin) == "function" then
            return A.tryGet(function() return assets.isFullAdmin(player) end, false) == true
        end
        return false
    end
    local ahOwner = (st == "CLAIMED" and proj and proj.owner) or ahOwnerOf(animal)
    if ahOwner and ahOwner ~= "" then
        local ownerOnly = (capability == "damage" or capability == "kill")
        if not (isClient and isClient()) and assets and type(assets.canInteractServer) == "function" then
            local allowed = A.tryGet(function() return assets.canInteractServer(animal, player, ownerOnly) end, false)
            return allowed == true
        end
        local username = name(player)
        if username == ahOwner then return true end
        if assets and type(assets.isFullAdmin) == "function" and A.tryGet(function() return assets.isFullAdmin(player) end, false) then
            return true
        end
        return false
    end
    return not A.blockingHouse(player, animalSquare(animal), 'animal')
end
function A.halo(player,resource,owner)
    if HaloTextHelper and HaloTextHelper.addBadText then
        HaloTextHelper.addBadText(player,L.text('AnimalProtected'))
    end
end
local JC=A
local lastHalo=0
function A.refuse(player, right)
    if not player or not (isClient and isClient()) or not player:isLocalPlayer() then return end
    local now = getTimestampMs()
    if now - lastHalo < 2000 then return end
    lastHalo = now
    JC.halo(player, "UI_JeevesClaims_AccessNoRight_" .. right)
end
require 'MewrenSafehouse/AnimalDamageGates'
return A
