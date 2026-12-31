require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/managed_catalog"
require "MewrenTrading/market_rotation"
require "MewrenTrading/protocol"

if YeseMarketServer.ManagedCatalogLoaded then
    return
end
YeseMarketServer.ManagedCatalogLoaded = true

local C = YeseMarketServer.Const
local M = YeseMarket.ManagedCatalog
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}
local MAX_FULL_TYPE_LENGTH = 128
local EXTRA_LIFE_SEED_PRICE = 300
local EXTRA_LIFE_RECORD_FIELDS = {
    serviceId = true,
    isExtraLifeService = true,
    marketChannel = true,
    basePrice = true,
    priceCurrency = true,
    recycleEnabled = true,
}
local managedCatalogPageQueryByKey = {}
local requestManagedCatalogPage
local normalizedFullTypeCache = {}
local normalizedFullTypeCacheCount = 0
local NORMALIZED_CACHE_LIMIT = 4096
local scriptMetadataCache = {}
local extraLifeEnsuredVersion = -1
local extraLifeEnsuredOverridesRef = nil

local function normalizedFullType(value)
    if type(value) ~= "string" then
        return ""
    end
    local cached = normalizedFullTypeCache[value]
    if cached ~= nil then
        return cached
    end
    local len = #value
    if len == 0 then
        return ""
    end
    local firstByte = string.byte(value, 1)
    local lastByte = string.byte(value, len)
    local fullType
    if firstByte > 32 and lastByte > 32 then
        fullType = value
    else
        fullType = value:match("^%s*(.-)%s*$") or ""
    end
    if fullType == "" or #fullType > MAX_FULL_TYPE_LENGTH then
        fullType = ""
    end
    if normalizedFullTypeCacheCount < NORMALIZED_CACHE_LIMIT then
        normalizedFullTypeCache[value] = fullType
        normalizedFullTypeCacheCount = normalizedFullTypeCacheCount + 1
    end
    return fullType
end

local function serviceRecordMatches(raw, normalized)
    if type(raw) ~= "table" or type(normalized) ~= "table" then
        return false
    end
    for key, value in pairs(normalized) do
        if raw[key] ~= value then
            return false
        end
    end
    for key, _ in pairs(raw) do
        if EXTRA_LIFE_RECORD_FIELDS[key] ~= true then
            return false
        end
    end
    return true
end

local function ensureExtraLifeService(data)
    local serviceId = M.EXTRA_LIFE_SERVICE_ID
    local existing = M.NormalizeExtraLifeServiceRecord(serviceId, data.items[serviceId])
    local overrides = YeseMarketServer.AdminPriceOverrides()
    local serviceOverrides = type(overrides.service) == "table" and overrides.service or nil
    local legacyValue = serviceOverrides and serviceOverrides[serviceId] or nil
    local legacy = nil
    if legacyValue ~= nil then
        legacy = M.NormalizeExtraLifeServiceRecord(serviceId, { basePrice = legacyValue, priceCurrency = "coins" })
    end

    local normalized = existing or legacy
    if normalized == nil then
        normalized = M.NormalizeExtraLifeServiceRecord(serviceId, { priceCurrency = "mew" })
    end

    if not serviceRecordMatches(data.items[serviceId], normalized) then
        data.items[serviceId] = normalized
        data.catalogVersion = data.catalogVersion + 1
        YeseMarketServer.Transmit(C.MANAGED_CATALOG_KEY)
    end

    if legacyValue ~= nil then
        serviceOverrides[serviceId] = nil
        overrides.version = YeseMarket.Version or overrides.version or 1
        YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
    end
end

local function safeScriptValue(scriptItem, methodName, fallback)
    if scriptItem == nil then
        return fallback
    end
    local method = scriptItem[methodName]
    if method == nil then
        return fallback
    end
    local ok, value = pcall(function()
        return method(scriptItem)
    end)
    if not ok or value == nil then
        return fallback
    end
    return value
end

local function lowerText(value)
    return string.lower(tostring(value or ""))
end

local function scriptMetadata(scriptItem, fullType)
    local cached = scriptMetadataCache[fullType]
    if cached ~= nil then
        return cached
    end
    local category = tostring(safeScriptValue(scriptItem, "getDisplayCategory", "") or "")
    local priceCategory = nil
    local detailCategory = tostring(safeScriptValue(scriptItem, "getTypeString", "") or "")
    if YeseMarket.BuildRecycleRow then
        local row = YeseMarket.BuildRecycleRow(scriptItem)
        if type(row) == "table" and tostring(row.category or "") ~= "" then
            priceCategory = tostring(row.category)
        end
    end
    if category == "" then
        category = "Generic"
    end
    if detailCategory == "" then
        detailCategory = category
    end
    local meta = {
        id = fullType,
        item = fullType,
        fullType = fullType,
        displayName = tostring(safeScriptValue(scriptItem, "getDisplayName", "") or ""),
        category = category,
        priceCategory = priceCategory,
        detailCategory = detailCategory,
    }
    scriptMetadataCache[fullType] = meta
    return meta
end

local function resolveManagedItem(value)
    local fullType = normalizedFullType(value)
    if fullType == "" or not YeseMarketServer.GetScriptItem then
        return nil, nil
    end
    local scriptItem = YeseMarketServer.GetScriptItem(fullType)
    if scriptItem == nil or not M.IsEligibleScriptItem(scriptItem) then
        return fullType, nil
    end
    local resolved = tostring(safeScriptValue(scriptItem, "getFullName", "") or "")
    if resolved ~= fullType then
        return fullType, nil
    end
    return fullType, scriptItem
end

function YeseMarketServer.ManagedCatalogData()
    local data = YeseMarketServer.DataBucket(C.MANAGED_CATALOG_KEY)
    data.version = 1
    data.catalogVersion = math.max(0, math.floor(tonumber(data.catalogVersion) or 0))
    data.items = type(data.items) == "table" and data.items or {}
    local overrides = YeseMarketServer.AdminPriceOverrides and YeseMarketServer.AdminPriceOverrides() or nil
    if extraLifeEnsuredVersion ~= data.catalogVersion
            or extraLifeEnsuredOverridesRef ~= overrides
            or data.items[M.EXTRA_LIFE_SERVICE_ID] == nil then
        ensureExtraLifeService(data)
        extraLifeEnsuredVersion = data.catalogVersion
        extraLifeEnsuredOverridesRef = overrides
    end
    return data
end

function YeseMarketServer.ManagedStockData()
    local data = YeseMarketServer.DataBucket(C.MANAGED_STOCK_KEY)
    local day = math.floor(YeseMarketServer.CurrentDay())
    if math.floor(tonumber(data.day) or -1) ~= day then
        data.day = day
        data.soldByType = {}
        YeseMarketServer.Transmit(C.MANAGED_STOCK_KEY)
    end
    data.soldByType = type(data.soldByType) == "table" and data.soldByType or {}
    return data
end

local emoteRotationCache = { version = -1, byGroup = {} }

local function invalidateEmoteRotationCache()
    emoteRotationCache.version = -1
    emoteRotationCache.byGroup = {}
end

local function ensureEmoteRotationCache()
    local data = YeseMarketServer.ManagedCatalogData()
    local ver = tonumber(data and data.catalogVersion) or 0
    if emoteRotationCache.version == ver then
        return emoteRotationCache.byGroup
    end
    local byGroup = {}
    for g = 1, M.EMOTE_ROTATION_GROUP_COUNT do
        byGroup[g] = {}
    end
    local allIds = M.AllPaidEmoteIds()
    for i = 1, #allIds do
        local emoteId = allIds[i]
        local record = YeseMarketServer.ManagedCatalogRecord(emoteId)
        if record ~= nil and record.marketChannel == "mew" and M.IsEmoteAvailable(emoteId) and type(record.rotationGroups) == "table" then
            for j = 1, #record.rotationGroups do
                local g = record.rotationGroups[j]
                if byGroup[g] ~= nil then
                    byGroup[g][#byGroup[g] + 1] = emoteId
                end
            end
        end
    end
    for g = 1, M.EMOTE_ROTATION_GROUP_COUNT do
        YeseMarketServer.SortRowsByTextKey(byGroup[g], function(value) return value end)
    end
    emoteRotationCache.version = ver
    emoteRotationCache.byGroup = byGroup
    return byGroup
end

function YeseMarketServer.ActiveRotationEmoteIds(nowSec)
    local byGroup = ensureEmoteRotationCache()
    local group = M.CurrentRotationGroup(nowSec)
    return byGroup[group] or {}
end

function YeseMarketServer.ReplaceManagedCatalogFromTransfer(items, catalogVersion, scope)
    if type(items) ~= "table" then
        return false
    end

    local currentService = YeseMarketServer.ManagedCatalogRecord(M.EXTRA_LIFE_SERVICE_ID)
    local preservedService, preservedError = M.NormalizeExtraLifeServiceRecord(
        M.EXTRA_LIFE_SERVICE_ID,
        currentService
    )
    if preservedError ~= nil or preservedService == nil then
        return false
    end

    local replacement = {}
    local serviceSeen = false
    local hasEmoteInInput = false
    for key, raw in pairs(items) do
        if type(raw) ~= "table" then
            return false
        end

        local keyIsService = type(key) == "string" and M.IsExtraLifeServiceId(key)
        local rawIsService = M.IsExtraLifeServiceId(raw.serviceId)
        if keyIsService or rawIsService then
            if serviceSeen then
                return false
            end
            local serviceRecord, serviceError = M.NormalizeExtraLifeServiceRecord(
                M.EXTRA_LIFE_SERVICE_ID,
                raw
            )
            if serviceError ~= nil or serviceRecord == nil then
                return false
            end
            replacement[M.EXTRA_LIFE_SERVICE_ID] = serviceRecord
            serviceSeen = true
        elseif M.IsEmoteProductId(type(key) == "string" and key or raw.fullType) then
            hasEmoteInInput = true
            local emoteId = type(key) == "string" and key or raw.fullType
            local record, errorKey = M.NormalizeEmoteRecord(emoteId, raw)
            if errorKey ~= nil or record == nil then
                return false
            end
            if not M.IsDefaultEmoteOverrideRedundant(emoteId, record) then
                replacement[emoteId] = record
            end
        else
            local fullType = type(key) == "string" and key or raw.fullType
            local resolvedType, scriptItem = resolveManagedItem(fullType)
            if resolvedType ~= fullType or scriptItem == nil then
                return false
            end
            local record, errorKey = M.NormalizeRecord(fullType, raw, scriptItem)
            if errorKey ~= nil or record == nil then
                return false
            end
            replacement[fullType] = record
        end
    end

    if not serviceSeen then
        replacement[M.EXTRA_LIFE_SERVICE_ID] = preservedService
    end

    local data = YeseMarketServer.ManagedCatalogData()
    local previousItems = data.items
    -- Preserve existing emote overrides when importing a non-emote scope (e.g. goods-only or legacy TSV).
    -- Check raw input presence (before sparse default pruning) so importing defaults clears stale overrides.
    if (scope == "goods" or scope == "none" or (not hasEmoteInInput and scope ~= "mew")) and type(previousItems) == "table" then
        for k, raw in pairs(previousItems) do
            if M.IsEmoteProductId(k) and replacement[k] == nil and type(raw) == "table" then
                replacement[k] = raw
            end
        end
    end
    data.items = replacement
    data.catalogVersion = math.max(0, math.floor(tonumber(catalogVersion) or 0))
    invalidateEmoteRotationCache()

    local stock = YeseMarketServer.DataBucket(C.MANAGED_STOCK_KEY)
    local sameStockDay = tonumber(stock.day) == math.floor(YeseMarketServer.CurrentDay())
    stock.day = math.floor(YeseMarketServer.CurrentDay())
    if not sameStockDay then stock.soldByType = {} end
    if scope == nil or scope == "all" then stock.soldByType = {} else
        stock.soldByType=type(stock.soldByType)=="table" and stock.soldByType or {}
        for id, raw in pairs(previousItems or {}) do
            if tostring(M.CanonicalChannel(raw.marketChannel) or "none")==scope then stock.soldByType[id]=nil end
        end
        for id,record in pairs(replacement) do
            if tostring(record.marketChannel or "none")==scope then stock.soldByType[id]=nil end
        end
    end
    return true
end

function YeseMarketServer.ManagedCatalogRecord(fullType)
    fullType = normalizedFullType(fullType)
    if fullType == "" then
        return nil
    end
    local raw = YeseMarketServer.ManagedCatalogData().items[fullType]
    if M.IsExtraLifeServiceId(fullType) then
        local record = M.NormalizeExtraLifeServiceRecord(fullType, raw)
        return record
    end
    if M.IsEmoteProductId(fullType) then
        if not M.IsEmoteAvailable(fullType) then
            return nil
        end
        if type(raw) == "table" then
            local record = M.NormalizeEmoteRecord(fullType, raw)
            return record
        end
        return M.DefaultEmoteRecord(fullType)
    end
    local resolvedType, scriptItem = resolveManagedItem(fullType)
    if type(raw) ~= "table" or scriptItem == nil or resolvedType ~= fullType then
        return nil
    end
    local record = M.NormalizeRecord(fullType, raw, scriptItem)
    return record
end

-- Low-frequency admin export helper: resolves effective emote record (override or static default)
-- even if ServerGameplayExpansion is temporarily unloaded so admin configs are never lost.
function YeseMarketServer.ManagedCatalogRecordForTransfer(fullType)
    fullType = normalizedFullType(fullType)
    if fullType == "" then
        return nil
    end
    if M.IsEmoteProductId(fullType) then
        local raw = YeseMarketServer.ManagedCatalogData().items[fullType]
        if type(raw) == "table" then
            local record = M.NormalizeEmoteRecord(fullType, raw)
            return record
        end
        return M.DefaultEmoteRecord(fullType)
    end
    return YeseMarketServer.ManagedCatalogRecord(fullType)
end

function YeseMarketServer.ExtraLifeManagedPrice()
    local record = YeseMarketServer.ManagedCatalogRecord(M.EXTRA_LIFE_SERVICE_ID)
    if type(record) ~= "table" then
        return nil
    end
    return record.basePrice
end

function YeseMarketServer.ManagedDailyPrice(record, day)
    if type(record) ~= "table" or record.marketChannel == nil
            or M.IsExtraLifeServiceId(record.serviceId) then
        return 0
    end
    if record.marketChannel == "mew" then return math.floor(tonumber(record.basePrice) or 0) end
    if day == nil then
        day = YeseMarketServer.CurrentDay()
    end
    local fullType, scriptItem = resolveManagedItem(record.fullType)
    local metadata = scriptMetadata(scriptItem, fullType or "")
    local factors = YeseMarketServer.SeasonFactors[YeseMarketServer.GetSeason()]
            or YeseMarketServer.SeasonFactors.Spring
            or {}
    local seasonFactor = factors[metadata.priceCategory or metadata.category] or factors.vehicle or 1
    return M.DailyPrice(record.basePrice, seasonFactor, day, record.fullType)
end

function YeseMarketServer.ManagedRemainingStock(fullType, record)
    if M.IsExtraLifeServiceId(fullType) then
        return 0
    end
    record = record or YeseMarketServer.ManagedCatalogRecord(fullType)
    if type(record) ~= "table" or record.marketChannel == nil then
        return 0
    end
    local stock = YeseMarketServer.ManagedStockData()
    local sold = tonumber(stock.soldByType[fullType]) or 0
    return M.RemainingStock(record, sold)
end

function YeseMarketServer.RecordManagedSale(fullType, amount)
    fullType = normalizedFullType(fullType)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if fullType == "" or amount <= 0 or M.IsExtraLifeServiceId(fullType) then
        return false
    end

    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    if type(record) ~= "table" or record.marketChannel == nil then
        return false
    end

    local stock = YeseMarketServer.ManagedStockData()
    local sold = math.max(0, math.floor(tonumber(stock.soldByType[fullType]) or 0))
    if not M.CanPurchase(record, sold, amount) then
        return false
    end

    stock.soldByType[fullType] = sold + amount
    stock.revision = math.max(0, math.floor(tonumber(stock.revision) or 0)) + 1
    if YeseMarketServer.InvalidateSharedStateCache then YeseMarketServer.InvalidateSharedStateCache() end
    YeseMarketServer.Transmit(C.MANAGED_STOCK_KEY)
    return true
end

local function priceTrend(currentPrice, previousPrice)
    currentPrice = tonumber(currentPrice) or 0
    previousPrice = tonumber(previousPrice) or 0
    if currentPrice > previousPrice then
        return "up"
    end
    if currentPrice < previousPrice then
        return "down"
    end
    return "flat"
end

local function publicRow(fullType, record, scriptItem)
    local row = scriptMetadata(scriptItem, fullType)
    if record ~= nil and record.marketChannel ~= nil then
        local currentDay = math.floor(YeseMarketServer.CurrentDay())
        row.marketPrice = YeseMarketServer.ManagedDailyPrice(record, currentDay)
        row.marketTrend = priceTrend(row.marketPrice, YeseMarketServer.ManagedDailyPrice(record, currentDay - 1))
        row.marketStock = YeseMarketServer.ManagedRemainingStock(fullType, record)
    end
    row.currency = record and record.priceCurrency or "coins"
    row.marketChannel = record and record.marketChannel or nil
    row.alwaysAvailable = record ~= nil and record.marketChannel == "goods" and record.alwaysAvailable == true
    return row
end

local function extraLifePublicRow(record)
    return {
        id = record.serviceId,
        serviceId = record.serviceId,
        category = "service",
        currency = "mew",
        marketPrice = record.basePrice,
        marketVisible = true,
        isExtraLifeService = true,
    }
end

local function emotePublicRow(record)
    local emoteId = record.emoteId or record.fullType
    return {
        id = emoteId,
        fullType = emoteId,
        emoteId = emoteId,
        category = M.EMOTE_CATEGORY,
        currency = "mew",
        marketPrice = record.basePrice,
        marketVisible = true,
        isEmote = true,
        rotationGroups = record.rotationGroups,
    }
end

local function emoteAdminRow(emoteId, record)
    local configured = type(record) == "table"
    local displayName = M.GetEmoteDisplayName(emoteId)
    local groups = configured and type(record.rotationGroups) == "table" and record.rotationGroups or {}
    local isOverride = type(YeseMarketServer.ManagedCatalogData().items[emoteId]) == "table"
    return {
        id = emoteId,
        item = emoteId,
        fullType = emoteId,
        emoteId = emoteId,
        isEmote = true,
        category = M.EMOTE_CATEGORY,
        displayName = displayName ~= "" and displayName or emoteId,
        scriptAvailable = M.IsEmoteAvailable(emoteId),
        marketChannel = configured and record.marketChannel or nil,
        priceCurrency = "mew",
        basePrice = configured and record.basePrice or nil,
        rotationGroups = groups,
        rotationGroupsText = M.FormatRotationGroups(groups),
        dailyStock = nil,
        recycleEnabled = false,
        recyclePrice = nil,
        alwaysAvailable = false,
        marketPrice = configured and record.marketChannel == "mew" and record.basePrice or nil,
        marketStock = nil,
        configured = configured,
        isOverride = isOverride,
    }
end

local function sanitizedRotationCollections(rotation, eligible)
    local changed = false
    local seen = {}
    if type(rotation.seen) == "table" then
        for value, wasSeen in pairs(rotation.seen) do
            local fullType = normalizedFullType(value)
            if wasSeen == true and eligible[fullType] == true and seen[fullType] ~= true then
                seen[fullType] = true
                if fullType ~= value then
                    changed = true
                end
            else
                changed = true
            end
        end
    else
        changed = true
    end

    local today = {}
    local todaySet = {}
    if type(rotation.today) == "table" then
        for _, value in ipairs(rotation.today) do
            local fullType = normalizedFullType(value)
            if eligible[fullType] == true and todaySet[fullType] ~= true then
                table.insert(today, fullType)
                todaySet[fullType] = true
            else
                changed = true
            end
        end
    else
        changed = true
    end
    return seen, today, todaySet, changed
end

local function candidatePool(candidates, seen, excluded)
    local pool = {}
    for _, fullType in ipairs(candidates) do
        if seen[fullType] ~= true and (excluded == nil or excluded[fullType] ~= true) then
            table.insert(pool, fullType)
        end
    end
    return pool
end

local function appendRandomCandidates(pool, count, today, todaySet, seen)
    local selectionCount = math.min(math.max(0, math.floor(tonumber(count) or 0)), #pool)
    for _ = 1, selectionCount do
        local index = 1
        if ZombRand then
            index = ZombRand(#pool) + 1
        else
            index = math.random(1, #pool)
        end
        local fullType = table.remove(pool, index)
        table.insert(today, fullType)
        todaySet[fullType] = true
        seen[fullType] = true
    end
    return selectionCount
end

local function managedMarketCandidates(channel)
    local rotating = {}
    local rotatingEligible = {}
    local permanent = {}
    for fullType, _ in pairs(YeseMarketServer.ManagedCatalogData().items) do
        if not M.IsEmoteProductId(fullType) then
            local isService = M.IsExtraLifeServiceId(fullType)
            if (not isService) or channel == "mew" then
                local record = YeseMarketServer.ManagedCatalogRecord(fullType)
                if record ~= nil and record.marketChannel == channel then
                    local resolvedType, scriptItem = resolveManagedItem(fullType)
                    if (scriptItem ~= nil and resolvedType == record.fullType) or isService then
                        if channel == "goods" and record.alwaysAvailable == true then
                            table.insert(permanent, fullType)
                        else
                            table.insert(rotating, fullType)
                            rotatingEligible[fullType] = true
                        end
                    end
                end
            end
        end
    end
    YeseMarketServer.SortRowsByTextKey(rotating, function(fullType)
        return fullType
    end)
    YeseMarketServer.SortRowsByTextKey(permanent, function(fullType)
        return fullType
    end)
    return rotating, rotatingEligible, permanent
end

local function marketRotationState(channel)
    local data = YeseMarketServer.ManagedCatalogData()
    local candidates, _, permanent = managedMarketCandidates(channel)
    local count = channel == "mew" and C.DAILY_MEW_MARKET_ITEM_COUNT or C.DAILY_GOODS_ITEM_COUNT
    YeseMarketServer.SelectDailyMarketRows(data, channel, candidates, count, C.MANAGED_CATALOG_KEY)
    return data.marketRotation[channel], permanent
end

function YeseMarketServer.IsManagedMarketActive(channel, fullType, nowSec)
    if channel ~= "goods" and channel ~= "mew" then
        return false
    end
    fullType = normalizedFullType(fullType)
    if fullType == "" then return false end
    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    if record == nil or record.marketChannel ~= channel then
        return false
    end
    if M.IsEmoteProductId(fullType) then
        if channel ~= "mew" or not M.IsEmoteAvailable(fullType) then
            return false
        end
        return M.HasRotationGroup(record.rotationGroups, M.CurrentRotationGroup(nowSec))
    end
    local resolvedType, scriptItem = resolveManagedItem(fullType)
    if not M.IsExtraLifeServiceId(fullType) and (scriptItem == nil or resolvedType ~= record.fullType) then
        return false
    end
    if channel == "goods" and record.alwaysAvailable == true then
        return true
    end
    local rotation = marketRotationState(channel)
    local active = false
    for _, activeType in ipairs(rotation.today) do
        if activeType == fullType then
            active = true
            break
        end
    end
    if not active then
        return false
    end
    return true
end

function YeseMarketServer.ManagedPublicRows(channel, nowSec)
    if channel ~= "goods" and channel ~= "mew" then
        return {}
    end
    local rows = {}
    local rotation, permanent = marketRotationState(channel)
    for _, fullType in ipairs(permanent) do
        local record = YeseMarketServer.ManagedCatalogRecord(fullType)
        if record ~= nil and record.marketChannel == channel and record.alwaysAvailable == true then
            local resolvedType, scriptItem = resolveManagedItem(fullType)
            if scriptItem ~= nil and resolvedType == record.fullType then
                table.insert(rows, publicRow(fullType, record, scriptItem))
            end
        end
    end
    for _, fullType in ipairs(rotation.today) do
        local record = YeseMarketServer.ManagedCatalogRecord(fullType)
        local resolvedType, scriptItem = resolveManagedItem(fullType)
        if record ~= nil and record.marketChannel == channel then
            if M.IsExtraLifeServiceId(fullType) then
                table.insert(rows, extraLifePublicRow(record))
            elseif scriptItem ~= nil and resolvedType == record.fullType then
                table.insert(rows, publicRow(fullType, record, scriptItem))
            end
        end
    end
    if channel == "mew" then
        local activeEmotes = YeseMarketServer.ActiveRotationEmoteIds(nowSec)
        for i = 1, #activeEmotes do
            local emoteId = activeEmotes[i]
            local record = YeseMarketServer.ManagedCatalogRecord(emoteId)
            if record ~= nil and record.marketChannel == "mew" and M.IsEmoteAvailable(emoteId) then
                table.insert(rows, emotePublicRow(record))
            end
        end
    end
    return rows
end

-- 与商品轮换一致：常驻回收品不占每日轮换名额，直接常驻可回收
local function managedRecycleCandidates()
    local rotating = {}
    local eligible = {}
    local permanent = {}
    for fullType, _ in pairs(YeseMarketServer.ManagedCatalogData().items) do
        if not M.IsExtraLifeServiceId(fullType) and not M.IsEmoteProductId(fullType) then
            local record = YeseMarketServer.ManagedCatalogRecord(fullType)
            local resolvedType, scriptItem = resolveManagedItem(fullType)
            if record ~= nil and scriptItem ~= nil and resolvedType == record.fullType
                    and record.recycleEnabled == true then
                if record.alwaysAvailable == true then
                    table.insert(permanent, fullType)
                else
                    table.insert(rotating, fullType)
                    eligible[fullType] = true
                end
            end
        end
    end
    YeseMarketServer.SortRowsByTextKey(rotating, function(fullType)
        return fullType
    end)
    YeseMarketServer.SortRowsByTextKey(permanent, function(fullType)
        return fullType
    end)
    return rotating, eligible, permanent
end

local function recycleRotationState()
    local data = YeseMarketServer.ManagedCatalogData()
    local rotation = data.recycleRotation
    local changed = false
    if type(rotation) ~= "table" then
        rotation = {}
        data.recycleRotation = rotation
        changed = true
    end

    local candidates, eligible, permanent = managedRecycleCandidates()
    local seen, today, todaySet, collectionsChanged = sanitizedRotationCollections(rotation, eligible)
    changed = changed or collectionsChanged

    local day = math.floor(YeseMarketServer.CurrentDay())
    local storedDay = math.floor(tonumber(rotation.day) or -1)
    local targetCount = math.max(1, math.min(10000, math.floor(tonumber(C.DAILY_RECYCLE_ITEM_COUNT) or 20)))
    if storedDay == day then
        if rotation.day ~= day then
            rotation.day = day
            changed = true
        end
        if #today < targetCount then
            local unseen = candidatePool(candidates, seen, todaySet)
            local added = appendRandomCandidates(unseen, targetCount - #today, today, todaySet, seen)
            if added > 0 then
                changed = true
            end
        end
    else
        local unseen = candidatePool(candidates, seen, nil)

        if #unseen == 0 and #candidates > 0 then
            seen = {}
            unseen = candidatePool(candidates, seen, nil)
        end

        today = {}
        todaySet = {}
        appendRandomCandidates(unseen, targetCount, today, todaySet, seen)
        rotation.day = day
        changed = true
    end

    if #today < math.min(targetCount, #candidates) then
        seen = {}
        local nextRound = candidatePool(candidates, seen, todaySet)
        appendRandomCandidates(nextRound, targetCount - #today, today, todaySet, seen)
        changed = true
    end
    rotation.seen = seen
    rotation.today = today
    if changed then
        YeseMarketServer.Transmit(C.MANAGED_CATALOG_KEY)
    end
    return rotation, permanent
end

function YeseMarketServer.IsManagedRecycleActive(fullType)
    fullType = normalizedFullType(fullType)
    if fullType == "" then
        return false
    end
    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    local resolvedType, scriptItem = resolveManagedItem(fullType)
    if record ~= nil and record.recycleEnabled == true and record.alwaysAvailable == true
            and scriptItem ~= nil and resolvedType == record.fullType then
        return true
    end
    local rotation = recycleRotationState()
    for _, activeType in ipairs(rotation.today) do
        if activeType == fullType then
            return true
        end
    end
    return false
end

function YeseMarketServer.ManagedRecycleRows()
    local rows = {}
    local rotation, permanent = recycleRotationState()
    local function appendRecycleRow(fullType)
        local record = YeseMarketServer.ManagedCatalogRecord(fullType)
        local resolvedType, scriptItem = resolveManagedItem(fullType)
        if record ~= nil and record.recycleEnabled == true
                and scriptItem ~= nil and resolvedType == record.fullType then
            local dailySalePrice = nil
            local previousDailySalePrice = nil
            if record.marketChannel ~= nil then
                local currentDay = math.floor(YeseMarketServer.CurrentDay())
                dailySalePrice = YeseMarketServer.ManagedDailyPrice(record, currentDay)
                previousDailySalePrice = YeseMarketServer.ManagedDailyPrice(record, currentDay - 1)
            end
            local row = scriptMetadata(scriptItem, fullType)
            row.recyclePrice = M.EffectiveRecyclePrice(record, dailySalePrice)
            row.recycleTrend = priceTrend(row.recyclePrice, M.EffectiveRecyclePrice(record, previousDailySalePrice))
            row.marketVisible = true
            table.insert(rows, row)
        end
    end
    for _, fullType in ipairs(permanent) do
        appendRecycleRow(fullType)
    end
    for _, fullType in ipairs(rotation.today) do
        appendRecycleRow(fullType)
    end
    return rows
end

local function extraLifeAdminRow(record)
    return {
        id = record.serviceId,
        serviceId = record.serviceId,
        category = "service",
        isExtraLifeService = true,
        marketChannel = record.marketChannel,
        priceCurrency = record.priceCurrency,
        basePrice = record.basePrice,
        recycleEnabled = false,
    }
end

local function adminRows()
    local rows = {}
    for fullType, raw in pairs(YeseMarketServer.ManagedCatalogData().items) do
        local record = YeseMarketServer.ManagedCatalogRecord(fullType)
        if record ~= nil then
            if M.IsExtraLifeServiceId(record.serviceId) then
                table.insert(rows, extraLifeAdminRow(record))
            else
                local resolvedType, scriptItem = resolveManagedItem(fullType)
                if scriptItem ~= nil and resolvedType == record.fullType then
                    local row = publicRow(fullType, record, scriptItem)
                    row.scriptAvailable = true
                    row.marketChannel = record.marketChannel
                    row.priceCurrency = record.priceCurrency
                    row.basePrice = record.basePrice
                    row.dailyStock = record.dailyStock
                    row.recycleEnabled = record.recycleEnabled == true
                    row.recyclePrice = record.recyclePrice
                    row.alwaysAvailable = record.alwaysAvailable == true
                    table.insert(rows, row)
                end
            end
        elseif not M.IsExtraLifeServiceId(fullType) and type(raw) == "table" then
            table.insert(rows, {
                id = fullType,
                item = fullType,
                scriptAvailable = false,
                marketChannel = raw.marketChannel,
                basePrice = tonumber(raw.basePrice),
                dailyStock = tonumber(raw.dailyStock),
                recycleEnabled = raw.recycleEnabled == true,
                recyclePrice = tonumber(raw.recyclePrice),
                alwaysAvailable = raw.alwaysAvailable == true,
            })
        end
    end
    YeseMarketServer.SortRowsByTextKey(rows, function(row)
        return row and row.id or ""
    end)
    return rows
end

local function sendAdminCatalog(player, result, forceFull)
    result = type(result) == "table" and result or {}
    local playerKey = YeseMarketServer.PlayerKey and tostring(YeseMarketServer.PlayerKey(player) or "") or ""
    local pageRequest = playerKey ~= "" and managedCatalogPageQueryByKey[playerKey] or nil
    if forceFull ~= true and pageRequest ~= nil and requestManagedCatalogPage ~= nil then
        requestManagedCatalogPage(player, pageRequest, result)
        return
    end
    local envelope = {
        ok = result.ok == true,
        errorKey = result.errorKey,
        fullType = result.fullType,
        rows = adminRows(),
        day = math.floor(YeseMarketServer.CurrentDay()),
    }
    YeseMarketServer.SendToPlayer(player, S2C.ManagedCatalogState or "ManagedCatalogState", envelope)
    YeseMarketServer.StateSentInCommand = true
end

local function sendManagedSharedAfterMutation(player)
    local built, sharedOrError = pcall(YeseMarketServer.BuildSharedState)
    if not built or type(sharedOrError) ~= "table" then
        print("[YeseMarket] managed shared payload build failed: " .. tostring(sharedOrError))
        return false
    end
    local sent, sendError = pcall(function()
        YeseMarketServer.SendSharedState(player, sharedOrError)
        YeseMarketServer.BroadcastSharedState(player, sharedOrError)
    end)
    if not sent then
        print("[YeseMarket] managed shared payload send failed: " .. tostring(sendError))
        return false
    end
    return true
end

function YeseMarketServer.PublishManagedCatalogTransfer(player)
    local transmitted, transmitError = pcall(function()
        YeseMarketServer.Transmit(C.MANAGED_CATALOG_KEY)
        YeseMarketServer.Transmit(C.MANAGED_STOCK_KEY)
    end)
    if not transmitted then
        print("[YeseMarket] managed catalog transfer publish failed: " .. tostring(transmitError))
        return false
    end
    if player ~= nil then
        return sendManagedSharedAfterMutation(player)
    end
    return true
end

local function requireCatalogAdmin(player)
    if YeseMarketServer.CanEditAdminPrices(player) then
        return true
    end
    YeseMarketServer.Reply(player, "AdminOnly")
    YeseMarketServer.StateSentInCommand = true
    return false
end

YeseMarketServer.ResolveManagedCatalogItem = resolveManagedItem
YeseMarketServer.NormalizeManagedCatalogRecord = function(fullType, raw, scriptItem)
    return M.NormalizeRecord(fullType, raw, scriptItem)
end
YeseMarketServer.RequireCatalogAdmin = requireCatalogAdmin

function YeseMarketServer.RequestManagedCatalog(player, args)
    if not requireCatalogAdmin(player) then
        return
    end
    -- 右键回收菜单只需要已配置物品索引；不能被当前商品管理页的分页查询替换，
    -- 否则客户端不会收到 configuredByFullType，菜单会一直判定为“未加载”。
    sendAdminCatalog(player, { ok = true }, true)
end

local MANAGED_CATALOG_PAGE_SIZE = 50
local MANAGED_CATALOG_PAGE_SIZE_MAX = 50
local MANAGED_CATALOG_PAGE_QUERY_MAX = 64
local MANAGED_CATALOG_LOCALIZED_SEARCH_IDS_MAX = 1024

-- 客户端仅负责把其语言下的显示名映射回物品 ID；服务端重新校验每个 ID，
-- 并始终自行执行权限、渠道、分类和回收筛选以及分页。
local function managedCatalogLocalizedSearchIds(args)
    local ids = {}
    local fullTypes = {}
    local values = type(args) == "table" and args.localizedFullTypes or nil
    if type(values) ~= "table" then return ids, fullTypes end
    local count = 0
    for _, value in ipairs(values) do
        if count >= MANAGED_CATALOG_LOCALIZED_SEARCH_IDS_MAX then break end
        count = count + 1
        local fullType = normalizedFullType(value)
        if fullType ~= "" and ids[fullType] ~= true and M.IsExtraLifeServiceId(fullType) ~= true then
            ids[fullType] = true
            table.insert(fullTypes, fullType)
        end
    end
    return ids, fullTypes
end

local function managedCatalogPageArgs(args)
    args = type(args) == "table" and args or {}
    local channel = tostring(args.channel or "all")
    if channel ~= "all" and channel ~= "goods" and channel ~= "mew" and channel ~= "none" then channel = "all" end
    local recycle = tostring(args.recycle or "all")
    if recycle ~= "all" and recycle ~= "on" and recycle ~= "off" then recycle = "all" end
    local category = lowerText(YeseMarketServer.SafeTrimmedString(args.category, 64))
    if category == "" then category = "all" end
    local localizedSearchIds, localizedFullTypes = managedCatalogLocalizedSearchIds(args)
    return {
        page = YeseMarketServer.SafeInt(args.page, 1, 1, 100000),
        pageSize = YeseMarketServer.SafeInt(args.pageSize, MANAGED_CATALOG_PAGE_SIZE, MANAGED_CATALOG_PAGE_SIZE, MANAGED_CATALOG_PAGE_SIZE_MAX),
        channel = channel,
        category = category,
        recycle = recycle,
        query = lowerText(YeseMarketServer.SafeTrimmedString(args.query, MANAGED_CATALOG_PAGE_QUERY_MAX)),
        localizedSearchIds = localizedSearchIds,
        -- 保存后会再次规范化最后一次查询，保留已清理的请求格式供回放。
        localizedFullTypes = localizedFullTypes,
    }
end

local function managedCatalogPageMatches(fullType, metadata, record, args)
    local channel = tostring(record and record.marketChannel or "none")
    if args.channel ~= "all" and channel ~= args.channel then return false end
    local recycled = record ~= nil and record.recycleEnabled == true
    if args.recycle == "on" and not recycled then return false end
    if args.recycle == "off" and recycled then return false end
    local category = lowerText(metadata and metadata.category or "other")
    if args.category ~= "all" and category ~= args.category then return false end
    if args.query == "" then return true end
    if args.localizedSearchIds[fullType] == true then return true end
    return string.find(lowerText(fullType), args.query, 1, true) ~= nil
        or string.find(lowerText(metadata and metadata.displayName or ""), args.query, 1, true) ~= nil
end

local function managedCatalogPageRow(fullType)
    local record = YeseMarketServer.ManagedCatalogRecord(fullType)
    if M.IsExtraLifeServiceId(fullType) then
        return record and extraLifeAdminRow(record) or nil
    end
    if M.IsEmoteProductId(fullType) then
        if M.IsEmoteAvailable(fullType) or record ~= nil then
            return emoteAdminRow(fullType, record)
        end
        return nil
    end
    local resolvedType, scriptItem = resolveManagedItem(fullType)
    if scriptItem ~= nil and resolvedType == fullType then
        local row = publicRow(fullType, record, scriptItem)
        row.scriptAvailable = true
        row.marketChannel = record and record.marketChannel or nil
        row.priceCurrency = record and record.priceCurrency or "coins"
        row.basePrice = record and record.basePrice or nil
        row.dailyStock = record and record.dailyStock or nil
        row.recycleEnabled = record and record.recycleEnabled == true or false
        row.recyclePrice = record and record.recyclePrice or nil
        row.alwaysAvailable = record and record.alwaysAvailable == true or false
        row.configured = record ~= nil
        return row
    end
    local raw = YeseMarketServer.ManagedCatalogData().items[fullType]
    if type(raw) ~= "table" then return nil end
    return { id = fullType, item = fullType, fullType = fullType, scriptAvailable = false,
        marketChannel = M.CanonicalChannel(raw.marketChannel), priceCurrency = raw.priceCurrency or M.ChannelCurrency(M.CanonicalChannel(raw.marketChannel)), basePrice = tonumber(raw.basePrice), dailyStock = tonumber(raw.dailyStock),
        recycleEnabled = raw.recycleEnabled == true, recyclePrice = tonumber(raw.recyclePrice), alwaysAvailable = raw.alwaysAvailable == true,
        configured = true }
end

requestManagedCatalogPage = function(player, args, result)
    if not requireCatalogAdmin(player) then return end
    local request = managedCatalogPageArgs(args)
    local playerKey = YeseMarketServer.PlayerKey and tostring(YeseMarketServer.PlayerKey(player) or "") or ""
    if playerKey ~= "" then managedCatalogPageQueryByKey[playerKey] = request end
    local matchedIds = {}
    local seen = {}
    local categories = {}
    local categorySeen = {}
    local function append(fullType, scriptItem, record)
        if seen[fullType] == true then return end
        seen[fullType] = true
        local metadata = scriptItem ~= nil and scriptMetadata(scriptItem, fullType) or nil
        local rawCategory = tostring(metadata and metadata.category or "other")
        if rawCategory == "" then rawCategory = "other" end
        local category = lowerText(rawCategory)
        if categorySeen[category] ~= true then categorySeen[category] = true; table.insert(categories, rawCategory) end
        if managedCatalogPageMatches(fullType, metadata, record, request) then table.insert(matchedIds, fullType) end
    end
    for _, fullType in ipairs(M.EligibleFullTypes() or {}) do
        local resolvedType, scriptItem = resolveManagedItem(fullType)
        if scriptItem ~= nil and resolvedType == fullType then append(fullType, scriptItem, YeseMarketServer.ManagedCatalogRecord(fullType)) end
    end
    for _, emoteEntry in ipairs(M.GetPaidEmotes()) do
        local emoteId = emoteEntry and emoteEntry.id or ""
        if emoteId ~= "" and seen[emoteId] ~= true then
            seen[emoteId] = true
            if categorySeen[M.EMOTE_CATEGORY] ~= true then
                categorySeen[M.EMOTE_CATEGORY] = true
                table.insert(categories, M.EMOTE_CATEGORY)
            end
            local record = YeseMarketServer.ManagedCatalogRecord(emoteId)
            local meta = {
                category = M.EMOTE_CATEGORY,
                displayName = M.GetEmoteDisplayName(emoteId) .. " " .. tostring(emoteEntry.label or "") .. " " .. tostring(emoteEntry.name or ""),
            }
            if managedCatalogPageMatches(emoteId, meta, record, request) then
                table.insert(matchedIds, emoteId)
            end
        end
    end
    for fullType, raw in pairs(YeseMarketServer.ManagedCatalogData().items) do
        if not M.IsExtraLifeServiceId(fullType) and not M.IsEmoteProductId(fullType) and seen[fullType] ~= true and type(raw) == "table" then append(fullType, nil, YeseMarketServer.ManagedCatalogRecord(fullType)) end
    end
    local serviceId = M.EXTRA_LIFE_SERVICE_ID
    local service = YeseMarketServer.ManagedCatalogRecord(serviceId)
    if service ~= nil and (request.category == "all" or request.category == "service") then
        if categorySeen.service ~= true then categorySeen.service = true; table.insert(categories, "service") end
        if request.recycle ~= "on" then
            if request.channel == "all" or request.channel == tostring(service.marketChannel or "none") then
            if request.query == "" or request.query == getText("IGUI_WinterHomeIdentity_c6b1fb781a15") or string.find(serviceId, request.query, 1, true) ~= nil then table.insert(matchedIds, serviceId) end
            end
        end
    end
    YeseMarketServer.SortRowsByTextKey(matchedIds, function(value) return tostring(value) end)
    YeseMarketServer.SortRowsByTextKey(categories, function(value) return tostring(value) end)
    local total = #matchedIds
    local totalPages = total > 0 and math.floor((total + request.pageSize - 1) / request.pageSize) or 1
    local page = math.min(request.page, totalPages)
    local first = (page - 1) * request.pageSize + 1
    local last = math.min(total, first + request.pageSize - 1)
    local pageRows = {}
    for index = first, last do
        local row = managedCatalogPageRow(matchedIds[index])
        if row ~= nil then table.insert(pageRows, row) end
    end
    result = type(result) == "table" and result or {}
    YeseMarketServer.SendToPlayer(player, S2C.ManagedCatalogState or "ManagedCatalogState", { pageReady = true, page = page,
        pageSize = request.pageSize, total = total, totalPages = totalPages, query = request.query, channel = request.channel,
        category = request.category, recycle = request.recycle, pageRows = pageRows, categories = categories, day = math.floor(YeseMarketServer.CurrentDay()),
        ok = result.ok, errorKey = result.errorKey, fullType = result.fullType, batch = result.batch == true,
        saved = math.max(0, math.floor(tonumber(result.saved) or 0)), failed = type(result.failed) == "table" and result.failed or nil })
    YeseMarketServer.StateSentInCommand = true
end

function YeseMarketServer.RequestManagedCatalogPage(player, args)
    return requestManagedCatalogPage(player, args, { ok = true })
end

-- 单条保存的核心校验与落表（权限检查之后、Transmit 之前），单条与批量共用。
-- 返回 { ok, errorKey, fullType, touchedStock }，由调用方统一处理版本号与 Transmit。
local function applyManagedCatalogSave(args)
    local serviceId = normalizedFullType(args.serviceId)
    if M.IsExtraLifeServiceId(serviceId) then
        local record, errorKey = M.NormalizeExtraLifeServiceRecord(serviceId, args)
        if errorKey ~= nil or record == nil then
            return { ok = false, errorKey = errorKey or "ManagedCatalogInvalidItem", fullType = serviceId, touchedStock = false }
        end

        local data = YeseMarketServer.ManagedCatalogData()
        data.items[serviceId] = record
        return { ok = true, fullType = serviceId, touchedStock = false }
    end

    local rawFullType = normalizedFullType(args.fullType)
    if M.IsEmoteProductId(rawFullType) then
        if not M.IsEmoteAvailable(rawFullType) then
            return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = rawFullType, touchedStock = false }
        end
        local record, errorKey = M.NormalizeEmoteRecord(rawFullType, args)
        if errorKey ~= nil then
            return { ok = false, errorKey = errorKey, fullType = rawFullType, touchedStock = false }
        end
        local data = YeseMarketServer.ManagedCatalogData()
        if record == nil or M.IsDefaultEmoteOverrideRedundant(rawFullType, record) then
            data.items[rawFullType] = nil
        else
            data.items[rawFullType] = record
        end
        invalidateEmoteRotationCache()
        return { ok = true, fullType = rawFullType, touchedStock = false }
    end

    local fullType, scriptItem = resolveManagedItem(args.fullType)
    if scriptItem == nil then
        return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = fullType, touchedStock = false }
    end
    local record, errorKey = M.NormalizeRecord(fullType, args, scriptItem)
    if errorKey ~= nil then
        return { ok = false, errorKey = errorKey, fullType = fullType, touchedStock = false }
    end
    if record == nil then
        return { ok = false, errorKey = "ManagedCatalogNoEnabledPurpose", fullType = fullType, touchedStock = false }
    end

    local data = YeseMarketServer.ManagedCatalogData()
    data.items[fullType] = record
    return { ok = true, fullType = fullType, touchedStock = true }
end

-- 单条删除的核心校验与落表，单条与批量共用。额外生命服务逐行拒绝。
local function applyManagedCatalogRemove(args)
    local serviceId = normalizedFullType(args.serviceId)
    local fullType = normalizedFullType(args.fullType)
    if M.IsExtraLifeServiceId(serviceId) or M.IsExtraLifeServiceId(fullType) then
        return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = M.EXTRA_LIFE_SERVICE_ID, touchedStock = false }
    end
    local data = YeseMarketServer.ManagedCatalogData()
    if M.IsEmoteProductId(fullType) then
        if not M.IsEmoteAvailable(fullType) then
            return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = fullType, touchedStock = false }
        end
        local current = YeseMarketServer.ManagedCatalogRecord(fullType)
        local delisted, errKey = M.NormalizeEmoteRecord(fullType, {
            marketChannel = "none",
            rotationGroups = {},
            basePrice = current and current.basePrice or nil,
        })
        if errKey ~= nil or delisted == nil then
            return { ok = false, errorKey = errKey or "ManagedCatalogInvalidItem", fullType = fullType, touchedStock = false }
        end
        data.items[fullType] = delisted
        invalidateEmoteRotationCache()
        return { ok = true, fullType = fullType, touchedStock = false }
    end
    if fullType == "" or type(data.items[fullType]) ~= "table" then
        return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = fullType, touchedStock = false }
    end

    data.items[fullType] = nil
    -- 原版单条删除只 Transmit 目录键，批量路径保持一致（touchedStock = false）
    return { ok = true, fullType = fullType, touchedStock = false }
end

local function commitManagedCatalogMutation(touchedStock)
    local data = YeseMarketServer.ManagedCatalogData()
    data.catalogVersion = data.catalogVersion + 1
    YeseMarketServer.Transmit(C.MANAGED_CATALOG_KEY)
    if touchedStock then
        YeseMarketServer.Transmit(C.MANAGED_STOCK_KEY)
    end
end

function YeseMarketServer.SaveManagedCatalogItem(player, args)
    if not requireCatalogAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local result = applyManagedCatalogSave(args)
    if result.ok then
        commitManagedCatalogMutation(result.touchedStock)
        sendAdminCatalog(player, { ok = true, fullType = result.fullType })
        sendManagedSharedAfterMutation(player)
        return
    end
    sendAdminCatalog(player, { ok = false, errorKey = result.errorKey, fullType = result.fullType })
end

function YeseMarketServer.RemoveManagedCatalogItem(player, args)
    if not requireCatalogAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local result = applyManagedCatalogRemove(args)
    if result.ok then
        -- 与原版单条删除一致：只 Transmit 目录键
        commitManagedCatalogMutation(false)
        sendAdminCatalog(player, { ok = true, fullType = result.fullType })
        sendManagedSharedAfterMutation(player)
        return
    end
    sendAdminCatalog(player, { ok = false, errorKey = result.errorKey, fullType = result.fullType })
end

local BATCH_MANAGED_CATALOG_LIMIT = 50

-- 批量保存的"保持不变"语义：未显式下发的字段沿用现有记录；
-- marketChannel 显式传 "none" 表示取消上架。额外生命服务只允许基础价补丁。
local function applyManagedCatalogBatchSave(row)
    local serviceId = normalizedFullType(row.serviceId)
    if M.IsExtraLifeServiceId(serviceId) then
        local current = YeseMarketServer.ManagedCatalogRecord(serviceId) or {}
        local args = {}
        for key, value in pairs(current) do args[key] = value end
        for key, value in pairs(row) do args[key] = value end
        if row.marketChannel == "none" then args.marketChannel = nil end
        if row.marketChannel == "mew" and current.priceCurrency ~= "mew" and row.basePrice == nil then
            return { ok = false, errorKey = "ManagedCatalogMewPriceRequired", fullType = serviceId }
        end
        if row.marketChannel == "mew" then args.priceCurrency = "mew" end
        local record, errorKey = M.NormalizeExtraLifeServiceRecord(serviceId, args)
        if errorKey ~= nil or record == nil then return { ok=false, errorKey=errorKey, fullType=serviceId } end
        YeseMarketServer.ManagedCatalogData().items[serviceId] = record
        return { ok=true, fullType=serviceId, touchedStock=false }
    end

    local rawBatchId = normalizedFullType(row.fullType)
    if M.IsEmoteProductId(rawBatchId) then
        if not M.IsEmoteAvailable(rawBatchId) then
            return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = rawBatchId, touchedStock = false }
        end
        if row.recycleEnabled == true or row.recyclePrice ~= nil or row.dailyStock ~= nil then
            return { ok = false, errorKey = "ManagedCatalogRecycleSaleConflict", fullType = rawBatchId, touchedStock = false }
        end
        local current = YeseMarketServer.ManagedCatalogRecord(rawBatchId) or {}
        local nextGroups = current.rotationGroups
        if row.marketChannel == "none" then
            nextGroups = {}
        elseif row.rotationGroups ~= nil then
            nextGroups = row.rotationGroups
        end
        local merged = {
            marketChannel = row.marketChannel == "none" and "none" or (row.marketChannel ~= nil and tostring(row.marketChannel) or current.marketChannel),
            rotationGroups = nextGroups,
            basePrice = row.basePrice ~= nil and row.basePrice or current.basePrice,
            priceCurrency = "mew",
        }
        local record, errorKey = M.NormalizeEmoteRecord(rawBatchId, merged)
        if errorKey ~= nil then
            return { ok = false, errorKey = errorKey, fullType = rawBatchId, touchedStock = false }
        end
        local data = YeseMarketServer.ManagedCatalogData()
        if record == nil or M.IsDefaultEmoteOverrideRedundant(rawBatchId, record) then
            data.items[rawBatchId] = nil
        else
            data.items[rawBatchId] = record
        end
        invalidateEmoteRotationCache()
        return { ok = true, fullType = rawBatchId, touchedStock = false }
    end

    local fullType, scriptItem = resolveManagedItem(row.fullType)
    if scriptItem == nil then
        return { ok = false, errorKey = "ManagedCatalogInvalidItem", fullType = fullType, touchedStock = false }
    end
    local current = YeseMarketServer.ManagedCatalogRecord(fullType)
    local merged = {}
    if row.marketChannel == "none" then
        merged.marketChannel = nil
    elseif row.marketChannel ~= nil then
        merged.marketChannel = tostring(row.marketChannel)
    else
        merged.marketChannel = current and current.marketChannel or nil
    end
    if merged.marketChannel ~= nil and current ~= nil and M.ChannelCurrency(merged.marketChannel) ~= (current.priceCurrency or "coins") and row.basePrice == nil then
        return { ok=false, errorKey="ManagedCatalogMewPriceRequired", fullType=fullType, touchedStock=false }
    end
    merged.priceCurrency = merged.marketChannel ~= nil and M.ChannelCurrency(merged.marketChannel)
        or row.priceCurrency or (current and current.priceCurrency) or "coins"
    merged.basePrice = row.basePrice ~= nil and row.basePrice or (current and current.basePrice or nil)
    merged.dailyStock = row.dailyStock ~= nil and row.dailyStock or (current and current.dailyStock or nil)
    if row.recycleEnabled ~= nil then
        merged.recycleEnabled = row.recycleEnabled == true
    else
        merged.recycleEnabled = current ~= nil and current.recycleEnabled == true
    end
    merged.recyclePrice = row.recyclePrice ~= nil and row.recyclePrice or (current and current.recyclePrice or nil)
    if row.alwaysAvailable ~= nil then
        merged.alwaysAvailable = row.alwaysAvailable == true
    else
        merged.alwaysAvailable = current ~= nil and current.alwaysAvailable == true
    end

    local record, errorKey = M.NormalizeRecord(fullType, merged, scriptItem)
    if errorKey ~= nil then
        return { ok = false, errorKey = errorKey, fullType = fullType, touchedStock = false }
    end
    if record == nil then
        return { ok = false, errorKey = "ManagedCatalogNoEnabledPurpose", fullType = fullType, touchedStock = false }
    end
    YeseMarketServer.ManagedCatalogData().items[fullType] = record
    return { ok = true, fullType = fullType, touchedStock = true }
end

-- 批量汇总回包：不带 fullType（客户端视为整体状态刷新），failed 逐行给出原因。
local function sendAdminBatchCatalog(player, result)
    result = type(result) == "table" and result or {}
    local failed = {}
    for _, row in ipairs(type(result.failed) == "table" and result.failed or {}) do
        table.insert(failed, {
            fullType = YeseMarketServer.SafeString(row.fullType or "", 128),
            errorKey = YeseMarketServer.SafeString(row.errorKey or "", 64),
        })
    end
    local pageResult = {
        ok = result.ok == true,
        batch = true,
        saved = math.max(0, math.floor(tonumber(result.saved) or 0)),
        failed = failed,
    }
    local playerKey = YeseMarketServer.PlayerKey and tostring(YeseMarketServer.PlayerKey(player) or "") or ""
    local pageRequest = playerKey ~= "" and managedCatalogPageQueryByKey[playerKey] or nil
    if pageRequest == nil then
        pageRequest = { page = 1, pageSize = MANAGED_CATALOG_PAGE_SIZE }
    end
    requestManagedCatalogPage(player, pageRequest, pageResult)
end

-- 批量命令公共流程：权限一次检查，逐行复用单条校验，结束时版本号只 +1、Transmit 一次。
local function batchManagedCatalog(player, args, applyRow)
    if not requireCatalogAdmin(player) then
        return
    end
    args = YeseMarketServer.CommandArgs(args)
    local rows = type(args.rows) == "table" and args.rows or {}
    local failed = {}
    local saved = 0
    local mutated = false
    local touchedStock = false
    local processed = 0
    for _, row in ipairs(rows) do
        if processed >= BATCH_MANAGED_CATALOG_LIMIT then
            -- 单命令上限 50 条，超出部分直接截断
            break
        end
        processed = processed + 1
        if type(row) ~= "table" then
            table.insert(failed, { fullType = "", errorKey = "ManagedCatalogInvalidItem" })
        else
            local result = applyRow(row)
            if result.ok then
                saved = saved + 1
                mutated = true
                touchedStock = touchedStock or result.touchedStock == true
            else
                table.insert(failed, { fullType = result.fullType, errorKey = result.errorKey })
            end
        end
    end

    if mutated then
        commitManagedCatalogMutation(touchedStock)
    end
    sendAdminBatchCatalog(player, { ok = #failed == 0, saved = saved, failed = failed })
    if mutated then
        sendManagedSharedAfterMutation(player)
    end
end

function YeseMarketServer.BatchSaveManagedCatalogItems(player, args)
    batchManagedCatalog(player, args, applyManagedCatalogBatchSave)
end

function YeseMarketServer.BatchRemoveManagedCatalogItems(player, args)
    batchManagedCatalog(player, args, applyManagedCatalogRemove)
end

require "MewrenTrading/catalog_transfer"
