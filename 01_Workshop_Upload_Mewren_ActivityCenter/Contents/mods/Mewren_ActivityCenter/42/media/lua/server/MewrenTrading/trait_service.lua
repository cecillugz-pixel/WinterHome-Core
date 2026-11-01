require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/trait_rules"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/state_sync"

YeseMarketServer = YeseMarketServer or {}
if YeseMarketServer.TraitsLoaded then
    return
end
YeseMarketServer.TraitsLoaded = true

local C = YeseMarketServer.Const
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}
local TraitUtil = YeseMarket and YeseMarket.Traits or {}

local function traitUtilReady()
    return TraitUtil and TraitUtil.ResolveTrait and TraitUtil.RollCandidates and TraitUtil.RollPrice
end

local function traitShopEnabled()
    return C.TRAIT_SHOP_ENABLED == true
end

local function resolveTrait(traitId)
    if not TraitUtil.ResolveTrait then
        return nil, nil, nil
    end
    local traitDef, traitType, id = TraitUtil.ResolveTrait(traitId)
    return traitDef, traitType, id
end

local function traitName(info, fallback)
    if info and info.name and tostring(info.name) ~= "" then
        return tostring(info.name)
    end
    return tostring(fallback or "")
end

local function playerKey(player)
    return YeseMarketServer.PlayerKey(player)
end

local function pendingFor(player)
    local data = YeseMarketServer.PlayerData(player)
    local pending = data and data.traitRollPending or nil
    if type(pending) ~= "table" then
        return nil
    end
    return pending
end

-- pending 持久化在 PlayerData 桶里而不是内存表：
-- 内存表在服务器重启后丢失，已扣费的未确认 roll 会被吞掉、玩家无法确认也无法重 roll
local function setPending(player, pending)
    local data = YeseMarketServer.PlayerData(player)
    if not data then
        return
    end
    if pending then
        data.traitRollPending = pending
    else
        data.traitRollPending = nil
    end
    YeseMarketServer.Transmit(playerKey(player))
end

local function makeNonce(player, traitId)
    local roll = 0
    if ZombRand then
        roll = ZombRand(1000000000)
    else
        roll = math.floor((tonumber(os and os.time and os.time()) or 0) % 1000000000)
    end
    return tostring(playerKey(player) or "") .. ":" .. tostring(traitId or "") .. ":" .. tostring(roll)
end

local function findCandidate(player, traitId)
    traitId = tostring(traitId or "")
    if traitId == "" or not traitUtilReady() then
        return nil
    end
    for _, row in ipairs(TraitUtil.RollCandidates(player) or {}) do
        if tostring(row.id or "") == traitId then
            return row
        end
    end
    return nil
end

local function currentRollPrice(player)
    local data = YeseMarketServer.PlayerData(player)
    if YeseMarketServer.NormalizeTraitShopCount and YeseMarketServer.NormalizeTraitShopCount(player, data) then
        YeseMarketServer.Transmit(playerKey(player))
    end
    return TraitUtil.RollPrice(data and data.traitShopAddedCount or 0)
end

local function shopTraitMap(data)
    if not data then
        return {}
    end
    data.traitShopAddedTraits = type(data.traitShopAddedTraits) == "table" and data.traitShopAddedTraits or {}
    return data.traitShopAddedTraits
end

local function shopTraitMapCount(data)
    local count = 0
    for _, enabled in pairs(shopTraitMap(data)) do
        if enabled == true then
            count = count + 1
        end
    end
    return count
end

local function ownedManageableCount(player)
    if not TraitUtil.OwnedManageableTraits then
        return nil
    end
    local ok, rows = pcall(function()
        return TraitUtil.OwnedManageableTraits(player)
    end)
    if ok and type(rows) == "table" then
        return #rows
    end
    return nil
end

local function copyShopTraitMap(data)
    local result = {}
    for traitId, enabled in pairs(shopTraitMap(data)) do
        traitId = tostring(traitId or "")
        if traitId ~= "" and enabled == true then
            result[traitId] = true
        end
    end
    return result
end

local function traitShopOwnedTraits(player)
    local rows = {}
    if not TraitUtil.OwnedManageableTraits then
        return rows
    end
    for _, row in ipairs(TraitUtil.OwnedManageableTraits(player) or {}) do
        local traitId = tostring(row and row.id or "")
        if traitId ~= "" then
            table.insert(rows, {
                id = traitId,
                name = tostring(row.name or traitId),
                description = tostring(row.description or ""),
                cost = math.floor(tonumber(row.cost) or 0),
            })
        end
    end
    return rows
end

function YeseMarketServer.TraitShopPlayerState(player, data)
    data = data or YeseMarketServer.PlayerData(player)
    return {
        traitShopAddedCount = math.max(0, math.floor(tonumber(data and data.traitShopAddedCount) or 0)),
        traitShopAddedTraits = copyShopTraitMap(data),
        traitShopOwnedTraits = traitShopOwnedTraits(player),
    }
end

local function attachTraitShopState(params, player, data)
    params = params or {}
    local state = YeseMarketServer.TraitShopPlayerState(player, data)
    params.traitShopAddedCount = state.traitShopAddedCount
    params.traitShopAddedTraits = state.traitShopAddedTraits
    params.traitShopOwnedTraits = state.traitShopOwnedTraits
    return params
end

function YeseMarketServer.NormalizeTraitShopCount(player, data)
    data = data or YeseMarketServer.PlayerData(player)
    if not data then
        return false
    end

    local changed = false
    local removedCount = 0
    local traits = shopTraitMap(data)
    if TraitUtil.PlayerHasTrait then
        for traitId, enabled in pairs(traits) do
            if enabled == true and not TraitUtil.PlayerHasTrait(player, traitId) then
                traits[traitId] = nil
                removedCount = removedCount + 1
                changed = true
            end
        end
    end

    local count = math.max(0, math.floor(tonumber(data.traitShopAddedCount) or 0))
    local trackedCount = shopTraitMapCount(data)
    if count < trackedCount then
        count = trackedCount
        changed = true
    end
    if removedCount > 0 then
        local lowered = math.max(trackedCount, count - removedCount)
        if lowered < count then
            count = lowered
            changed = true
        end
    end

    local ownedCount = ownedManageableCount(player)
    if ownedCount and count > ownedCount then
        count = ownedCount
        changed = true
    end

    if data.traitShopAddedCount ~= count then
        data.traitShopAddedCount = count
        changed = true
    end
    return changed
end

local function rememberShopTrait(data, traitId)
    traitId = tostring(traitId or "")
    if not data or traitId == "" then
        return
    end
    local traits = shopTraitMap(data)
    if traits[traitId] ~= true then
        traits[traitId] = true
        data.traitShopAddedCount = math.max(0, math.floor(tonumber(data.traitShopAddedCount) or 0)) + 1
    end
end

local function forgetShopTrait(data, traitId)
    traitId = tostring(traitId or "")
    if not data or traitId == "" then
        return false
    end
    local traits = shopTraitMap(data)
    local trackedCount = shopTraitMapCount(data)
    local count = math.max(0, math.floor(tonumber(data.traitShopAddedCount) or 0))
    if traits[traitId] == true then
        traits[traitId] = nil
        data.traitShopAddedCount = math.max(0, count - 1)
        return true
    end
    if count > trackedCount then
        data.traitShopAddedCount = math.max(0, count - 1)
        return true
    end
    return false
end

local function syncPlayerTraits(player, includeRecipes)
    if includeRecipes and player then
        pcall(function()
            player:applyCharacterTraitsRecipes()
        end)
    end
    if SyncXp then
        pcall(function()
            SyncXp(player)
        end)
    end
    if sendSyncPlayerFields then
        pcall(function()
            sendSyncPlayerFields(player, includeRecipes and 0x03 or 0x02)
        end)
    end
end

local function characterTraits(player)
    local ok, traits = pcall(function()
        return player:getCharacterTraits()
    end)
    if ok then
        return traits
    end
    return nil
end

local function intValue(value)
    if value == nil then
        return 0
    end
    local ok, result = pcall(function()
        return value:intValue()
    end)
    if ok and tonumber(result) then
        return math.floor(tonumber(result) or 0)
    end
    return math.floor(tonumber(value) or 0)
end

local function perkTotalXpForLevel(perk, level)
    if not perk then
        return nil
    end
    level = math.max(0, math.min(10, math.floor(tonumber(level) or 0)))
    local ok, total = pcall(function()
        return perk:getTotalXpForLevel(level)
    end)
    if ok and tonumber(total) then
        return tonumber(total)
    end
    if PerkFactory and PerkFactory.getPerk then
        local perkDef = nil
        ok, perkDef = pcall(function()
            return PerkFactory.getPerk(perk)
        end)
        if ok and perkDef then
            ok, total = pcall(function()
                return perkDef:getTotalXpForLevel(level)
            end)
            if ok and tonumber(total) then
                return tonumber(total)
            end
        end
    end
    return nil
end

local function playerPerkLevel(player, perk)
    if not player or not perk then
        return 0
    end
    local ok, level = pcall(function()
        return player:getPerkLevel(perk)
    end)
    if ok and tonumber(level) then
        return math.max(0, math.min(10, math.floor(tonumber(level) or 0)))
    end
    return 0
end

local function addPerkXp(player, perk, amount)
    amount = tonumber(amount) or 0
    if not player or not perk or amount == 0 then
        return false
    end
    local ok, xp = pcall(function()
        return player:getXp()
    end)
    if not ok or not xp then
        return false
    end
    ok = pcall(function()
        xp:AddXP(perk, amount, false, false, false, false)
    end)
    if ok then
        return true
    end
    ok = pcall(function()
        xp:AddXP(perk, amount, false)
    end)
    return ok == true
end

local function xpBoostTable(traitDef)
    if not traitDef then
        return nil
    end
    local ok, boosts = pcall(function()
        return traitDef:getXpBoosts()
    end)
    if not ok or not boosts then
        return nil
    end
    if transformIntoKahluaTable then
        local tableOk, tableBoosts = pcall(function()
            return transformIntoKahluaTable(boosts)
        end)
        if tableOk and type(tableBoosts) == "table" then
            return tableBoosts
        end
    end
    return nil
end

local function applyTraitSkillLevels(player, traitDef, direction)
    direction = direction or 1
    local boosts = xpBoostTable(traitDef)
    if type(boosts) ~= "table" then
        return false
    end

    local changed = false
    for perk, levelValue in pairs(boosts) do
        local levelDelta = intValue(levelValue) * direction
        if perk and levelDelta ~= 0 then
            local currentLevel = playerPerkLevel(player, perk)
            local targetLevel = math.max(0, math.min(10, currentLevel + levelDelta))
            if targetLevel ~= currentLevel then
                local currentXp = perkTotalXpForLevel(perk, currentLevel)
                local targetXp = perkTotalXpForLevel(perk, targetLevel)
                if currentXp ~= nil and targetXp ~= nil then
                    changed = addPerkXp(player, perk, targetXp - currentXp) or changed
                end
            end
        end
    end
    return changed
end

-- 烟鬼的尼古丁戒断值（NICOTINE_WITHDRAWAL）和 timeSinceLastSmoke 不会随特质移除
-- 自动消退：原版只有“带烟鬼特质吸烟”这一条清除路径，特质被移除后残留值会让
-- 压力惩罚永久存在；重新添加时过大的 timeSinceLastSmoke 又会让戒断瞬间拉满。
-- 增删烟鬼特质时一并重置这两个状态。
local function resetSmokerState(player)
    pcall(function()
        local stats = player:getStats()
        if stats and CharacterStat and CharacterStat.NICOTINE_WITHDRAWAL then
            stats:remove(CharacterStat.NICOTINE_WITHDRAWAL, CharacterStat.NICOTINE_WITHDRAWAL:getMaximumValue())
        end
    end)
    pcall(function()
        player:setTimeSinceLastSmoke(0)
    end)
end

local function isSmokerTrait(traitDef, traitId)
    if TraitUtil.TraitId and traitDef then
        local ok, id = pcall(function()
            return TraitUtil.TraitId(traitDef)
        end)
        if ok and tostring(id) == "Smoker" then
            return true
        end
    end
    return tostring(traitId) == "Smoker"
end

local function addTraitEffect(player, traitType)
    if not player or not traitType then
        return false
    end
    local traits = characterTraits(player)
    if not traits then
        return false
    end
    local ok = pcall(function()
        traits:add(traitType)
    end)
    pcall(function()
        player:modifyTraitXPBoost(traitType, false)
    end)
    return ok == true
end

local function removeTraitEffect(player, traitType)
    if not player or not traitType then
        return false
    end
    local traits = characterTraits(player)
    if not traits then
        return false
    end
    local ok = pcall(function()
        traits:remove(traitType)
    end)
    pcall(function()
        player:modifyTraitXPBoost(traitType, true)
    end)
    return ok == true
end

local function traitListSize(list)
    if not list then
        return 0
    end
    local ok, size = pcall(function()
        return list:size()
    end)
    if ok and tonumber(size) then
        return math.max(0, math.floor(tonumber(size) or 0))
    end
    if type(list) == "table" then
        return #list
    end
    return 0
end

local function traitListGet(list, index)
    if not list then
        return nil
    end
    local ok, value = pcall(function()
        return list:get(index)
    end)
    if ok and value ~= nil then
        return value
    end
    if type(list) == "table" then
        return list[index + 1] or list[index]
    end
    return nil
end

local function grantedIds(def)
    local ids = {}
    if not def then
        return ids
    end
    local ok, list = pcall(function()
        return def:getGrantedTraits()
    end)
    if not ok or not list then
        return ids
    end
    for i = 0, traitListSize(list) - 1 do
        local traitType = traitListGet(list, i)
        if traitType then
            local id = TraitUtil.TraitId and TraitUtil.TraitId(traitType) or tostring(traitType)
            if id and id ~= "" then
                table.insert(ids, id)
            end
        end
    end
    return ids
end

local function isGrantedByOtherSource(player, grantedId, removedId)
    grantedId = tostring(grantedId or "")
    removedId = tostring(removedId or "")
    if grantedId == "" then
        return false
    end
    if TraitUtil.IsProfessionGranted and TraitUtil.IsProfessionGranted(player, grantedId) then
        return true
    end
    for _, row in ipairs(TraitUtil.OwnedManageableTraits and TraitUtil.OwnedManageableTraits(player) or {}) do
        local rowId = tostring(row.id or "")
        if rowId ~= "" and rowId ~= removedId then
            for _, otherGrantedId in ipairs(grantedIds(row.def)) do
                if tostring(otherGrantedId or "") == grantedId then
                    return true
                end
            end
        end
    end
    return false
end

local function applyTrait(player, traitId)
    local traitDef, traitType = resolveTrait(traitId)
    if not traitDef or not traitType then
        return nil
    end
    if not addTraitEffect(player, traitType) then
        return nil
    end
    if isSmokerTrait(traitDef, traitId) then
        resetSmokerState(player)
    end
    applyTraitSkillLevels(player, traitDef, 1)
    for _, grantedId in ipairs(grantedIds(traitDef)) do
        local grantedDef, grantedType = resolveTrait(grantedId)
        if grantedType then
            addTraitEffect(player, grantedType)
            applyTraitSkillLevels(player, grantedDef, 1)
        end
    end
    syncPlayerTraits(player, true)
    return TraitUtil.TraitInfo and TraitUtil.TraitInfo(traitDef) or { id = traitId }
end

local function removeTrait(player, traitId)
    local traitDef, traitType = resolveTrait(traitId)
    if not traitDef or not traitType then
        return nil
    end
    local info = TraitUtil.TraitInfo and TraitUtil.TraitInfo(traitDef) or { id = traitId }
    if not removeTraitEffect(player, traitType) then
        return nil
    end
    if isSmokerTrait(traitDef, traitId) then
        resetSmokerState(player)
    end
    applyTraitSkillLevels(player, traitDef, -1)
    for _, grantedId in ipairs(grantedIds(traitDef)) do
        if TraitUtil.PlayerHasTrait and TraitUtil.PlayerHasTrait(player, grantedId) and not isGrantedByOtherSource(player, grantedId, traitId) then
            local grantedDef, grantedType = resolveTrait(grantedId)
            if grantedType then
                removeTraitEffect(player, grantedType)
                applyTraitSkillLevels(player, grantedDef, -1)
            end
        end
    end
    syncPlayerTraits(player, false)
    return info
end

local function sendRollResult(player, pending, info, price)
    YeseMarketServer.SendToPlayer(player, S2C.TraitRollResult or "TraitRollResult", {
        nonce = pending and pending.nonce,
        trait = info,
        price = price or 0,
        addedCount = (YeseMarketServer.PlayerData(player) or {}).traitShopAddedCount or 0,
    })
    YeseMarketServer.SendPlayerState(player)
end

local function traitCandidateWeight(info)
    local weight = tonumber(info and info.rollWeight) or 1
    if weight <= 0 then
        return 0
    end
    return weight
end

local function pickTraitCandidate(candidates)
    local totalWeight = 0
    for _, info in ipairs(candidates or {}) do
        totalWeight = totalWeight + traitCandidateWeight(info)
    end
    if totalWeight <= 0 then
        return candidates and candidates[1] or nil
    end

    local roll = totalWeight
    if ZombRand then
        roll = (ZombRand(1000000) / 1000000) * totalWeight
    elseif math and math.random then
        roll = math.random() * totalWeight
    end

    local cursor = 0
    for _, info in ipairs(candidates or {}) do
        cursor = cursor + traitCandidateWeight(info)
        if roll <= cursor then
            return info
        end
    end
    return candidates and candidates[#candidates] or nil
end

local function rollTrait(player, existingNonce)
    if existingNonce then
        local current = pendingFor(player)
        if not current or tostring(current.nonce or "") ~= tostring(existingNonce or "") then
            YeseMarketServer.Reply(player, "TraitShopNoPending")
            return
        end
        setPending(player, nil)
    end
    if not traitShopEnabled() then
        YeseMarketServer.Reply(player, "TraitShopDisabled")
        return
    end
    if not traitUtilReady() then
        YeseMarketServer.Reply(player, "TraitShopInvalid")
        return
    end
    local candidates = TraitUtil.RollCandidates(player) or {}
    if #candidates <= 0 then
        YeseMarketServer.Reply(player, "TraitShopNoCandidates")
        return
    end
    local info = pickTraitCandidate(candidates)
    local traitId = tostring(info and info.id or "")
    if traitId == "" then
        YeseMarketServer.Reply(player, "TraitShopInvalid", nil, { player = true })
        return
    end
    local price = currentRollPrice(player)
    if not YeseMarketServer.Pay(player, price) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end
    local pending = {
        nonce = makeNonce(player, traitId),
        traitId = traitId,
    }
    setPending(player, pending)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "trait_roll", traitId, 1, price, {
            label = traitName(info, traitId),
        })
    end
    sendRollResult(player, pending, info, price)
end

function YeseMarketServer.RollRandomTrait(player, args)
    rollTrait(player, nil)
end

function YeseMarketServer.RerollRandomTrait(player, args)
    args = YeseMarketServer.CommandArgs(args)
    rollTrait(player, YeseMarketServer.SafeTrimmedString(args.nonce, 64))
end

function YeseMarketServer.CancelTraitRoll(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local current = pendingFor(player)
    local nonce = YeseMarketServer.SafeTrimmedString(args.nonce, 64)
    if current and (nonce == "" or tostring(current.nonce or "") == nonce) then
        setPending(player, nil)
    end
    YeseMarketServer.SendPlayerState(player)
end

function YeseMarketServer.ConfirmTraitRoll(player, args)
    if not traitShopEnabled() then
        YeseMarketServer.Reply(player, "TraitShopDisabled")
        return
    end
    if not traitUtilReady() then
        YeseMarketServer.Reply(player, "TraitShopInvalid")
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local current = pendingFor(player)
    local nonce = YeseMarketServer.SafeTrimmedString(args.nonce, 64)
    if not current or tostring(current.nonce or "") ~= nonce then
        YeseMarketServer.Reply(player, "TraitShopNoPending")
        return
    end
    local candidate = findCandidate(player, current.traitId)
    if not candidate then
        setPending(player, nil)
        YeseMarketServer.Reply(player, "TraitShopCandidateGone", nil, { player = true })
        return
    end
    local info = applyTrait(player, current.traitId)
    if not info then
        setPending(player, nil)
        YeseMarketServer.Reply(player, "TraitShopInvalid", nil, { player = true })
        return
    end
    local data = YeseMarketServer.PlayerData(player)
    rememberShopTrait(data, current.traitId)
    if YeseMarketServer.NormalizeTraitShopCount then
        YeseMarketServer.NormalizeTraitShopCount(player, data)
    end
    YeseMarketServer.Transmit(playerKey(player))
    setPending(player, nil)
    local params = attachTraitShopState({ traitName(info, current.traitId) }, player, data)
    params.traitId = current.traitId
    YeseMarketServer.Reply(player, "TraitShopAdded", params, { player = true })
end

function YeseMarketServer.RemoveTrait(player, args)
    if not traitShopEnabled() then
        YeseMarketServer.Reply(player, "TraitShopDisabled")
        return
    end
    if not traitUtilReady() then
        YeseMarketServer.Reply(player, "TraitShopInvalid")
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local traitId = YeseMarketServer.SafeTrimmedString(args.id or args.traitId, 64)
    if traitId == "" or not TraitUtil.IsManageableOwnedTrait or not TraitUtil.IsManageableOwnedTrait(player, traitId) then
        YeseMarketServer.Reply(player, "TraitShopInvalid")
        return
    end
    local price = math.max(1, math.floor(tonumber(C.TRAIT_REMOVE_PRICE) or 2000))
    if not YeseMarketServer.Pay(player, price) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end
    local info = removeTrait(player, traitId)
    if not info then
        -- 费用已在上面 Pay 扣除，特质移除失败必须原路退回，否则白扣钱
        YeseMarketServer.AddCoins(player, price)
        YeseMarketServer.Reply(player, "TraitShopInvalid", nil, { player = true })
        return
    end
    local data = YeseMarketServer.PlayerData(player)
    local dirty = forgetShopTrait(data, traitId)
    if YeseMarketServer.NormalizeTraitShopCount and YeseMarketServer.NormalizeTraitShopCount(player, data) then
        dirty = true
    end
    if dirty then
        YeseMarketServer.Transmit(playerKey(player))
    end
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "trait_remove", traitId, 1, price, {
            label = traitName(info, traitId),
        })
    end
    local params = attachTraitShopState({ traitName(info, traitId) }, player, data)
    params.traitId = traitId
    YeseMarketServer.Reply(player, "TraitShopRemoved", params, { player = true })
end
