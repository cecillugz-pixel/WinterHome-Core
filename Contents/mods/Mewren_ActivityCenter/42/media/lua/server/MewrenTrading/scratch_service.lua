require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"

if YeseMarketServer.ScratchLoaded then
    return
end
YeseMarketServer.ScratchLoaded = true

local C = YeseMarketServer.Const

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

-- 结算凭证是"主背包里真实存在的一张未刮票"本身：服务端删除该票并
-- 自行开奖，一张票只能结算一次。绝不读取客户端可写的物品 modData
-- 标记（MP 下物品 modData 由客户端权威同步，可被任意伪造）。

local function rollScratchPrize()
    local prizeTable = type(C.SCRATCH_PRIZE_TABLE) == "table" and C.SCRATCH_PRIZE_TABLE or {}
    local totalWeight = 0
    for _, row in ipairs(prizeTable) do
        totalWeight = totalWeight + math.max(0, math.floor(tonumber(row and row.weight) or 0))
    end

    local rollMax = math.max(1, math.floor(tonumber(C.SCRATCH_PRIZE_ROLL_MAX) or totalWeight or 1000))
    if totalWeight <= 0 then
        return 0
    end
    if rollMax < totalWeight then
        rollMax = totalWeight
    end

    local roll = randomInt(1, rollMax)
    local cursor = 0
    for _, row in ipairs(prizeTable) do
        cursor = cursor + math.max(0, math.floor(tonumber(row and row.weight) or 0))
        if roll <= cursor then
            return math.max(0, math.floor(tonumber(row and row.amount) or 0))
        end
    end
    return 0
end

local function markDirty(player)
    if YeseMarketServer.MarkInventoryDirty then
        YeseMarketServer.MarkInventoryDirty(player)
    end
end

local function replyFailure(player)
    markDirty(player)
    YeseMarketServer.Reply(player, "ScratchTicketFailed", nil, { player = true })
end

-- 中奖票兑付即删除，"一张票兑一次"由删除保证，无需额外的已兑付标记。
-- 装备（手持）中的票跳过不算数：装备物品删除后仍可能残留在手上导致结算状态不一致
local function findScratchWinner(player)
    local items = YeseMarketServer.FindMainInventoryItems(player, C.SCRATCH_WINNER_TYPE)
    for _, item in ipairs(items or {}) do
        if not YeseMarketServer.IsEquippedItem(player, item) then
            return item
        end
    end
    return nil
end

local function findSettleableScratchTicket(player)
    local items = YeseMarketServer.FindMainInventoryItems(player, C.SCRATCH_TICKET_TYPE)
    for _, item in ipairs(items or {}) do
        if not YeseMarketServer.IsEquippedItem(player, item) then
            return item
        end
    end
    return nil
end

function YeseMarketServer.SettleScratchTicket(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local ticket = findSettleableScratchTicket(player)
    if not ticket then
        if args.auto ~= true then
            YeseMarketServer.Reply(player, "ScratchTicketNoTicket", nil, { player = true })
        end
        return
    end

    if not YeseMarketServer.RemoveInventoryItem(player, ticket, true) then
        replyFailure(player)
        return
    end

    local amount = rollScratchPrize()
    if amount > 0 then
        YeseMarketServer.AddCoins(player, amount)
        if YeseMarketServer.RecordPlayerFlow then
            YeseMarketServer.RecordPlayerFlow(player, "in", "scratch_ticket", C.SCRATCH_TICKET_TYPE, 1, amount, { labelKey = "ScratchTicketPrize" })
        end
        markDirty(player)
        YeseMarketServer.Reply(player, "ScratchTicketWon", { tostring(amount) }, { player = true })
        return
    end

    local loser = YeseMarketServer.AddInventoryItem(player, C.SCRATCH_LOSER_TYPE)
    if not loser then
        YeseMarketServer.AddInventoryItem(player, C.SCRATCH_TICKET_TYPE)
        replyFailure(player)
        return
    end

    markDirty(player)
    YeseMarketServer.Reply(player, "ScratchTicketLost", nil, { player = true })
end

function YeseMarketServer.RedeemScratchWinner(player)
    local winner = findScratchWinner(player)
    if not winner then
        YeseMarketServer.Reply(player, "ScratchWinnerNoTicket", nil, { player = true })
        return
    end

    if not YeseMarketServer.RemoveInventoryItem(player, winner, true) then
        replyFailure(player)
        return
    end

    local amount = math.max(1, math.floor(tonumber(C.SCRATCH_WINNER_REDEEM_VALUE) or 5))
    YeseMarketServer.AddCoins(player, amount)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "in", "scratch_winner", C.SCRATCH_WINNER_TYPE, 1, amount, { labelKey = "ScratchWinnerRedeem" })
    end
    markDirty(player)
    YeseMarketServer.Reply(player, "ScratchWinnerRedeemed", { tostring(amount) }, { player = true })
end

function YeseMarketServer.RecycleScratchLosers(player)
    local needed = math.max(1, math.floor(tonumber(C.SCRATCH_LOSER_RECYCLE_COUNT) or 10))
    local items = YeseMarketServer.FindMainInventoryItems(player, C.SCRATCH_LOSER_TYPE, needed)
    if not items or #items < needed then
        YeseMarketServer.Reply(player, "ScratchLoserNotEnough", { tostring(needed) }, { player = true })
        return
    end

    local removed = 0
    for index = 1, needed do
        if YeseMarketServer.RemoveInventoryItem(player, items[index], true) then
            removed = removed + 1
        else
            for _ = 1, removed do
                YeseMarketServer.AddInventoryItem(player, C.SCRATCH_LOSER_TYPE)
            end
            replyFailure(player)
            return
        end
    end

    local amount = math.max(1, math.floor(tonumber(C.SCRATCH_LOSER_RECYCLE_VALUE) or 1))
    YeseMarketServer.AddCoins(player, amount)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "in", "scratch_loser_recycle", C.SCRATCH_LOSER_TYPE, needed, amount, { labelKey = "ScratchLoserRecycle" })
    end
    markDirty(player)
    YeseMarketServer.Reply(player, "ScratchLoserRecycled", { tostring(needed), tostring(amount) }, { player = true })
end
