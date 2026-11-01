require "MewrenTrading/settings"

YeseMarket = YeseMarket or {}
YeseMarket.ManagedCatalog = YeseMarket.ManagedCatalog or {}
local M = YeseMarket.ManagedCatalog

M.EXTRA_LIFE_SERVICE_ID = "extra_life_service"
function M.CanonicalChannel(value)
    if value == "black" then return "goods" end -- legacy Winter Coin channel
    if value == "none" or value == "" then return nil end
    return value
end
function M.ChannelCurrency(channel) return channel == "mew" and "mew" or "coins" end
function M.IsMarketChannel(channel) return channel == "goods" or channel == "mew" end

function M.IsExtraLifeServiceId(value)
    return type(value) == "string" and value == M.EXTRA_LIFE_SERVICE_ID
end

local function safeBooleanCall(object, methodName)
    if object == nil then return false end
    local method = object[methodName]
    if method == nil then return false end
    local ok, value = pcall(function() return method(object) end)
    return ok and value == true
end

local function safeStringCall(object, methodName)
    if object == nil then return nil end
    local method = object[methodName]
    if method == nil then return nil end
    local ok, value = pcall(function() return method(object) end)
    if not ok or type(value) ~= "string" then return nil end
    return string.match(value, "^%s*(.-)%s*$")
end

local function safeFullType(scriptItem)
    if scriptItem == nil then return nil end
    local method = scriptItem.getFullName
    if method == nil then return nil end
    local ok, value = pcall(function() return method(scriptItem) end)
    if not ok or type(value) ~= "string" or value == "" then return nil end
    return value
end

local function positiveInteger(value, maximum)
    local number = tonumber(value)
    if number == nil or number ~= number then return nil end
    if number < 1 or number > maximum then return nil end
    if math.floor(number) ~= number then return nil end
    return number
end

local function priceMaximum()
    local constants = YeseMarket.Const or {}
    return tonumber(constants.MAX_ADMIN_MARKET_PRICE) or 999999
end

function M.NormalizeExtraLifeServiceRecord(serviceId, raw)
    if not M.IsExtraLifeServiceId(serviceId) then return nil, "ManagedCatalogInvalidItem" end
    raw = type(raw) == "table" and raw or {}
    local channel = raw.marketChannel
    -- The old Black Market service price is a Winter Coin price, never a Mew price.
    if channel == "black" then channel = nil end
    channel = M.CanonicalChannel(channel)
    if channel ~= nil and channel ~= "mew" then return nil, "ManagedCatalogServiceMewOnly" end
    local currency = raw.priceCurrency or (raw.marketChannel == "black" and "coins" or "mew")
    if currency ~= "coins" and currency ~= "mew" then return nil, "ManagedCatalogInvalidCurrency" end
    if channel == "mew" and currency ~= "mew" then return nil, "ManagedCatalogInvalidCurrency" end
    local price = raw.basePrice ~= nil and positiveInteger(raw.basePrice, priceMaximum()) or nil
    if (raw.basePrice ~= nil and price == nil) or (channel ~= nil and price == nil) then
        return nil, "ManagedCatalogInvalidBasePrice"
    end
    return { serviceId = M.EXTRA_LIFE_SERVICE_ID, isExtraLifeService = true,
        marketChannel = channel, priceCurrency = currency, basePrice = price, recycleEnabled = false }, nil
end

local function stockMaximum()
    local constants = YeseMarket.Const or {}
    return tonumber(constants.MAX_MANAGED_DAILY_STOCK) or 100000
end

local function fullTypeSalt(fullType)
    local text = tostring(fullType or "")
    local salt = 0
    for index = 1, string.len(text) do
        salt = (salt * 31 + string.byte(text, index)) % 1000003
    end
    return salt
end

-- B42 多纹理物品（登山包等）只设 IconsForTexture，icon 字段为空（javap 实锤：
-- getIcon 只读 icon 字段，多纹理物品的贴图是从 iconsForTexture[0] 派生的）。
-- icon 兜底必须同时认 getIconsForTexture()，否则这批物品在资格缓存构建时
-- （mod 加载期，canSpawnAsLoot 尚未由 ItemPickerJava.Parse 置位）被误排。
local function hasAnyIcon(scriptItem)
    local icon = safeStringCall(scriptItem, "getIcon")
    if icon ~= nil and icon ~= "" and string.lower(icon) ~= "none" then
        return true
    end
    if scriptItem ~= nil and scriptItem.getIconsForTexture ~= nil then
        local ok, icons = pcall(function() return scriptItem:getIconsForTexture() end)
        if ok and icons ~= nil and icons.size ~= nil then
            local okSize, size = pcall(function() return icons:size() end)
            if okSize and tonumber(size) ~= nil and tonumber(size) > 0 then
                return true
            end
        end
    end
    return false
end

local function eligibleFullType(scriptItem)
    local fullType = safeFullType(scriptItem)
    if fullType == nil then return nil end
    if safeBooleanCall(scriptItem, "getObsolete") then return nil end
    if safeBooleanCall(scriptItem, "isHidden") then return nil end
    if not safeBooleanCall(scriptItem, "canSpawnAsLoot")
            and not safeBooleanCall(scriptItem, "canBeForaged") then
        if not hasAnyIcon(scriptItem) then
            return nil
        end
    end
    return fullType
end

function M.IsEligibleScriptItem(scriptItem)
    return eligibleFullType(scriptItem) ~= nil
end

function M.NormalizeRecord(fullType, raw, scriptItem)
    local resolvedFullType = eligibleFullType(scriptItem)
    if type(fullType) ~= "string" or fullType == "" or resolvedFullType ~= fullType then
        return nil, "ManagedCatalogInvalidItem"
    end

    raw = type(raw) == "table" and raw or {}
    local channel = M.CanonicalChannel(raw.marketChannel)
    if channel ~= nil and not M.IsMarketChannel(channel) then
        return nil, "ManagedCatalogInvalidChannel"
    end

    local currency = raw.priceCurrency or M.ChannelCurrency(channel)
    if currency ~= "coins" and currency ~= "mew" then return nil, "ManagedCatalogInvalidCurrency" end
    if channel ~= nil and currency ~= M.ChannelCurrency(channel) then return nil, "ManagedCatalogInvalidCurrency" end
    local recycleEnabled = raw.recycleEnabled == true

    -- 回收物品不允许同时上架售卖：默认回收结算会按物品重量放大单价，
    -- 与购买价并存时（weight > 1）会产生买入-回收套利。沙盒可关闭按重量
    -- 回收，但售卖与回收仍互斥。旧存档中已存在的双属性记录按"仅回收"
    -- 迁移：返回去掉售卖渠道的记录，并附带错误键，使保存/导入路径显式
    -- 拒绝、读取路径继续可用。
    if channel ~= nil and recycleEnabled then
        local conflictRecyclePrice = positiveInteger(raw.recyclePrice, priceMaximum())
        if conflictRecyclePrice == nil then
            return nil, "ManagedCatalogInvalidRecyclePrice"
        end
        return {
            fullType = fullType,
            marketChannel = nil,
            basePrice = nil,
            dailyStock = nil,
            recycleEnabled = true,
            recyclePrice = conflictRecyclePrice,
            alwaysAvailable = raw.alwaysAvailable == true,
        }, "ManagedCatalogRecycleConflict"
    end

    local basePrice = nil
    local dailyStock = nil
    if channel ~= nil then
        basePrice = positiveInteger(raw.basePrice, priceMaximum())
        if basePrice == nil then
            return nil, "ManagedCatalogInvalidBasePrice"
        end
        dailyStock = positiveInteger(raw.dailyStock, stockMaximum())
        if dailyStock == nil then
            return nil, "ManagedCatalogInvalidDailyStock"
        end
    elseif raw.basePrice ~= nil and tostring(raw.basePrice) ~= "" then
        -- 未上架也可保存基准价，供低价寄售自动回收对照；不进入商品市场或黑市。
        basePrice = positiveInteger(raw.basePrice, priceMaximum())
        if basePrice == nil then
            return nil, "ManagedCatalogInvalidBasePrice"
        end
    end

    local recyclePrice = nil
    if recycleEnabled then
        recyclePrice = positiveInteger(raw.recyclePrice, priceMaximum())
        if recyclePrice == nil then
            return nil, "ManagedCatalogInvalidRecyclePrice"
        end
    end

    if channel == nil and not recycleEnabled and basePrice == nil then
        return nil, nil
    end

    return {
        fullType = fullType,
        marketChannel = channel,
        priceCurrency = currency,
        basePrice = basePrice,
        dailyStock = dailyStock,
        recycleEnabled = recycleEnabled,
        recyclePrice = recyclePrice,
        alwaysAvailable = raw.alwaysAvailable == true,
    }, nil
end

function M.DailyPrice(basePrice, seasonFactor, day, fullType)
    local base = math.max(1, tonumber(basePrice) or 1)
    local seasonal = math.max(0, tonumber(seasonFactor) or 1)
    local currentDay = math.floor(tonumber(day) or 0)
    local salt = fullTypeSalt(fullType)
    local seeded = math.sin((currentDay + 1) * 12.9898 + salt * 78.233) * 43758.5453
    local noise = 0.86 + (seeded - math.floor(seeded)) * 0.28
    return math.max(1, math.floor(base * seasonal * noise + 0.5))
end

function M.RemainingStock(record, soldCount)
    local daily = math.max(0, math.floor(tonumber(record and record.dailyStock) or 0))
    local sold = math.max(0, math.floor(tonumber(soldCount) or 0))
    return math.max(0, daily - sold)
end

function M.CanPurchase(record, soldCount, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    return amount > 0 and amount <= M.RemainingStock(record, soldCount)
end

function M.EffectiveRecyclePrice(record, dailySalePrice)
    if not record or record.recycleEnabled ~= true then return nil end
    local configured = math.max(1, math.floor(tonumber(record.recyclePrice) or 1))
    if record.marketChannel == "goods" then
        local daily = math.max(1, math.floor(tonumber(dailySalePrice) or configured))
        return math.min(configured, daily)
    end
    return configured
end

function M.RecycleByItemWeight()
    local constants = YeseMarket.Const or {}
    return constants.RECYCLE_BY_ITEM_WEIGHT ~= false
end

function M.RecycleItemValue(unitPrice, itemWeight)
    local price = tonumber(unitPrice)
    if price == nil or price ~= price or price == math.huge or price == -math.huge then
        return 0
    end
    price = math.floor(price)
    if price <= 0 then
        return 0
    end

    if M.RecycleByItemWeight() ~= true then
        return math.max(0, price)
    end

    local weight = tonumber(itemWeight)
    if weight == nil or weight ~= weight or weight == math.huge or weight == -math.huge or weight < 1 then
        weight = 1
    end
    return math.max(0, math.floor(price * weight + 0.5))
end

-- 可用条目共享缓存：扫描全部物品脚本（与商品管理页候选同一套过滤），服务端盲盒
-- 奖池与客户端商品管理候选列表共用。物品脚本集在运行期不变，但 canSpawnAsLoot /
-- canBeForaged 标记在世界初始化（ItemPickerJava.Parse）后才置位，故缓存在世界加载
-- 完成时由 RefreshEligibleFullTypes 统一构建；构建失败（脚本管理器暂不可用）
-- 则留待首次读取时重试。
M.EligibleFullTypesCache = nil

function M.BuildEligibleFullTypes()
    local types = {}
    local allItems = nil
    if getScriptManager then
        local ok, result = pcall(function()
            return getScriptManager():getAllItems()
        end)
        if ok then
            allItems = result
        end
    end
    if allItems == nil and ScriptManager and ScriptManager.instance and ScriptManager.instance.getAllItems then
        local ok, result = pcall(function()
            return ScriptManager.instance:getAllItems()
        end)
        if ok then
            allItems = result
        end
    end
    if allItems and allItems.size and allItems.get then
        local seen = {}
        for index = 0, allItems:size() - 1 do
            local fullType = eligibleFullType(allItems:get(index))
            if fullType ~= nil and seen[fullType] == nil then
                seen[fullType] = true
                table.insert(types, fullType)
            end
        end
    end
    -- 全物品脚本资格表可达数万行，禁用 Kahlua 递归快排
    YeseMarket.SortRowsByTextKey(types, function(value)
        return value
    end)
    if #types > 0 then
        M.EligibleFullTypesCache = types
    end
    return types
end

function M.EligibleFullTypes()
    if M.EligibleFullTypesCache ~= nil then
        return M.EligibleFullTypesCache
    end
    return M.BuildEligibleFullTypes()
end

-- loot/采集标记要等世界初始化（ItemPickerJava.Parse，全部 mod 的脚本与掉落表
-- 加载完毕）后才成熟，mod 加载期构建的缓存可能漏收物品；世界加载完成后
-- （服务端 OnServerStarted / 客户端 OnGameStart）必须调用本函数重建一次。
function M.RefreshEligibleFullTypes()
    M.EligibleFullTypesCache = nil
    return M.BuildEligibleFullTypes()
end

-- 不在 mod 加载期预建：那时 canSpawnAsLoot/canBeForaged 尚未由 ItemPickerJava.Parse
-- 置位，只会得到近似缓存；且所有读取方（盲盒奖池、商品管理候选扫描、保存校验）都在
-- 世界加载完成后才使用，统一由 RefreshEligibleFullTypes 构建权威版本，读取方兜底惰性构建
