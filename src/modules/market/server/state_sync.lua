require "MewrenTrading/server_settings"
require "MewrenTrading/protocol"
require "MewrenTrading/catalog"
require "MewrenTrading/server_runtime"
require "MewrenTrading/market_rotation"
require "MewrenTrading/economy_service"
require "MewrenTrading/skill_restore_service"

if YeseMarketServer.StateLoaded then
    return
end
YeseMarketServer.StateLoaded = true

local C = YeseMarketServer.Const
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}

YeseMarketServer.NOTICE_COLOR_RADIO = YeseMarketServer.NOTICE_COLOR_RADIO or "<RGB:0.7,0.7,0.7>"
YeseMarketServer.NOTICE_COLOR_GOLD = YeseMarketServer.NOTICE_COLOR_GOLD or "<RGB:1,0.82,0.25>"

local function maxPendingClaimAmount()
    local buyOrderMax = YeseMarketServer.SafeInt(C.MAX_BUY_ORDER_AMOUNT or 100, 100, 1, 10000)
    local recycleMax = YeseMarketServer.SafeInt(C.MAX_RECYCLE_AMOUNT or 100, 100, 1, 10000)
    return math.max(10000, buyOrderMax, recycleMax)
end

local function pendingSourceGroup(row)
    local source = tostring(row and row.source or "buy_order")
    if source == "admin_delisted_listing"
            or source == "expired_listing"
            or source == "cancelled_listing"
            or source == "purchased_listing"
            or source == "intercepted_listing" then
        return "listing"
    end
    if source == "redeem_code" then return "redeem_code" end
    return "buy_order"
end

local function delayedTradesList(trades)
    if type(trades) ~= "table" then
        return {}
    end
    if type(trades.delayedTrades) ~= "table" then
        trades.delayedTrades = {}
    end
    return trades.delayedTrades
end

local function nextDelayedTradeId(trades)
    trades.delayedNextId = YeseMarketServer.SafeInt(trades.delayedNextId, 1, 1, 2147483647)
    local id = tostring(trades.delayedNextId)
    trades.delayedNextId = trades.delayedNextId + 1
    if trades.delayedNextId > 2147483647 then
        trades.delayedNextId = 1
    end
    return id
end

function YeseMarketServer.UnregisterDelayedTrade(delayTradeId)
    delayTradeId = YeseMarketServer.SafeTrimmedString(delayTradeId, 64)
    if delayTradeId == "" then
        return
    end
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    local list = delayedTradesList(trades)
    local removed = false
    local index = #list
    while index >= 1 do
        local entry = list[index]
        if entry and tostring(entry.id or "") == delayTradeId then
            table.remove(list, index)
            removed = true
        end
        index = index - 1
    end
    if removed == true then
        YeseMarketServer.Transmit(C.TRADE_KEY)
    end
end

function YeseMarketServer.FindDelayedTrade(delayTradeId)
    delayTradeId = YeseMarketServer.SafeTrimmedString(delayTradeId, 64)
    if delayTradeId == "" then
        return nil, nil
    end
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    local list = delayedTradesList(trades)
    local index = 1
    while index <= #list do
        local entry = list[index]
        if entry and tostring(entry.id or "") == delayTradeId then
            return entry, index
        end
        index = index + 1
    end
    return nil, nil
end

local function registerDelayedTrade(ownerKey, row, reversal)
    ownerKey = YeseMarketServer.SafeTrimmedString(ownerKey, 128)
    if ownerKey == "" or type(row) ~= "table" or type(reversal) ~= "table" then
        return false
    end
    local kind = YeseMarketServer.SafeTrimmedString(reversal.kind, 32)
    if kind ~= "purchased_listing" and kind ~= "buy_order" then
        return false
    end
    local buyerKey = YeseMarketServer.SafeTrimmedString(reversal.buyerKey, 128)
    local sellerKey = YeseMarketServer.SafeTrimmedString(reversal.sellerKey, 128)
    if buyerKey == "" or sellerKey == "" then
        return false
    end
    local paid = YeseMarketServer.SafeInt(reversal.paid, 0, 0, 2147483647)
    local payout = YeseMarketServer.SafeInt(reversal.payout, 0, 0, 2147483647)
    local fee = YeseMarketServer.SafeInt(reversal.fee, 0, 0, 2147483647)
    if paid <= 0 or payout < 0 then
        return false
    end
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    local list = delayedTradesList(trades)
    local delayTradeId = YeseMarketServer.SafeTrimmedString(row.delayTradeId, 64)
    if delayTradeId == "" then
        delayTradeId = nextDelayedTradeId(trades)
    end
    row.delayTradeId = delayTradeId
    row.delayKind = kind
    row.buyerKey = buyerKey
    row.sellerKey = sellerKey
    row.buyerName = YeseMarketServer.SafeTrimmedString(reversal.buyerName, 64)
    row.sellerName = YeseMarketServer.SafeTrimmedString(reversal.sellerName, 64)
    row.paid = paid
    row.payout = payout
    row.fee = fee
    if reversal.orderId ~= nil then
        row.orderId = reversal.orderId
    end
    local entry = {
        id = delayTradeId,
        ownerKey = ownerKey,
        kind = kind,
        item = tostring(row.item or ""),
        amount = YeseMarketServer.SafeInt(row.amount, 0, 0, maxPendingClaimAmount()),
        paid = paid,
        payout = payout,
        fee = fee,
        buyerKey = buyerKey,
        sellerKey = sellerKey,
        buyerName = row.buyerName,
        sellerName = row.sellerName,
        availableAt = YeseMarketServer.SafeInt(row.availableAt, 0, 0, 2147483647),
    }
    if row.orderId ~= nil then
        entry.orderId = row.orderId
    end
    table.insert(list, entry)
    YeseMarketServer.Transmit(C.TRADE_KEY)
    return true
end

local function safeDelayedTradeRow(entry, serverNow)
    if type(entry) ~= "table" then
        return nil
    end
    local id = YeseMarketServer.SafeTrimmedString(entry.id, 64)
    local item = YeseMarketServer.SafeTrimmedString(entry.item, 128)
    local amount = YeseMarketServer.SafeInt(entry.amount, 0, 0, maxPendingClaimAmount())
    local paid = YeseMarketServer.SafeInt(entry.paid, 0, 0, 2147483647)
    local availableAt = YeseMarketServer.SafeInt(entry.availableAt, 0, 0, 2147483647)
    if id == "" or item == "" or amount <= 0 or paid <= 0 or availableAt <= 0 then
        return nil
    end
    serverNow = math.floor(tonumber(serverNow) or 0)
    if serverNow > 0 and availableAt <= serverNow then
        return nil
    end
    local kind = YeseMarketServer.SafeTrimmedString(entry.kind, 32)
    if kind ~= "purchased_listing" and kind ~= "buy_order" then
        return nil
    end
    return {
        id = id,
        kind = kind,
        item = item,
        amount = amount,
        paid = paid,
        payout = YeseMarketServer.SafeInt(entry.payout, 0, 0, 2147483647),
        fee = YeseMarketServer.SafeInt(entry.fee, 0, 0, 2147483647),
        buyer = YeseMarketServer.SafeTrimmedString(entry.buyerName, 64),
        seller = YeseMarketServer.SafeTrimmedString(entry.sellerName, 64),
        availableAt = availableAt,
    }
end

local function pendingRealTimeSeconds()
    if YeseMarketServer.RealTimeSeconds then
        local value = tonumber(YeseMarketServer.RealTimeSeconds())
        if value and value > 0 then
            return math.floor(value)
        end
    end
    if getTimestamp then
        local ok, value = pcall(function()
            return getTimestamp()
        end)
        value = tonumber(ok and value or nil)
        if value and value > 0 then
            return math.floor(value)
        end
    end
    if os and os.time then
        local ok, value = pcall(function()
            return os.time()
        end)
        value = tonumber(ok and value or nil)
        if value and value > 0 then
            return math.floor(value)
        end
    end
    return 0
end

local function pendingAvailableAt(row)
    return YeseMarketServer.SafeInt(row and row.availableAt, 0, 0, 2147483647)
end

local function isPendingClaimable(row, now)
    local availableAt = pendingAvailableAt(row)
    if availableAt <= 0 then
        return true
    end
    now = math.floor(tonumber(now) or 0)
    if now <= 0 then
        return true
    end
    return availableAt <= now
end

function YeseMarketServer.IsPendingClaimable(row, now)
    return isPendingClaimable(row, now) == true
end

local function forEachOnlinePlayer(exceptPlayer, callback)
    if not getOnlinePlayers or not callback then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end
    for i = 0, players:size() - 1 do
        local onlinePlayer = players:get(i)
        if onlinePlayer and onlinePlayer ~= exceptPlayer then
            callback(onlinePlayer)
        end
    end
end

local function refreshSandboxOptions()
    if YeseMarket and YeseMarket.ApplySandboxOptions then
        pcall(function()
            YeseMarket.ApplySandboxOptions()
        end)
    end
end

local function copyDisplayRow(row)
    local copy = {}
    if type(row) ~= "table" then
        return copy
    end
    for key, value in pairs(row) do
        copy[key] = value
    end
    return copy
end

local function rowDisplayPrice(row)
    return math.floor(tonumber(row and (row.marketPrice or row.recyclePrice or row.price or row.base)) or 0)
end

local function rowDisplayName(row)
    return tostring(row and (row.name or row.item or row.id) or "")
end

-- 目录行来自已按名称排好序的托管目录，价格并列时按名称的次序键等于已有序输入，
-- Kahlua 递归快排会在这种大列表上栈溢出，统一走迭代归并排序。
local function sortRowsByDisplayPrice(rows)
    YeseMarketServer.SortRowsByTextKey(rows, function(row)
        local price = math.max(0, rowDisplayPrice(row))
        return string.format("%012d", price) .. "\t" .. rowDisplayName(row)
    end)
end

local function categoryLabelKey(category)
    return "Category_" .. tostring(category or "other")
end

local function blackCategoryLabelKey(category)
    return "BlackCategory_" .. tostring(category or "other")
end

local function marketRowsWithPrices(rows)
    local result = {}
    for _, row in ipairs(rows or {}) do
        local copy = copyDisplayRow(row)
        copy.marketPrice = YeseMarketServer.MarketPrice(copy)
        table.insert(result, copy)
    end
    return result
end

local function goodsDisplayRows(rows)
    local buckets = {}
    for _, copy in ipairs(marketRowsWithPrices(rows)) do
        local category = tostring(copy.category or "other")
        buckets[category] = buckets[category] or {}
        table.insert(buckets[category], copy)
    end

    local sections = {}
    local function collectSection(category)
        local bucket = buckets[category]
        if not bucket or #bucket <= 0 then
            return
        end
        sortRowsByDisplayPrice(bucket)
        table.insert(sections, {
            category = category,
            rows = bucket,
            minPrice = rowDisplayPrice(bucket[1]),
            visibleCount = math.min(6, #bucket),
        })
        buckets[category] = nil
    end

    local extras = {}
    for category, _ in pairs(buckets) do
        table.insert(extras, category)
    end
    table.sort(extras)
    for _, category in ipairs(extras) do
        collectSection(category)
    end

    table.sort(sections, function(a, b)
        if a.minPrice == b.minPrice then
            return tostring(a.category or "") < tostring(b.category or "")
        end
        return (a.minPrice or 0) < (b.minPrice or 0)
    end)

    local result = {}
    for _, section in ipairs(sections) do
        for index, row in ipairs(section.rows or {}) do
            row.marketSection = section.category
            row.marketSectionLabelKey = categoryLabelKey(section.category)
            row.marketSectionCount = section.visibleCount or 0
            row.marketSectionFirst = index == 1
            row.marketVisible = index <= (section.visibleCount or 0)
            table.insert(result, row)
        end
    end
    return result
end

local function vehicleDisplayRows(rows)
    local result = {}
    for _, row in ipairs(rows or {}) do
        local copy = copyDisplayRow(row)
        copy.vehicleDisplayKind = "vehicle"
        copy.marketPrice = YeseMarketServer.MarketPrice(copy)
        table.insert(result, copy)
    end
    sortRowsByDisplayPrice(result)
    return result
end

local function buildSharedState()
    refreshSandboxOptions()
    if not YeseMarketServer.CommandEconomyRolled then
        YeseMarketServer.RollEconomy(false)
    end
    local economy = YeseMarketServer.Economy()
    local vehiclePool = YeseMarketServer.GetVehiclePool()

    return {
        economy = {
            day = economy.day,
            nextRefreshWorldHours = (math.floor(YeseMarketServer.CurrentDay()) + 1) * 24,
            prices = economy.prices,
            trends = economy.trends,
            fuelPrice = economy.fuelPrice,
            fuelPriceFactor = economy.fuelPriceFactor,
            fuelPriceTrend = economy.fuelPriceTrend,
            fuelPricePeriod = economy.fuelPricePeriod,
        },
        goods = YeseMarketServer.ManagedPublicRows("goods"),
        recycleGoods = YeseMarketServer.ManagedRecycleRows(),
        mewGoods = C.MEW_MARKET_ENABLED ~= false and YeseMarketServer.ManagedPublicRows("mew") or {},
        vehicles = vehiclePool,
        vehicleServices = {},
        vehicleGoods = vehicleDisplayRows(YeseMarketServer.VehicleMarketRows()),
        animals = YeseMarketServer.AnimalPublicRows(),
        furnitureCatalog = YeseMarketServer.FurniturePublicRows(),
        priceOverrides = YeseMarketServer.PublicAdminPriceOverrides and YeseMarketServer.PublicAdminPriceOverrides()
                or YeseMarket.EnsureAdminPriceBuckets(),

        sandboxConfig = YeseMarket.SandboxConfigSnapshot and YeseMarket.SandboxConfigSnapshot() or {},
    }
end

function YeseMarketServer.BuildSharedState()
    return buildSharedState()
end

local function shallowSharedEnvelope(payload)
    return {
        economy = payload.economy,
        goods = payload.goods,
        recycleGoods = payload.recycleGoods,
        mewGoods = payload.mewGoods,
        vehicles = payload.vehicles,
        vehicleServices = payload.vehicleServices,
        vehicleGoods = payload.vehicleGoods,
        animals = payload.animals,
        furnitureCatalog = payload.furnitureCatalog,
        priceOverrides = payload.priceOverrides,

        sandboxConfig = payload.sandboxConfig,
    }
end

local function buildStatsState()
    local stats = YeseMarketServer.MarketStats()
    return {
        stats = {
            day = stats.day,
            todayVolume = stats.todayVolume,
            yesterdayVolume = stats.yesterdayVolume,
            soldItems = stats.soldItems,
            recentEvents = stats.recentEvents,
        },
    }
end

local function finiteStateNumber(value)
    local number = tonumber(value)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        return nil
    end
    return number
end

local function roundedStateNumber(value)
    value = finiteStateNumber(value)
    if value == nil then return nil end
    return math.floor((value * 100) + 0.5) / 100
end

local function scriptItemHasType(definition, itemType)
    if definition == nil or itemType == nil or definition.isItemType == nil then return false end
    local ok, matches = pcall(function() return definition:isItemType(itemType) end)
    return ok and matches == true
end

local function stateSummaryForSnapshot(snapshot, definition)
    if type(snapshot) ~= "table" then
        return nil
    end
    local fluid = type(snapshot.fluid) == "table" and snapshot.fluid or nil
    if fluid ~= nil then
        local capacity = finiteStateNumber(fluid.capacity)
        if capacity ~= nil and capacity > 0 then
            local amount = 0
            for _, component in ipairs(type(fluid.components) == "table" and fluid.components or {}) do
                local componentAmount = finiteStateNumber(component and component.amount)
                if componentAmount ~= nil and componentAmount > 0 then
                    amount = amount + componentAmount
                end
            end
            amount = math.max(0, math.min(capacity, amount))
            return {
                kind = "remaining",
                current = roundedStateNumber(amount),
                maximum = roundedStateNumber(capacity),
                precision = 2,
                percent = math.max(0, math.min(100, math.floor((amount * 100 / capacity) + 0.5))),
            }
        end
    end
    local fields = type(snapshot.fields) == "table" and snapshot.fields or {}
    if ItemType ~= nil and scriptItemHasType(definition, ItemType.DRAINABLE) then
        local useDelta = finiteStateNumber(fields.useDelta)
        local maximum = useDelta ~= nil and useDelta > 0 and math.max(1, math.floor((1 / useDelta) + 0.5)) or nil
        local current = finiteStateNumber(fields.currentUses)
        if current == nil and useDelta ~= nil and useDelta > 0 then
            local currentUsesFloat = finiteStateNumber(fields.currentUsesFloat)
            if currentUsesFloat ~= nil then current = currentUsesFloat / useDelta end
        end
        if current == nil and useDelta ~= nil and useDelta > 0 then
            local usedDelta = finiteStateNumber(fields.usedDelta)
            if usedDelta ~= nil then current = usedDelta / useDelta end
        end
        if current ~= nil and maximum ~= nil then
            current = math.max(0, math.min(maximum, current))
            return {
                kind = "remaining",
                current = roundedStateNumber(current),
                maximum = maximum,
                precision = 0,
                percent = math.max(0, math.min(100, math.floor((current * 100 / maximum) + 0.5))),
            }
        end
    end
    local isDurabilityItem = ItemType ~= nil and (
        scriptItemHasType(definition, ItemType.WEAPON)
        or scriptItemHasType(definition, ItemType.CLOTHING)
    )
    if isDurabilityItem then
        local condition = finiteStateNumber(fields.condition)
        local conditionMax = finiteStateNumber(fields.conditionMax)
        if condition ~= nil and conditionMax ~= nil and conditionMax > 0 then
            condition = math.max(0, math.min(conditionMax, condition))
            return {
                kind = "durability",
                current = roundedStateNumber(condition),
                maximum = roundedStateNumber(conditionMax),
                precision = 0,
                percent = math.max(0, math.min(100, math.floor((condition * 100 / conditionMax) + 0.5))),
            }
        end
    end
    return nil
end

local function listingStateSummary(row)
    row = type(row) == "table" and row or {}
    local definition = nil
    if YeseMarketServer.GetScriptItem then
        local okDefinition, result = pcall(function()
            return YeseMarketServer.GetScriptItem(tostring(row.item or ""))
        end)
        if okDefinition then definition = result end
    end
    local summary = nil
    for _, snapshot in ipairs(type(row.itemSnapshots) == "table" and row.itemSnapshots or {}) do
        local snapshotSummary = stateSummaryForSnapshot(snapshot, definition)
        if snapshotSummary ~= nil and (summary == nil or snapshotSummary.percent < summary.percent) then
            summary = snapshotSummary
        end
    end
    if summary ~= nil then
        return summary
    end
    local usedDelta = finiteStateNumber(row.usedDelta)
    if usedDelta ~= nil then
        return { percent = math.max(0, math.min(100, math.floor((usedDelta * 100) + 0.5))) }
    end
    return nil
end

local function safeTradeRow(row, viewerKey, viewerAdmin)
    row = type(row) == "table" and row or {}
    local amount = YeseMarketServer.SafeInt(row.amount, 0, 0, 10000)
    local sellerKey = tostring(row.sellerKey or row.seller or "")
    local isMine = sellerKey ~= "" and sellerKey == tostring(viewerKey or "")
    local itemState = listingStateSummary(row)
    return {
        id = YeseMarketServer.SafeString(row.id, 128),
        seller = YeseMarketServer.SafeString(row.seller, 64),
        item = YeseMarketServer.SafeTrimmedString(row.item, 128),
        recordedMediaIndex = YeseMarketServer.SafeInt(row.recordedMediaIndex, -1, -1, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        amount = amount,
        price = YeseMarketServer.SafeInt(row.price, 0, 0, C.MAX_TRADE_PRICE or 9999),
        itemStateKind = itemState and itemState.kind or nil,
        itemStateCurrent = itemState and itemState.current or nil,
        itemStateMaximum = itemState and itemState.maximum or nil,
        itemStatePrecision = itemState and itemState.precision or nil,
        day = YeseMarketServer.SafeInt(row.day, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        listedAt = YeseMarketServer.SafeInt(row.listedAt, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        isMine = isMine,
        canBuy = isMine ~= true and amount > 0,
        canCancel = isMine == true,
        canAdminDelist = viewerAdmin == true and isMine ~= true,
    }
end

local function safeBuyOrderRow(row, viewerKey, viewerAdmin)
    row = type(row) == "table" and row or {}
    local amount = YeseMarketServer.SafeInt(row.amount, 0, 0, 10000)
    local remaining = YeseMarketServer.SafeInt(row.remaining, amount, 0, amount)
    local buyerKey = tostring(row.buyerKey or "")
    local isMine = buyerKey ~= "" and buyerKey == tostring(viewerKey or "")
    local unitPrice = YeseMarketServer.SafeInt(row.price, 0, 0, C.MAX_TRADE_PRICE or 9999)
    local escrow = YeseMarketServer.SafeInt(row.escrow, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647)
    local forfeitAmount = escrow
    return {
        id = YeseMarketServer.SafeInt(row.id, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        buyer = YeseMarketServer.SafeString(row.buyer, 64),
        item = YeseMarketServer.SafeTrimmedString(row.item, 128),
        amount = amount,
        remaining = remaining,
        price = unitPrice,
        day = YeseMarketServer.SafeInt(row.day, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        listedAt = YeseMarketServer.SafeInt(row.listedAt, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, YeseMarketServer.MAX_COMMAND_NUMBER or 2147483647),
        isMine = isMine,
        canCancel = isMine == true,
        canAdminDelist = viewerAdmin == true and isMine ~= true,
        forfeitAmount = viewerAdmin == true and forfeitAmount or nil,
        canFulfill = isMine ~= true and remaining > 0,
    }
end

local function buildPublicGroups(rows, listKey, amountKey, partyKey, descending, includeGroupId)
    local byItem = {}
    for _, row in ipairs(rows or {}) do
        if row and (row[amountKey] or 0) > 0 then
            local item = tostring(row.item or "")
            local group = byItem[item]
            if not group then
                group = { item = item, name = item }
                group[listKey] = {}
                if includeGroupId then group.groupId = "item:" .. item end
                byItem[item] = group
            end
            table.insert(group[listKey], row)
        end
    end

    local groups = {}
    for _, group in pairs(byItem) do
        table.sort(group[listKey], function(a, b)
            local ap, bp = tonumber(a and a.price) or 0, tonumber(b and b.price) or 0
            if ap == bp then
                return tostring(a and a[partyKey] or "") < tostring(b and b[partyKey] or "")
            end
            if descending then return ap > bp end
            return ap < bp
        end)
        table.insert(groups, group)
    end
    table.sort(groups, function(a, b)
        return tostring(a.name or "") < tostring(b.name or "")
    end)
    return groups
end

local function buildPublicTradeGroups(rows)
    return buildPublicGroups(rows, "listings", "amount", "seller", false, true)
end

local function buildPublicBuyOrderGroups(rows)
    return buildPublicGroups(rows, "orders", "remaining", "buyer", true, false)
end

local function tradeSummaryForPlayer(player)
    local playerKey = YeseMarketServer.PlayerKey(player)
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    trades.list = trades.list or {}
    local mine = 0
    local active = 0
    for _, listing in ipairs(trades.list) do
        local amount = type(listing) == "table" and YeseMarketServer.SafeInt(listing.amount, 0, 0, 10000) or 0
        if type(listing) == "table" and listing.sold ~= true and listing.cancelled ~= true and amount > 0 then
            active = active + 1
            if tostring(listing.sellerKey or listing.seller or "") == playerKey then
                mine = mine + 1
            end
        end
    end
    return mine, active
end

local TRADE_PAGE_QUERY_MAX = 64
local tradePageQueryByKey = {}
local hasTradePinyin, toTradePinyin = pcall(require, "pinyin")
local tradeSearchNameCache = {}

local function tradeServerNow()
    return pendingRealTimeSeconds()
end

local function tradePageSizeDefault()
    return YeseMarketServer.SafeInt(C.TRADE_PAGE_SIZE or 20, 20, 10, C.TRADE_PAGE_SIZE_MAX or 50)
end

local function tradePageSizeMax()
    return YeseMarketServer.SafeInt(C.TRADE_PAGE_SIZE_MAX or 50, 50, 10, 100)
end

local function lowerTradeText(value)
    return string.lower(tostring(value or ""))
end

local function trimTradeText(value)
    value = tostring(value or "")
    value = string.gsub(value, "^%s+", "")
    value = string.gsub(value, "%s+$", "")
    return value
end

local function tradeItemSearchName(fullType)
    fullType = tostring(fullType or "")
    local cached = tradeSearchNameCache[fullType]
    if cached ~= nil then
        return cached
    end
    local name = fullType
    if YeseMarketServer.GetScriptItem then
        local okDefinition, definition = pcall(function()
            return YeseMarketServer.GetScriptItem(fullType)
        end)
        if okDefinition == true and definition ~= nil and definition.getDisplayName ~= nil then
            local okName, displayName = pcall(function()
                return definition:getDisplayName()
            end)
            if okName == true and displayName ~= nil and tostring(displayName) ~= "" then
                name = tostring(displayName)
            end
        end
    end
    tradeSearchNameCache[fullType] = name
    return name
end

local function appendTradeSearchKey(keys, value)
    value = lowerTradeText(trimTradeText(value))
    if value == "" then
        return
    end
    table.insert(keys, value)
end

local function tradeSearchKeys(fullType, extraA, extraB)
    local keys = {}
    local item = tostring(fullType or "")
    local displayName = tradeItemSearchName(item)
    appendTradeSearchKey(keys, item)
    appendTradeSearchKey(keys, displayName)
    appendTradeSearchKey(keys, extraA)
    appendTradeSearchKey(keys, extraB)
    local shortType = string.match(item, "([^%.]+)$")
    appendTradeSearchKey(keys, shortType)
    if hasTradePinyin == true and toTradePinyin ~= nil and toTradePinyin ~= false then
        local ok, pinyin = pcall(function()
            return toTradePinyin(tostring(displayName or ""), " ")
        end)
        if ok == true and pinyin ~= nil and pinyin ~= false and tostring(pinyin) ~= "" then
            pinyin = lowerTradeText(pinyin)
            appendTradeSearchKey(keys, pinyin)
            local compactPinyin = string.gsub(pinyin, "%s+", "")
            appendTradeSearchKey(keys, compactPinyin)
            local initials = ""
            for token in string.gmatch(pinyin, "[^%s]+") do
                initials = initials .. string.sub(token, 1, 1)
            end
            appendTradeSearchKey(keys, initials)
        end
    end
    return keys
end

local function tradeQueryMatches(keys, query)
    if query == "" then
        return true
    end
    local index = 1
    while index <= #keys do
        if string.find(tostring(keys[index] or ""), query, 1, true) ~= nil then
            return true
        end
        index = index + 1
    end
    return false
end

local function tradeRowExpired(expiresAt, serverNow)
    expiresAt = math.floor(tonumber(expiresAt) or 0)
    if expiresAt <= 0 then
        return true
    end
    serverNow = math.floor(tonumber(serverNow) or 0)
    if serverNow <= 0 then
        return false
    end
    return expiresAt <= serverNow
end

local function tradePublicationTime(listedAt, expiresAt)
    listedAt = math.floor(tonumber(listedAt) or 0)
    if listedAt > 0 then
        return listedAt
    end
    return math.max(0, math.floor(tonumber(expiresAt) or 0))
end

local function tradePageSortKey(sortMode, price, listedAt, expiresAt, name, kind, id, amount)
    local timeValue = tradePublicationTime(listedAt, expiresAt)
    local priceValue = math.max(0, math.floor(tonumber(price) or 0))
    local nameKey = lowerTradeText(name)
    local kindKey = tostring(kind or "")
    local idKey = tostring(id or "")
    local timeKey = string.format("%012d", timeValue)
    if sortMode == "newest" then
        timeKey = string.format("%012d", math.max(0, 2147483647 - timeValue))
    end
    local priceKey = string.format("%012d", priceValue)
    if sortMode == "priceDesc" then
        priceKey = string.format("%012d", math.max(0, 999999 - priceValue))
    end
    if sortMode == "priceAsc" or sortMode == "priceDesc" then
        return priceKey .. "\t" .. timeKey .. "\t" .. nameKey .. "\t" .. kindKey .. "\t" .. idKey
    end
    local value = nil
    if sortMode == "amountAsc" or sortMode == "amountDesc" then
        value = math.max(0, math.floor(tonumber(amount) or 0))
    elseif sortMode == "expiryAsc" or sortMode == "expiryDesc" then
        value = math.max(0, math.floor(tonumber(expiresAt) or 0))
    end
    if value ~= nil then
        if sortMode == "amountDesc" or sortMode == "expiryDesc" then value = math.max(0, 2147483647 - value) end
        return string.format("%012d", value) .. "\t" .. timeKey .. "\t" .. nameKey .. "\t" .. kindKey .. "\t" .. idKey
    end
    return timeKey .. "\t" .. nameKey .. "\t" .. kindKey .. "\t" .. idKey
end

local function normalizeTradePageArgs(player, args)
    args = type(args) == "table" and args or {}
    local viewerAdmin = YeseMarketServer.IsFullAdmin and YeseMarketServer.IsFullAdmin(player) == true
    local filter = tostring(args.filter or "all")
    if filter ~= "listing" and filter ~= "buyOrder" and filter ~= "delayed" then
        filter = "all"
    end
    if filter == "delayed" and viewerAdmin ~= true then
        filter = "all"
    end
    local sortMode = tostring(args.sort or "oldest")
    if sortMode ~= "newest" and sortMode ~= "priceAsc" and sortMode ~= "priceDesc"
            and sortMode ~= "amountAsc" and sortMode ~= "amountDesc"
            and sortMode ~= "expiryAsc" and sortMode ~= "expiryDesc" then
        sortMode = "oldest"
    end
    local category = tostring(args.category or "all")
    local categories = YeseMarket.TRADE_CATEGORY_SET or {
        all=true, firearm=true, ammo=true, melee=true, vehicle=true,
        equipment=true, medical=true, food=true, material=true, tool=true,
        farming=true, electronics=true, book=true, growth=true, other=true,
    }
    if not categories[category] then category = "all" end
    local pageSizeMax = tradePageSizeMax()
    local pageSize = YeseMarketServer.SafeInt(args.pageSize, tradePageSizeDefault(), 1, pageSizeMax)
    local page = YeseMarketServer.SafeInt(args.page, 1, 1, 100000)
    local query = lowerTradeText(trimTradeText(args.query))
    if string.len(query) > TRADE_PAGE_QUERY_MAX then
        query = string.sub(query, 1, TRADE_PAGE_QUERY_MAX)
    end
    return {
        filter = filter,
        category = category,
        sort = sortMode,
        page = page,
        pageSize = pageSize,
        query = query,
    }
end

local function playerTradePageKey(player)
    if YeseMarketServer.PlayerKey then
        return tostring(YeseMarketServer.PlayerKey(player) or "")
    end
    return ""
end

local function rememberTradePageQuery(player, query)
    local key = playerTradePageKey(player)
    if key == "" then
        return
    end
    tradePageQueryByKey[key] = {
        filter = query.filter,
        category = query.category,
        sort = query.sort,
        page = query.page,
        pageSize = query.pageSize,
        query = query.query,
    }
end

local function lastTradePageQuery(player)
    local key = playerTradePageKey(player)
    if key == "" then
        return nil
    end
    local stored = tradePageQueryByKey[key]
    if type(stored) ~= "table" then
        return nil
    end
    return stored
end

local function tradePageContext()
    local trades = YeseMarketServer.DataBucket(C.TRADE_KEY)
    local context = { trades = trades, listings = {}, mineByKey = {}, queries = {}, serverNow = tradeServerNow() }
    for _, row in ipairs(trades.list or {}) do
        if type(row) == "table" and row.sold ~= true and row.cancelled ~= true and YeseMarketServer.SafeInt(row.amount, 0, 0, 10000) > 0 then
            context.listings[#context.listings + 1] = row
            local key = tostring(row.sellerKey or row.seller or "")
            if context.mineByKey[key] == nil then context.mineByKey[key] = {} end
            local mine = context.mineByKey[key]
            mine[#mine + 1] = row
        end
    end
    tradeSearchNameCache = {}
    return context
end

local function buildTradesSummary(player, context)
    local mine, active
    if context then
        mine = #(context.mineByKey[YeseMarketServer.PlayerKey(player)] or {})
        active = #context.listings
    else
        mine, active = tradeSummaryForPlayer(player)
    end
    return {
        paged = true,
        pageReady = false,
        trades = {},
        buyOrders = {},
        pageRows = {},
        mineListings = {},
        delayedTrades = {},
        tradeActiveListings = active,
        tradeMineListings = mine,
        serverNow = tradeServerNow(),
    }
end

-- Sort/filter fields contain no snapshots and no viewer-specific permissions.
local function tradePageFields(row, kind)
    return {
        id = kind == "listing" and YeseMarketServer.SafeString(row.id, 128)
                or YeseMarketServer.SafeInt(row.id, 0, 0, 2147483647),
        item = YeseMarketServer.SafeTrimmedString(row.item, 128),
        seller = YeseMarketServer.SafeString(row.seller, 64),
        buyer = YeseMarketServer.SafeString(row.buyer, 64),
        price = YeseMarketServer.SafeInt(row.price, 0, 0, C.MAX_TRADE_PRICE or 9999),
        listedAt = YeseMarketServer.SafeInt(row.listedAt, 0, 0, 2147483647),
        expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, 2147483647),
    }
end

local function tradePageEntries(context, args, viewerAdmin)
    local cacheKey = args.filter .. "\n" .. args.category .. "\n" .. args.sort .. "\n" .. tostring(viewerAdmin == true) .. "\n" .. args.query
    if context.queries[cacheKey] then return context.queries[cacheKey] end
    local trades = context.trades
    local serverNow = context.serverNow
    local buyOrders = YeseMarketServer.DataBucket(C.BUY_ORDER_KEY)
    buyOrders.list = buyOrders.list or {}
    local entries = {}
    local includeListings = args.filter == "all" or args.filter == "listing"
    local includeBuyOrders = args.filter == "all" or args.filter == "buyOrder"
    local includeDelayed = viewerAdmin == true and (args.filter == "all" or args.filter == "delayed")
    local query = args.query
    local function categoryMatches(item)
        return args.category == "all" or YeseMarket.TradeDisplayCategory(item) == args.category
    end

    local listingIndex = 1
    while includeListings == true and listingIndex <= #context.listings do
        local row = context.listings[listingIndex]
        if row then
            local publicRow = tradePageFields(row, "listing")
            if includeListings == true and tradeRowExpired(publicRow.expiresAt, serverNow) ~= true then
                if categoryMatches(publicRow.item) and (query == "" or tradeQueryMatches(tradeSearchKeys(publicRow.item, publicRow.seller, nil), query) == true) then
                    table.insert(entries, {
                        kind = "listing",
                        row = row,
                        sortKey = tradePageSortKey(args.sort, publicRow.price, publicRow.listedAt, publicRow.expiresAt, tradeItemSearchName(publicRow.item), "listing", publicRow.id, row.amount),
                    })
                end
            end
        end
        listingIndex = listingIndex + 1
    end

    local buyIndex = 1
    while includeBuyOrders == true and buyIndex <= #buyOrders.list do
        local row = buyOrders.list[buyIndex]
        if type(row) == "table" and row.cancelled ~= true and row.completed ~= true and row.expired ~= true and YeseMarketServer.SafeInt(row.remaining, 0, 0, 10000) > 0 then
            local publicRow = tradePageFields(row, "buyOrder")
            if includeBuyOrders == true and tradeRowExpired(publicRow.expiresAt, serverNow) ~= true then
                if categoryMatches(publicRow.item) and (query == "" or tradeQueryMatches(tradeSearchKeys(publicRow.item, publicRow.buyer, nil), query) == true) then
                    table.insert(entries, {
                        kind = "buyOrder",
                        row = row,
                        sortKey = tradePageSortKey(args.sort, publicRow.price, publicRow.listedAt, publicRow.expiresAt, tradeItemSearchName(publicRow.item), "buyOrder", publicRow.id, row.remaining),
                    })
                end
            end
        end
        buyIndex = buyIndex + 1
    end

    if includeDelayed == true then
        local delayedList = delayedTradesList(trades)
        local delayedIndex = 1
        while delayedIndex <= #delayedList do
            local publicDelayed = safeDelayedTradeRow(delayedList[delayedIndex], serverNow)
            if publicDelayed ~= nil then
                if categoryMatches(publicDelayed.item) and (query == "" or tradeQueryMatches(tradeSearchKeys(publicDelayed.item, publicDelayed.buyer, publicDelayed.seller), query) == true) then
                    table.insert(entries, {
                        kind = "delayed",
                        row = publicDelayed,
                        sortKey = tradePageSortKey(args.sort, math.floor((tonumber(publicDelayed.paid) or 0)/math.max(1,tonumber(publicDelayed.amount) or 1)), publicDelayed.availableAt, publicDelayed.availableAt, tradeItemSearchName(publicDelayed.item), "delayed", publicDelayed.id, publicDelayed.amount),
                    })
                end
            end
            delayedIndex = delayedIndex + 1
        end
    end

    YeseMarketServer.SortRowsByTextKey(entries, function(entry)
        return entry.sortKey
    end)
    -- Distinct searches must not retain one whole index per connected player.
    if (context.queryCount or 0) < 4 then
        context.queries[cacheKey] = entries
        context.queryCount = (context.queryCount or 0) + 1
    end
    return entries
end

local function buildTradesPage(player, args, context)
    args = normalizeTradePageArgs(player, args)
    context = context or tradePageContext()
    local viewerKey = YeseMarketServer.PlayerKey(player)
    local viewerAdmin = YeseMarketServer.IsFullAdmin and YeseMarketServer.IsFullAdmin(player) == true
    local entries = tradePageEntries(context, args, viewerAdmin)
    local mineListings = {}
    for _, row in ipairs(context.mineByKey[viewerKey] or {}) do
        mineListings[#mineListings + 1] = safeTradeRow(row, viewerKey, viewerAdmin)
    end

    local total = #entries
    local pageSize = args.pageSize
    local totalPages = 1
    if total > 0 then
        totalPages = math.floor((total + pageSize - 1) / pageSize)
    end
    local page = args.page
    if page > totalPages then
        page = totalPages
    end
    local startIndex = (page - 1) * pageSize + 1
    local endIndex = math.min(total, startIndex + pageSize - 1)
    local pageRows = {}
    local pageTrades = {}
    local pageBuyOrders = {}
    local pageDelayed = {}
    if startIndex <= endIndex then
        local index = startIndex
        while index <= endIndex do
            local entry = entries[index]
            local publicRow
            if entry.kind == "listing" then publicRow = safeTradeRow(entry.row, viewerKey, viewerAdmin)
            elseif entry.kind == "buyOrder" then publicRow = safeBuyOrderRow(entry.row, viewerKey, viewerAdmin)
            else publicRow = entry.row end
            table.insert(pageRows, {
                kind = entry.kind,
                row = publicRow,
            })
            if entry.kind == "listing" then
                table.insert(pageTrades, publicRow)
            elseif entry.kind == "buyOrder" then
                table.insert(pageBuyOrders, publicRow)
            else
                table.insert(pageDelayed, publicRow)
            end
            index = index + 1
        end
    end

    return {
        paged = true,
        pageReady = true,
        page = page,
        pageSize = pageSize,
        total = total,
        totalPages = totalPages,
        filter = args.filter,
        category = args.category,
        sort = args.sort,
        query = args.query,
        trades = pageTrades,
        buyOrders = pageBuyOrders,
        pageRows = pageRows,
        mineListings = mineListings,
        delayedTrades = pageDelayed,
        tradeActiveListings = #context.listings,
        serverNow = context.serverNow,
    }
end

function YeseMarketServer.RequestTradePage(player, args)
    args = normalizeTradePageArgs(player, args)
    rememberTradePageQuery(player, args)
    YeseMarketServer.SendTradeState(player, buildTradesPage(player, args))
end

local function buildTradesState(player, context)
    local stored = lastTradePageQuery(player)
    if stored ~= nil then
        return buildTradesPage(player, stored, context)
    end
    return buildTradesSummary(player, context)
end

local function buildAuctionsState(player)
    local viewerKey = YeseMarketServer.PlayerKey(player)
    local viewerAdmin = YeseMarketServer.IsAdmin and YeseMarketServer.IsAdmin(player) == true
    local data = YeseMarketServer.DataBucket(C.AUCTION_KEY)
    data.list = type(data.list) == "table" and data.list or {}
    local rows = {}
    for _, row in ipairs(data.list) do
        if type(row) == "table" and row.status == "active" then
            local bidderKey = tostring(row.currentBidderKey or "")
            local minBid = YeseMarketServer.SafeInt(row.startPrice, 1, 1, 2147483647)
            if YeseMarketServer.AuctionMinBid then
                minBid = YeseMarketServer.AuctionMinBid(row)
            end
            local publicItems = {}
            if YeseMarketServer.AuctionPublicItems then
                publicItems = YeseMarketServer.AuctionPublicItems(row)
            end
            if type(publicItems) ~= "table" or #publicItems <= 0 then
                publicItems = {
                    {
                        item = tostring(row.item or ""),
                        amount = YeseMarketServer.SafeInt(row.amount, 1, 1, 10000),
                    },
                }
            end
            local totalAmount = 0
            local sanitizedItems = {}
            for _, line in ipairs(publicItems) do
                local fullType = tostring(line and line.item or "")
                local amount = YeseMarketServer.SafeInt(line and line.amount, 0, 0, 10000)
                if fullType ~= "" and amount > 0 then
                    table.insert(sanitizedItems, { item = fullType, amount = amount })
                    totalAmount = totalAmount + amount
                end
            end
            if #sanitizedItems <= 0 then
                sanitizedItems = { { item = tostring(row.item or ""), amount = YeseMarketServer.SafeInt(row.amount, 1, 1, 10000) } }
                totalAmount = sanitizedItems[1].amount
            end
            table.insert(rows, {
                id = YeseMarketServer.SafeInt(row.id, 0, 0, 2147483647),
                item = sanitizedItems[1].item,
                amount = totalAmount,
                items = sanitizedItems,
                startPrice = YeseMarketServer.SafeInt(row.startPrice, 1, 1, 2147483647),
                currentBid = YeseMarketServer.SafeInt(row.currentBid, 0, 0, 2147483647),
                currentBidder = tostring(row.currentBidder or ""),
                bidCount = YeseMarketServer.SafeInt(row.bidCount, 0, 0, 2147483647),
                createdBy = tostring(row.createdBy or ""),
                createdAt = YeseMarketServer.SafeInt(row.createdAt, 0, 0, 2147483647),
                expiresAt = YeseMarketServer.SafeInt(row.expiresAt, 0, 0, 2147483647),
                minBid = minBid,
                isHighBidder = bidderKey ~= "" and bidderKey == viewerKey,
                canCancel = viewerAdmin,
            })
        end
    end
    local serverNow = 0
    if YeseMarketServer.RealTimeSeconds then
        serverNow = YeseMarketServer.RealTimeSeconds()
    end
    return { auctions = rows, serverNow = serverNow }
end

local function pendingDeliveryName(row)
    row = row or {}
    return tostring(row.item or "")
end

local function buildPendingDeliveries(data)
    local rows = {}
    for index, row in ipairs((data and data.returns) or {}) do
        if row then
            local snapshots = type(row.snapshots) == "table" and row.snapshots or nil
            local amount = snapshots and #snapshots or 0
            if amount > 0 then
                table.insert(rows, {
                    id = index,
                    item = tostring(row.item or ""),
                    name = pendingDeliveryName(row),
                    amount = amount,
                    source = tostring(row.source or "buy_order"),
                    group = pendingSourceGroup(row),
                    availableAt = pendingAvailableAt(row),
                })
            end
        end
    end
    return rows
end

local function recentAccountFlowItemRows(source)
    if type(source) ~= "table" then
        return nil
    end
    local rows = {}
    for _, sourceRow in ipairs(source) do
        if #rows >= 100 then
            break
        end
        local item = YeseMarketServer.SafeString(sourceRow and sourceRow.item, 128)
        local amount = math.max(0, math.floor(tonumber(sourceRow and sourceRow.amount) or 0))
        if item ~= "" and amount > 0 then
            table.insert(rows, { item = item, amount = amount })
        end
    end
    return #rows > 0 and rows or nil
end

local function recentAccountFlowRows(pdata)
    if YeseMarketServer.RollAccountFlowLedger then
        YeseMarketServer.RollAccountFlowLedger(pdata)
    end
    local source = type(pdata and pdata.accountFlowLedger) == "table" and pdata.accountFlowLedger or {}
    local rows = {}
    local maximum = math.min(#source, 10)
    for index = 1, maximum do
        local row = source[index]
        if type(row) == "table" then
            table.insert(rows, {
                time = YeseMarketServer.SafeString(row.time, 16),
                kind = YeseMarketServer.SafeString(row.kind, 48),
                direction = tostring(row.direction or "out") == "in" and "in" or "out",
                item = YeseMarketServer.SafeString(row.item, 128),
                amount = math.max(0, math.floor(tonumber(row.amount) or 0)),
                coins = math.max(0, math.floor(tonumber(row.coins) or 0)),
                peer = row.peer and YeseMarketServer.SafeString(row.peer, 64) or nil,
                label = row.label and YeseMarketServer.SafeString(row.label, 128) or nil,
                labelKey = row.labelKey and YeseMarketServer.SafeString(row.labelKey, 128) or nil,
                cash = row.cash ~= nil and math.max(0, math.floor(tonumber(row.cash) or 0)) or nil,
                items = recentAccountFlowItemRows(row.items),
            })
        end
    end
    return rows
end

local checkoutNonceSyncFailed = false
local function playerCheckoutNonce(player)
    if not YeseMarketServer.GetMewCheckoutNonce then return nil end
    local ok, nonce = pcall(YeseMarketServer.GetMewCheckoutNonce, player)
    if ok then
        checkoutNonceSyncFailed = false
        return nonce
    end
    -- An optional purchase token must not block balances, flows or rewards.
    -- A missing nonce keeps Mew purchases closed until the next successful sync.
    if not checkoutNonceSyncFailed then
        print("[MewrenMarket] checkout nonce sync failed; account state still sent: " .. tostring(nonce))
        checkoutNonceSyncFailed = true
    end
    return nil
end

local function buildPlayerSlice(player)
    local pdata = YeseMarketServer.PlayerData(player)
    if YeseMarketServer.NormalizeTraitShopCount and YeseMarketServer.NormalizeTraitShopCount(player, pdata) then
        YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    end
    if YeseMarketServer.RollPlayerFlowData then
        YeseMarketServer.RollPlayerFlowData(pdata)
    end
    local day = math.floor(YeseMarketServer.CurrentDay())
    local recentFlows = recentAccountFlowRows(pdata)
    local tradeMineListings, tradeActiveListings = tradeSummaryForPlayer(player)
    local traitShop = YeseMarketServer.TraitShopPlayerState and YeseMarketServer.TraitShopPlayerState(player, pdata) or nil
    local serverNow = pendingRealTimeSeconds()

    return {
        coins = pdata.coins or 0,
        mewCoins = pdata.mewCoins or 0,
        mewCheckoutNonce = playerCheckoutNonce(player),
        flowDay = pdata.flowDay or day,
        flowIncome = pdata.flowIncome or 0,
        flowExpense = pdata.flowExpense or 0,
        recentAccountFlows = recentFlows,
        extraLifeCharges = pdata.extraLifeCharges or 0,
        extraLifeMax = C.EXTRA_LIFE_MAX or 5,
        traitShopAddedCount = traitShop and traitShop.traitShopAddedCount or pdata.traitShopAddedCount or 0,
        traitShopAddedTraits = traitShop and traitShop.traitShopAddedTraits or pdata.traitShopAddedTraits or {},
        traitShopOwnedTraits = traitShop and traitShop.traitShopOwnedTraits or {},
        traitRestore = YeseMarketServer.TraitRestorePlayerState and YeseMarketServer.TraitRestorePlayerState(player, pdata) or nil,
        tradeFeeRate = YeseMarketServer.TradeFeeRate(0),
        tradeMineListings = tradeMineListings,
        tradeActiveListings = tradeActiveListings,
        pendingDeliveries = buildPendingDeliveries(pdata),

        skillRestore = YeseMarketServer.SkillRestorePlayerState and YeseMarketServer.SkillRestorePlayerState(player, pdata) or nil,
        recycleQuota = YeseMarketServer.RecycleQuotaPlayerState and YeseMarketServer.RecycleQuotaPlayerState(player) or nil,
        serverNow = serverNow,
    }
end

function YeseMarketServer.SendScopedState(player, shared)
    YeseMarketServer.SendSharedState(player, shared)
    YeseMarketServer.SendTradeState(player)
    YeseMarketServer.SendAuctionsState(player)
    YeseMarketServer.SendStatsState(player)
    YeseMarketServer.SendPlayerState(player)
end

function YeseMarketServer.SendSharedState(player, shared)
    YeseMarketServer.StateSentInCommand = true
    local payload = shared or YeseMarketServer.BuildSharedState()
    YeseMarketServer.SendToPlayer(player, S2C.SharedState or "SharedState", shallowSharedEnvelope(payload))
end

function YeseMarketServer.SendStatsState(player, payload)
    YeseMarketServer.StateSentInCommand = true
    YeseMarketServer.SendToPlayer(player, S2C.StatsState or "StatsState", payload or buildStatsState())
end

function YeseMarketServer.SendTradeState(player, payload)
    YeseMarketServer.StateSentInCommand = true
    YeseMarketServer.SendToPlayer(player, S2C.TradeState or "TradeState", payload or buildTradesState(player))
end

function YeseMarketServer.SendAuctionsState(player, payload)
    YeseMarketServer.StateSentInCommand = true
    YeseMarketServer.SendToPlayer(player, S2C.AuctionState or "AuctionState", payload or buildAuctionsState(player))
end

function YeseMarketServer.SendPlayerState(player)
    local payload = buildPlayerSlice(player)
    YeseMarketServer.SendToPlayer(player, S2C.PlayerState or "PlayerState", payload)
    YeseMarketServer.StateSentInCommand = true
end

function YeseMarketServer.SendPlayerStateByPlayerKey(targetKey)
    local onlinePlayer = YeseMarketServer.GetOnlinePlayerByKey(targetKey)
    if onlinePlayer then
        YeseMarketServer.SendPlayerState(onlinePlayer)
    end
end

function YeseMarketServer.Reply(player, key, params, sync)
    sync = sync or { player = true }
    YeseMarketServer.SendToPlayer(player, S2C.Message or "Message", {
        key = key,
        params = params or {},
        action = sync.messageAction,
    })
    if sync.full then
        YeseMarketServer.SendScopedState(player)
        return
    end
    if sync.shared then
        YeseMarketServer.SendSharedState(player)
    end
    if sync.stats then
        YeseMarketServer.SendStatsState(player)
    end
    if sync.trades then
        YeseMarketServer.SendTradeState(player)
    end
    if sync.auction then
        YeseMarketServer.SendAuctionsState(player)
    end
    if sync.player then
        YeseMarketServer.SendPlayerState(player)
    end
end

function YeseMarketServer.SendNotice(player, messageKey, params, color)
    if not messageKey or messageKey == "" then
        return
    end
    YeseMarketServer.SendToPlayer(player, S2C.Notice or "Notice", {
        key = messageKey,
        params = params or {},
        color = color or YeseMarketServer.NOTICE_COLOR_RADIO,
    })
end

function YeseMarketServer.BroadcastNotice(messageKey, exceptPlayer, params, color)
    if not messageKey or messageKey == "" then
        return
    end
    local payload = { key = messageKey, params = params or {}, color = color or YeseMarketServer.NOTICE_COLOR_GOLD }
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        YeseMarketServer.SendToPlayer(onlinePlayer, S2C.Notice or "Notice", payload)
    end)
end

function YeseMarketServer.BroadcastSharedState(exceptPlayer, shared)
    local payload = shared or YeseMarketServer.BuildSharedState()
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        YeseMarketServer.SendSharedState(onlinePlayer, payload)
    end)
end

function YeseMarketServer.BroadcastStatsState(exceptPlayer)
    local payload = buildStatsState()
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        YeseMarketServer.SendStatsState(onlinePlayer, payload)
    end)
end

function YeseMarketServer.BroadcastTradeState(exceptPlayer)
    -- Scope caches to this synchronous broadcast so mutations/permissions never go stale.
    local context
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        context = context or tradePageContext()
        YeseMarketServer.SendTradeState(onlinePlayer, buildTradesState(onlinePlayer, context))
    end)
end

function YeseMarketServer.BroadcastAuctionsState(exceptPlayer)
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        YeseMarketServer.SendAuctionsState(onlinePlayer)
    end)
end

function YeseMarketServer.BroadcastPlayerState(exceptPlayer)
    forEachOnlinePlayer(exceptPlayer, function(onlinePlayer)
        YeseMarketServer.SendPlayerState(onlinePlayer)
    end)
end

function YeseMarketServer.QueueReturnedItems(targetKey, itemType, amount, snapshots, displayName, source, availableAt, reversal)
    targetKey = YeseMarketServer.SafeTrimmedString(targetKey, 128)
    itemType = YeseMarketServer.SafeTrimmedString(itemType, 128)
    if targetKey == "" or itemType == "" or not YeseMarketServer.GetScriptItem or not YeseMarketServer.GetScriptItem(itemType) then
        return false
    end
    if type(snapshots) ~= "table" or #snapshots <= 0 then
        return false
    end
    local data = YeseMarketServer.DataBucket(targetKey)
    data.returns = data.returns or {}
    local row = {
        item = itemType,
        amount = YeseMarketServer.SafeInt(amount, 1, 1, maxPendingClaimAmount()),
        source = YeseMarketServer.SafeTrimmedString(source or "buy_order", 64),
        availableAt = YeseMarketServer.SafeInt(availableAt, 0, 0, 2147483647),
    }
    row.snapshots = snapshots
    row.amount = math.min(#snapshots, maxPendingClaimAmount())
    table.insert(data.returns, row)
    if pendingAvailableAt(row) > 0 and type(reversal) == "table" then
        if registerDelayedTrade(targetKey, row, reversal) ~= true then
            table.remove(data.returns, #data.returns)
            return false
        end
    end
    YeseMarketServer.Transmit(targetKey)
    return true
end

local function tryAddPendingItem(player, row, snapshot)
    local fullType = tostring(row and row.item or "")
    if fullType == "" or not YeseMarketServer.GetScriptItem or not YeseMarketServer.GetScriptItem(fullType) then
        return nil
    end
    if not snapshot then
        return nil
    end
    local ok, item = pcall(function()
        if YeseMarketServer.AddInventoryItemFromSnapshot then
            return YeseMarketServer.AddInventoryItemFromSnapshot(player, snapshot, fullType)
        end
        return nil
    end)
    if ok then
        return item
    end
    return nil
end

local function claimReturnedItems(player, requestedIndex, requestedAmount, requestedGroup)
    local data = YeseMarketServer.PlayerData(player)
    if not data.returns or #data.returns <= 0 then
        return 0
    end
    requestedIndex = YeseMarketServer.SafeInt(requestedIndex, 0, 0, maxPendingClaimAmount())
    requestedAmount = YeseMarketServer.SafeInt(requestedAmount, 1, 1, maxPendingClaimAmount())
    requestedGroup = tostring(requestedGroup or "")
    if requestedGroup ~= "listing" and requestedGroup ~= "buy_order" then
        requestedGroup = ""
    end
    local now = pendingRealTimeSeconds()
    local remaining = {}
    local claimed = 0
    local lockedRequested = false
    for rowIndex, row in ipairs(data.returns) do
        row.item = YeseMarketServer.SafeTrimmedString(row and row.item, 128)
        if row.item == "" or not YeseMarketServer.GetScriptItem or not YeseMarketServer.GetScriptItem(row.item) then
            -- Missing scripts must not destroy the only copy of a player's item.
            table.insert(remaining, row)
        else
        local groupMatches = requestedGroup == "" or pendingSourceGroup(row) == requestedGroup
        local shouldClaim = groupMatches and (requestedIndex <= 0 or requestedIndex == rowIndex)
        local claimable = isPendingClaimable(row, now)
        if requestedIndex > 0 and shouldClaim == true and claimable ~= true then
            lockedRequested = true
        end
        local snapshots = type(row.snapshots) == "table" and row.snapshots or nil
        local count = snapshots and math.min(#snapshots, maxPendingClaimAmount()) or YeseMarketServer.SafeInt(row.amount, 1, 1, maxPendingClaimAmount())
        local claimCount = (shouldClaim == true and claimable == true) and math.min(count, requestedAmount - claimed) or 0
        local delivered = true
        local added = {}
        for i = 1, claimCount do
            local addedItem = tryAddPendingItem(player, row, snapshots and snapshots[i] or nil)
            if not addedItem then
                delivered = false
                break
            end
            table.insert(added, addedItem)
        end
        if not delivered then
            for _, addedItem in ipairs(added) do
                if YeseMarketServer.RemoveInventoryItem then
                    YeseMarketServer.RemoveInventoryItem(player, addedItem)
                end
            end
        end
        if claimCount <= 0 or not delivered then
            table.insert(remaining, row)
        else
            claimed = claimed + claimCount
            local delayTradeId = YeseMarketServer.SafeTrimmedString(row.delayTradeId, 64)
            if delayTradeId ~= "" then
                YeseMarketServer.UnregisterDelayedTrade(delayTradeId)
            end
            local left = count - claimCount
            if left > 0 then
                local nextRow = {
                    item = row.item,
                    amount = left,
                    source = row.source,
                    availableAt = pendingAvailableAt(row),
                }
                if snapshots then
                    nextRow.snapshots = {}
                    for i = claimCount + 1, count do
                        table.insert(nextRow.snapshots, snapshots[i])
                    end
                    nextRow.amount = #nextRow.snapshots
                end
                table.insert(remaining, nextRow)
            end
        end
        if requestedIndex > 0 and shouldClaim then
            for i = rowIndex + 1, #data.returns do
                table.insert(remaining, data.returns[i])
            end
            break
        end
        if requestedIndex <= 0 and claimed >= requestedAmount then
            for i = rowIndex + 1, #data.returns do
                table.insert(remaining, data.returns[i])
            end
            break
        end
        end
    end
    data.returns = remaining
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    return claimed, lockedRequested
end

function YeseMarketServer.ClaimPendingItems(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local claimed, lockedRequested = claimReturnedItems(player, args.id, args.amount, nil)
    if claimed <= 0 then
        if lockedRequested == true then
            YeseMarketServer.Reply(player, "PendingNotReady", nil, { player = true })
        else
            YeseMarketServer.Reply(player, "NoPendingItems", nil, { player = true })
        end
        return
    end
    YeseMarketServer.Reply(player, "PendingClaimed", { claimed }, { player = true })
end

function YeseMarketServer.ClaimAllPendingItems(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local claimed = claimReturnedItems(player, 0, 2147483647, args.group)
    if claimed <= 0 then
        YeseMarketServer.Reply(player, "NoPendingItems", nil, { player = true })
        return
    end
    YeseMarketServer.Reply(player, "PendingClaimed", { claimed }, { player = true })
end
