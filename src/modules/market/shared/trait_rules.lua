require "MewrenTrading/settings"

YeseMarket = YeseMarket or {}
if YeseMarket.TraitsLoaded then
    return
end
YeseMarket.TraitsLoaded = true

YeseMarket.Traits = YeseMarket.Traits or {}

local T = YeseMarket.Traits

local DEFAULT_ROLL_PRICE_TIER_1 = 1000
local DEFAULT_ROLL_PRICE_TIER_2 = 1500
local DEFAULT_ROLL_PRICE_TIER_3 = 2000
local DEFAULT_ROLL_PRICE_TIER_4 = 2500

local SLEEP_TRAIT_IDS = {
    ["base:insomniac"] = true,
    ["base:needslesssleep"] = true,
    ["base:needsmoresleep"] = true,
}

local function safeCall(callback)
    if not callback then
        return nil
    end
    local ok, result = pcall(callback)
    if ok then
        return result
    end
    return nil
end

local function stringValue(value)
    if value == nil then
        return nil
    end
    local ok, result = pcall(function()
        return tostring(value)
    end)
    if ok and result and result ~= "" and result ~= "nil" then
        return result
    end
    return nil
end

local function numberValue(value, fallback)
    local result = tonumber(value)
    if result == nil and value ~= nil then
        result = tonumber(stringValue(value))
    end
    if result == nil then
        return fallback
    end
    return result
end

local callMethod0 = YeseMarket.SafeInvoke
local callMethod1 = YeseMarket.SafeInvoke

local function safeListSize(list)
    if not list then
        return 0
    end
    local size = callMethod0(list, "size")
    size = numberValue(size, nil)
    if size ~= nil then
        if size < 0 then
            return 0
        end
        return math.floor(size)
    end
    if type(list) == "table" then
        return #list
    end
    return 0
end

local function safeListGet(list, index)
    if not list then
        return nil
    end
    local value = callMethod1(list, "get", index)
    if value ~= nil then
        return value
    end
    if type(list) == "table" then
        return list[index + 1] or list[index]
    end
    return nil
end

local function addCandidate(list, seen, value)
    if value == nil then
        return
    end
    value = stringValue(value)
    if not value or value == "" then
        return
    end
    if not seen[value] then
        seen[value] = true
        table.insert(list, value)
    end
end

local function normalizedEnumKey(id)
    id = stringValue(id)
    if not id or id == "" then
        return nil
    end
    local colon = string.find(id, ":", 1, true)
    if colon then
        id = string.sub(id, colon + 1)
    end
    id = string.upper(id)
    id = string.gsub(id, "[^A-Z0-9]+", "_")
    id = string.gsub(id, "^_+", "")
    id = string.gsub(id, "_+$", "")
    if id == "" then
        return nil
    end
    return id
end

local function characterTraitByEnumKey(key)
    if not CharacterTrait or not key then
        return nil
    end
    local traitType = safeCall(function()
        return CharacterTrait[key]
    end)
    if traitType ~= nil and type(traitType) ~= "string" then
        return traitType
    end
    return nil
end

local function characterTraitByResourceId(id)
    if not CharacterTrait or not ResourceLocation or not id then
        return nil
    end
    local traitType = safeCall(function()
        return CharacterTrait.get(ResourceLocation.of(id))
    end)
    if traitType ~= nil and type(traitType) ~= "string" then
        return traitType
    end
    return nil
end

local function traitTypeFromString(id)
    id = stringValue(id)
    if not id or id == "" then
        return nil
    end

    local candidates = {}
    local seen = {}
    addCandidate(candidates, seen, id)
    addCandidate(candidates, seen, string.lower(id))
    if not string.find(id, ":", 1, true) then
        addCandidate(candidates, seen, "base:" .. id)
        addCandidate(candidates, seen, "base:" .. string.lower(id))
    end

    for _, candidate in ipairs(candidates) do
        local traitType = characterTraitByResourceId(candidate)
        if traitType ~= nil then
            return traitType
        end
    end

    local traitType = characterTraitByEnumKey(id)
    if traitType ~= nil then
        return traitType
    end

    local key = normalizedEnumKey(id)
    traitType = characterTraitByEnumKey(key)
    if traitType ~= nil then
        return traitType
    end

    return nil
end

local function traitTypeName(traitType)
    if not traitType then
        return nil
    end
    local name = callMethod0(traitType, "getName")
    if name ~= nil then
        return stringValue(name)
    end
    return nil
end

local function traitTypeFromDefinition(traitDef)
    if not traitDef then
        return nil
    end
    return callMethod0(traitDef, "getType")
end

local function traitDefinitionFromType(traitType)
    if not CharacterTraitDefinition or not traitType or type(traitType) == "string" then
        return nil
    end
    return safeCall(function()
        return CharacterTraitDefinition.getCharacterTraitDefinition(traitType)
    end)
end

local function traitLabel(traitDef, fallback)
    local label = callMethod0(traitDef, "getLabel")
    label = stringValue(label)
    if label and label ~= "" then
        return label
    end
    label = callMethod0(traitDef, "getName")
    label = stringValue(label)
    if label and label ~= "" then
        return label
    end
    return fallback or ""
end

local function traitDescription(traitDef)
    local description = callMethod0(traitDef, "getDescription")
    description = stringValue(description)
    if description and description ~= "" then
        return description
    end
    return ""
end

local function traitCost(traitDef)
    local cost = callMethod0(traitDef, "getCost")
    return numberValue(cost, 0) or 0
end

local function traitIsFree(traitDef)
    local isFree = callMethod0(traitDef, "isFree")
    return isFree == true
end

local allProfessionGrantedCache = nil

local function allProfessionGrantedSet()
    if allProfessionGrantedCache then
        return allProfessionGrantedCache
    end

    local set = {}
    if not CharacterProfessionDefinition then
        return set
    end

    local professions = safeCall(function()
        return CharacterProfessionDefinition.getProfessions()
    end)
    local professionCount = safeListSize(professions)
    for i = 0, professionCount - 1 do
        local professionDef = safeListGet(professions, i)
        local grantedTraits = callMethod0(professionDef, "getGrantedTraits")
        local traitCount = safeListSize(grantedTraits)
        for j = 0, traitCount - 1 do
            local traitType = safeListGet(grantedTraits, j)
            local traitId = T.TraitId(traitType)
            if traitId then
                set[traitId] = true
            end
        end
    end

    allProfessionGrantedCache = set
    return set
end

local function allTraitDefinitions()
    local rows = {}
    if not CharacterTraitDefinition then
        return rows
    end

    local traitList = safeCall(function()
        return CharacterTraitDefinition.getTraits()
    end)
    local count = safeListSize(traitList)
    for i = 0, count - 1 do
        local traitDef = safeListGet(traitList, i)
        if traitDef then
            table.insert(rows, traitDef)
        end
    end
    return rows
end

local function traitIdMatchKey(value)
    local key = normalizedEnumKey(value)
    if not key or key == "" then
        return nil, nil
    end
    return key, string.gsub(key, "_", "")
end

local function traitIdMatches(value, target, targetKey, targetCompactKey)
    value = stringValue(value)
    if not value or value == "" then
        return false
    end
    if value == target or string.lower(value) == string.lower(target) then
        return true
    end
    local key, compactKey = traitIdMatchKey(value)
    if targetKey and key == targetKey then
        return true
    end
    return targetCompactKey and compactKey == targetCompactKey
end

local function traitDefinitionFromId(id)
    id = stringValue(id)
    if not id or id == "" then
        return nil
    end

    local targetKey, targetCompactKey = traitIdMatchKey(id)
    for _, traitDef in ipairs(allTraitDefinitions()) do
        local traitType = traitTypeFromDefinition(traitDef)
        if traitIdMatches(traitTypeName(traitType), id, targetKey, targetCompactKey)
                or traitIdMatches(callMethod0(traitDef, "getName"), id, targetKey, targetCompactKey)
                or traitIdMatches(callMethod0(traitDef, "getId"), id, targetKey, targetCompactKey)
                or traitIdMatches(callMethod0(traitDef, "getID"), id, targetKey, targetCompactKey) then
            return traitDef
        end
    end
    return nil
end

local function textLess(left, right)
    left = stringValue(left) or ""
    right = stringValue(right) or ""
    if left == right then
        return false
    end
    return left < right
end

local function sortTraitRows(rows)
    table.sort(rows, function(a, b)
        local leftName = a and a.name or ""
        local rightName = b and b.name or ""
        if leftName == rightName then
            return textLess(a and a.id, b and b.id)
        end
        return textLess(leftName, rightName)
    end)
end

local function safeListContainsTrait(list, traitType, traitId)
    if not list then
        return false
    end

    if traitType ~= nil then
        local contains = callMethod1(list, "contains", traitType)
        if contains == true then
            return true
        end
    end

    if traitId ~= nil then
        local contains = callMethod1(list, "contains", traitId)
        if contains == true then
            return true
        end
    end

    local count = safeListSize(list)
    for i = 0, count - 1 do
        local value = safeListGet(list, i)
        if value ~= nil then
            if traitType ~= nil and value == traitType then
                return true
            end
            local valueId = T.TraitId(value)
            if traitId ~= nil and valueId == traitId then
                return true
            end
        end
    end
    return false
end

local function characterTraitsHas(characterTraits, traitType)
    if not characterTraits or traitType == nil then
        return false
    end
    local result = callMethod1(characterTraits, "get", traitType)
    return result == true
end

local function playerHasTraitType(player, traitType, traitId)
    if not player then
        return false
    end

    if traitType ~= nil then
        local hasTrait = callMethod1(player, "hasTrait", traitType)
        if hasTrait == true then
            return true
        end
    end

    local characterTraits = callMethod0(player, "getCharacterTraits")
    if not characterTraits then
        return false
    end

    if characterTraitsHas(characterTraits, traitType) then
        return true
    end

    local knownTraits = callMethod0(characterTraits, "getKnownTraits")
    return safeListContainsTrait(knownTraits, traitType, traitId)
end

local function playerProfessionDefinition(player)
    if not player or not CharacterProfessionDefinition then
        return nil
    end
    local descriptor = callMethod0(player, "getDescriptor")
    if not descriptor then
        return nil
    end
    local professionType = callMethod0(descriptor, "getCharacterProfession")
    if not professionType then
        return nil
    end
    return safeCall(function()
        return CharacterProfessionDefinition.getCharacterProfessionDefinition(professionType)
    end)
end

local function knownTraitTypes(player)
    local rows = {}
    if not player then
        return rows
    end

    local characterTraits = callMethod0(player, "getCharacterTraits")
    local knownTraits = nil
    if characterTraits then
        knownTraits = callMethod0(characterTraits, "getKnownTraits")
    end

    local count = safeListSize(knownTraits)
    for i = 0, count - 1 do
        local traitType = safeListGet(knownTraits, i)
        if traitType then
            table.insert(rows, traitType)
        end
    end

    if #rows > 0 then
        return rows
    end

    for _, traitDef in ipairs(allTraitDefinitions()) do
        local traitType = traitTypeFromDefinition(traitDef)
        local traitId = T.TraitId(traitDef)
        if playerHasTraitType(player, traitType, traitId) then
            table.insert(rows, traitType or traitDef)
        end
    end
    return rows
end

local function traitsAreMutuallyExclusive(leftDef, leftType, leftId, rightDef, rightType, rightId)
    if not leftDef or not rightDef then
        return false
    end

    local isExclusive = callMethod1(leftDef, "isMutuallyExclusive", rightDef)
    if isExclusive == true then
        return true
    end

    isExclusive = callMethod1(rightDef, "isMutuallyExclusive", leftDef)
    if isExclusive == true then
        return true
    end

    local leftExcludes = callMethod0(leftDef, "getMutuallyExclusiveTraits")
    if safeListContainsTrait(leftExcludes, rightType, rightId) then
        return true
    end

    local rightExcludes = callMethod0(rightDef, "getMutuallyExclusiveTraits")
    if safeListContainsTrait(rightExcludes, leftType, leftId) then
        return true
    end

    return false
end

local function isMultiplayerWorld()
    if isMultiplayer then
        local result = safeCall(function()
            return isMultiplayer()
        end)
        return result == true
    end
    return false
end

local function sleepTraitsAllowed()
    if not isMultiplayerWorld() then
        return true
    end
    if not getServerOptions then
        return true
    end

    local options = safeCall(function()
        return getServerOptions()
    end)
    if not options then
        return true
    end

    local sleepAllowed = callMethod1(options, "getBoolean", "SleepAllowed")
    local sleepNeeded = callMethod1(options, "getBoolean", "SleepNeeded")

    if sleepAllowed == false or sleepNeeded == false then
        return false
    end
    return true
end

local function shopAddedTraitSet(player)
    local pdata = nil
    if YeseMarket and YeseMarket.PlayerData then
        pdata = safeCall(function()
            return YeseMarket.PlayerData(player)
        end)
    end
    if (not pdata or type(pdata.traitShopAddedTraits) ~= "table") and YeseMarketServer and YeseMarketServer.PlayerData then
        pdata = safeCall(function()
            return YeseMarketServer.PlayerData(player)
        end)
    end
    if pdata and type(pdata.traitShopAddedTraits) == "table" then
        return pdata.traitShopAddedTraits
    end
    return {}
end

local function isShopAddedTrait(player, traitId)
    traitId = tostring(traitId or "")
    if traitId == "" then
        return false
    end
    return shopAddedTraitSet(player)[traitId] == true
end

local function isManageableResolved(player, traitDef, traitType, traitId, professionSet)
    if not player or not traitDef or not traitId then
        return false
    end
    if not playerHasTraitType(player, traitType, traitId) then
        return false
    end
    if professionSet and professionSet[traitId] == true then
        return false
    end
    if traitIsFree(traitDef) and not isShopAddedTrait(player, traitId) then
        return false
    end
    return true
end

function T.TraitId(traitTypeOrDef)
    if traitTypeOrDef == nil then
        return nil
    end

    if type(traitTypeOrDef) == "string" then
        local traitType = traitTypeFromString(traitTypeOrDef)
        local name = traitTypeName(traitType)
        if name and name ~= "" then
            return name
        end
        local traitDef = traitDefinitionFromId(traitTypeOrDef)
        traitType = traitTypeFromDefinition(traitDef)
        name = traitTypeName(traitType)
        if name and name ~= "" then
            return name
        end
        return stringValue(traitTypeOrDef)
    end

    local traitType = traitTypeFromDefinition(traitTypeOrDef)
    if traitType ~= nil then
        local name = traitTypeName(traitType)
        if name and name ~= "" then
            return name
        end
    end

    local name = traitTypeName(traitTypeOrDef)
    if name and name ~= "" then
        return name
    end

    return stringValue(traitTypeOrDef)
end

function T.ResolveTrait(traitId)
    if traitId == nil then
        return nil
    end

    local traitDef = nil
    local traitType = nil

    if type(traitId) == "string" then
        traitType = traitTypeFromString(traitId)
        if traitType then
            traitDef = traitDefinitionFromType(traitType)
        end
        if not traitDef then
            traitDef = traitDefinitionFromId(traitId)
            if traitDef then
                traitType = traitTypeFromDefinition(traitDef)
            end
        end
    else
        traitType = traitTypeFromDefinition(traitId)
        if traitType then
            traitDef = traitDefinitionFromType(traitType)
        else
            traitType = traitId
            traitDef = traitDefinitionFromType(traitType)
        end
    end

    if not traitDef then
        return nil
    end

    if not traitType then
        traitType = traitTypeFromDefinition(traitDef)
    end

    local id = T.TraitId(traitDef)
    if not id and traitType then
        id = traitTypeName(traitType)
    end
    if not id and type(traitId) == "string" then
        id = traitId
    end

    return traitDef, traitType, id
end

function T.TraitInfo(traitDefOrId)
    local traitDef, traitType, id = T.ResolveTrait(traitDefOrId)
    if not traitDef then
        return nil
    end
    if not id then
        id = T.TraitId(traitType)
    end

    return {
        id = id,
        name = traitLabel(traitDef, id),
        description = traitDescription(traitDef),
        cost = traitCost(traitDef),
        isFree = traitIsFree(traitDef),
    }
end

function T.LocalizeTraitInfo(serverTrait)
    if type(serverTrait) ~= "table" then
        return serverTrait
    end

    local localInfo = nil
    if serverTrait.id ~= nil then
        localInfo = T.TraitInfo(serverTrait.id)
    end
    if not localInfo then
        return serverTrait
    end

    local result = {}
    for key, value in pairs(serverTrait) do
        result[key] = value
    end
    if localInfo.name and localInfo.name ~= "" then
        result.name = localInfo.name
    end
    if localInfo.description and localInfo.description ~= "" then
        result.description = localInfo.description
    end
    if result.cost == nil then
        result.cost = localInfo.cost
    end
    if result.isFree == nil then
        result.isFree = localInfo.isFree
    end
    return result
end

function T.PlayerHasTrait(player, traitTypeOrId)
    local traitDef, traitType, traitId = T.ResolveTrait(traitTypeOrId)
    if not traitDef and type(traitTypeOrId) ~= "string" then
        traitType = traitTypeOrId
        traitId = T.TraitId(traitTypeOrId)
    end
    return playerHasTraitType(player, traitType, traitId)
end

function T.ProfessionGrantedSet(player)
    local set = {}
    local professionDef = playerProfessionDefinition(player)
    if not professionDef then
        return set
    end

    local grantedTraits = callMethod0(professionDef, "getGrantedTraits")
    local count = safeListSize(grantedTraits)
    for i = 0, count - 1 do
        local traitType = safeListGet(grantedTraits, i)
        local traitId = T.TraitId(traitType)
        if traitId then
            set[traitId] = true
        end
    end
    return set
end

function T.IsProfessionGranted(player, traitId)
    traitId = T.TraitId(traitId)
    if not traitId then
        return false
    end
    local set = T.ProfessionGrantedSet(player)
    return set[traitId] == true
end

function T.IsManageableOwnedTrait(player, traitDefOrId)
    local traitDef, traitType, traitId = T.ResolveTrait(traitDefOrId)
    local professionSet = T.ProfessionGrantedSet(player)
    return isManageableResolved(player, traitDef, traitType, traitId, professionSet)
end

function T.OwnedManageableTraits(player)
    local rows = {}
    local seen = {}
    local professionSet = T.ProfessionGrantedSet(player)

    for _, ownedTraitType in ipairs(knownTraitTypes(player)) do
        local traitDef, traitType, traitId = T.ResolveTrait(ownedTraitType)
        if isManageableResolved(player, traitDef, traitType, traitId, professionSet) and not seen[traitId] then
            seen[traitId] = true
            table.insert(rows, {
                id = traitId,
                def = traitDef,
                type = traitType,
                name = traitLabel(traitDef, traitId),
                description = traitDescription(traitDef),
                cost = traitCost(traitDef),
            })
        end
    end

    sortTraitRows(rows)
    return rows
end

function T.IsMutuallyExclusiveWithOwned(player, traitDefOrId)
    local traitDef, traitType, traitId = T.ResolveTrait(traitDefOrId)
    if not traitDef or not traitId then
        return false
    end

    for _, ownedTraitType in ipairs(knownTraitTypes(player)) do
        local ownedDef, ownedType, ownedId = T.ResolveTrait(ownedTraitType)
        if ownedDef and ownedId and ownedId ~= traitId then
            if traitsAreMutuallyExclusive(traitDef, traitType, traitId, ownedDef, ownedType, ownedId) then
                return true
            end
        end
    end
    return false
end

function T.IsTraitEnabledByVanillaRules(player, traitDefOrId)
    local traitDef, traitType, traitId = T.ResolveTrait(traitDefOrId)
    if not traitDef then
        traitId = T.TraitId(traitDefOrId)
    end
    if traitDef and isMultiplayerWorld() then
        local disabledInMultiplayer = callMethod0(traitDef, "isDisabledInMultiplayer")
        if disabledInMultiplayer == true then
            return false
        end
    end
    if traitId and SLEEP_TRAIT_IDS[traitId] == true then
        return sleepTraitsAllowed()
    end
    return true
end

function T.RollCandidates(player)
    local rows = {}
    local seen = {}
    local professionSet = T.ProfessionGrantedSet(player)
    local professionGrantedSet = allProfessionGrantedSet()

    for _, traitDef in ipairs(allTraitDefinitions()) do
        local traitType = traitTypeFromDefinition(traitDef)
        local traitId = T.TraitId(traitDef)
        if traitId and not seen[traitId] then
            seen[traitId] = true
            local isProfessionGrantedCandidate = professionGrantedSet[traitId] == true
            if (not traitIsFree(traitDef) or isProfessionGrantedCandidate)
                    and not (professionSet and professionSet[traitId] == true)
                    and not playerHasTraitType(player, traitType, traitId)
                    and not T.IsMutuallyExclusiveWithOwned(player, traitDef)
                    and T.IsTraitEnabledByVanillaRules(player, traitDef) then
                local info = T.TraitInfo(traitDef)
                if info then
                    info.isProfessionGrantedCandidate = isProfessionGrantedCandidate
                    if isProfessionGrantedCandidate then
                        local C = YeseMarket.Const or {}
                        info.rollWeight = math.max(0.01, numberValue(C.TRAIT_ROLL_PROFESSION_WEIGHT, 0.25) or 0.25)
                    else
                        info.rollWeight = 1
                    end
                    table.insert(rows, info)
                end
            end
        end
    end

    sortTraitRows(rows)
    return rows
end

function T.RollPrice(count)
    count = math.max(0, math.floor(numberValue(count, 0) or 0))
    local C = YeseMarket.Const or {}
    if count <= 1 then
        return C.TRAIT_ROLL_PRICE_TIER_1 or DEFAULT_ROLL_PRICE_TIER_1
    end
    if count <= 3 then
        return C.TRAIT_ROLL_PRICE_TIER_2 or DEFAULT_ROLL_PRICE_TIER_2
    end
    if count <= 5 then
        return C.TRAIT_ROLL_PRICE_TIER_3 or DEFAULT_ROLL_PRICE_TIER_3
    end
    return C.TRAIT_ROLL_PRICE_TIER_4 or DEFAULT_ROLL_PRICE_TIER_4
end
