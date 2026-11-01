require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/managed_catalog"

if YeseMarketServer.MysteryBoxLoaded then
    return
end
YeseMarketServer.MysteryBoxLoaded = true

local C = YeseMarketServer.Const
local M = YeseMarket.ManagedCatalog
local S2C = ((YeseMarket and YeseMarket.Protocol) and YeseMarket.Protocol.S2C) or {}

local function randomInt(minValue, maxValue)
    minValue = math.floor(tonumber(minValue) or 0)
    maxValue = math.floor(tonumber(maxValue) or minValue)
    if maxValue < minValue then
        maxValue = minValue
    end
    if ZombRand then
        return minValue + ZombRand(maxValue - minValue + 1)
    end
    return minValue + math.floor(math.random() * (maxValue - minValue + 1))
end

local function markDirty(player)
    if YeseMarketServer.MarkInventoryDirty then
        YeseMarketServer.MarkInventoryDirty(player)
    end
end

-- 奖池 = 商品管理的全部可用条目（managed_catalog 加载时构建的共享缓存），
-- 但剔除制作（配方产出）、搜寻（可采集）、战利品刷新全否的物品——与玩家交易
-- 求购候选同一判定 IsBuyOrderCandidateFullType，其配方产出集自带缓存。
-- 所有条目等概率，与售价无关。首次过滤后缓存复用。
local cachedPool = nil
local function parseMysteryBoxBlacklist()
    local blacklist = {}
    local configured = tostring(C.MYSTERY_BOX_BLACKLIST or "")
    for rawFullType in string.gmatch(configured, "[^,]+") do
        local fullType = string.match(rawFullType, "^%s*(.-)%s*$")
        if fullType ~= nil and fullType ~= "" then
            blacklist[fullType] = true
        end
    end
    return blacklist
end

local function mysteryBoxPool()
    if cachedPool ~= nil then
        return cachedPool
    end
    local eligible = M.EligibleFullTypes()
    local blacklist = parseMysteryBoxBlacklist()
    local pool = {}
    if YeseMarket.IsBuyOrderCandidateFullType then
        for _, fullType in ipairs(eligible) do
            if blacklist[fullType] == true then
                -- 黑名单按完整物品类型精确匹配，不进入本次运行期的盲盒奖池。
            elseif YeseMarket.IsBuyOrderCandidateFullType(fullType) then
                table.insert(pool, fullType)
            end
        end
    else
        pool = eligible
    end
    if #pool > 0 then
        cachedPool = pool
    end
    return pool
end

-- 轮盘诱饵：从奖池随机采样若干 fullType（可重复），仅供客户端揭示动画使用，
-- 与真实发放结果无关；奖池异常时有什么给什么（客户端对空诱饵也有兜底）。
local function mysteryBoxDecoys(pool, sampleCount)
    local decoys = {}
    if type(pool) ~= "table" or #pool <= 0 then
        return decoys
    end
    sampleCount = math.max(1, math.floor(tonumber(sampleCount) or 24))
    for _ = 1, sampleCount do
        table.insert(decoys, pool[randomInt(1, #pool)])
    end
    return decoys
end

function YeseMarketServer.OpenMysteryBox(player, args)
    args = YeseMarketServer.CommandArgs(args)
    -- 沙盒开关：关闭时拒绝开盒（客户端按钮同步隐藏，这里是权威校验）
    if C.MYSTERY_BOX_ENABLED ~= true then
        YeseMarketServer.Reply(player, "MysteryBoxDisabled")
        return
    end

    local price = math.max(1, math.floor(tonumber(C.MYSTERY_BOX_PRICE) or 100))
    local count = math.max(1, math.min(100, math.floor(tonumber(C.MYSTERY_BOX_COUNT) or 5)))

    local pool = mysteryBoxPool()
    if #pool <= 0 then
        YeseMarketServer.Reply(player, "MysteryBoxEmptyPool", nil, { player = true })
        return
    end

    if not YeseMarketServer.Pay(player, price) then
        YeseMarketServer.Reply(player, "NoMoney")
        return
    end

    -- 每次开盒抽取 count 件（沙盒可调），逐件独立等概率抽取。
    -- 发放循环包 pcall：中途抛错与发放失败走同一条回滚路径，不允许吞钱或半发货
    local addedItems = {}
    local addedFullTypes = {}
    local grantFailed = false
    local grantOk, grantErr = pcall(function()
        for _ = 1, count do
            local fullType = pool[randomInt(1, #pool)]
            local item = fullType and YeseMarketServer.AddInventoryItem(player, fullType) or nil
            if not item then
                grantFailed = true
                return
            end
            table.insert(addedItems, item)
            table.insert(addedFullTypes, fullType)
        end
    end)
    if not grantOk or grantFailed then
        if not grantOk then
            print("[YeseMarket] MysteryBox grant error: " .. tostring(grantErr))
        end
        -- 发放失败/异常：回收本次已发物品并全额退款，不允许吞钱
        for _, addedItem in ipairs(addedItems) do
            YeseMarketServer.RemoveInventoryItem(player, addedItem, true)
        end
        YeseMarketServer.AddCoins(player, price)
        markDirty(player)
        YeseMarketServer.Reply(player, "MysteryBoxFailed", nil, { player = true })
        return
    end

    if YeseMarketServer.RecordPlayerFlow then
        local flowItem = count == 1 and addedFullTypes[1] or ""
        YeseMarketServer.RecordPlayerFlow(player, "out", "mystery_box", flowItem, count, price, { labelKey = "MysteryBoxFlow" })
    end
    markDirty(player)
    -- 成功路径不再走 Message 回执，改为轮盘揭示结果包；玩家状态同步保留
    -- 原 Reply(..., { player = true }) 的效果（state_sync.lua:732-734 的 SendPlayerState）
    YeseMarketServer.SendToPlayer(player, S2C.MysteryBoxRollResult or "MysteryBoxRollResult", {
        results = addedFullTypes,
        decoys = mysteryBoxDecoys(pool, 24),
        count = count,
        price = price,
    })
    YeseMarketServer.SendPlayerState(player)
end
