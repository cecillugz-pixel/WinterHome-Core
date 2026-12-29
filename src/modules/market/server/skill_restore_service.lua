require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/server_runtime"

if YeseMarketServer.SkillRestoreLoaded then
    return
end
YeseMarketServer.SkillRestoreLoaded = true

local C = YeseMarketServer.Const

local function safeCall(callback)
    local ok, value = pcall(callback)
    if ok then
        return value
    end
    return nil
end

-- BeyondTen（Workshop 3765241705）把 11-15 级经验放在自己的权威
-- mastery 存储中，并把原生 XP 槽位保留作 10 级经验池。这里仅消费其
-- 已公开的运行时 API；未加载或 API 不完整时保持原版 1-10 级路径。
local function beyondTenApi()
    local api = BeyondTen
    if type(api) ~= "table" or tonumber(api.API_VERSION) ~= 1 then
        return nil
    end
    if type(api.IsTrainablePerk) ~= "function"
            or type(api.GetNativeLevel) ~= "function"
            or type(api.GetNativeCapXP) ~= "function"
            or type(api.GetStoredXP) ~= "function"
            or type(api.AddStoredXP) ~= "function" then
        return nil
    end
    return api
end

local function beyondTenPerk(api, perkType)
    if not api or not perkType then
        return false
    end
    return safeCall(function()
        return api.IsTrainablePerk(perkType)
    end) == true
end

local function beyondTenNativeCapXp(player, perkType)
    local api = beyondTenApi()
    if not beyondTenPerk(api, perkType) then
        return nil
    end
    local nativeLevel = tonumber(safeCall(function()
        return api.GetNativeLevel(player, perkType)
    end)) or 0
    local nativeMax = math.floor(tonumber(api.NATIVE_MAX_LEVEL) or 10)
    if nativeLevel < nativeMax then
        return nil
    end
    local cap = tonumber(safeCall(function()
        return api.GetNativeCapXP(perkType)
    end))
    if cap and cap >= 0 then
        return cap
    end
    return nil
end

local function beyondTenMasteryXp(player, perkType)
    local api = beyondTenApi()
    if not beyondTenPerk(api, perkType) then
        return 0
    end
    local nativeLevel = tonumber(safeCall(function()
        return api.GetNativeLevel(player, perkType)
    end)) or 0
    local nativeMax = math.floor(tonumber(api.NATIVE_MAX_LEVEL) or 10)
    if nativeLevel < nativeMax then
        return 0
    end
    return math.max(0, tonumber(safeCall(function()
        return api.GetStoredXP(player, perkType)
    end)) or 0)
end

local function beyondTenStoredLevel(perkType, masteryXp)
    local api = beyondTenApi()
    if not beyondTenPerk(api, perkType) or type(api.GetMasteryCost) ~= "function" then
        return 0
    end
    local nativeMax = math.floor(tonumber(api.NATIVE_MAX_LEVEL) or 10)
    local maxLevel = math.max(nativeMax, math.floor(tonumber(api.MAX_LEVEL) or nativeMax))
    local remaining = math.max(0, tonumber(masteryXp) or 0)
    local level = nativeMax
    for targetLevel = nativeMax + 1, maxLevel do
        local cost = math.max(0, tonumber(safeCall(function()
            return api.GetMasteryCost(perkType, targetLevel)
        end)) or 0)
        if cost <= 0 or remaining + 0.0001 < cost then
            return level
        end
        remaining = remaining - cost
        level = targetLevel
    end
    return level
end

local function addBeyondTenMasteryXp(player, perkType, amount)
    amount = tonumber(amount) or 0
    local api = beyondTenApi()
    if amount <= 0 or not beyondTenPerk(api, perkType) then
        return 0
    end
    local before = beyondTenMasteryXp(player, perkType)
    local result = safeCall(function()
        return api.AddStoredXP(player, perkType, amount)
    end)
    local added = tonumber(result)
    if added and added > 0 then
        return added
    end
    return math.max(0, beyondTenMasteryXp(player, perkType) - before)
end

local function syncBeyondTenMastery(player, perkType)
    if not player or type(isServer) ~= "function" or isServer() ~= true
            or type(sendServerCommand) ~= "function" then
        return
    end
    local api = beyondTenApi()
    if not beyondTenPerk(api, perkType) then
        return
    end
    safeCall(function()
        sendServerCommand(player, "BeyondTen", "SyncPerk", {
            player = player:getOnlineID(),
            perk = tostring(perkType or ""),
            xp = beyondTenMasteryXp(player, perkType),
        })
    end)
end

local function perkId(perkType)
    return tostring(perkType or "")
end

local function perkFromId(id)
    id = tostring(id or "")
    if id == "" or not Perks then
        return nil
    end
    if Perks.FromString then
        local perk = safeCall(function()
            return Perks.FromString(id)
        end)
        if perk then
            return perk
        end
    end
    if Perks.getMaxIndex and Perks.fromIndex then
        for i = 0, Perks.getMaxIndex() - 1 do
            local perk = Perks.fromIndex(i)
            if perk and tostring(perk) == id then
                return perk
            end
        end
    end
    return nil
end

local function getPerkDef(perkType)
    if not PerkFactory or not PerkFactory.getPerk or not perkType then
        return nil
    end
    return safeCall(function()
        return PerkFactory.getPerk(perkType)
    end)
end

local function perkName(perkType, perkDef, fallback)
    local name = perkDef and safeCall(function()
        return perkDef:getName()
    end) or nil
    if name and tostring(name) ~= "" then
        return tostring(name)
    end
    if PerkFactory and PerkFactory.getPerkName and perkType then
        name = safeCall(function()
            return PerkFactory.getPerkName(perkType)
        end)
        if name and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    return tostring(fallback or perkType or "")
end

-- 体格（Fitness）与力量（Strength）不纳入经验恢复：
-- 原版被动技能达到阈值会自动覆盖建号特质，将其排除在经验恢复之外可避免
-- 重生换职业/点负面特质白嫖特质点并与特质商店冲突；后续体格力量成长交由人体改造系统承载。
local EXCLUDED_RESTORE_PERK_IDS = {
    fitness = true,
    strength = true,
}

local function isExcludedRestorePerkId(id)
    id = string.lower(tostring(id or ""))
    return EXCLUDED_RESTORE_PERK_IDS[id] == true
end

local function isExcludedRestorePerk(perkType, id)
    if perkType ~= nil and Perks ~= nil then
        if (Perks.Fitness ~= nil and perkType == Perks.Fitness)
                or (Perks.Strength ~= nil and perkType == Perks.Strength) then
            return true
        end
    end
    if id ~= nil and isExcludedRestorePerkId(id) then
        return true
    end
    if perkType ~= nil and isExcludedRestorePerkId(perkId(perkType)) then
        return true
    end
    return false
end

local function isExcludedRestoreKey(rawKey)
    local id = tostring(rawKey or "")
    if type(rawKey) ~= "string" and isExcludedRestorePerk(rawKey, id) then
        return true
    end
    if isExcludedRestorePerkId(id) then
        return true
    end
    local resolved = id ~= "" and perkFromId(id) or nil
    return resolved ~= nil and isExcludedRestorePerk(resolved, id)
end

-- 弱表缓存已清理干净的媒体经验表，避免后续热路径重复遍历与 perkFromId 解析
local prunedMediaPerks = setmetatable({}, { __mode = "k" })

local function hasExcludedMediaPerks(perks)
    if type(perks) ~= "table" or prunedMediaPerks[perks] then
        return false
    end
    for rawKey in pairs(perks) do
        if isExcludedRestoreKey(rawKey) then
            return true
        end
    end
    prunedMediaPerks[perks] = true
    return false
end

local function pruneExcludedMediaPerks(perks)
    if type(perks) ~= "table" then
        local empty = {}
        prunedMediaPerks[empty] = true
        return empty, false
    end
    if prunedMediaPerks[perks] then
        return perks, false
    end
    if not hasExcludedMediaPerks(perks) then
        return perks, false
    end
    local clean = {}
    for rawKey, value in pairs(perks) do
        if not isExcludedRestoreKey(rawKey) then
            clean[rawKey] = value
        end
    end
    prunedMediaPerks[clean] = true
    return clean, true
end

local function pruneLegacyMediaLedgerIfPresent(pdata)
    local ledger = type(pdata) == "table" and type(pdata.skillRestoreMediaXp) == "table" and pdata.skillRestoreMediaXp or nil
    if not ledger or type(ledger.perks) ~= "table" then
        return false
    end
    local clean, changed = pruneExcludedMediaPerks(ledger.perks)
    if changed then
        ledger.perks = clean
    end
    return changed
end

local function forEachStoredPerk(callback)
    if not callback or not Perks or not PerkFactory then
        return
    end
    if Perks.getMaxIndex and Perks.fromIndex then
        for i = 0, Perks.getMaxIndex() - 1 do
            local perkType = Perks.fromIndex(i)
            local perkDef = getPerkDef(perkType)
            if perkType and perkDef then
                local parent = safeCall(function()
                    return perkDef:getParent()
                end)
                if parent and parent ~= Perks.None and not isExcludedRestorePerk(perkType) then
                    callback(perkType, perkDef)
                end
            end
        end
    elseif PerkFactory.PerkList then
        for i = 0, PerkFactory.PerkList:size() - 1 do
            local perkDef = PerkFactory.PerkList:get(i)
            local perkType = perkDef and safeCall(function()
                return perkDef:getType()
            end) or nil
            local parent = perkDef and safeCall(function()
                return perkDef:getParent()
            end) or nil
            if perkType and parent and parent ~= Perks.None and not isExcludedRestorePerk(perkType) then
                callback(perkType, perkDef)
            end
        end
    end
end

local function normalizeStringList(source)
    local result = {}
    local seen = {}
    if type(source) ~= "table" then
        return result
    end
    for _, value in ipairs(source) do
        value = tostring(value or "")
        if value ~= "" and not seen[value] then
            seen[value] = true
            table.insert(result, value)
        end
    end
    return result
end

local normalizedPools = setmetatable({}, { __mode = "k" })

function YeseMarketServer.NormalizeSkillRestorePool(pool)
    pool = type(pool) == "table" and pool or {}
    local rawSkills = type(pool.skills) == "table" and pool.skills or {}
    local rawOrder = normalizeStringList(pool.skillOrder)
    pool.recipes = normalizeStringList(pool.recipes)
    pool.autoRecipes = normalizeStringList(pool.autoRecipes)

    local removedExcluded = false
    local cleanSkills = {}
    for rawKey, row in pairs(rawSkills) do
        local id = tostring(rawKey or "")
        if isExcludedRestoreKey(rawKey) then
            removedExcluded = true
        elseif id ~= "" and type(row) == "table" then
            row.id = id
            row.name = tostring(row.name or id)
            row.level = math.max(0, math.floor(tonumber(row.level) or 0))
            row.totalXp = math.max(0, tonumber(row.totalXp) or 0)
            row.remainingXp = row.totalXp
            row.masteryXp = math.max(0, tonumber(row.masteryXp) or 0)
            row.remainingMasteryXp = row.masteryXp
            cleanSkills[id] = row
        end
    end

    local ordered = {}
    local orderSeen = {}
    for _, id in ipairs(rawOrder) do
        if isExcludedRestoreKey(id) then
            removedExcluded = true
        elseif cleanSkills[id] and not orderSeen[id] then
            orderSeen[id] = true
            table.insert(ordered, id)
        end
    end
    for id in pairs(cleanSkills) do
        if not orderSeen[id] then
            orderSeen[id] = true
            table.insert(ordered, id)
        end
    end

    pool.skills = cleanSkills
    pool.skillOrder = ordered
    pool.storedDay = math.floor(tonumber(pool.storedDay) or 0)
    pool.version = YeseMarket.Version or pool.version or 1
    normalizedPools[pool] = true
    return pool, removedExcluded
end

function YeseMarketServer.EnsureNormalizedSkillRestorePool(pool)
    if type(pool) == "table" and normalizedPools[pool] then
        return pool, false
    end
    return YeseMarketServer.NormalizeSkillRestorePool(pool)
end

local function playerKnownRecipes(player)
    local recipes = {}
    local seen = {}
    if not player or not player.getKnownRecipes then
        return recipes, false
    end
    local source = safeCall(function()
        return player:getKnownRecipes()
    end)
    if not source then
        return recipes, false
    end
    if source.size and source.get then
        local ok = pcall(function()
            for i = 0, source:size() - 1 do
                local recipe = tostring(source:get(i) or "")
                if recipe ~= "" and not seen[recipe] then
                    seen[recipe] = true
                    table.insert(recipes, recipe)
                end
            end
        end)
        if not ok then
            return {}, false
        end
        return recipes, true
    elseif type(source) == "table" then
        for _, value in ipairs(source) do
            local recipe = tostring(value or "")
            if recipe ~= "" and not seen[recipe] then
                seen[recipe] = true
                table.insert(recipes, recipe)
            end
        end
        return recipes, true
    end
    return recipes, false
end

local function recipeKnown(player, recipe)
    recipe = tostring(recipe or "")
    if recipe == "" or not player then
        return true
    end
    if player.isRecipeActuallyKnown then
        local known = safeCall(function()
            return player:isRecipeActuallyKnown(recipe)
        end)
        if known ~= nil then
            return known == true
        end
    end
    if player.getKnownRecipes then
        local source = safeCall(function()
            return player:getKnownRecipes()
        end)
        if source and source.contains then
            local known = safeCall(function()
                return source:contains(recipe)
            end)
            if known ~= nil then
                return known == true
            end
        end
    end
    return false
end

local function playerKnownRecipeSet(player)
    local list, ok = playerKnownRecipes(player)
    if not ok then
        return nil
    end
    local set = {}
    for _, recipe in ipairs(list) do
        set[recipe] = true
    end
    return set
end

local function learnRecipeFast(player, recipe)
    recipe = tostring(recipe or "")
    if recipe == "" then
        return
    end
    if player and player.learnRecipe then
        safeCall(function()
            player:learnRecipe(recipe)
        end)
    elseif player and player.getKnownRecipes then
        local known = safeCall(function()
            return player:getKnownRecipes()
        end)
        if known and known.add then
            safeCall(function()
                known:add(recipe)
            end)
        end
    end
end

local function learnRecipe(player, recipe)
    recipe = tostring(recipe or "")
    if recipe == "" or recipeKnown(player, recipe) then
        return false
    end
    learnRecipeFast(player, recipe)
    return recipeKnown(player, recipe)
end

local function syncKnownRecipes(player)
    if player and sendSyncPlayerFields then
        safeCall(function()
            sendSyncPlayerFields(player, 0x00000001)
        end)
    end
end

local function addRecipe(set, list, recipe)
    recipe = tostring(recipe or "")
    if recipe ~= "" and not set[recipe] then
        set[recipe] = true
        table.insert(list, recipe)
    end
end

local function farmingSeasonRecipes(set, list)
    if not farming_vegetableconf then
        pcall(require, "Farming/farming_vegetableconf")
    end
    local props = farming_vegetableconf and farming_vegetableconf.props
    if type(props) ~= "table" then
        return
    end
    for _, row in pairs(props) do
        if type(row) == "table" then
            addRecipe(set, list, row.seasonRecipe)
        end
    end
end

local function storedLevel(levels, perkType)
    if not perkType then
        return 0
    end
    return math.max(0, math.floor(tonumber(levels[perkId(perkType)]) or 0))
end

local function autoRecipeSetForLevels(levels)
    local set = {}
    local list = {}
    levels = type(levels) == "table" and levels or {}
    if Perks then
        if storedLevel(levels, Perks.Farming) >= 10 then
            farmingSeasonRecipes(set, list)
        end
        if storedLevel(levels, Perks.Mechanics) >= 10 then
            addRecipe(set, list, "Advanced Mechanics")
        end
        if storedLevel(levels, Perks.Mechanics) >= 9 then
            addRecipe(set, list, "Intermediate Mechanics")
        end
        if storedLevel(levels, Perks.Mechanics) >= 8 then
            addRecipe(set, list, "Basic Mechanics")
        end
        if storedLevel(levels, Perks.Electricity) >= 3 then
            addRecipe(set, list, "Generator")
        end
    end
    return set, list
end

local function currentPerkLevel(player, perkType)
    if not player or not player.getPerkLevel or not perkType then
        return 0
    end
    return math.max(0, math.floor(tonumber(safeCall(function()
        return player:getPerkLevel(perkType)
    end)) or 0))
end

local function currentPerkXp(player, perkType)
    if not player or not player.getXp or not perkType then
        return 0
    end
    local xp = safeCall(function()
        return player:getXp()
    end)
    if not xp then
        return 0
    end
    local current = math.max(0, tonumber(safeCall(function()
        return xp:getXP(perkType)
    end)) or 0)
    local nativeCap = beyondTenNativeCapXp(player, perkType)
    if nativeCap then
        return math.max(current, nativeCap)
    end
    return current
end

local function perkLevelFromXp(perkType, xp)
    xp = math.max(0, tonumber(xp) or 0)
    if xp <= 0 or not perkType or not perkType.getXpForLevel then
        return 0
    end
    local level = 0
    for i = 1, 10 do
        local threshold = safeCall(function()
            return perkType:getXpForLevel(i)
        end)
        threshold = tonumber(threshold)
        if threshold and xp + 0.001 >= threshold then
            level = i
        end
    end
    return level
end

local function addPerkXp(player, perkType, amount)
    amount = tonumber(amount) or 0
    if amount <= 0 or not player or not perkType then
        return 0
    end
    local xp = player.getXp and safeCall(function()
        return player:getXp()
    end) or nil
    if xp then
        local ok = pcall(function()
            if type(isServer) == "function" and isServer() == true then
                -- amount 已在 RestoreSkillPool 按当前角色加成换算；这里不能让原版
                -- AddXP 再次套用职业/特质/书籍/沙盒加成，否则会少量恢复。
                xp:AddXP(perkType, amount, false, false, true, false)
            else
                xp:AddXP(perkType, amount, false, false, false, false)
            end
        end)
        if ok then
            return amount
        end
    end
    if addXp then
        local ok = pcall(function()
            addXp(player, perkType, amount)
        end)
        if ok then
            return amount
        end
    end
    return 0
end

local function applyAutoRecipes(player)
    local learned = 0
    if getScriptManager then
        safeCall(function()
            getScriptManager():checkAutoLearn(player)
        end)
    end
    local modifier = 0
    if player and player.isInventive and safeCall(function()
        return player:isInventive()
    end) == true then
        modifier = 1
    end
    if Perks then
        if currentPerkLevel(player, Perks.Farming) + modifier > 9 then
            local set, recipes = {}, {}
            farmingSeasonRecipes(set, recipes)
            for _, recipe in ipairs(recipes) do
                if learnRecipe(player, recipe) then
                    learned = learned + 1
                end
            end
        end
        if currentPerkLevel(player, Perks.Mechanics) + modifier > 9 then
            if learnRecipe(player, "Advanced Mechanics") then
                learned = learned + 1
            end
        end
        if currentPerkLevel(player, Perks.Mechanics) + modifier > 8 then
            if learnRecipe(player, "Intermediate Mechanics") then
                learned = learned + 1
            end
        end
        if currentPerkLevel(player, Perks.Mechanics) + modifier > 7 then
            if learnRecipe(player, "Basic Mechanics") then
                learned = learned + 1
            end
        end
        if currentPerkLevel(player, Perks.Electricity) + modifier > 2 then
            if learnRecipe(player, "Generator") then
                learned = learned + 1
            end
        end
    end
    return learned
end

local function addSkillOrder(skillOrder, seen, id)
    id = tostring(id or "")
    if id ~= "" and not seen[id] then
        seen[id] = true
        table.insert(skillOrder, id)
    end
end

local function copyRecipeList(source, target, seen, bucket, bucketName)
    for _, recipe in ipairs(source or {}) do
        recipe = tostring(recipe or "")
        if recipe ~= "" and not bucket[recipe] then
            addRecipe(seen, target, recipe)
            bucket[recipe] = bucketName
        end
    end
end

local function combinedStoredRecipes(pool)
    local set = {}
    local recipes = {}
    for _, recipe in ipairs(pool.recipes or {}) do
        addRecipe(set, recipes, recipe)
    end
    for _, recipe in ipairs(pool.autoRecipes or {}) do
        addRecipe(set, recipes, recipe)
    end
    return recipes
end

-- 创建起点与加成折算（借鉴 Skill Recovery Journal 的写入/读取模型）：
-- 创建时职业/特质白送的技能等级与配方直接从角色定义重算，不依赖任何快照
-- 或死亡事件时序，SP/MP/专用服结果一致；存储时把赚取经验除以角色的经验
-- 加成系数折成“无加成等效经验”（unBoost），恢复时按当前角色的加成系数
-- 乘回（reBoost），反复自杀重建角色无法把白送进度叠加进池。
local function boostLevelValue(value)
    if value == nil then
        return 0
    end
    if type(value) ~= "number" and value.intValue then
        local ok, result = pcall(function()
            return value:intValue()
        end)
        if ok and tonumber(result) then
            return math.max(0, math.floor(tonumber(result) or 0))
        end
    end
    return math.max(0, math.floor(tonumber(value) or 0))
end

local function accumulateXpBoosts(target, boosts)
    if not boosts then
        return
    end
    local source = boosts
    if type(source) ~= "table" and transformIntoKahluaTable then
        source = safeCall(function()
            return transformIntoKahluaTable(boosts)
        end)
    end
    if type(source) ~= "table" then
        return
    end
    for perk, levelValue in pairs(source) do
        local id = perkId(perk)
        local level = boostLevelValue(levelValue)
        if id ~= "" and level > 0 then
            target[id] = (target[id] or 0) + level
        end
    end
end

local function accumulateGrantedRecipes(target, recipes)
    if not recipes then
        return
    end
    if type(recipes) == "table" then
        for _, recipe in ipairs(recipes) do
            recipe = tostring(recipe or "")
            if recipe ~= "" then
                target[recipe] = true
            end
        end
        return
    end
    if recipes.size and recipes.get then
        for i = 0, recipes:size() - 1 do
            local recipe = tostring(safeCall(function()
                return recipes:get(i)
            end) or "")
            if recipe ~= "" then
                target[recipe] = true
            end
        end
    end
end

-- 返回 creationLevels（perkId -> 白送等级）与 creationRecipes（白送配方集合）
local function creationBaseline(player)
    local levels = {}
    local recipes = {}
    local desc = player and player.getDescriptor and safeCall(function()
        return player:getDescriptor()
    end) or nil
    local professionId = desc and desc.getCharacterProfession and safeCall(function()
        return desc:getCharacterProfession()
    end) or nil
    if professionId and CharacterProfessionDefinition and CharacterProfessionDefinition.getCharacterProfessionDefinition then
        local profDef = safeCall(function()
            return CharacterProfessionDefinition.getCharacterProfessionDefinition(professionId)
        end)
        if profDef then
            if profDef.getXpBoosts then
                accumulateXpBoosts(levels, safeCall(function()
                    return profDef:getXpBoosts()
                end))
            end
            if profDef.getGrantedRecipes then
                accumulateGrantedRecipes(recipes, safeCall(function()
                    return profDef:getGrantedRecipes()
                end))
            end
        end
    end
    local traits = player and player.getCharacterTraits and safeCall(function()
        return player:getCharacterTraits()
    end) or nil
    local knownTraits = traits and traits.getKnownTraits and safeCall(function()
        return traits:getKnownTraits()
    end) or nil
    if knownTraits and knownTraits.size and knownTraits.get then
        for i = 0, knownTraits:size() - 1 do
            local trait = safeCall(function()
                return knownTraits:get(i)
            end)
            if trait and CharacterTraitDefinition and CharacterTraitDefinition.getCharacterTraitDefinition then
                local traitDef = safeCall(function()
                    return CharacterTraitDefinition.getCharacterTraitDefinition(trait)
                end)
                if traitDef then
                    if traitDef.getXpBoosts then
                        accumulateXpBoosts(levels, safeCall(function()
                            return traitDef:getXpBoosts()
                        end))
                    end
                    if traitDef.getGrantedRecipes then
                        accumulateGrantedRecipes(recipes, safeCall(function()
                            return traitDef:getGrantedRecipes()
                        end))
                    end
                end
            end
        end
    end
    return levels, recipes
end

local function totalXpForPerkLevel(perkType, level)
    level = math.max(0, math.min(10, math.floor(tonumber(level) or 0)))
    if level <= 0 or not perkType then
        return 0
    end
    local value = safeCall(function()
        return perkType:getTotalXpForLevel(level)
    end)
    if tonumber(value) then
        return math.max(0, tonumber(value))
    end
    local perkDef = getPerkDef(perkType)
    if perkDef then
        value = safeCall(function()
            return perkDef:getTotalXpForLevel(level)
        end)
        if tonumber(value) then
            return math.max(0, tonumber(value))
        end
    end
    value = safeCall(function()
        return perkType:getXpForLevel(level)
    end)
    if tonumber(value) then
        return math.max(0, tonumber(value))
    end
    return 0
end

local function hasNamedTrait(player, traitName)
    if not player or not player.hasTrait or not CharacterTrait then
        return false
    end
    local trait = CharacterTrait[traitName]
    if not trait then
        return false
    end
    return safeCall(function()
        return player:hasTrait(trait)
    end) == true
end

local function perkIs(perkType, name)
    return perkType ~= nil and Perks ~= nil and Perks[name] ~= nil and perkType == Perks[name]
end

local function excludedFromSpeedReduction(perkType)
    return perkIs(perkType, "Sprinting") or perkIs(perkType, "Fitness") or perkIs(perkType, "Strength")
end

local function excludedFromSpeedIncrease(perkType)
    return perkIs(perkType, "Fitness") or perkIs(perkType, "Strength")
end

local function perkParentIs(perkType, name)
    local parent = perkType and perkType.getParent and safeCall(function()
        return perkType:getParent()
    end) or nil
    return parent ~= nil and Perks ~= nil and Perks[name] ~= nil and parent == Perks[name]
end

-- 与原版 AddXP 相同口径的经验加成系数（职业/特质 boost × 学习类特质）
local function xpGainMultiplier(player, perkType)
    local multi = 1
    if hasNamedTrait(player, "FAST_LEARNER") and not excludedFromSpeedIncrease(perkType) then
        multi = multi * 1.3
    end
    if hasNamedTrait(player, "SLOW_LEARNER") and not excludedFromSpeedReduction(perkType) then
        multi = multi * 0.7
    end
    if hasNamedTrait(player, "PACIFIST") and (perkParentIs(perkType, "Combat") or perkIs(perkType, "Aiming")) then
        multi = multi * 0.75
    end
    if hasNamedTrait(player, "CRAFTY") and perkParentIs(perkType, "Crafting") then
        multi = multi * 1.3
    end

    local boostId = 0
    local xp = player and player.getXp and safeCall(function()
        return player:getXp()
    end) or nil
    if xp and xp.getPerkBoost then
        boostId = math.floor(tonumber(safeCall(function()
            return xp:getPerkBoost(perkType)
        end)) or 0)
    end
    if boostId <= 0 then
        if not excludedFromSpeedReduction(perkType) then
            multi = multi * 0.25
        end
    elseif boostId == 1 then
        if perkIs(perkType, "Sprinting") then
            multi = multi * 1.25
        end
    elseif boostId == 2 then
        if not excludedFromSpeedIncrease(perkType) then
            multi = multi * 1.33
        end
    elseif not excludedFromSpeedIncrease(perkType) then
        multi = multi * 1.66
    end
    if multi <= 0 then
        multi = 1
    end
    return multi
end

local function skillRestoreStorePercent()
    local percent = math.floor(tonumber(C.SKILL_RESTORE_PERCENT) or 100)
    if percent < 0 then
        return 0
    end
    if percent > 100 then
        return 100
    end
    return percent
end

-- 角色当前“无加成等效”赚取经验：扣除创建白送起点和媒体（广播/电视/录像带）
-- 经验后除以加成系数。媒体经验每条命都可重复观看再拿一次，不入库。
local function earnedNormalizedXp(player, perkType, creationLevels, id, mediaPerks)
    local totalXp = currentPerkXp(player, perkType)
    local startXp = totalXpForPerkLevel(perkType, creationLevels and creationLevels[id] or 0)
    local multi = xpGainMultiplier(player, perkType)
    local mediaXp = 0
    if mediaPerks then
        -- 跟踪记录的是实际落地量（与 getXP 同口径），直接扣除
        mediaXp = math.max(0, tonumber(mediaPerks[id]) or 0)
    end
    return math.max(0, totalXp - startXp - mediaXp) / multi, startXp, multi
end

-- 广播/录像带经验跟踪：Events.AddXP 在 GameClient 存在时（co-op 主机）不触发，
-- 改为包装 ISRadioInteractions 单例的 checkPlayer 标记上下文 + 包装全局 addXp，
-- 以前后差值记录实际落地量（与 getXP 同口径）——满级提前返回、maxXP 封顶、
-- 健身营养阻断、力量蛋白质缩放、技能书/沙盒倍率全部自动按真实落地值记账。
-- 账本按角色存活时长倒退判新生命并重置（同 SRJ reconcileLedgerAge），不依赖死亡事件。
local function excludeMediaXpEnabled()
    return C.SKILL_RESTORE_EXCLUDE_MEDIA ~= false
end

local function mediaXpPerks(player, pdata)
    local hours = 0
    if player and player.getHoursSurvived then
        hours = math.max(0, tonumber(safeCall(function()
            return player:getHoursSurvived()
        end)) or 0)
    end
    local ledger = type(pdata.skillRestoreMediaXp) == "table" and pdata.skillRestoreMediaXp or nil
    local lastHours = ledger and tonumber(ledger.hours) or 0
    local mediaChanged = false
    if not ledger or hours < lastHours then
        if ledger and type(ledger.perks) == "table" and hasExcludedMediaPerks(ledger.perks) then
            mediaChanged = true
        end
        local freshPerks = {}
        prunedMediaPerks[freshPerks] = true
        ledger = { hours = hours, perks = freshPerks }
    else
        local prunedPerks, prunedChanged = pruneExcludedMediaPerks(ledger.perks)
        ledger.perks = prunedPerks
        mediaChanged = prunedChanged
    end
    ledger.hours = math.max(hours, lastHours)
    pdata.skillRestoreMediaXp = ledger
    return ledger.perks, mediaChanged
end

local broadcastContext = false

local function recordBroadcastXp(player, perkType, amount)
    amount = tonumber(amount) or 0
    if amount <= 0 or not perkType or isExcludedRestorePerk(perkType) then
        return
    end
    if not YeseMarketServer.IsPlayerObject(player) then
        return
    end
    if player.isAnimal and safeCall(function()
        return player:isAnimal()
    end) == true then
        return
    end
    local pdata = YeseMarketServer.PlayerData(player)
    local perks = mediaXpPerks(player, pdata)
    local id = perkId(perkType)
    perks[id] = math.max(0, tonumber(perks[id]) or 0) + amount
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
end

local function installBroadcastXpTracking()
    if type(addXp) == "function" and not YeseMarketServer.BroadcastAddXpWrapped then
        YeseMarketServer.BroadcastAddXpWrapped = true
        local originalAddXp = addXp
        addXp = function(player, perk, amount, ...)
            if not broadcastContext or not excludeMediaXpEnabled() then
                return originalAddXp(player, perk, amount, ...)
            end
            local function currentXp()
                if not player or not player.getXp then
                    return nil
                end
                return safeCall(function()
                    local xp = player:getXp()
                    return xp and xp:getXP(perk) or nil
                end)
            end
            local before = currentXp()
            local result = originalAddXp(player, perk, amount, ...)
            local after = currentXp()
            if tonumber(before) and tonumber(after) then
                local landed = tonumber(after) - tonumber(before)
                if landed > 0.0001 then
                    local ok, err = pcall(recordBroadcastXp, player, perk, landed)
                    if not ok then
                        print("[YeseMarket][SkillRestore] media xp track failed: " .. tostring(err))
                    end
                end
            end
            return result
        end
    end
    if not YeseMarketServer.BroadcastCheckPlayerWrapped
            and ISRadioInteractions and ISRadioInteractions.getInstance then
        local ok, err = pcall(function()
            local interactions = ISRadioInteractions:getInstance()
            if interactions and interactions.checkPlayer then
                YeseMarketServer.BroadcastCheckPlayerWrapped = true
                local originalCheckPlayer = interactions.checkPlayer
                interactions.checkPlayer = function(...)
                    broadcastContext = true
                    local callOk, callErr = pcall(originalCheckPlayer, ...)
                    broadcastContext = false
                    if not callOk then
                        print("[YeseMarket][SkillRestore] broadcast checkPlayer error: " .. tostring(callErr))
                    end
                end
            end
        end)
        if not ok then
            print("[YeseMarket][SkillRestore] broadcast wrap install failed: " .. tostring(err))
        end
    end
end

-- 等全部 Lua 加载完再挂包装（与 SRJ 的 OnGameBoot 挂钩同一时机）
if Events and Events.OnGameBoot then
    Events.OnGameBoot.Add(installBroadcastXpTracking)
end

local function mergeStoredSkillRow(existing, current)
    existing = type(existing) == "table" and existing or {}
    current = type(current) == "table" and current or {}
    local storedLevelValue = math.max(0, math.floor(tonumber(existing.level) or 0))
    local storedXpValue = math.max(0, tonumber(existing.totalXp) or 0)
    local currentLevelValue = math.max(0, math.floor(tonumber(current.level) or 0))
    local currentXpValue = math.max(0, tonumber(current.totalXp) or 0)
    local storedMasteryValue = math.max(0, tonumber(existing.masteryXp) or 0)
    local currentMasteryValue = math.max(0, tonumber(current.masteryXp) or 0)
    local totalXp = math.max(storedXpValue, currentXpValue)
    return {
        id = tostring(current.id or existing.id or ""),
        name = tostring(current.name or existing.name or current.id or existing.id or ""),
        level = math.max(storedLevelValue, currentLevelValue),
        totalXp = totalXp,
        remainingXp = totalXp,
        masteryXp = math.max(storedMasteryValue, currentMasteryValue),
        remainingMasteryXp = math.max(storedMasteryValue, currentMasteryValue),
    }
end

local function mergeSkillRestorePool(player, pdata)
    local existingPool = YeseMarketServer.NormalizeSkillRestorePool(pdata.skillRestorePool)
    local creationLevels, creationRecipes = creationBaseline(player)
    local mediaPerks = excludeMediaXpEnabled() and mediaXpPerks(player, pdata) or nil
    local storePercent = skillRestoreStorePercent() / 100
    local skills = {}
    local skillOrder = {}
    local orderSeen = {}
    local currentLevels = {}

    for _, id in ipairs(existingPool.skillOrder or {}) do
        local row = existingPool.skills[id]
        if row then
            skills[id] = mergeStoredSkillRow(row, row)
            addSkillOrder(skillOrder, orderSeen, id)
        end
    end

    forEachStoredPerk(function(perkType, perkDef)
        local id = perkId(perkType)
        local earnedXp = earnedNormalizedXp(player, perkType, creationLevels, id, mediaPerks) * storePercent
        local multi = xpGainMultiplier(player, perkType)
        local masteryXp = beyondTenMasteryXp(player, perkType) / multi * storePercent
        local level = perkLevelFromXp(perkType, earnedXp)
        local current = {
            id = id,
            name = perkName(perkType, perkDef, id),
            level = level,
            totalXp = earnedXp,
            masteryXp = masteryXp,
        }
        skills[id] = mergeStoredSkillRow(skills[id], current)
        currentLevels[id] = level
        addSkillOrder(skillOrder, orderSeen, id)
    end)

    local autoSet = autoRecipeSetForLevels(currentLevels)
    local paidRecipes = {}
    local autoRecipes = {}
    local paidSeen = {}
    local autoSeen = {}
    local bucket = {}
    copyRecipeList(existingPool.recipes, paidRecipes, paidSeen, bucket, "paid")
    copyRecipeList(existingPool.autoRecipes, autoRecipes, autoSeen, bucket, "auto")

    for _, recipe in ipairs(playerKnownRecipes(player)) do
        if not bucket[recipe] and not creationRecipes[recipe] then
            if autoSet[recipe] then
                addRecipe(autoSeen, autoRecipes, recipe)
                bucket[recipe] = "auto"
            else
                addRecipe(paidSeen, paidRecipes, recipe)
                bucket[recipe] = "paid"
            end
        end
    end

    return YeseMarketServer.NormalizeSkillRestorePool({
        storedDay = YeseMarketServer.CurrentDay and math.floor(YeseMarketServer.CurrentDay()) or 0,
        skills = skills,
        skillOrder = skillOrder,
        recipes = paidRecipes,
        autoRecipes = autoRecipes,
    })
end

local function skillRestoreState(player, pool, pdata)
    local poolChanged = false
    pool, poolChanged = YeseMarketServer.EnsureNormalizedSkillRestorePool(pool)
    local creationLevels = creationBaseline(player)
    local mediaPerks, mediaChanged = nil, false
    if pdata then
        if excludeMediaXpEnabled() then
            mediaPerks, mediaChanged = mediaXpPerks(player, pdata)
        else
            mediaChanged = pruneLegacyMediaLedgerIfPresent(pdata)
        end
    end
    local rows = {}
    local totalSkillXp = 0
    local remainingSkillXp = 0
    for _, id in ipairs(pool.skillOrder or {}) do
        local row = pool.skills[id]
        local perkType = row and perkFromId(id) or nil
        if row and not isExcludedRestorePerk(perkType, id) then
            local earned, startXp, multi = 0, 0, 1
            if perkType then
                earned, startXp, multi = earnedNormalizedXp(player, perkType, creationLevels, id, mediaPerks)
            end
            local currentMastery = beyondTenMasteryXp(player, perkType) / multi
            local available = math.max(0, (row.totalXp or 0) - earned)
            local availableMastery = math.max(0, (row.masteryXp or 0) - currentMastery)
            local restoredMastery = (row.masteryXp or 0) * multi
            local level = math.max(row.level or 0, perkLevelFromXp(perkType, startXp + (row.totalXp or 0) * multi),
                beyondTenStoredLevel(perkType, restoredMastery))
            totalSkillXp = totalSkillXp + (row.totalXp or 0) + (row.masteryXp or 0)
            remainingSkillXp = remainingSkillXp + available + availableMastery
            table.insert(rows, {
                id = id,
                name = row.name or id,
                level = level,
                totalXp = math.floor((row.totalXp or 0) + (row.masteryXp or 0) + 0.5),
                remainingXp = math.floor(available + availableMastery + 0.5),
            })
        end
    end

    local remainingRecipes = 0
    local allRecipes = combinedStoredRecipes(pool)
    for _, recipe in ipairs(allRecipes) do
        if not recipeKnown(player, recipe) then
            remainingRecipes = remainingRecipes + 1
        end
    end

    return {
        storedDay = pool.storedDay or 0,
        totalSkillXp = math.floor(totalSkillXp + 0.5),
        remainingSkillXp = math.floor(remainingSkillXp + 0.5),
        totalRecipes = #allRecipes,
        remainingRecipes = remainingRecipes,
        autoRecipes = #(pool.autoRecipes or {}),
        skills = rows,
    }, (poolChanged or mediaChanged)
end

function YeseMarketServer.SkillRestorePlayerState(player, pdata)
    pdata = pdata or YeseMarketServer.PlayerData(player)
    local poolChanged = false
    pdata.skillRestorePool, poolChanged = YeseMarketServer.EnsureNormalizedSkillRestorePool(pdata.skillRestorePool)
    -- 旧版快照基线字段已废弃（创建起点改为定义重算）
    pdata.skillRestoreBaseline = nil
    pdata.skillRestoreCharDead = nil
    local state, stateChanged = skillRestoreState(player, pdata.skillRestorePool, pdata)
    if (poolChanged or stateChanged) and player and YeseMarketServer.Transmit and YeseMarketServer.PlayerKey then
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    end
    return state
end

function YeseMarketServer.StoreSkillRestorePool(player, args)
    if not YeseMarketServer.IsPlayerObject(player) then
        return
    end
    local data = YeseMarketServer.PlayerData(player)
    data.skillRestorePool = mergeSkillRestorePool(player, data)
    local storedRecipes = combinedStoredRecipes(data.skillRestorePool)
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    YeseMarketServer.Reply(player, "SkillRestoreStored", { tostring(#(data.skillRestorePool.skillOrder or {})), tostring(#storedRecipes) }, { player = true })
end

function YeseMarketServer.RestoreSkillPool(player, args)
    if not YeseMarketServer.IsPlayerObject(player) then
        return
    end
    local data = YeseMarketServer.PlayerData(player)
    local pool, poolChanged = YeseMarketServer.EnsureNormalizedSkillRestorePool(data.skillRestorePool)
    data.skillRestorePool = pool
    local creationLevels = creationBaseline(player)
    local mediaPerks, mediaChanged = nil, false
    if excludeMediaXpEnabled() then
        mediaPerks, mediaChanged = mediaXpPerks(player, data)
    else
        mediaChanged = pruneLegacyMediaLedgerIfPresent(data)
    end
    local dirty = poolChanged or mediaChanged
    local multipliers = {}
    local current = {}
    local currentMastery = {}
    local availableSkillXp = 0
    for _, id in ipairs(pool.skillOrder or {}) do
        local perkType = perkFromId(id)
        if perkType and not isExcludedRestorePerk(perkType, id) then
            local earned, _, multi = earnedNormalizedXp(player, perkType, creationLevels, id, mediaPerks)
            current[id] = earned
            multipliers[id] = multi
            local row = pool.skills[id]
            if row then
                currentMastery[id] = beyondTenMasteryXp(player, perkType) / multi
                availableSkillXp = availableSkillXp
                    + math.max(0, (row.totalXp or 0) - (current[id] or 0))
                    + math.max(0, (row.masteryXp or 0) - (currentMastery[id] or 0))
            end
        end
    end

    local knownSet = playerKnownRecipeSet(player)
    local missingRecipes = {}
    for _, recipe in ipairs(combinedStoredRecipes(pool)) do
        if recipe ~= "" then
            local known = knownSet and knownSet[recipe] or (knownSet == nil and recipeKnown(player, recipe))
            if not known then
                missingRecipes[#missingRecipes + 1] = recipe
            end
        end
    end
    local availableRecipes = #missingRecipes

    if availableSkillXp <= 0.001 and availableRecipes <= 0 then
        if dirty and YeseMarketServer.Transmit and YeseMarketServer.PlayerKey then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        YeseMarketServer.Reply(player, "SkillRestoreSkillsNothing", nil, { player = true })
        return
    end

    local restoreCost = math.max(1, math.floor(tonumber(C.SKILL_RESTORE_COST) or 1000))
    local WH_Storage = require "Core/WH_Storage"
    if YeseMarketServer.GetCoins(player) < restoreCost then
        if dirty and YeseMarketServer.Transmit and YeseMarketServer.PlayerKey then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        YeseMarketServer.Reply(player, "SkillRestoreNoMoney", { tostring(restoreCost) }, { player = true })
        return
    end

    local accKey = YeseMarketServer.PlayerName(player)
    local restored = 0
    local restoredRecipes = 0
    local replyNothing = false
    local txOk = WH_Storage.runBusinessTx(accKey, "skill_restore", function()
        local okPay, _, payStatus = YeseMarketServer.Pay(player, restoreCost, "skill_restore")
        if not okPay then
            return payStatus == "review" and "review" or "failed"
        end
    for _, id in ipairs(pool.skillOrder or {}) do
        local row = pool.skills[id]
        local perkType = perkFromId(id)
        if row and perkType and not isExcludedRestorePerk(perkType, id) then
            local missing = math.max(0, (row.totalXp or 0) - (current[id] or 0))
            if missing > 0.001 then
                -- 存的是无加成等效经验，恢复时按当前角色加成系数乘回
                local grant = missing * (multipliers[id] or 1)
                local added = addPerkXp(player, perkType, grant)
                if added > 0 then
                    current[id] = (current[id] or 0) + added / (multipliers[id] or 1)
                    restored = restored + added
                end
            end
            local masteryMissing = math.max(0, (row.masteryXp or 0) - (currentMastery[id] or 0))
            if masteryMissing > 0.001 then
                local masteryAdded = addBeyondTenMasteryXp(player, perkType, masteryMissing * (multipliers[id] or 1))
                if masteryAdded > 0 then
                    currentMastery[id] = (currentMastery[id] or 0) + masteryAdded / (multipliers[id] or 1)
                    restored = restored + masteryAdded
                    syncBeyondTenMastery(player, perkType)
                end
            end
        end
    end

    restoredRecipes = applyAutoRecipes(player) or 0
    if #missingRecipes > 0 then
        -- Unconditionally refresh after applyAutoRecipes (checkAutoLearn may add recipes without incrementing restoredRecipes).
        local beforeSet = playerKnownRecipeSet(player)
        if beforeSet == nil then
            -- Bulk read failed: fall back to original per-recipe check/learn path.
            for _, recipe in ipairs(missingRecipes) do
                if learnRecipe(player, recipe) then
                    restoredRecipes = restoredRecipes + 1
                end
            end
        else
            local attempted = {}
            local attemptedSeen = {}
            for _, recipe in ipairs(missingRecipes) do
                if recipe ~= "" and not beforeSet[recipe] and not attemptedSeen[recipe] then
                    attemptedSeen[recipe] = true
                    attempted[#attempted + 1] = recipe
                    learnRecipeFast(player, recipe)
                end
            end
            if #attempted > 0 then
                local afterSet = playerKnownRecipeSet(player)
                for _, recipe in ipairs(attempted) do
                    local learned = afterSet and afterSet[recipe] or (afterSet == nil and recipeKnown(player, recipe))
                    if learned then
                        restoredRecipes = restoredRecipes + 1
                    end
                end
            end
        end
    end

    if restoredRecipes > 0 then
        syncKnownRecipes(player)
    end

        if restored <= 0.001 and restoredRecipes <= 0 then
            replyNothing = true
            local _, okRef, _, refStatus = YeseMarketServer.AddCoins(player, restoreCost, "skill_restore_refund")
            if not okRef or refStatus == "review" then
                return "review"
            end
            return "failed"
        end

        if YeseMarketServer.RecordPlayerFlow then
            YeseMarketServer.RecordPlayerFlow(player, "out", "skill_restore", "YeseMarket.SkillRestore", 1, restoreCost, {
                xp = math.floor(restored + 0.5),
                recipes = restoredRecipes,
            })
        end
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        return "ok"
    end)

    if replyNothing then
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        YeseMarketServer.Reply(player, "SkillRestoreSkillsNothing", nil, { player = true })
        return
    end
    if not txOk then
        if dirty and YeseMarketServer.Transmit and YeseMarketServer.PlayerKey then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        YeseMarketServer.Reply(player, "SkillRestoreNoMoney", { tostring(restoreCost) }, { player = true })
        return
    end
    YeseMarketServer.Reply(player, "SkillRestoreSkillsDone", { tostring(math.floor(restored + 0.5)), tostring(restoredRecipes), tostring(restoreCost) }, { player = true })
end

function YeseMarketServer.RestoreRecipePool(player, args)
    return YeseMarketServer.RestoreSkillPool(player, args)
end
