require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/state_sync"

if YeseMarketServer.FuelLoaded then
    return
end
YeseMarketServer.FuelLoaded = true

local P = (YeseMarket and YeseMarket.Protocol) or { S2C = {} }
local S2C = P.S2C or {}
local C = YeseMarketServer.Const
local MAX_FUEL_QUOTE_UNITS = 1000
-- 报价单的现实时间上限：只占用购买额度不扣钱，超时释放防止断线卡死额度
local FUEL_QUOTE_TTL_MS = 10 * 60 * 1000

-- 现款现付（2026-08-14 用户定案"不要预支付，加多少付多少"）：
-- FuelPumpPrepay 只报价不扣款——按"余额 − 未结算报价占用额"批准可购单位上限并记账
-- （fuelQuotes[token] = {units,cost,createdAt}），客户端据此截短加油计划，保证
-- 同一笔余额不会被多次排队加油重复批准；FuelPumpSettle 按客户端实测加入量扣款，
-- 且加入量钳制不超过该 token 的批准量。协议名沿用旧称，语义已变。

local function nowTimestampMs()
    if not getTimestampMs then
        return nil
    end
    local ok, value = pcall(getTimestampMs)
    value = tonumber(ok and value or nil)
    if not value or value <= 0 then
        return nil
    end
    return value
end

local function quoteToken(args)
    args = YeseMarketServer.CommandArgs(args)
    return YeseMarketServer.SafeTrimmedString(args.token, 64)
end

local function sendPrepayResult(player, payload)
    YeseMarketServer.SendToPlayer(player, S2C.FuelPrepayResult or "FuelPrepayResult", payload or {})
end

-- 清掉过期报价单，返回（未结算报价占用额合计, 是否有变化）
local function pruneFuelQuotes(data, now)
    local quotes = type(data and data.fuelQuotes) == "table" and data.fuelQuotes or nil
    if not quotes then
        return 0, false
    end
    local outstanding = 0
    local changed = false
    for token, row in pairs(quotes) do
        local createdAt = tonumber(row and row.createdAt) or 0
        if now and createdAt > 0 and (now - createdAt) < FUEL_QUOTE_TTL_MS then
            outstanding = outstanding + math.max(0, math.floor(tonumber(row and row.cost) or 0))
        else
            quotes[token] = nil
            changed = true
        end
    end
    return outstanding, changed
end

-- 旧版预付制的遗留挂账：现付制不再产生新挂账，发现的全部退还（离线玩家同样可退）
local function refundLegacyFuelPrepay(playerKey)
    playerKey = tostring(playerKey or "")
    if playerKey == "" then
        return
    end
    local data = YeseMarketServer.PlayerDataByKey(playerKey)
    local pending = type(data and data.fuelPrepay) == "table" and data.fuelPrepay or nil
    if not pending then
        return
    end
    local refund = 0
    local changed = false
    for token, row in pairs(pending) do
        refund = refund + math.max(0, math.floor(tonumber(row and row.cost) or 0))
        pending[token] = nil
        changed = true
    end
    if not changed then
        return
    end
    if refund > 0 then
        data.coins = YeseMarketServer.ClampCoins((data.coins or 0) + refund)
    end
    YeseMarketServer.Transmit(playerKey)
end

local function sweepPlayerFuelState()
    local now = nowTimestampMs()
    local prefix = tostring(C.PLAYER_KEY_PREFIX or "YeseMarketPlayer_")
    for key, bucket in pairs(YeseMarketServer.AuthoritativeBuckets or {}) do
        if type(key) == "string"
                and string.sub(key, 1, string.len(prefix)) == prefix
                and type(bucket) == "table" then
            if type(bucket.fuelPrepay) == "table" then
                refundLegacyFuelPrepay(key)
            end
            if now and type(bucket.fuelQuotes) == "table" then
                local _, changed = pruneFuelQuotes(YeseMarketServer.PlayerDataByKey(key), now)
                if changed then
                    YeseMarketServer.Transmit(key)
                end
            end
        end
    end
end

if Events and Events.EveryTenMinutes then
    Events.EveryTenMinutes.Add(sweepPlayerFuelState)
end

-- 按可用余额批准可购单位（availableBalance 已由调用方扣除未结算报价占用额）
local function approvedUnitsForBalance(availableBalance, requested)
    requested = YeseMarketServer.SafeNumber(requested, 0, 0, MAX_FUEL_QUOTE_UNITS)
    availableBalance = math.max(0, math.floor(tonumber(availableBalance) or 0))
    if requested <= 0 or availableBalance <= 0 then
        return 0, 0
    end

    local fullCost = YeseMarketServer.FuelCost(requested)
    if fullCost > 0 and availableBalance >= fullCost then
        return requested, fullCost
    end

    local price = tonumber(YeseMarketServer.FuelUnitPrice and YeseMarketServer.FuelUnitPrice()) or 0
    local approved = 0
    if price > 0 then
        approved = math.min(requested, availableBalance / price)
    else
        approved = requested
    end

    approved = math.max(0, approved)
    local cost = YeseMarketServer.FuelCost(approved)
    while approved > 0 and cost > availableBalance do
        approved = math.max(0, approved - 0.001)
        cost = YeseMarketServer.FuelCost(approved)
    end
    if approved <= 0 or cost <= 0 then
        return 0, 0
    end
    return approved, cost
end

function YeseMarketServer.FuelPumpPrepay(player, args)
    args = YeseMarketServer.CommandArgs(args)
    refundLegacyFuelPrepay(YeseMarketServer.PlayerKey(player))
    local token = quoteToken(args)
    local requestedUnits = YeseMarketServer.SafeNumber(args.units, 0, 0, MAX_FUEL_QUOTE_UNITS)
    local source = YeseMarketServer.SafeTrimmedString(args.source, 32)
    if source == "" then
        source = "pump"
    end
    if token == "" then
        return
    end

    if C.FUEL_CHARGING_ENABLED == false then
        sendPrepayResult(player, {
            token = token,
            ok = requestedUnits > 0,
            units = requestedUnits,
            cost = 0,
            source = source,
        })
        return
    end

    local data = YeseMarketServer.PlayerData(player)
    data.fuelQuotes = type(data.fuelQuotes) == "table" and data.fuelQuotes or {}
    local quotes = data.fuelQuotes
    local outstanding, pruned = pruneFuelQuotes(data, nowTimestampMs())

    local existing = quotes[token]
    if existing then
        if pruned then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        sendPrepayResult(player, {
            token = token,
            ok = true,
            units = existing.units,
            cost = existing.cost,
            source = existing.source,
        })
        return
    end

    local balance = math.max(0, math.floor(tonumber(data.coins) or 0))
    local units, cost = approvedUnitsForBalance(balance - outstanding, requestedUnits)
    if units <= 0 or cost <= 0 then
        if pruned then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        sendPrepayResult(player, {
            token = token,
            ok = false,
            units = 0,
            cost = 0,
            key = "FuelNoMoney",
            source = source,
        })
        YeseMarketServer.SendPlayerState(player)
        return
    end

    -- 记账占用额度（不扣款），结算时按 token 核销
    quotes[token] = {
        units = units,
        cost = cost,
        source = source,
        createdAt = nowTimestampMs(),
    }
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    sendPrepayResult(player, {
        token = token,
        ok = true,
        units = units,
        cost = cost,
        source = source,
    })
end

function YeseMarketServer.FuelPumpSettle(player, args)
    args = YeseMarketServer.CommandArgs(args)
    if C.FUEL_CHARGING_ENABLED == false then
        return
    end
    local token = quoteToken(args)
    local data = YeseMarketServer.PlayerData(player)
    local quotes = type(data.fuelQuotes) == "table" and data.fuelQuotes or nil
    local quote = quotes and token ~= "" and quotes[token] or nil
    if type(quote) ~= "table" then
        return
    end
    if quotes and token ~= "" then
        -- 核销报价单，结算幂等（重复结算命令不会重复扣款）
        quotes[token] = nil
    end

    -- usedUnits 是客户端实测上报的加入量；加油付费本身即可被改包整体绕过（审查已知），
    -- 这里以防呆为主：上限钳制 + 不超过该 token 的批准量 + 实际扣款以余额封顶
    local usedUnits = YeseMarketServer.SafeNumber(args.usedUnits, 0, 0, MAX_FUEL_QUOTE_UNITS)
    if quote then
        usedUnits = math.min(usedUnits, math.max(0, tonumber(quote.units) or 0))
    end
    if usedUnits <= 0 then
        if quote then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        return
    end
    local cost = YeseMarketServer.FuelCost(usedUnits)
    if cost <= 0 then
        if quote then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        return
    end
    local balance = math.max(0, math.floor(tonumber(data.coins) or 0))
    local charge = math.min(cost, balance)
    if charge <= 0 then
        if quote then
            YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
        end
        return
    end
    YeseMarketServer.AddCoins(player, -charge)
    if YeseMarketServer.RecordPlayerFlow then
        YeseMarketServer.RecordPlayerFlow(player, "out", "fuel", "YeseMarket.Fuel", usedUnits, charge, {
            labelKey = "FuelPaid",
            allowFractionalAmount = true,
        })
    end
    if usedUnits and usedUnits > 0 then
        pcall(function()
            local bridge = require "MewrenActivity/MAC_HandbookBridge"
            if bridge and type(bridge.emit) == "function" then
                bridge.emit("fuel", player, "VEHICLE_REFUELED", { method = "fuel_pump", units = usedUnits })
            end
        end)
    end
    YeseMarketServer.Reply(player, "FuelPaid", { charge }, { player = true })
end
