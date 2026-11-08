YeseMarket = YeseMarket or {}
if YeseMarket.ConfigLoaded then
    return
end
YeseMarket.ConfigLoaded = true

YeseMarket.Window = YeseMarket.Window or nil
YeseMarket.Version = 1
YeseMarket.ReleaseVersion = "0.8.6"

local marketRequestSequence = 0
function YeseMarket.NewMarketRequestToken()
    marketRequestSequence = marketRequestSequence + 1
    -- PZ's Kahlua runtime exposes ZombRand, not Lua's math.random.
    return tostring(getTimestampMs and getTimestampMs() or 0) .. ":" .. tostring(100000 + ZombRand(900000)) .. ":" .. marketRequestSequence
end

local unpackArgs = unpack or (table and table.unpack)

function YeseMarket.TryCall(object, methodName, ...)
    if object == nil or methodName == nil then
        return false, nil
    end
    local method = object[methodName]
    if method == nil then
        return false, nil
    end
    local args = { ... }
    return pcall(function()
        return method(object, unpackArgs(args))
    end)
end

function YeseMarket.SafeInvoke(object, methodName, ...)
    local ok, value = YeseMarket.TryCall(object, methodName, ...)
    if ok then return value end
    return nil
end

function YeseMarket.SafeValue(object, methodName, fallback)
    local value = YeseMarket.SafeInvoke(object, methodName)
    if value ~= nil then return value end
    return fallback
end

-- Kahlua table.sort is recursive quicksort and can overflow on a large,
-- already-ordered list. Catalog payloads may contain tens of thousands of rows.
function YeseMarket.SortRowsByTextKey(rows, keyFunction)
    if type(rows) ~= "table" or type(keyFunction) ~= "function" then
        return rows
    end
    local count = #rows
    if count < 2 then
        return rows
    end

    local source = rows
    local target = {}
    local width = 1
    while width < count do
        local startIndex = 1
        while startIndex <= count do
            local leftIndex = startIndex
            local leftEnd = math.min(startIndex + width - 1, count)
            local rightIndex = leftEnd + 1
            local rightEnd = math.min(startIndex + width + width - 1, count)
            local targetIndex = startIndex

            while leftIndex <= leftEnd and rightIndex <= rightEnd do
                local leftKey = tostring(keyFunction(source[leftIndex]) or "")
                local rightKey = tostring(keyFunction(source[rightIndex]) or "")
                if leftKey <= rightKey then
                    target[targetIndex] = source[leftIndex]
                    leftIndex = leftIndex + 1
                else
                    target[targetIndex] = source[rightIndex]
                    rightIndex = rightIndex + 1
                end
                targetIndex = targetIndex + 1
            end
            while leftIndex <= leftEnd do
                target[targetIndex] = source[leftIndex]
                leftIndex = leftIndex + 1
                targetIndex = targetIndex + 1
            end
            while rightIndex <= rightEnd do
                target[targetIndex] = source[rightIndex]
                rightIndex = rightIndex + 1
                targetIndex = targetIndex + 1
            end
            startIndex = startIndex + width + width
        end
        local previousSource = source
        source = target
        target = previousSource
        width = width + width
    end

    if source ~= rows then
        for index = 1, count do
            rows[index] = source[index]
        end
    end
    return rows
end

function YeseMarket.WorldSeason()
    local month = tonumber(YeseMarket.SafeInvoke(getGameTime and getGameTime() or nil, "getMonth"))
    month = month and month + 1 or 1
    if month == 12 or month <= 2 then return "Winter" end
    if month <= 5 then return "Spring" end
    if month <= 8 then return "Summer" end
    return "Autumn"
end

function YeseMarket.WorldDay()
    local gameTime = getGameTime and getGameTime() or nil
    if not gameTime then return 0 end
    return (tonumber(gameTime:getWorldAgeHours()) or 0) / 24
end

YeseMarket.AdminPriceKinds = { "service", "vehicle" }
YeseMarket.AdminPriceKindSet = {}
for _, kind in ipairs(YeseMarket.AdminPriceKinds) do
    YeseMarket.AdminPriceKindSet[kind] = true
end

function YeseMarket.EnsureAdminPriceBuckets(data)
    data = type(data) == "table" and data or {}
    for _, kind in ipairs(YeseMarket.AdminPriceKinds) do
        data[kind] = type(data[kind]) == "table" and data[kind] or {}
    end
    return data
end

YeseMarket.Const = {
    ECONOMY_KEY = "economy",
    PRICE_FORMULA_VERSION = 11,
    STATS_KEY = "YeseMarketStats",
    TRADE_KEY = "YeseMarketTrades",
    BUY_ORDER_KEY = "YeseMarketBuyOrders",
    VEHICLE_POOL_KEY = "YeseMarketVehiclePool",
    ADMIN_PRICE_OVERRIDES_KEY = "YeseMarketAdminPriceOverrides",
    ANIMAL_CATALOG_KEY = "YeseMarketAnimalCatalog",
    FURNITURE_CATALOG_KEY = "YeseMarketFurnitureCatalog",
    MANAGED_CATALOG_KEY = "managed_catalog",
    MANAGED_STOCK_KEY = "YeseMarketManagedStock",
    MAX_MANAGED_DAILY_STOCK = 100000,
    LOTTERY_KEY = "YeseMarketLottery",
    AUCTION_KEY = "YeseMarketAuctions",
    PLAYER_INDEX_KEY = "YeseMarketPlayerIndex",
    PLAYER_KEY_PREFIX = "YeseMarketPlayer_",
    REDEEM_CODE_KEY = "MewrenMarketRedeemCodes",
    MEW_LEDGER_KEY = "MewrenMarketMewLedger",
    MEW_FLOW_PREFIX = "MewrenMarketMewFlow_",

    TICKET_TYPE = "YeseMarket.VehicleTicket",
    VEHICLE_REPAIR_TOOL_TYPE = "YeseMarket.VehicleRepairTool",
    VEHICLE_REPAIR_TOOL_ID = "YeseMarket.VehicleRepairTool",
    VEHICLE_REPAIR_TOOL_MAX_USES = 10,
    VEHICLE_SKIN_TOOL_TYPE = "YeseMarket.VehicleSkinTool",
    VEHICLE_SKIN_TOOL_ID = "YeseMarket.VehicleSkinTool",
    VEHICLE_SKIN_TOOL_DEFAULT_PRICE = 100,
    VEHICLE_LICENSE_TYPE = "Base.VehicleLicense",
    VEHICLE_LICENSE_ID = "Base.VehicleLicense",
    MONEY_TYPE = "Base.Money",
    MONEY_PER_COIN = 10,
    MONEY_DEPOSIT_LIMIT = 1000,
    TRANSFER_FEE_RATE = 0,
    ALLOW_TRANSFERS = false,
    TRAIT_SHOP_ENABLED = true,

    SCRATCH_TICKET_TYPE = "Base.ScratchTicket",
    SCRATCH_WINNER_TYPE = "Base.ScratchTicket_Winner",
    SCRATCH_LOSER_TYPE = "Base.ScratchTicket_Loser",
    SCRATCH_WINNER_REDEEM_VALUE = 5,
    SCRATCH_LOSER_RECYCLE_COUNT = 10,
    SCRATCH_LOSER_RECYCLE_VALUE = 1,
    SCRATCH_PRIZE_ROLL_MAX = 1000,
    SCRATCH_PRIZE_TABLE = {
        { weight = 550, amount = 0 },
        { weight = 250, amount = 1 },
        { weight = 120, amount = 2 },
        { weight = 50, amount = 5 },
        { weight = 20, amount = 10 },
        { weight = 8, amount = 20 },
        { weight = 2, amount = 50 },
    },

    MYSTERY_BOX_ENABLED = false,
    MYSTERY_BOX_PRICE = 100,
    MYSTERY_BOX_COUNT = 5,
    MEW_MARKET_ENABLED = true,
    EXTRA_LIFE_ENABLED = true,

    ZOMBIE_KILL_MONEY_CHANCE = 15,
    ZOMBIE_KILL_MONEY_MIN = 1,
    ZOMBIE_KILL_MONEY_MAX = 3,
    -- Opt-in special-infected payout. Disabled means byte-for-byte equivalent
    -- ordinary/other zombie payout behavior until an admin enables it.
    SPECIAL_ZOMBIE_KILL_MONEY_ENABLED = false,
    SPECIAL_ZOMBIE_KILL_MONEY_CHANCE = 100,
    SPECIAL_ZOMBIE_KILL_MONEY_MIN = 10,
    SPECIAL_ZOMBIE_KILL_MONEY_MAX = 20,
    ZOMBIE_KILL_OVERHEAD_NOTIFY = false,

    TOP_STATUS_H = 52,
    SIDEBAR_W = 168,
    NAV_X = 8,
    NAV_Y = 64,
    NAV_W = 152,
    NAV_BUTTON_H = 40,
    NAV_GAP = 3,
    NAV_GROUP_H = 26,
    LIST_X = 184,
    LIST_Y = 108,
    LIST_W = 500,
    DETAIL_X = 704,
    DETAIL_W = 292,
    DETAIL_Y = 226,
    DETAIL_LINE_H = 20,
    DETAIL_TITLE_W = 292,
    DETAIL_ICON_X = 814,
    DETAIL_ICON_Y = 150,
    DETAIL_ICON_SIZE = 48,

    MAX_RECYCLE_AMOUNT = 100,
    RECYCLE_REAL_DAY_LIMIT = 0,
    RECYCLE_SCAN_ALL_CONTAINERS = false,
    RECYCLE_BY_ITEM_WEIGHT = true,
    DAILY_RECYCLE_ITEM_COUNT = 20,
    DAILY_GOODS_ITEM_COUNT = 24,
    DAILY_MEW_MARKET_ITEM_COUNT = 12,
    DAILY_ANIMAL_ITEM_COUNT = 12,
    DAILY_FURNITURE_ITEM_COUNT = 12,
    DAILY_VEHICLE_ITEM_COUNT = 12,
    MAX_TRADE_PRICE = 9999,
    TRADE_SCAN_WORN_CONTAINERS = false,
    MAX_BUY_ORDER_AMOUNT = 100,
    MAX_VEHICLE_PRICE = 999999,
    MAX_ADMIN_MARKET_PRICE = 999999,
    LISTING_FEE_RATE = 0.10,
    LOW_PRICE_LISTING_RECYCLE_RATE = 0,
    LOW_PRICE_LISTING_RECYCLE_DELAY_SECONDS = 0,
    LISTING_ITEM_DELAY_SECONDS = 0,
    BUY_ORDER_ITEM_DELAY_SECONDS = 0,
    TRADE_ITEM_DELAY_SECONDS_MAX = 86400,
    TRADE_LISTING_EXPIRY_HOURS = 72,
    TRADE_EXPIRY_CHECK_INTERVAL_SECONDS = 600,
    MAX_TRADE_ITEM_AMOUNT = 10,
    MAX_PLAYER_LISTINGS = 10,
    TRADE_PAGE_SIZE = 20,
    TRADE_PAGE_SIZE_MAX = 50,
    FUEL_CHARGING_ENABLED = true,
    GAS_PUMP_BASE_PRICE = 0.8,
    GAS_PUMP_PRICE_PERIOD_DAYS = 30,
    GAS_PUMP_PRICE_MIN_FACTOR = 0.70,
    GAS_PUMP_PRICE_MAX_FACTOR = 1.60,
    GAS_PUMP_PRICE_STEP_MIN = 0.05,
    GAS_PUMP_PRICE_STEP_MAX = 0.20,
    GAS_PUMP_PRICE_UP_CHANCE = 50,
    EXTRA_LIFE_MAX = 5,
    EXTRA_LIFE_HEALTH_THRESHOLD = 5,
    -- 坠落保护：引擎判定当前坠速为 Lethal 级（约 3.5m+）且仍有次数时，
    -- 将下落速度钳制到该值（低于无伤阈值 2.236），落地后由服务端消耗一次次数。
    -- 致命判定直接用引擎的 getFallSpeedSeverity()，不自行估算伤害。
    EXTRA_LIFE_FALL_SAFE_SPEED = 2.0,

    TRAIT_REMOVE_PRICE = 2000,
    TRAIT_RESTORE_PRICE = 1000,
    TRAIT_ROLL_PRICE_TIER_1 = 1000,
    TRAIT_ROLL_PRICE_TIER_2 = 1500,
    TRAIT_ROLL_PRICE_TIER_3 = 2000,
    TRAIT_ROLL_PRICE_TIER_4 = 2500,
    TRAIT_ROLL_PROFESSION_WEIGHT = 0.25,

    SKILL_RESTORE_COST = 1000,
    FURNITURE_SALE_ENABLED = true,
    ANIMAL_SHOP_ENABLED = true,
    LOTTERY_ENABLED = false, -- retired in 0.8.44; old ledger key remains reserved

    AUCTION_ENABLED = false,
    AUCTION_MAX_CONCURRENT = 5,
    AUCTION_MAX_LOT_TYPES = 16,
    AUCTION_BID_STEP_RATE = 0.10,
    AUCTION_MIN_BID_STEP = 1,
    AUCTION_MAX_START_PRICE = 999999,
    AUCTION_ANTISNIPE_ENABLED = true,
    AUCTION_ANTISNIPE_WINDOW_MIN = 5,
    AUCTION_ANTISNIPE_EXTEND_MIN = 5,
    AUCTION_DURATION_OPTIONS = { 2, 4, 6, 12, 24, 48, 72 },
}

YeseMarket.SandboxOptionDefs = {
    { option = "MoneyPerCoin", key = "MONEY_PER_COIN", kind = "integer", default = 10, min = 1, max = 1000 },
    { option = "MoneyDepositLimit", key = "MONEY_DEPOSIT_LIMIT", kind = "integer", default = 1000, min = 1, max = 100000 },
    { option = "TransferFeeRate", key = "TRANSFER_FEE_RATE", kind = "double", default = 0, min = 0, max = 1 },
    { option = "AllowTransfers", key = "ALLOW_TRANSFERS", kind = "boolean", default = false },
    { option = "TraitShopEnabled", key = "TRAIT_SHOP_ENABLED", kind = "boolean", default = true },
    { option = "TraitRemovePrice", key = "TRAIT_REMOVE_PRICE", kind = "integer", default = 2000, min = 1, max = 10000 },
    { option = "TraitRestorePrice", key = "TRAIT_RESTORE_PRICE", kind = "integer", default = 1000, min = 1, max = 999999 },
    { option = "ZombieKillMoneyChance", key = "ZOMBIE_KILL_MONEY_CHANCE", kind = "integer", default = 15, min = 0, max = 100 },
    { option = "ZombieKillMoneyMin", key = "ZOMBIE_KILL_MONEY_MIN", kind = "integer", default = 1, min = 0, max = 1000 },
    { option = "ZombieKillMoneyMax", key = "ZOMBIE_KILL_MONEY_MAX", kind = "integer", default = 3, min = 0, max = 1000 },
    { option = "SpecialZombieKillMoneyEnabled", key = "SPECIAL_ZOMBIE_KILL_MONEY_ENABLED", kind = "boolean", default = false },
    { option = "SpecialZombieKillMoneyChance", key = "SPECIAL_ZOMBIE_KILL_MONEY_CHANCE", kind = "integer", default = 100, min = 0, max = 100 },
    { option = "SpecialZombieKillMoneyMin", key = "SPECIAL_ZOMBIE_KILL_MONEY_MIN", kind = "integer", default = 10, min = 0, max = 1000 },
    { option = "SpecialZombieKillMoneyMax", key = "SPECIAL_ZOMBIE_KILL_MONEY_MAX", kind = "integer", default = 20, min = 0, max = 1000 },
    { option = "ZombieKillOverheadNotify", key = "ZOMBIE_KILL_OVERHEAD_NOTIFY", kind = "boolean", default = false },

    { option = "MaxRecycleAmount", key = "MAX_RECYCLE_AMOUNT", kind = "integer", default = 100, min = 1, max = 10000 },
    { option = "RecycleRealDayLimit", key = "RECYCLE_REAL_DAY_LIMIT", kind = "integer", default = 0, min = 0, max = 1000000 },
    { option = "RecycleScanAllContainers", key = "RECYCLE_SCAN_ALL_CONTAINERS", kind = "boolean", default = false },
    { option = "RecycleByItemWeight", key = "RECYCLE_BY_ITEM_WEIGHT", kind = "boolean", default = true },
    { option = "DailyRecycleItemCount", key = "DAILY_RECYCLE_ITEM_COUNT", kind = "integer", default = 20, min = 1, max = 10000 },
    { option = "DailyGoodsItemCount", key = "DAILY_GOODS_ITEM_COUNT", kind = "integer", default = 24, min = 1, max = 10000 },
    { option = "DailyMewMarketItemCount", key = "DAILY_MEW_MARKET_ITEM_COUNT", kind = "integer", default = 12, min = 1, max = 10000 },
    { option = "DailyAnimalItemCount", key = "DAILY_ANIMAL_ITEM_COUNT", kind = "integer", default = 12, min = 1, max = 10000 },
    { option = "DailyFurnitureItemCount", key = "DAILY_FURNITURE_ITEM_COUNT", kind = "integer", default = 12, min = 1, max = 10000 },
    { option = "DailyVehicleItemCount", key = "DAILY_VEHICLE_ITEM_COUNT", kind = "integer", default = 12, min = 1, max = 10000 },

    { option = "MaxTradePrice", key = "MAX_TRADE_PRICE", kind = "integer", default = 9999, min = 1, max = 999999 },
    { option = "TradeScanWornContainers", key = "TRADE_SCAN_WORN_CONTAINERS", kind = "boolean", default = false },
    { option = "MaxBuyOrderAmount", key = "MAX_BUY_ORDER_AMOUNT", kind = "integer", default = 100, min = 1, max = 100 },
    { option = "ListingFeeRate", key = "LISTING_FEE_RATE", kind = "double", default = 0.10, min = 0, max = 1 },
    { option = "LowPriceListingRecycleRate", key = "LOW_PRICE_LISTING_RECYCLE_RATE", kind = "double", default = 0, min = 0, max = 1 },
    { option = "LowPriceListingRecycleDelaySeconds", key = "LOW_PRICE_LISTING_RECYCLE_DELAY_SECONDS", kind = "integer", default = 0, min = 0, max = 600 },
    { option = "ListingItemDelaySeconds", key = "LISTING_ITEM_DELAY_SECONDS", kind = "integer", default = 0, min = 0, max = 86400 },
    { option = "BuyOrderItemDelaySeconds", key = "BUY_ORDER_ITEM_DELAY_SECONDS", kind = "integer", default = 0, min = 0, max = 86400 },
    { option = "TradeListingExpiryHours", key = "TRADE_LISTING_EXPIRY_HOURS", kind = "integer", default = 72, min = 1, max = 72 },
    { option = "TradeExpiryCheckIntervalSeconds", key = "TRADE_EXPIRY_CHECK_INTERVAL_SECONDS", kind = "integer", default = 600, min = 1, max = 600 },
    { option = "TradeMaxItemAmount", key = "MAX_TRADE_ITEM_AMOUNT", kind = "integer", default = 10, min = 1, max = 1000 },
    { option = "MaxPlayerListings", key = "MAX_PLAYER_LISTINGS", kind = "integer", default = 10, min = 1, max = 20 },

    { option = "FuelChargingEnabled", key = "FUEL_CHARGING_ENABLED", kind = "boolean", default = true },
    { option = "GasPumpBasePrice", key = "GAS_PUMP_BASE_PRICE", kind = "double", default = 0.8, min = 0.01, max = 100 },
    { option = "GasPumpPricePeriodDays", key = "GAS_PUMP_PRICE_PERIOD_DAYS", kind = "integer", default = 30, min = 1, max = 3650 },
    { option = "GasPumpPriceMinFactor", key = "GAS_PUMP_PRICE_MIN_FACTOR", kind = "double", default = 0.70, min = 0, max = 10 },
    { option = "GasPumpPriceMaxFactor", key = "GAS_PUMP_PRICE_MAX_FACTOR", kind = "double", default = 1.60, min = 0, max = 10 },
    { option = "GasPumpPriceUpChance", key = "GAS_PUMP_PRICE_UP_CHANCE", kind = "integer", default = 50, min = 0, max = 100 },

    { option = "TraitRollPriceTier1", key = "TRAIT_ROLL_PRICE_TIER_1", kind = "integer", default = 1000, min = 1, max = 999999 },
    { option = "TraitRollPriceTier2", key = "TRAIT_ROLL_PRICE_TIER_2", kind = "integer", default = 1500, min = 1, max = 999999 },
    { option = "TraitRollPriceTier3", key = "TRAIT_ROLL_PRICE_TIER_3", kind = "integer", default = 2000, min = 1, max = 999999 },
    { option = "TraitRollPriceTier4", key = "TRAIT_ROLL_PRICE_TIER_4", kind = "integer", default = 2500, min = 1, max = 999999 },

    { option = "SkillRestoreCost", key = "SKILL_RESTORE_COST", kind = "integer", default = 1000, min = 1, max = 999999 },
    { option = "SkillRestorePercent", key = "SKILL_RESTORE_PERCENT", kind = "integer", default = 100, min = 0, max = 100 },
    { option = "SkillRestoreExcludeMedia", key = "SKILL_RESTORE_EXCLUDE_MEDIA", kind = "boolean", default = true },
    { option = "FurnitureSaleEnabled", key = "FURNITURE_SALE_ENABLED", kind = "boolean", default = true },
    { option = "AnimalShopEnabled", key = "ANIMAL_SHOP_ENABLED", kind = "boolean", default = true },
    { option = "MysteryBoxEnabled", key = "MYSTERY_BOX_ENABLED", kind = "boolean", default = false },
    { option = "MysteryBoxPrice", key = "MYSTERY_BOX_PRICE", kind = "integer", default = 100, min = 1, max = 999999 },
    { option = "MysteryBoxItemCount", key = "MYSTERY_BOX_COUNT", kind = "integer", default = 5, min = 1, max = 100 },
    { option = "MysteryBoxBlacklist", key = "MYSTERY_BOX_BLACKLIST", kind = "string", default = "", maxLength = 512 },
    { option = "MewMarketEnabled", key = "MEW_MARKET_ENABLED", kind = "boolean", default = true },
    { option = "ExtraLifeEnabled", key = "EXTRA_LIFE_ENABLED", kind = "boolean", default = true },
    { option = "ExtraLifeMax", key = "EXTRA_LIFE_MAX", kind = "integer", default = 5, min = 1, max = 100 },

    { option = "AuctionEnabled", key = "AUCTION_ENABLED", kind = "boolean", default = false },
    { option = "AuctionMaxConcurrent", key = "AUCTION_MAX_CONCURRENT", kind = "integer", default = 5, min = 1, max = 20 },
    { option = "AuctionBidStepRate", key = "AUCTION_BID_STEP_RATE", kind = "double", default = 0.10, min = 0, max = 1 },
    { option = "AuctionMinBidStep", key = "AUCTION_MIN_BID_STEP", kind = "integer", default = 1, min = 1, max = 999999 },
    { option = "AuctionMaxStartPrice", key = "AUCTION_MAX_START_PRICE", kind = "integer", default = 999999, min = 1, max = 2147483647 },
    { option = "AuctionAntiSnipeEnabled", key = "AUCTION_ANTISNIPE_ENABLED", kind = "boolean", default = true },
    { option = "AuctionAntiSnipeWindowMin", key = "AUCTION_ANTISNIPE_WINDOW_MIN", kind = "integer", default = 5, min = 0, max = 120 },
    { option = "AuctionAntiSnipeExtendMin", key = "AUCTION_ANTISNIPE_EXTEND_MIN", kind = "integer", default = 5, min = 1, max = 120 },
}

local function clamp(value, minValue, maxValue)
    value = tonumber(value)
    if value == nil then
        return nil
    end
    if minValue ~= nil and value < minValue then
        value = minValue
    end
    if maxValue ~= nil and value > maxValue then
        value = maxValue
    end
    return value
end

local function sandboxOptionValue(optionName)
    if not SandboxVars then
        return nil
    end
    local modOptions = SandboxVars.YeseMarket
    if type(modOptions) == "table" and modOptions[optionName] ~= nil then
        return modOptions[optionName]
    end
    local dottedKey = "YeseMarket." .. tostring(optionName or "")
    if SandboxVars[dottedKey] ~= nil then
        return SandboxVars[dottedKey]
    end
    return nil
end

local function coerceRawSandboxValue(def, raw, fallback)
    if raw == nil then
        return fallback
    end
    if def.kind == "boolean" then
        if raw == true or raw == 1 or raw == "1" or raw == "true" or raw == "True" then
            return true
        end
        if raw == false or raw == 0 or raw == "0" or raw == "false" or raw == "False" then
            return false
        end
        return fallback == true
    end
    if def.kind == "string" then
        local text = tostring(raw)
        text = string.match(text, "^%s*(.-)%s*$") or ""
        local maxLength = math.floor(tonumber(def.maxLength) or 512)
        if maxLength < 1 then
            maxLength = 512
        end
        if string.len(text) > maxLength then
            text = string.sub(text, 1, maxLength)
        end
        return text
    end
    local value = clamp(raw, def.min, def.max)
    if value == nil then
        return fallback
    end
    if def.kind == "integer" then
        return math.floor(value)
    end
    return value
end

local function coerceSandboxValue(def, fallback)
    return coerceRawSandboxValue(def, sandboxOptionValue(def.option), fallback)
end

local function normalizeSandboxConstants(C)
    C.MONEY_DEPOSIT_LIMIT = math.max(C.MONEY_PER_COIN or 1, C.MONEY_DEPOSIT_LIMIT or C.MONEY_PER_COIN or 1)
    C.ZOMBIE_KILL_MONEY_MAX = math.max(C.ZOMBIE_KILL_MONEY_MIN or 0, C.ZOMBIE_KILL_MONEY_MAX or 0)
    C.SPECIAL_ZOMBIE_KILL_MONEY_MAX = math.max(C.SPECIAL_ZOMBIE_KILL_MONEY_MIN or 0, C.SPECIAL_ZOMBIE_KILL_MONEY_MAX or 0)
    C.GAS_PUMP_PRICE_MAX_FACTOR = math.max(C.GAS_PUMP_PRICE_MIN_FACTOR or 0, C.GAS_PUMP_PRICE_MAX_FACTOR or 0)
    C.TRAIT_ROLL_PRICE_TIER_2 = math.max(C.TRAIT_ROLL_PRICE_TIER_1 or 1, C.TRAIT_ROLL_PRICE_TIER_2 or 1)
    C.TRAIT_ROLL_PRICE_TIER_3 = math.max(C.TRAIT_ROLL_PRICE_TIER_2 or 1, C.TRAIT_ROLL_PRICE_TIER_3 or 1)
    C.TRAIT_ROLL_PRICE_TIER_4 = math.max(C.TRAIT_ROLL_PRICE_TIER_3 or 1, C.TRAIT_ROLL_PRICE_TIER_4 or 1)
end

local function sandboxValuesSnapshot(C)
    local snapshot = {}
    C = C or {}
    for _, def in ipairs(YeseMarket.SandboxOptionDefs or {}) do
        snapshot[def.key] = C[def.key]
    end
    return snapshot
end

local function sandboxValuesChanged(before, C)
    if type(before) ~= "table" then
        return true
    end
    C = C or {}
    for _, def in ipairs(YeseMarket.SandboxOptionDefs or {}) do
        if before[def.key] ~= C[def.key] then
            return true
        end
    end
    return false
end

local function clearCatalogCache()
    if YeseMarket.ClearCatalogCache then
        YeseMarket.ClearCatalogCache()
    end
end

function YeseMarket.ApplyServerSandboxConfig(config)
    if type(config) ~= "table" then
        return false
    end

    local C = YeseMarket.Const or {}
    local before = sandboxValuesSnapshot(C)
    for _, def in ipairs(YeseMarket.SandboxOptionDefs or {}) do
        local fallback = def.default
        if fallback == nil then
            fallback = C[def.key]
        end
        local raw = config[def.key]
        if raw == nil then
            raw = config[def.option]
        end
        C[def.key] = coerceRawSandboxValue(def, raw, fallback)
    end

    normalizeSandboxConstants(C)
    YeseMarket.ServerSandboxConfig = config
    YeseMarket.ServerSandboxConfigReceived = true
    if sandboxValuesChanged(before, C) then
        clearCatalogCache()
    end
    return true
end

function YeseMarket.SandboxConfigSnapshot()
    local snapshot = {}
    local C = YeseMarket.Const or {}
    for _, def in ipairs(YeseMarket.SandboxOptionDefs or {}) do
        snapshot[def.key] = C[def.key]
    end
    return snapshot
end

function YeseMarket.ApplySandboxOptions()
    -- 始终直读活的 SandboxVars：引擎在世界载入(单机/主机)、联机连接握手以及
    -- 管理员应用沙盒时都会同步并 toLua(42.20.2 GameClient.receiveSandboxOptions 实证，
    -- 自定义选项随 this.options 一并下发)，任何环境下它都是最新权威值；
    -- 服务端推送的 ServerSandboxConfig 只是冗余缓存，不再优先使用
    local C = YeseMarket.Const or {}
    local before = sandboxValuesSnapshot(C)
    for _, def in ipairs(YeseMarket.SandboxOptionDefs or {}) do
        local fallback = def.default
        if fallback == nil then
            fallback = C[def.key]
        end
        C[def.key] = coerceSandboxValue(def, fallback)
    end

    normalizeSandboxConstants(C)
    if sandboxValuesChanged(before, C) then
        clearCatalogCache()
    end
end

YeseMarket.ApplySandboxOptions()

YeseMarket.SeasonFactors = {
    Spring = { food = 1.0, tool = 0.96, electronics = 1.0, camping = 0.96, medical = 1.0, clothing = 0.98, farming = 0.88, seed = 0.88, literature = 1.0, material = 0.98, livestock = 1.02, vehicle = 1.0 },
    Summer = { food = 0.92, tool = 1.0, electronics = 1.02, camping = 0.96, medical = 1.04, clothing = 0.94, farming = 0.94, seed = 0.94, literature = 1.0, material = 1.0, livestock = 0.96, vehicle = 1.02 },
    Autumn = { food = 0.95, tool = 1.02, electronics = 1.0, camping = 1.02, medical = 1.0, clothing = 1.02, farming = 1.08, seed = 1.06, literature = 1.0, material = 1.02, livestock = 0.98, vehicle = 1.0 },
    Winter = { food = 1.18, tool = 1.08, electronics = 1.06, camping = 1.10, medical = 1.12, clothing = 1.10, farming = 1.28, seed = 1.24, literature = 1.0, material = 1.08, livestock = 1.14, vehicle = 1.06 },
}

YeseMarket.Vehicles = YeseMarket.Vehicles or {}
