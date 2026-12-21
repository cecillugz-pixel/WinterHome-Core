require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"

if YeseMarketServer.EconomyLoaded then
    return
end
YeseMarketServer.EconomyLoaded = true

local C = YeseMarketServer.Const
local TRANSACTION_LOGGER_NAME = "yesemarket-transactions"
local FLOW_ITEM_DETAIL_MAX_ENTRIES = 100
local ACCOUNT_FLOW_LEDGER_MAX_ROWS = 50
local ACCOUNT_FLOW_LEDGER_MAX_AGE_SECONDS = 86400

YeseMarketServer.GetSeason = YeseMarket.WorldSeason
YeseMarketServer.CurrentDay = YeseMarket.WorldDay

function YeseMarketServer.Economy()
    local data = YeseMarketServer.DataBucket(C.ECONOMY_KEY)
    data.day = data.day or -1
    data.prices = data.prices or {}
    data.trends = data.trends or {}
    data.fuelPriceFactor = tonumber(data.fuelPriceFactor) or 1
    data.fuelPricePeriod = math.floor(tonumber(data.fuelPricePeriod) or -1)
    data.fuelPrice = tonumber(data.fuelPrice) or C.GAS_PUMP_BASE_PRICE or 0.8
    data.fuelPriceTrend = data.fuelPriceTrend or "flat"
    return data
end

local PRICE_OVERRIDE_KINDS = YeseMarket.AdminPriceKindSet

function YeseMarketServer.AdminPriceOverrides()
    local data = YeseMarketServer.DataBucket(C.ADMIN_PRICE_OVERRIDES_KEY)
    return YeseMarket.EnsureAdminPriceBuckets(data)
end

function YeseMarketServer.AdminPriceOverride(kind, id)
    kind = tostring(kind or "")
    id = tostring(id or "")
    if not PRICE_OVERRIDE_KINDS[kind] or id == "" then
        return nil
    end
    local data = YeseMarketServer.AdminPriceOverrides()
    local price = math.floor(tonumber(data[kind] and data[kind][id]) or 0)
    if price <= 0 then
        return nil
    end
    return math.min(C.MAX_ADMIN_MARKET_PRICE or 999999, math.max(1, price))
end

function YeseMarketServer.PublicAdminPriceOverrides()
    local source = YeseMarketServer.AdminPriceOverrides()
    local copy = YeseMarket.EnsureAdminPriceBuckets()
    for kind in pairs(copy) do
        for id, price in pairs(source[kind] or {}) do
            price = math.floor(tonumber(price) or 0)
            if id and id ~= "" and price > 0 then
                copy[kind][id] = math.min(C.MAX_ADMIN_MARKET_PRICE or 999999, math.max(1, price))
            end
        end
    end
    return copy
end

function YeseMarketServer.PruneVehicleAdminPriceOverrides(rows)
    local available = {}
    for _, row in ipairs(rows or {}) do
        local id = tostring(row and row.id or "")
        if id ~= "" then
            available[id] = true
        end
    end

    local data = YeseMarketServer.AdminPriceOverrides()
    local changed = false
    for id, _ in pairs(data.vehicle or {}) do
        if not available[tostring(id)] then
            data.vehicle[id] = nil
            changed = true
        end
    end
    if changed then
        data.version = YeseMarket.Version or data.version or 1
        YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
    end
    return changed
end

function YeseMarketServer.CanEditAdminPrices(player)
    if YeseMarket and YeseMarket.IsSinglePlayer and YeseMarket.IsSinglePlayer() then
        return true
    end
    if not player or not player.getAccessLevel then
        return false
    end
    local ok, accessLevel = pcall(function() return player:getAccessLevel() end)
    if not ok or not accessLevel then
        return false
    end
    return string.lower(tostring(accessLevel)) == "admin"
end

local function marketOverrideKind(item)
    if not item or not item.id then
        return nil
    end
    if item.category == "service" then
        return "service"
    end
    if item.category == "vehicle" then
        return "vehicle"
    end
    return nil
end

function YeseMarketServer.MarketStats()
    local data = YeseMarketServer.DataBucket(C.STATS_KEY)
    data.day = math.floor(tonumber(data.day) or math.floor(YeseMarketServer.CurrentDay()))
    data.todayVolume = math.max(0, math.floor(tonumber(data.todayVolume) or 0))
    data.yesterdayVolume = math.max(0, math.floor(tonumber(data.yesterdayVolume) or 0))
    data.soldItems = type(data.soldItems) == "table" and data.soldItems or {}
    data.recentEvents = type(data.recentEvents) == "table" and data.recentEvents or {}
    return data
end

function YeseMarketServer.RollMarketStats()
    local day = math.floor(YeseMarketServer.CurrentDay())
    local data = YeseMarketServer.MarketStats()
    if data.day ~= day then
        data.yesterdayVolume = data.todayVolume or 0
        data.todayVolume = 0
        data.soldItems = {}
        data.recentEvents = {}
        data.day = day
        YeseMarketServer.Transmit(C.STATS_KEY)
    end
end

local function transactionLogField(value, maxLength)
    local text = YeseMarketServer.SafeString(value, maxLength)
    text = string.gsub(text, "\r", " ")
    text = string.gsub(text, "\n", " ")
    text = string.gsub(text, '"', "'")
    return text
end

local function transactionLogNumber(value, allowFraction)
    local number = tonumber(value)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        number = 0
    end
    number = math.max(0, number)
    if allowFraction == true then
        return string.format("%.3f", number)
    end
    return tostring(math.floor(number))
end

local function flowItemDetailRows(source)
    if type(source) ~= "table" then
        return nil
    end
    local rows = {}
    for _, sourceRow in ipairs(source) do
        if #rows >= FLOW_ITEM_DETAIL_MAX_ENTRIES then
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

local function playerNameFromKey(playerKey)
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    playerKey = tostring(playerKey or "")
    if string.sub(playerKey, 1, string.len(prefix)) == prefix then
        return string.sub(playerKey, string.len(prefix) + 1)
    end
    return playerKey
end

function YeseMarketServer.WriteTransactionLog(playerKey, direction, kind, itemType, amount, coins, extra)
    if writeLog == nil then
        return false
    end

    local logItem = extra and extra.logItem or itemType
    local message = string.format(
        'player="%s" type="%s" direction="%s" item="%s" amount="%s" coins="%s"',
        transactionLogField(playerNameFromKey(playerKey), 64),
        transactionLogField(kind, 64),
        transactionLogField(direction, 8),
        transactionLogField(logItem, 4096),
        transactionLogNumber(amount, extra and extra.allowFractionalAmount == true),
        transactionLogNumber(coins, false)
    )
    local ok = pcall(writeLog, TRANSACTION_LOGGER_NAME, message)
    return ok
end

local function realTimeSeconds()
    if YeseMarketServer.RealTimeSeconds then
        local value = tonumber(YeseMarketServer.RealTimeSeconds()) or 0
        if value > 0 then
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
    return 0
end

local function realCalendarParts()
    if os == nil or os.date == nil then
        return nil
    end
    local ok, parts = pcall(function()
        return os.date("*t")
    end)
    if ok ~= true or type(parts) ~= "table" then
        return nil
    end
    local year = math.floor(tonumber(parts.year) or 0)
    local month = math.floor(tonumber(parts.month) or 0)
    local day = math.floor(tonumber(parts.day) or 0)
    local hour = math.floor(tonumber(parts.hour) or 0)
    local minute = math.floor(tonumber(parts.min) or 0)
    local second = math.floor(tonumber(parts.sec) or 0)
    if year < 1970 or month < 1 or month > 12 or day < 1 or day > 31 then
        return nil
    end
    return year, month, day, hour, minute, second
end

local function accountFlowLedgerDayKey()
    local year, month, day = realCalendarParts()
    if year ~= nil then
        return year * 10000 + month * 100 + day
    end
    local now = realTimeSeconds()
    return now > 0 and math.floor(now / 86400) or 0
end

local function accountFlowLedgerTime()
    local _, _, _, hour, minute, second = realCalendarParts()
    if hour == nil then
        return ""
    end
    return string.format("%02d:%02d:%02d", hour, minute, second)
end

local function compactAccountFlowLedger(list)
    local rows = {}
    if type(list) ~= "table" then
        return rows
    end
    local keys = {}
    for key, row in pairs(list) do
        if type(key) == "number" and type(row) == "table" then
            table.insert(keys, key)
        end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local row = list[key]
        table.insert(rows, {
            time = YeseMarketServer.SafeString(row.time, 16),
            timestamp = math.max(0, math.floor(tonumber(row.timestamp) or 0)),
            kind = tostring(row.kind or ""),
            direction = tostring(row.direction or "out") == "in" and "in" or "out",
            item = tostring(row.item or ""),
            amount = math.max(0, math.floor(tonumber(row.amount) or 0)),
            coins = math.max(0, math.floor(tonumber(row.coins) or 0)),
            peer = row.peer and tostring(row.peer) or nil,
            label = row.label and tostring(row.label) or nil,
            labelKey = row.labelKey and tostring(row.labelKey) or nil,
            cash = row.cash ~= nil and math.max(0, math.floor(tonumber(row.cash) or 0)) or nil,
            items = flowItemDetailRows(row.items),
        })
    end
    return rows
end

local function isTableEmpty(t)
    if table.isempty then return table.isempty(t) end
    for _ in pairs(t) do return false end
    return true
end

local function filterAccountFlowRows(rows, recDay, today, cutoff)
    local kept = {}
    local removed = 0
    for i = 1, #rows do
        local row = rows[i]
        local ts = math.max(0, math.floor(tonumber(row.timestamp) or 0))
        local fresh = false
        if ts > 0 and cutoff > 0 then
            fresh = ts >= cutoff
        elseif today > 0 then
            fresh = (recDay == today)
        else
            fresh = true
        end
        if fresh and #kept < ACCOUNT_FLOW_LEDGER_MAX_ROWS then
            kept[#kept + 1] = row
        else
            removed = removed + 1
        end
    end
    return kept, removed
end

local function isCleanFlowLedger(list, recDay, today, cutoff)
    if type(list) ~= "table" then return false end
    local n = #list
    if n > ACCOUNT_FLOW_LEDGER_MAX_ROWS then return false end
    if n == 0 then
        return isTableEmpty(list)
    end
    for i = 1, n do
        local row = list[i]
        if type(row) ~= "table" then return false end
        local ts = tonumber(row.timestamp) or 0
        if ts > 0 and cutoff > 0 then
            if ts < cutoff then return false end
        elseif today > 0 and recDay ~= today then
            return false
        end
    end
    -- Verify no stray non-sequential keys (e.g. sparse legacy tables)
    local totalKeys = 0
    for _ in pairs(list) do
        totalKeys = totalKeys + 1
    end
    return totalKeys == n
end

function YeseMarketServer.RollAccountFlowLedger(data)
    if type(data) ~= "table" then
        return nil
    end
    local today = accountFlowLedgerDayKey()
    local now = realTimeSeconds()
    local cutoff = now > ACCOUNT_FLOW_LEDGER_MAX_AGE_SECONDS and (now - ACCOUNT_FLOW_LEDGER_MAX_AGE_SECONDS) or 0
    local recDay = math.max(0, math.floor(tonumber(data.accountFlowLedgerDay) or 0))
    if isCleanFlowLedger(data.accountFlowLedger, recDay, today, cutoff) then
        if today > 0 and recDay ~= today then
            data.accountFlowLedgerDay = today
        end
        return data
    end
    local compacted = compactAccountFlowLedger(data.accountFlowLedger)
    local kept = filterAccountFlowRows(compacted, recDay, today, cutoff)
    data.accountFlowLedger = kept
    data.accountFlowLedgerDay = today > 0 and today or recDay
    return data
end

function YeseMarketServer.AccountFlowLedgerNow()
    return realTimeSeconds()
end

function YeseMarketServer.SweepStaleAccountFlowLedgers()
    local today = accountFlowLedgerDayKey()
    local now = realTimeSeconds()
    local cutoff = now > ACCOUNT_FLOW_LEDGER_MAX_AGE_SECONDS and (now - ACCOUNT_FLOW_LEDGER_MAX_AGE_SECONDS) or 0
    if today <= 0 and cutoff <= 0 then return 0, 0 end
    local prefix = C.PLAYER_KEY_PREFIX
    local bucketsCleaned, rowsRemoved = 0, 0
    for key, data in pairs(YeseMarketServer.AuthoritativeBuckets or {}) do
        if type(key) == "string" and key:sub(1, #prefix) == prefix and type(data) == "table" then
            local ledger = data.accountFlowLedger
            if type(ledger) == "table" and not isTableEmpty(ledger) then
                local recDay = math.max(0, math.floor(tonumber(data.accountFlowLedgerDay) or 0))
                local keys = {}
                for idx, row in pairs(ledger) do
                    if type(idx) == "number" and type(row) == "table" then keys[#keys + 1] = idx end
                end
                table.sort(keys)
                local ordered = {}
                for i = 1, #keys do ordered[i] = ledger[keys[i]] end
                local kept, removed = filterAccountFlowRows(ordered, recDay, today, cutoff)
                if removed > 0 or (today > 0 and recDay ~= today) then
                    data.accountFlowLedger = kept
                    if today > 0 then data.accountFlowLedgerDay = today end
                    if YeseMarketServer.MarkBucketDirty then YeseMarketServer.MarkBucketDirty(key) end
                    if removed > 0 then
                        bucketsCleaned = bucketsCleaned + 1
                        rowsRemoved = rowsRemoved + removed
                    end
                end
            end
        end
    end
    if rowsRemoved > 0 then
        print(string.format("[YeseMarket] pruned stale accountFlowLedger: buckets=%d rows=%d day=%d", bucketsCleaned, rowsRemoved, today))
    end
    return bucketsCleaned, rowsRemoved
end

function YeseMarketServer.RollPlayerFlowData(data)
    if type(data) ~= "table" then
        return nil
    end
    local day = math.floor(YeseMarketServer.CurrentDay())
    data.flowDay = math.floor(tonumber(data.flowDay) or day)
    data.flowIncome = math.max(0, math.floor(tonumber(data.flowIncome) or 0))
    data.flowExpense = math.max(0, math.floor(tonumber(data.flowExpense) or 0))
    if data.flowDay ~= day then
        data.flowDay = day
        data.flowIncome = 0
        data.flowExpense = 0
    end
    return data
end

function YeseMarketServer.RecordPlayerFlowByKey(playerKey, direction, kind, itemType, amount, coins, extra)
    playerKey = tostring(playerKey or "")
    if playerKey == "" then
        return
    end
    local data = YeseMarketServer.PlayerDataByKey(playerKey)
    YeseMarketServer.RollPlayerFlowData(data)
    YeseMarketServer.RollAccountFlowLedger(data)

    direction = tostring(direction or "out") == "in" and "in" or "out"
    local loggedAmount = amount
    local itemDetails = flowItemDetailRows(extra and extra.items)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    coins = math.max(0, math.floor(tonumber(coins) or 0))
    local row = {
        kind = tostring(kind or ""),
        direction = direction,
        item = tostring(itemType or ""),
        amount = amount,
        coins = coins,
        peer = extra and extra.peer and tostring(extra.peer) or nil,
        label = extra and extra.label and tostring(extra.label) or nil,
        labelKey = extra and extra.labelKey and tostring(extra.labelKey) or nil,
        cash = extra and extra.cash ~= nil and math.max(0, math.floor(tonumber(extra.cash) or 0)) or nil,
        items = itemDetails,
    }
    local ledgerRow = {
        time = accountFlowLedgerTime(),
        timestamp = realTimeSeconds(),
        kind = row.kind,
        direction = row.direction,
        item = row.item,
        amount = row.amount,
        coins = row.coins,
        peer = row.peer,
        label = row.label,
        labelKey = row.labelKey,
        cash = row.cash,
        items = row.items,
    }

    if direction == "in" then
        data.flowIncome = math.max(0, math.floor((data.flowIncome or 0) + coins))
    else
        data.flowExpense = math.max(0, math.floor((data.flowExpense or 0) + coins))
    end

    table.insert(data.accountFlowLedger, 1, ledgerRow)
    while #data.accountFlowLedger > ACCOUNT_FLOW_LEDGER_MAX_ROWS do
        table.remove(data.accountFlowLedger)
    end
    YeseMarketServer.WriteTransactionLog(playerKey, direction, kind, itemType, loggedAmount, coins, extra)
    YeseMarketServer.Transmit(playerKey)
    if YeseMarketServer.ActivityBridge then YeseMarketServer.ActivityBridge.flow(playerKey, ledgerRow) end
    return row
end

function YeseMarketServer.RecordPlayerFlow(player, direction, kind, itemType, amount, coins, extra)
    if not player then
        return
    end
    return YeseMarketServer.RecordPlayerFlowByKey(YeseMarketServer.PlayerKey(player), direction, kind, itemType, amount, coins, extra)
end

function YeseMarketServer.RecordMarketEvent(kind, player, itemType, amount, coins, playerNameOverride)
    YeseMarketServer.RollMarketStats()
    local data = YeseMarketServer.MarketStats()
    amount = math.max(1, math.floor(tonumber(amount) or 1))
    coins = math.max(0, math.floor(tonumber(coins) or 0))
    data.todayVolume = math.max(0, math.floor((data.todayVolume or 0) + coins))

    itemType = tostring(itemType or "")
    if itemType ~= "" then
        local row = data.soldItems[itemType] or { count = 0, amount = 0 }
        row.count = math.max(0, math.floor((row.count or 0) + amount))
        row.amount = math.max(0, math.floor((row.amount or 0) + coins))
        data.soldItems[itemType] = row
    end

    local eventPlayer = YeseMarketServer.PlayerName(player)
    if type(playerNameOverride) == "string" and playerNameOverride ~= "" then
        eventPlayer = playerNameOverride
    end
    table.insert(data.recentEvents, 1, {
        kind = tostring(kind or ""),
        player = eventPlayer,
        item = itemType,
        amount = amount,
        coins = coins,
    })
    while #data.recentEvents > 8 do
        table.remove(data.recentEvents)
    end
    YeseMarketServer.Transmit(C.STATS_KEY)
end

local function seededNoise(day, salt)
    local n = math.sin((day + 1) * 12.9898 + salt * 78.233) * 43758.5453
    return n - math.floor(n)
end

local function roundTwo(value)
    return math.floor((tonumber(value) or 0) * 100 + 0.5) / 100
end

function YeseMarketServer.RollFuelPrice(force)
    local day = math.floor(YeseMarketServer.CurrentDay())
    local periodDays = math.max(1, math.floor(tonumber(C.GAS_PUMP_PRICE_PERIOD_DAYS) or 30))
    local period = math.floor(day / periodDays)
    local data = YeseMarketServer.Economy()
    if data.fuelPricePeriod == period then
        return
    end

    local previous = tonumber(data.fuelPriceFactor) or 1
    local noise = seededNoise(period, 7301)
    local upChance = math.max(0, math.min(100, tonumber(C.GAS_PUMP_PRICE_UP_CHANCE) or 50))
    local direction = (noise * 100) < upChance and 1 or -1
    local minStep = tonumber(C.GAS_PUMP_PRICE_STEP_MIN) or 0.05
    local maxStep = tonumber(C.GAS_PUMP_PRICE_STEP_MAX) or 0.20
    if maxStep < minStep then
        maxStep = minStep
    end
    local step = minStep + seededNoise(period, 7302) * (maxStep - minStep)
    local nextFactor = previous * (1 + direction * step)
    nextFactor = math.max(tonumber(C.GAS_PUMP_PRICE_MIN_FACTOR) or 0.70, math.min(tonumber(C.GAS_PUMP_PRICE_MAX_FACTOR) or 1.60, nextFactor))

    data.fuelPricePeriod = period
    data.fuelPriceFactor = roundTwo(nextFactor)
    data.fuelPrice = roundTwo((tonumber(C.GAS_PUMP_BASE_PRICE) or 0.8) * data.fuelPriceFactor)
    if data.fuelPriceFactor > previous then
        data.fuelPriceTrend = "up"
    elseif data.fuelPriceFactor < previous then
        data.fuelPriceTrend = "down"
    else
        data.fuelPriceTrend = "flat"
    end
end

function YeseMarketServer.FuelUnitPrice()
    YeseMarketServer.RollFuelPrice(false)
    return tonumber(YeseMarketServer.Economy().fuelPrice) or tonumber(C.GAS_PUMP_BASE_PRICE) or 0.8
end

function YeseMarketServer.FuelCost(units)
    units = math.max(0, tonumber(units) or 0)
    if units <= 0 then
        return 0
    end
    return math.max(1, math.ceil(units * YeseMarketServer.FuelUnitPrice()))
end

function YeseMarketServer.RollEconomy(force)
    local day = math.floor(YeseMarketServer.CurrentDay())
    YeseMarketServer.RollMarketStats()
    local data = YeseMarketServer.Economy()
    local newDay = data.day ~= day
    local priceFormulaVersion = math.floor(tonumber(C.PRICE_FORMULA_VERSION) or 1)
    local formulaChanged = math.floor(tonumber(data.priceFormulaVersion) or 0) ~= priceFormulaVersion
    YeseMarketServer.RollFuelPrice(force)
    if not force and not newDay and not formulaChanged then
        return
    end

    data.day = day
    data.priceFormulaVersion = priceFormulaVersion
    data.prices = {}
    data.trends = {}

    local factors = YeseMarketServer.SeasonFactors[YeseMarketServer.GetSeason()] or YeseMarketServer.SeasonFactors.Spring
    local all = {}
    for _, item in ipairs(YeseMarketServer.Vehicles) do table.insert(all, item) end

    for index, item in ipairs(all) do
        if item.fixedPrice then
            data.prices[item.id] = item.price or item.base or 1
            data.trends[item.id] = "flat"
        else
            local previous = data.previous and data.previous[item.id] or item.base
            local seasonal = factors[item.category or "vehicle"] or factors.vehicle or 1
            local noise = 0.86 + seededNoise(day, index) * 0.28
            local price = math.max(1, math.floor(item.base * seasonal * noise + 0.5))
            data.prices[item.id] = price

            if price > previous then
                data.trends[item.id] = "up"
            elseif price < previous then
                data.trends[item.id] = "down"
            else
                data.trends[item.id] = "flat"
            end
        end
    end

    data.previous = {}
    for id, price in pairs(data.prices) do
        data.previous[id] = price
    end
    YeseMarketServer.Transmit(C.ECONOMY_KEY)
    if YeseMarketServer.InvalidateSharedStateCache then YeseMarketServer.InvalidateSharedStateCache() end
end

function YeseMarketServer.MarketPrice(item)
    YeseMarketServer.RollEconomy(false)
    if tonumber(item and item.marketPrice) then
        return math.max(1, math.floor(tonumber(item.marketPrice)))
    end
    local overrideKind = marketOverrideKind(item)
    local overridePrice = overrideKind and YeseMarketServer.AdminPriceOverride(overrideKind, item and item.id)
    if overridePrice then
        return overridePrice
    end
    if item.fixedPrice then
        return item.price or item.base or 1
    end
    if item.category == "service" then
        return item.price or item.base or 1
    end
    if item.category == "black" then
        return item.price or item.base or 1
    end
    return YeseMarketServer.Economy().prices[item.id] or item.base or 1
end

function YeseMarketServer.RecyclePrice(item, inventoryItem)
    local factors = YeseMarketServer.SeasonFactors[YeseMarketServer.GetSeason()] or YeseMarketServer.SeasonFactors.Spring
    local factor = factors[item.category or "farming"] or factors.farming or 1
    local base = item.price or 1
    if YeseMarket.RecycleBasePriceForInventoryItem then
        base = YeseMarket.RecycleBasePriceForInventoryItem(item, inventoryItem)
    end
    local cap = 20
    if YeseMarket.RecyclePriceCap then
        cap = YeseMarket.RecyclePriceCap(item, inventoryItem)
    end
    return math.max(1, math.min(cap, math.floor(base * factor + 0.5)))
end

local function currentOverrideRows(kind)
    if kind == "service" then
        local rows = {}
        if C.VEHICLE_REPAIR_TOOL_ID and C.VEHICLE_REPAIR_TOOL_ID ~= "" then
            table.insert(rows, { id = C.VEHICLE_REPAIR_TOOL_ID })
        end
        if C.VEHICLE_SKIN_TOOL_ID and C.VEHICLE_SKIN_TOOL_ID ~= "" then
            table.insert(rows, { id = C.VEHICLE_SKIN_TOOL_ID })
        end
        return rows
    end
    if kind == "vehicle" then
        return YeseMarketServer.GetVehiclePool() or {}
    end
    return {}
end

local function isOverrideTargetAvailable(kind, id)
    id = tostring(id or "")
    if id == "" then
        return false
    end
    for _, row in ipairs(currentOverrideRows(kind)) do
        if row and tostring(row.id or "") == id then
            return true
        end
    end
    return false
end

local function adminOverridePrice(value)
    local price = tonumber(value)
    local maxPrice = C.MAX_ADMIN_MARKET_PRICE or 999999
    if not price or price ~= math.floor(price) or price < 1 or price > maxPrice then
        return nil
    end
    return price
end

function YeseMarketServer.SetAdminPriceOverride(player, args)
    if not YeseMarketServer.CanEditAdminPrices(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        return
    end

    args = YeseMarketServer.CommandArgs(args)
    local kind = YeseMarketServer.SafeTrimmedString(args.kind, 32)
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    local price = adminOverridePrice(args.price)
    if not PRICE_OVERRIDE_KINDS[kind] or id == "" or not price or not isOverrideTargetAvailable(kind, id) then
        YeseMarketServer.Reply(player, "AdminPriceInvalid")
        return
    end

    price = math.min(C.MAX_ADMIN_MARKET_PRICE or 999999, math.max(1, price))
    local data = YeseMarketServer.AdminPriceOverrides()
    data[kind][id] = price
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
    YeseMarketServer.RollEconomy(true)
    YeseMarketServer.Reply(player, "AdminPriceSaved", { price }, { player = true, shared = true })
    YeseMarketServer.BroadcastSharedState(player)
end

function YeseMarketServer.ClearAdminPriceOverride(player, args)
    if not YeseMarketServer.CanEditAdminPrices(player) then
        YeseMarketServer.Reply(player, "AdminOnly")
        return
    end

    args = YeseMarketServer.CommandArgs(args)
    local kind = YeseMarketServer.SafeTrimmedString(args.kind, 32)
    local id = YeseMarketServer.SafeTrimmedString(args.id, 128)
    if not PRICE_OVERRIDE_KINDS[kind] or id == "" or not isOverrideTargetAvailable(kind, id) then
        YeseMarketServer.Reply(player, "AdminPriceInvalid")
        return
    end

    local data = YeseMarketServer.AdminPriceOverrides()
    data[kind][id] = nil
    data.version = YeseMarket.Version or data.version or 1
    YeseMarketServer.Transmit(C.ADMIN_PRICE_OVERRIDES_KEY)
    YeseMarketServer.RollEconomy(true)
    YeseMarketServer.Reply(player, "AdminPriceCleared", nil, { player = true, shared = true })
    YeseMarketServer.BroadcastSharedState(player)
end
