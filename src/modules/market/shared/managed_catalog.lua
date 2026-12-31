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

M.EMOTE_ID_PREFIX = "TME_"
M.EMOTE_CATEGORY = "emote"
M.EMOTE_RECEIPT_PREFIX = "mew_emote:"
M.EMOTE_ROTATION_GROUP_COUNT = 10
M.EMOTE_ROTATION_WEEK_SECONDS = 604800
M.EMOTE_ROTATION_UTC_OFFSET = 28800
-- Fixed anchor: Monday 2026-01-05 00:00:00 Beijing Time (UTC+8) = 2026-01-04 16:00:00 UTC.
M.EMOTE_ROTATION_ANCHOR_UNIX = 1767542400
M.EMOTE_DEFAULT_ICON_PATH = "media/ui/TooManyEmotes/category.png"
M.EMOTE_ICON_DIR = "media/ui/TooManyEmotes/icons/"

M.EMOTE_DEFAULTS = {
    ["TME_APT_start"] = { price = 80, groups = { 1 } },
    ["TME_a_bar_song_start"] = { price = 50, groups = { 8 } },
    ["TME_a_tear_in_space_start"] = { price = 50, groups = { 9 } },
    ["TME_all_I_want_for_christmas_is_you_start"] = { price = 60, groups = { 9 } },
    ["TME_attraction_start"] = { price = 50, groups = { 10 } },
    ["TME_backflip"] = { price = 80, groups = { 2 } },
    ["TME_bad_guy_start"] = { price = 50, groups = { 1 } },
    ["TME_beatzbunny_start"] = { price = 50, groups = { 2 } },
    ["TME_best_mates"] = { price = 50, groups = { 3, 10 } },
    ["TME_billy_bounce"] = { price = 60, groups = { 10 } },
    ["TME_bim_bam_boom"] = { price = 50, groups = { 4 } },
    ["TME_bird_is_the_word"] = { price = 50, groups = { 5 } },
    ["TME_bizcochito_start"] = { price = 50, groups = { 6 } },
    ["TME_blinding_lights_start"] = { price = 80, groups = { 3 } },
    ["TME_blow_kiss"] = { price = 40, groups = { 2 } },
    ["TME_bobbin"] = { price = 40, groups = { 3 } },
    ["TME_bold_stance"] = { price = 50, groups = { 7 } },
    ["TME_boneless"] = { price = 40, groups = { 4 } },
    ["TME_boney_bounce_start"] = { price = 60, groups = { 1 } },
    ["TME_bood_up_groove_start"] = { price = 60, groups = { 2, 10 } },
    ["TME_boogie_down_start"] = { price = 60, groups = { 3 } },
    ["TME_bounce_with_it_start"] = { price = 60, groups = { 4 } },
    ["TME_boys_a_liar"] = { price = 50, groups = { 8 } },
    ["TME_bratty_start"] = { price = 50, groups = { 9 } },
    ["TME_breakdance"] = { price = 80, groups = { 4 } },
    ["TME_breakdown"] = { price = 50, groups = { 10 } },
    ["TME_breezy"] = { price = 40, groups = { 5 } },
    ["TME_bring_it_around"] = { price = 50, groups = { 1 } },
    ["TME_brite_moves_start"] = { price = 50, groups = { 2 } },
    ["TME_broke_up_start"] = { price = 40, groups = { 6 } },
    ["TME_brokenhearted_start"] = { price = 50, groups = { 3 } },
    ["TME_build_up_start"] = { price = 40, groups = { 7 } },
    ["TME_bunny_hop"] = { price = 60, groups = { 5 } },
    ["TME_bust_a_move"] = { price = 50, groups = { 4 } },
    ["TME_bye_bye_bye_start"] = { price = 80, groups = { 5 } },
    ["TME_cairo_start"] = { price = 50, groups = { 5 } },
    ["TME_california_gurls"] = { price = 80, groups = { 6 } },
    ["TME_california_love_start"] = { price = 50, groups = { 6 } },
    ["TME_caramell_dansen"] = { price = 50, groups = { 7 } },
    ["TME_celebrate_me"] = { price = 60, groups = { 6 } },
    ["TME_challenge_start"] = { price = 50, groups = { 8 } },
    ["TME_chicken_wing_it_start"] = { price = 40, groups = { 8 } },
    ["TME_clean_groove"] = { price = 60, groups = { 7 } },
    ["TME_clix_groove_start"] = { price = 60, groups = { 8 } },
    ["TME_company_jig_start"] = { price = 50, groups = { 9 } },
    ["TME_conga"] = { price = 60, groups = { 9 } },
    ["TME_controller_crew_start"] = { price = 50, groups = { 10 } },
    ["TME_copines"] = { price = 40, groups = { 9 } },
    ["TME_crabby"] = { price = 40, groups = { 10 } },
    ["TME_crossbounce"] = { price = 50, groups = { 1 } },
    ["TME_culture_festival_dance"] = { price = 60, groups = { 10 } },
    ["TME_cupids_arrow_start"] = { price = 50, groups = { 2 } },
    ["TME_dance_monkey"] = { price = 60, groups = { 1 } },
    ["TME_dance_therapy_start"] = { price = 60, groups = { 2 } },
    ["TME_dancery"] = { price = 40, groups = { 1 } },
    ["TME_dancin_domino_start"] = { price = 50, groups = { 3 } },
    ["TME_daydream"] = { price = 40, groups = { 2 } },
    ["TME_death_pose_random_backwards"] = { price = 80, groups = { 7 } },
    ["TME_deep_end"] = { price = 50, groups = { 4 } },
    ["TME_deep_explorer_start"] = { price = 50, groups = { 5 } },
    ["TME_desirable_start"] = { price = 50, groups = { 6 } },
    ["TME_disco_fever"] = { price = 60, groups = { 3 } },
    ["TME_distraction_dance"] = { price = 60, groups = { 4 } },
    ["TME_do_the_split"] = { price = 60, groups = { 5 } },
    ["TME_dont_start_now"] = { price = 50, groups = { 7 } },
    ["TME_dream_feet"] = { price = 40, groups = { 3 } },
    ["TME_dream_stance_start"] = { price = 50, groups = { 8 } },
    ["TME_drippin_flavor"] = { price = 50, groups = { 9 } },
    ["TME_eagle"] = { price = 40, groups = { 4 } },
    ["TME_electro_shuffle"] = { price = 80, groups = { 8 } },
    ["TME_electro_swing"] = { price = 60, groups = { 6 } },
    ["TME_entranced_start"] = { price = 50, groups = { 10 } },
    ["TME_evil_plan_start"] = { price = 50, groups = { 1 } },
    ["TME_fancy_feet"] = { price = 40, groups = { 5 } },
    ["TME_fandangle"] = { price = 50, groups = { 2 } },
    ["TME_fantasy_faceoff_start"] = { price = 50, groups = { 3 } },
    ["TME_fast_feet"] = { price = 40, groups = { 6 } },
    ["TME_fast_flex_start"] = { price = 40, groups = { 7 } },
    ["TME_fast_slow_disco_start"] = { price = 60, groups = { 7 } },
    ["TME_feel_good_start"] = { price = 50, groups = { 4 } },
    ["TME_feel_the_flow"] = { price = 50, groups = { 5 } },
    ["TME_feelin_jaunty"] = { price = 50, groups = { 6 } },
    ["TME_feelin_royal_start"] = { price = 60, groups = { 8 } },
    ["TME_firework_start"] = { price = 50, groups = { 7 } },
    ["TME_fishy_flourish"] = { price = 50, groups = { 8 } },
    ["TME_flashback_breakdown"] = { price = 50, groups = { 9 } },
    ["TME_flippin_sexy_pose"] = { price = 40, groups = { 8 } },
    ["TME_floss"] = { price = 80, groups = { 9 } },
    ["TME_flux"] = { price = 40, groups = { 9 } },
    ["TME_fly_to_tokyo_start"] = { price = 50, groups = { 10 } },
    ["TME_forget_me_not_start"] = { price = 50, groups = { 1 } },
    ["TME_free_flow_start"] = { price = 50, groups = { 2 } },
    ["TME_freedom_wheels"] = { price = 50, groups = { 3 } },
    ["TME_freemix"] = { price = 40, groups = { 10 } },
    ["TME_freestylin"] = { price = 50, groups = { 4 } },
    ["TME_fresh"] = { price = 40, groups = { 1 } },
    ["TME_gangnam_style"] = { price = 80, groups = { 10 } },
    ["TME_get_HOT_start"] = { price = 50, groups = { 5 } },
    ["TME_get_down"] = { price = 40, groups = { 2 } },
    ["TME_get_loose"] = { price = 50, groups = { 6 } },
    ["TME_glitchin"] = { price = 50, groups = { 7 } },
    ["TME_glitter"] = { price = 40, groups = { 3 } },
    ["TME_go_with_the_flow_start"] = { price = 40, groups = { 4 } },
    ["TME_groove_destroyer_start"] = { price = 60, groups = { 9 } },
    ["TME_groove_jam"] = { price = 60, groups = { 10 } },
    ["TME_gun_show_pose"] = { price = 60, groups = { 1 } },
    ["TME_gunslinger_smokeshow"] = { price = 50, groups = { 8 } },
    ["TME_gwen_step_start"] = { price = 60, groups = { 2 } },
    ["TME_harmony_start"] = { price = 50, groups = { 9 } },
    ["TME_headspin_start"] = { price = 50, groups = { 10 } },
    ["TME_hellfire_dance_start"] = { price = 60, groups = { 3 } },
    ["TME_hey_now"] = { price = 40, groups = { 5 } },
    ["TME_hip_thrust"] = { price = 60, groups = { 4 } },
    ["TME_hit_it_start"] = { price = 50, groups = { 1 } },
    ["TME_hootenanny_start"] = { price = 50, groups = { 2 } },
    ["TME_hot_marat_start"] = { price = 50, groups = { 3 } },
    ["TME_hype"] = { price = 60, groups = { 5 } },
    ["TME_i_dont_care_start"] = { price = 50, groups = { 4 } },
    ["TME_i_like_to_move_it"] = { price = 50, groups = { 5 } },
    ["TME_illusive_start"] = { price = 50, groups = { 6 } },
    ["TME_im_diamond"] = { price = 60, groups = { 6 } },
    ["TME_image_start"] = { price = 50, groups = { 7 } },
    ["TME_in_da_party"] = { price = 60, groups = { 7 } },
    ["TME_independence_start"] = { price = 50, groups = { 8 } },
    ["TME_infectious"] = { price = 50, groups = { 9 } },
    ["TME_infinite_dab_loop"] = { price = 60, groups = { 8 } },
    ["TME_intensity_start"] = { price = 50, groups = { 10 } },
    ["TME_introducing"] = { price = 50, groups = { 1 } },
    ["TME_invisible_stairs_start"] = { price = 50, groups = { 2 } },
    ["TME_its_a_vibe"] = { price = 60, groups = { 9 } },
    ["TME_its_complicated"] = { price = 50, groups = { 3 } },
    ["TME_its_dynamite"] = { price = 50, groups = { 4 } },
    ["TME_its_go_time"] = { price = 40, groups = { 6 } },
    ["TME_its_ok_im_ok_start"] = { price = 40, groups = { 7 } },
    ["TME_its_you"] = { price = 50, groups = { 5 } },
    ["TME_jake_bug_dance_start"] = { price = 60, groups = { 10 } },
    ["TME_jar_of_dirt_start"] = { price = 50, groups = { 6 } },
    ["TME_jiggle_jiggle_start"] = { price = 40, groups = { 8 } },
    ["TME_jubi_slide"] = { price = 60, groups = { 1 } },
    ["TME_jubilation_start"] = { price = 50, groups = { 7 } },
    ["TME_jug_band_layer_0_fiddle"] = { price = 80, groups = { 1, 10 } },
    ["TME_jump_around"] = { price = 40, groups = { 9 } },
    ["TME_junk_food_start"] = { price = 50, groups = { 8 } },
    ["TME_kindness_punk_start"] = { price = 50, groups = { 9 } },
    ["TME_laid_back_shuffle"] = { price = 60, groups = { 2 } },
    ["TME_last_forever_start"] = { price = 50, groups = { 10 } },
    ["TME_lazer_blast"] = { price = 50, groups = { 1 } },
    ["TME_leave_the_door_open"] = { price = 50, groups = { 2 } },
    ["TME_leilt_elomr"] = { price = 50, groups = { 3 } },
    ["TME_line_dancin_start"] = { price = 50, groups = { 4 } },
    ["TME_looking_good_start"] = { price = 50, groups = { 5 } },
    ["TME_loser_dance"] = { price = 60, groups = { 3 } },
    ["TME_lucid_dreams_start"] = { price = 50, groups = { 6 } },
    ["TME_lunar_party"] = { price = 60, groups = { 4 } },
    ["TME_ma_ya_hi_start"] = { price = 40, groups = { 10 } },
    ["TME_macarena"] = { price = 80, groups = { 2 } },
    ["TME_made_you_look_start"] = { price = 40, groups = { 1 } },
    ["TME_make_some_waves"] = { price = 50, groups = { 7 } },
    ["TME_marsh_walk"] = { price = 40, groups = { 2 } },
    ["TME_mashed_potato"] = { price = 50, groups = { 8 } },
    ["TME_matrix_dodge"] = { price = 50, groups = { 9 } },
    ["TME_matrix_kick"] = { price = 40, groups = { 3 } },
    ["TME_maximum_bounce"] = { price = 60, groups = { 5 } },
    ["TME_miku_live_start"] = { price = 50, groups = { 10 } },
    ["TME_miku_miku_beam_start"] = { price = 50, groups = { 1 } },
    ["TME_mime_time"] = { price = 50, groups = { 2 } },
    ["TME_mine_start"] = { price = 50, groups = { 3 } },
    ["TME_miracle_trickshot"] = { price = 50, groups = { 4 } },
    ["TME_mr_brightside_start"] = { price = 50, groups = { 5 } },
    ["TME_mwahaha_start"] = { price = 50, groups = { 6 } },
    ["TME_nana_nana"] = { price = 50, groups = { 7 } },
    ["TME_never_gonna_give_start"] = { price = 80, groups = { 3 } },
    ["TME_ninja_style"] = { price = 60, groups = { 6 } },
    ["TME_no_cure_start"] = { price = 40, groups = { 4 } },
    ["TME_no_tears_start"] = { price = 40, groups = { 5 } },
    ["TME_nuthin_but_a_g_thang_start"] = { price = 50, groups = { 8 } },
    ["TME_old_school"] = { price = 50, groups = { 9 } },
    ["TME_onda_onda"] = { price = 50, groups = { 10 } },
    ["TME_orange_justice_start"] = { price = 80, groups = { 4 } },
    ["TME_outlaw_start"] = { price = 50, groups = { 1 } },
    ["TME_paddle_royale_start"] = { price = 50, groups = { 2 } },
    ["TME_party_hips"] = { price = 60, groups = { 7 } },
    ["TME_paws_claws"] = { price = 50, groups = { 3 } },
    ["TME_perfect_score"] = { price = 50, groups = { 4 } },
    ["TME_pick_it_up"] = { price = 40, groups = { 6 } },
    ["TME_pirouette_start"] = { price = 50, groups = { 5 } },
    ["TME_planetary_vibes"] = { price = 50, groups = { 6 } },
    ["TME_poki"] = { price = 40, groups = { 7 } },
    ["TME_popular_vibe"] = { price = 60, groups = { 8 } },
    ["TME_potted_groot"] = { price = 50, groups = { 7 } },
    ["TME_praise_the_sun_pose"] = { price = 40, groups = { 8 } },
    ["TME_prickly_pose_start"] = { price = 40, groups = { 9 } },
    ["TME_primo_moves"] = { price = 50, groups = { 8 } },
    ["TME_pull_up"] = { price = 40, groups = { 10 } },
    ["TME_pump_me_up_start"] = { price = 40, groups = { 1 } },
    ["TME_pump_up_the_jam"] = { price = 60, groups = { 9 } },
    ["TME_pumping_iron_start"] = { price = 50, groups = { 9 } },
    ["TME_rain_check_start"] = { price = 40, groups = { 2 } },
    ["TME_raise_the_roof"] = { price = 50, groups = { 10 } },
    ["TME_rambunctious"] = { price = 50, groups = { 1 } },
    ["TME_rat_dance_start"] = { price = 60, groups = { 10 } },
    ["TME_reanimated"] = { price = 50, groups = { 2 } },
    ["TME_rebellious_start"] = { price = 50, groups = { 3 } },
    ["TME_red_card"] = { price = 50, groups = { 4 } },
    ["TME_ride_the_pony_start"] = { price = 50, groups = { 5 } },
    ["TME_rocket_rodeo"] = { price = 50, groups = { 6 } },
    ["TME_rollie"] = { price = 40, groups = { 3 } },
    ["TME_rootin_tootin"] = { price = 50, groups = { 7 } },
    ["TME_royals_start"] = { price = 50, groups = { 8 } },
    ["TME_run_it_down"] = { price = 40, groups = { 4 } },
    ["TME_running_man"] = { price = 50, groups = { 9 } },
    ["TME_rushin_around"] = { price = 50, groups = { 10 } },
    ["TME_sad_trombone"] = { price = 40, groups = { 5 } },
    ["TME_savage"] = { price = 60, groups = { 1 } },
    ["TME_say_so"] = { price = 50, groups = { 1 } },
    ["TME_scenario"] = { price = 60, groups = { 2 } },
    ["TME_scout_regiment_salute_pose"] = { price = 40, groups = { 6 } },
    ["TME_sexy_saxophone_random_epic_sax"] = { price = 80, groups = { 5 } },
    ["TME_shimmy_wiggle_start"] = { price = 40, groups = { 7 } },
    ["TME_showstopper"] = { price = 50, groups = { 2 } },
    ["TME_side_hustle"] = { price = 50, groups = { 3 } },
    ["TME_signature_shuffle"] = { price = 60, groups = { 3 } },
    ["TME_skyward_start"] = { price = 50, groups = { 4 } },
    ["TME_slick"] = { price = 40, groups = { 8 } },
    ["TME_slide_stride"] = { price = 60, groups = { 4 } },
    ["TME_slim_shady_start"] = { price = 50, groups = { 5 } },
    ["TME_slitherin"] = { price = 50, groups = { 6 } },
    ["TME_smeeze_start"] = { price = 50, groups = { 7 } },
    ["TME_smitten_start"] = { price = 50, groups = { 8 } },
    ["TME_smooth_moves"] = { price = 60, groups = { 5 } },
    ["TME_smooth_operator_start"] = { price = 60, groups = { 6 } },
    ["TME_smug_dance"] = { price = 60, groups = { 7 } },
    ["TME_snake_summoner"] = { price = 50, groups = { 9 } },
    ["TME_soar_above_start"] = { price = 50, groups = { 10 } },
    ["TME_social_climber_start"] = { price = 50, groups = { 1 } },
    ["TME_socks_start"] = { price = 50, groups = { 2 } },
    ["TME_spiderman"] = { price = 50, groups = { 3 } },
    ["TME_spring_loaded_start"] = { price = 50, groups = { 4 } },
    ["TME_springy"] = { price = 40, groups = { 9 } },
    ["TME_sprinkler"] = { price = 50, groups = { 5 } },
    ["TME_squat_kick_start"] = { price = 40, groups = { 1 } },
    ["TME_squeak_step_start"] = { price = 60, groups = { 8 } },
    ["TME_stand_off_start"] = { price = 40, groups = { 2 } },
    ["TME_star_power"] = { price = 60, groups = { 9 } },
    ["TME_starlit_start"] = { price = 50, groups = { 6 } },
    ["TME_starting_prance_start"] = { price = 50, groups = { 7 } },
    ["TME_steady"] = { price = 40, groups = { 3 } },
    ["TME_step_it_up_start"] = { price = 60, groups = { 10 } },
    ["TME_still_into_you_start"] = { price = 50, groups = { 8 } },
    ["TME_stride"] = { price = 40, groups = { 4 } },
    ["TME_stuck"] = { price = 40, groups = { 5 } },
    ["TME_summoning_jutsu"] = { price = 50, groups = { 9 } },
    ["TME_sweet_shot"] = { price = 50, groups = { 10 } },
    ["TME_switchstep"] = { price = 50, groups = { 1 } },
    ["TME_swole_cat"] = { price = 40, groups = { 6 } },
    ["TME_symbol_of_peace_pose"] = { price = 40, groups = { 7 } },
    ["TME_t_pose_start"] = { price = 40, groups = { 8 } },
    ["TME_t_rex"] = { price = 40, groups = { 9 } },
    ["TME_that_one_thing_black_widow_do"] = { price = 50, groups = { 2 } },
    ["TME_the_dance_laroi"] = { price = 60, groups = { 1 } },
    ["TME_the_look"] = { price = 40, groups = { 1 } },
    ["TME_the_pollo_dance"] = { price = 60, groups = { 2 } },
    ["TME_the_quick_style"] = { price = 50, groups = { 3 } },
    ["TME_the_renegade"] = { price = 60, groups = { 3 } },
    ["TME_the_spark_start"] = { price = 50, groups = { 4 } },
    ["TME_tippy_tap"] = { price = 40, groups = { 2 } },
    ["TME_toosie_slide"] = { price = 60, groups = { 4 } },
    ["TME_toothless_dance"] = { price = 60, groups = { 5 } },
    ["TME_tootsee_start"] = { price = 50, groups = { 5 } },
    ["TME_touch_start"] = { price = 50, groups = { 6 } },
    ["TME_touching_the_sky_start"] = { price = 50, groups = { 7 } },
    ["TME_tra_la_la"] = { price = 50, groups = { 8 } },
    ["TME_travelers_layer_0_banjo"] = { price = 80, groups = { 6 } },
    ["TME_triumphant"] = { price = 50, groups = { 9 } },
    ["TME_true_heart"] = { price = 40, groups = { 3 } },
    ["TME_twerk_start"] = { price = 60, groups = { 6 } },
    ["TME_twist"] = { price = 60, groups = { 7 } },
    ["TME_u_cant_c_me"] = { price = 50, groups = { 10 } },
    ["TME_verve"] = { price = 40, groups = { 4 } },
    ["TME_vibrant_vibin"] = { price = 50, groups = { 1 } },
    ["TME_wakanda_forever"] = { price = 50, groups = { 2 } },
    ["TME_wake_up_start"] = { price = 40, groups = { 5 } },
    ["TME_wanna_see_me"] = { price = 40, groups = { 6 } },
    ["TME_we_are_venom"] = { price = 50, groups = { 3 } },
    ["TME_what_you_want_start"] = { price = 50, groups = { 4 } },
    ["TME_where_is_matt"] = { price = 50, groups = { 5 } },
    ["TME_whirlwind"] = { price = 50, groups = { 6 } },
    ["TME_wiggle"] = { price = 40, groups = { 7 } },
    ["TME_windmill_start"] = { price = 50, groups = { 7 } },
    ["TME_without_you_start"] = { price = 50, groups = { 8 } },
    ["TME_wolf_howl"] = { price = 50, groups = { 9 } },
    ["TME_work_it"] = { price = 50, groups = { 10 } },
    ["TME_work_it_out"] = { price = 50, groups = { 1 } },
    ["TME_yay"] = { price = 40, groups = { 8 } },
    ["TME_ymca"] = { price = 80, groups = { 7 } },
    ["TME_zany"] = { price = 40, groups = { 9 } },
    ["TME_zombified"] = { price = 80, groups = { 8 } },
}

M.EMOTE_PAID_IDS = {
    "TME_APT_start",
    "TME_a_bar_song_start",
    "TME_a_tear_in_space_start",
    "TME_all_I_want_for_christmas_is_you_start",
    "TME_attraction_start",
    "TME_backflip",
    "TME_bad_guy_start",
    "TME_beatzbunny_start",
    "TME_best_mates",
    "TME_billy_bounce",
    "TME_bim_bam_boom",
    "TME_bird_is_the_word",
    "TME_bizcochito_start",
    "TME_blinding_lights_start",
    "TME_blow_kiss",
    "TME_bobbin",
    "TME_bold_stance",
    "TME_boneless",
    "TME_boney_bounce_start",
    "TME_bood_up_groove_start",
    "TME_boogie_down_start",
    "TME_bounce_with_it_start",
    "TME_boys_a_liar",
    "TME_bratty_start",
    "TME_breakdance",
    "TME_breakdown",
    "TME_breezy",
    "TME_bring_it_around",
    "TME_brite_moves_start",
    "TME_broke_up_start",
    "TME_brokenhearted_start",
    "TME_build_up_start",
    "TME_bunny_hop",
    "TME_bust_a_move",
    "TME_bye_bye_bye_start",
    "TME_cairo_start",
    "TME_california_gurls",
    "TME_california_love_start",
    "TME_caramell_dansen",
    "TME_celebrate_me",
    "TME_challenge_start",
    "TME_chicken_wing_it_start",
    "TME_clean_groove",
    "TME_clix_groove_start",
    "TME_company_jig_start",
    "TME_conga",
    "TME_controller_crew_start",
    "TME_copines",
    "TME_crabby",
    "TME_crossbounce",
    "TME_culture_festival_dance",
    "TME_cupids_arrow_start",
    "TME_dance_monkey",
    "TME_dance_therapy_start",
    "TME_dancery",
    "TME_dancin_domino_start",
    "TME_daydream",
    "TME_death_pose_random_backwards",
    "TME_deep_end",
    "TME_deep_explorer_start",
    "TME_desirable_start",
    "TME_disco_fever",
    "TME_distraction_dance",
    "TME_do_the_split",
    "TME_dont_start_now",
    "TME_dream_feet",
    "TME_dream_stance_start",
    "TME_drippin_flavor",
    "TME_eagle",
    "TME_electro_shuffle",
    "TME_electro_swing",
    "TME_entranced_start",
    "TME_evil_plan_start",
    "TME_fancy_feet",
    "TME_fandangle",
    "TME_fantasy_faceoff_start",
    "TME_fast_feet",
    "TME_fast_flex_start",
    "TME_fast_slow_disco_start",
    "TME_feel_good_start",
    "TME_feel_the_flow",
    "TME_feelin_jaunty",
    "TME_feelin_royal_start",
    "TME_firework_start",
    "TME_fishy_flourish",
    "TME_flashback_breakdown",
    "TME_flippin_sexy_pose",
    "TME_floss",
    "TME_flux",
    "TME_fly_to_tokyo_start",
    "TME_forget_me_not_start",
    "TME_free_flow_start",
    "TME_freedom_wheels",
    "TME_freemix",
    "TME_freestylin",
    "TME_fresh",
    "TME_gangnam_style",
    "TME_get_HOT_start",
    "TME_get_down",
    "TME_get_loose",
    "TME_glitchin",
    "TME_glitter",
    "TME_go_with_the_flow_start",
    "TME_groove_destroyer_start",
    "TME_groove_jam",
    "TME_gun_show_pose",
    "TME_gunslinger_smokeshow",
    "TME_gwen_step_start",
    "TME_harmony_start",
    "TME_headspin_start",
    "TME_hellfire_dance_start",
    "TME_hey_now",
    "TME_hip_thrust",
    "TME_hit_it_start",
    "TME_hootenanny_start",
    "TME_hot_marat_start",
    "TME_hype",
    "TME_i_dont_care_start",
    "TME_i_like_to_move_it",
    "TME_illusive_start",
    "TME_im_diamond",
    "TME_image_start",
    "TME_in_da_party",
    "TME_independence_start",
    "TME_infectious",
    "TME_infinite_dab_loop",
    "TME_intensity_start",
    "TME_introducing",
    "TME_invisible_stairs_start",
    "TME_its_a_vibe",
    "TME_its_complicated",
    "TME_its_dynamite",
    "TME_its_go_time",
    "TME_its_ok_im_ok_start",
    "TME_its_you",
    "TME_jake_bug_dance_start",
    "TME_jar_of_dirt_start",
    "TME_jiggle_jiggle_start",
    "TME_jubi_slide",
    "TME_jubilation_start",
    "TME_jug_band_layer_0_fiddle",
    "TME_jump_around",
    "TME_junk_food_start",
    "TME_kindness_punk_start",
    "TME_laid_back_shuffle",
    "TME_last_forever_start",
    "TME_lazer_blast",
    "TME_leave_the_door_open",
    "TME_leilt_elomr",
    "TME_line_dancin_start",
    "TME_looking_good_start",
    "TME_loser_dance",
    "TME_lucid_dreams_start",
    "TME_lunar_party",
    "TME_ma_ya_hi_start",
    "TME_macarena",
    "TME_made_you_look_start",
    "TME_make_some_waves",
    "TME_marsh_walk",
    "TME_mashed_potato",
    "TME_matrix_dodge",
    "TME_matrix_kick",
    "TME_maximum_bounce",
    "TME_miku_live_start",
    "TME_miku_miku_beam_start",
    "TME_mime_time",
    "TME_mine_start",
    "TME_miracle_trickshot",
    "TME_mr_brightside_start",
    "TME_mwahaha_start",
    "TME_nana_nana",
    "TME_never_gonna_give_start",
    "TME_ninja_style",
    "TME_no_cure_start",
    "TME_no_tears_start",
    "TME_nuthin_but_a_g_thang_start",
    "TME_old_school",
    "TME_onda_onda",
    "TME_orange_justice_start",
    "TME_outlaw_start",
    "TME_paddle_royale_start",
    "TME_party_hips",
    "TME_paws_claws",
    "TME_perfect_score",
    "TME_pick_it_up",
    "TME_pirouette_start",
    "TME_planetary_vibes",
    "TME_poki",
    "TME_popular_vibe",
    "TME_potted_groot",
    "TME_praise_the_sun_pose",
    "TME_prickly_pose_start",
    "TME_primo_moves",
    "TME_pull_up",
    "TME_pump_me_up_start",
    "TME_pump_up_the_jam",
    "TME_pumping_iron_start",
    "TME_rain_check_start",
    "TME_raise_the_roof",
    "TME_rambunctious",
    "TME_rat_dance_start",
    "TME_reanimated",
    "TME_rebellious_start",
    "TME_red_card",
    "TME_ride_the_pony_start",
    "TME_rocket_rodeo",
    "TME_rollie",
    "TME_rootin_tootin",
    "TME_royals_start",
    "TME_run_it_down",
    "TME_running_man",
    "TME_rushin_around",
    "TME_sad_trombone",
    "TME_savage",
    "TME_say_so",
    "TME_scenario",
    "TME_scout_regiment_salute_pose",
    "TME_sexy_saxophone_random_epic_sax",
    "TME_shimmy_wiggle_start",
    "TME_showstopper",
    "TME_side_hustle",
    "TME_signature_shuffle",
    "TME_skyward_start",
    "TME_slick",
    "TME_slide_stride",
    "TME_slim_shady_start",
    "TME_slitherin",
    "TME_smeeze_start",
    "TME_smitten_start",
    "TME_smooth_moves",
    "TME_smooth_operator_start",
    "TME_smug_dance",
    "TME_snake_summoner",
    "TME_soar_above_start",
    "TME_social_climber_start",
    "TME_socks_start",
    "TME_spiderman",
    "TME_spring_loaded_start",
    "TME_springy",
    "TME_sprinkler",
    "TME_squat_kick_start",
    "TME_squeak_step_start",
    "TME_stand_off_start",
    "TME_star_power",
    "TME_starlit_start",
    "TME_starting_prance_start",
    "TME_steady",
    "TME_step_it_up_start",
    "TME_still_into_you_start",
    "TME_stride",
    "TME_stuck",
    "TME_summoning_jutsu",
    "TME_sweet_shot",
    "TME_switchstep",
    "TME_swole_cat",
    "TME_symbol_of_peace_pose",
    "TME_t_pose_start",
    "TME_t_rex",
    "TME_that_one_thing_black_widow_do",
    "TME_the_dance_laroi",
    "TME_the_look",
    "TME_the_pollo_dance",
    "TME_the_quick_style",
    "TME_the_renegade",
    "TME_the_spark_start",
    "TME_tippy_tap",
    "TME_toosie_slide",
    "TME_toothless_dance",
    "TME_tootsee_start",
    "TME_touch_start",
    "TME_touching_the_sky_start",
    "TME_tra_la_la",
    "TME_travelers_layer_0_banjo",
    "TME_triumphant",
    "TME_true_heart",
    "TME_twerk_start",
    "TME_twist",
    "TME_u_cant_c_me",
    "TME_verve",
    "TME_vibrant_vibin",
    "TME_wakanda_forever",
    "TME_wake_up_start",
    "TME_wanna_see_me",
    "TME_we_are_venom",
    "TME_what_you_want_start",
    "TME_where_is_matt",
    "TME_whirlwind",
    "TME_wiggle",
    "TME_windmill_start",
    "TME_without_you_start",
    "TME_wolf_howl",
    "TME_work_it",
    "TME_work_it_out",
    "TME_yay",
    "TME_ymca",
    "TME_zany",
    "TME_zombified",
}

local emoteFallbackIconCache = nil
local emoteStandaloneIconCache = {}

local function cleanEmoteString(value, maxLen)
    if type(value) ~= "string" then
        return ""
    end
    local text = value:match("^%s*(.-)%s*$") or ""
    if maxLen and #text > maxLen then
        text = string.sub(text, 1, maxLen)
    end
    return text
end

local function copyIntList(list)
    local out = {}
    if type(list) == "table" then
        for i = 1, #list do
            out[i] = list[i]
        end
    end
    return out
end

function M.CurrentUnixTime(overrideSec)
    if type(overrideSec) == "number" and overrideSec == overrideSec then
        return math.floor(overrideSec)
    end
    if type(getTimestamp) == "function" then
        local ok, ts = pcall(getTimestamp)
        if ok and type(ts) == "number" and ts == ts then
            return math.floor(ts)
        end
    end
    if os and type(os.time) == "function" then
        local ok, ts = pcall(os.time)
        if ok and type(ts) == "number" and ts == ts then
            return math.floor(ts)
        end
    end
    return M.EMOTE_ROTATION_ANCHOR_UNIX
end

function M.CurrentRotationWeekIndex(nowSec)
    local ts = M.CurrentUnixTime(nowSec)
    return math.floor((ts - M.EMOTE_ROTATION_ANCHOR_UNIX) / M.EMOTE_ROTATION_WEEK_SECONDS)
end

function M.CurrentRotationGroup(nowSec)
    local weekIndex = M.CurrentRotationWeekIndex(nowSec)
    local n = M.EMOTE_ROTATION_GROUP_COUNT
    return ((weekIndex % n) + n) % n + 1
end

function M.NextRotationUnix(nowSec)
    local weekIndex = M.CurrentRotationWeekIndex(nowSec)
    return M.EMOTE_ROTATION_ANCHOR_UNIX + (weekIndex + 1) * M.EMOTE_ROTATION_WEEK_SECONDS
end

-- Pure arithmetic civil-date conversion in UTC+8 (timezone-independent, no os.date reliance).
function M.FormatBeijingTime(unixSec)
    local ts = math.floor(tonumber(unixSec) or M.EMOTE_ROTATION_ANCHOR_UNIX) + M.EMOTE_ROTATION_UTC_OFFSET
    local days = math.floor(ts / 86400)
    local rem = ts - days * 86400
    local hour = math.floor(rem / 3600)
    local minute = math.floor((rem - hour * 3600) / 60)

    local z = days + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp + (mp < 10 and 3 or -9)
    if m <= 2 then
        y = y + 1
    end
    return string.format("%04d-%02d-%02d %02d:%02d", y, m, d, hour, minute)
end

function M.CurrentRotationMeta(nowSec)
    local weekIndex = M.CurrentRotationWeekIndex(nowSec)
    local n = M.EMOTE_ROTATION_GROUP_COUNT
    local group = ((weekIndex % n) + n) % n + 1
    local nextUnix = M.EMOTE_ROTATION_ANCHOR_UNIX + (weekIndex + 1) * M.EMOTE_ROTATION_WEEK_SECONDS
    return {
        group = group,
        weekIndex = weekIndex,
        totalGroups = n,
        nextRotationUnix = nextUnix,
        nextRotationText = M.FormatBeijingTime(nextUnix),
    }
end

function M.AllPaidEmoteIds()
    return M.EMOTE_PAID_IDS
end

function M.IsEmoteProductId(value)
    local id = cleanEmoteString(value, 160)
    if #id <= #M.EMOTE_ID_PREFIX or string.sub(id, 1, #M.EMOTE_ID_PREFIX) ~= M.EMOTE_ID_PREFIX then
        return false
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.IsFreeEmote) == "function" and TooManyEmotes.IsFreeEmote(id) then
        return false
    end
    if M.EMOTE_DEFAULTS[id] ~= nil then
        return true
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.IsPaidEmoteId) == "function" then
        return TooManyEmotes.IsPaidEmoteId(id) == true
    end
    return false
end

function M.IsEmoteModuleLoaded()
    return TooManyEmotes ~= nil and type(TooManyEmotes.IsPaidEmoteId) == "function"
end

-- Runtime availability: strictly requires ServerGameplayExpansion (TooManyEmotes) to be loaded.
-- Static ID recognition (M.IsEmoteProductId) stays separate so saved overrides & receipts are preserved.
function M.IsEmoteAvailable(value)
    local id = cleanEmoteString(value, 160)
    if id == "" or not M.IsEmoteModuleLoaded() then
        return false
    end
    return TooManyEmotes.IsPaidEmoteId(id) == true
end

function M.GetPaidEmotes()
    if TooManyEmotes ~= nil and type(TooManyEmotes.GetPaidEmotes) == "function" then
        return TooManyEmotes.GetPaidEmotes() or {}
    end
    return {}
end

function M.GetEmoteDisplayName(emoteId)
    local id = cleanEmoteString(emoteId, 160)
    if id == "" then
        return ""
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.GetEmoteDisplayName) == "function" then
        return TooManyEmotes.GetEmoteDisplayName(id)
    end
    return id
end

function M.GetEmoteIcon(emoteId)
    if type(isServer) == "function" and isServer() then
        return nil
    end
    local id = cleanEmoteString(emoteId, 160)
    if id == "" then
        return nil
    end
    if TooManyEmotes ~= nil and type(TooManyEmotes.GetEmoteIcon) == "function" then
        return TooManyEmotes.GetEmoteIcon(id)
    end
    local cached = emoteStandaloneIconCache[id]
    if cached == false then
        if emoteFallbackIconCache == nil and type(getTexture) == "function" then
            emoteFallbackIconCache = getTexture(M.EMOTE_DEFAULT_ICON_PATH) or false
        end
        return emoteFallbackIconCache or nil
    end
    if cached ~= nil then
        return cached
    end
    local tex = type(getTexture) == "function" and getTexture(M.EMOTE_ICON_DIR .. id .. ".png") or nil
    emoteStandaloneIconCache[id] = tex or false
    if tex ~= nil then
        return tex
    end
    if emoteFallbackIconCache == nil and type(getTexture) == "function" then
        emoteFallbackIconCache = getTexture(M.EMOTE_DEFAULT_ICON_PATH) or false
    end
    return emoteFallbackIconCache or nil
end

function M.EmoteReceiptId(emoteId)
    local id = cleanEmoteString(emoteId, 160)
    if id == "" then
        return ""
    end
    return M.EMOTE_RECEIPT_PREFIX .. id
end

function M.ParseRotationGroups(value)
    local groups = {}
    local seen = {}
    if value == nil or value == "" then
        return groups, nil
    end
    if type(value) == "number" then
        local g = tonumber(value)
        if g == nil or g ~= math.floor(g) or g < 1 or g > M.EMOTE_ROTATION_GROUP_COUNT then
            return nil, "ManagedCatalogInvalidRotationGroups"
        end
        groups[1] = g
        return groups, nil
    end
    if type(value) == "table" then
        for i = 1, #value do
            local g = tonumber(value[i])
            if g == nil or g ~= math.floor(g) or g < 1 or g > M.EMOTE_ROTATION_GROUP_COUNT then
                return nil, "ManagedCatalogInvalidRotationGroups"
            end
            if not seen[g] then
                seen[g] = true
                groups[#groups + 1] = g
            end
        end
        table.sort(groups)
        return groups, nil
    end
    if type(value) == "string" then
        local trimmed = cleanEmoteString(value, 128)
        if trimmed == "" or string.lower(trimmed) == "none" then
            return groups, nil
        end
        for token in string.gmatch(trimmed, "[^,%s;|]+") do
            local g = tonumber(token)
            if g == nil or g ~= math.floor(g) or g < 1 or g > M.EMOTE_ROTATION_GROUP_COUNT then
                return nil, "ManagedCatalogInvalidRotationGroups"
            end
            if not seen[g] then
                seen[g] = true
                groups[#groups + 1] = g
            end
        end
        table.sort(groups)
        return groups, nil
    end
    return nil, "ManagedCatalogInvalidRotationGroups"
end

function M.FormatRotationGroups(groups)
    if type(groups) ~= "table" or #groups == 0 then
        return ""
    end
    local parts = {}
    for i = 1, #groups do
        parts[i] = tostring(groups[i])
    end
    return table.concat(parts, ",")
end

function M.HasRotationGroup(groups, groupNum)
    if type(groups) ~= "table" or type(groupNum) ~= "number" then
        return false
    end
    for i = 1, #groups do
        if groups[i] == groupNum then
            return true
        end
    end
    return false
end

function M.DefaultEmoteRecord(emoteId)
    local id = cleanEmoteString(emoteId, 160)
    local def = M.EMOTE_DEFAULTS[id]
    if type(def) ~= "table" then
        return nil
    end
    local groups = copyIntList(def.groups)
    return {
        fullType = id,
        emoteId = id,
        isEmote = true,
        category = M.EMOTE_CATEGORY,
        marketChannel = #groups > 0 and "mew" or nil,
        priceCurrency = "mew",
        basePrice = def.price,
        rotationGroups = groups,
        dailyStock = nil,
        recycleEnabled = false,
        recyclePrice = nil,
        alwaysAvailable = false,
        isDefault = true,
    }
end

function M.IsDefaultEmoteOverrideRedundant(emoteId, record)
    local def = M.EMOTE_DEFAULTS[cleanEmoteString(emoteId, 160)]
    if type(def) ~= "table" or type(record) ~= "table" then
        return false
    end
    if record.basePrice ~= def.price then
        return false
    end
    local groups = type(record.rotationGroups) == "table" and record.rotationGroups or {}
    if #groups ~= #def.groups then
        return false
    end
    for i = 1, #groups do
        if groups[i] ~= def.groups[i] then
            return false
        end
    end
    return true
end

function M.NormalizeEmoteRecord(emoteId, raw)
    local id = cleanEmoteString(emoteId, 160)
    if not M.IsEmoteProductId(id) then
        return nil, "ManagedCatalogInvalidItem"
    end
    raw = type(raw) == "table" and raw or {}
    if raw.recycleEnabled == true then
        return nil, "ManagedCatalogRecycleSaleConflict"
    end
    local rawChannel = cleanEmoteString(raw.marketChannel, 32)
    if rawChannel ~= "" and rawChannel ~= "none" and rawChannel ~= "mew" then
        return nil, "ManagedCatalogInvalidChannel"
    end
    local def = M.EMOTE_DEFAULTS[id]

    local groups = nil
    local grpErr = nil
    if raw.rotationGroups ~= nil then
        groups, grpErr = M.ParseRotationGroups(raw.rotationGroups)
        if grpErr ~= nil then
            return nil, grpErr
        end
    elseif rawChannel == "none" or rawChannel == "" then
        groups = {}
    elseif def ~= nil then
        groups = copyIntList(def.groups)
    else
        groups = {}
    end

    -- Single source of truth: rotationGroups non-empty => active on mew channel, empty => delisted.
    if rawChannel == "none" then
        groups = {}
    end
    local channel = #groups > 0 and "mew" or nil

    local basePrice = nil
    if raw.basePrice ~= nil and raw.basePrice ~= "" then
        basePrice = positiveInteger(raw.basePrice, priceMaximum())
        if basePrice == nil then
            return nil, "ManagedCatalogInvalidBasePrice"
        end
    elseif def ~= nil then
        basePrice = def.price
    end
    if channel == "mew" and basePrice == nil then
        return nil, "ManagedCatalogInvalidBasePrice"
    end

    return {
        fullType = id,
        emoteId = id,
        isEmote = true,
        category = M.EMOTE_CATEGORY,
        marketChannel = channel,
        priceCurrency = "mew",
        basePrice = basePrice,
        rotationGroups = groups,
        dailyStock = nil,
        recycleEnabled = false,
        recyclePrice = nil,
        alwaysAvailable = false,
    }, nil
end
