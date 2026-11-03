require "MewrenTrading/settings"
require "MewrenTrading/catalog"
require "MewrenTrading/client_api"

if YeseMarket.EconomyLoaded then
    return
end
YeseMarket.EconomyLoaded = true

YeseMarket.GetSeason = YeseMarket.WorldSeason
YeseMarket.CurrentDay = YeseMarket.WorldDay

local function adminPriceOverrides()
    YeseMarket.AdminPriceOverrides = YeseMarket.EnsureAdminPriceBuckets(YeseMarket.AdminPriceOverrides)
    return YeseMarket.AdminPriceOverrides
end

function YeseMarket.AdminPriceOverride(kind, id)
    kind = tostring(kind or "")
    id = tostring(id or "")
    if id == "" then
        return nil
    end
    local data = adminPriceOverrides()
    local bucket = type(data[kind]) == "table" and data[kind] or nil
    local price = math.floor(tonumber(bucket and bucket[id]) or 0)
    if price <= 0 then
        return nil
    end
    return math.min(YeseMarket.Const.MAX_ADMIN_MARKET_PRICE or 999999, math.max(1, price))
end

function YeseMarket.RecyclePrice(item)
    local serverPrice = math.floor(tonumber(item and item.recyclePrice) or 0)
    if serverPrice > 0 then
        return serverPrice
    end
    local factors = YeseMarket.SeasonFactors[YeseMarket.GetSeason()] or YeseMarket.SeasonFactors.Spring
    local factor = factors[item.category or "farming"] or factors.farming or 1
    local base = item.price or 1
    local overrideBase = YeseMarket.AdminPriceOverride("recycle", item and item.id)
    if overrideBase then
        base = overrideBase
        if YeseMarket.RecycleBasePriceForInventoryItem then
            base = YeseMarket.RecycleBasePriceForInventoryItem(item, nil, overrideBase)
        end
    elseif YeseMarket.RecycleBasePriceForInventoryItem then
        base = YeseMarket.RecycleBasePriceForInventoryItem(item, nil)
    end
    local cap = overrideBase and (YeseMarket.Const.MAX_ADMIN_MARKET_PRICE or 999999) or 20
    if YeseMarket.RecyclePriceCap then
        local naturalCap = YeseMarket.RecyclePriceCap(item, nil)
        if not overrideBase then
            cap = naturalCap
        elseif naturalCap and naturalCap > cap then
            cap = naturalCap
        end
    end
    return math.max(1, math.min(cap, math.floor(base * factor + 0.5)))
end

function YeseMarket.MarketRefreshText()
    local gameTime = getGameTime()
    local currentDay = YeseMarket.CurrentDay()
    if gameTime and gameTime.getWorldAgeHours then
        local ok, hours = pcall(function()
            return gameTime:getWorldAgeHours()
        end)
        if ok and tonumber(hours) then
            currentDay = tonumber(hours) / 24
        end
    end
    local fraction = currentDay - math.floor(currentDay)
    local remainingHours = math.max(0, math.floor((1 - fraction) * 24 * 60 + 0.5))
    if remainingHours >= 24 * 60 then
        remainingHours = 0
    end
    local hours = math.floor(remainingHours / 60)
    local minutes = remainingHours % 60
    return string.format("%02d:%02d", hours, minutes)
end
