-- The client has its own extra_life.lua monitor and sends intent to the server.
if isClient and isClient() then return end

require "MewrenTrading/server_settings"
require "MewrenTrading/server_runtime"
require "MewrenTrading/economy_service"
require "MewrenTrading/catalog_service"
require "MewrenTrading/state_sync"
require "MewrenTrading/health_restore"

if YeseMarketServer.ExtraLifeLoaded then
    return
end
YeseMarketServer.ExtraLifeLoaded = true

local C = YeseMarketServer.Const
YeseMarketServer.ExtraLifeMonitorTick = YeseMarketServer.ExtraLifeMonitorTick or 0
YeseMarketServer.ExtraLifeTransient = YeseMarketServer.ExtraLifeTransient or {}
local EXTRA_LIFE_MONITOR_INTERVAL = 5

local function clampCharges(value)
    return math.max(0, math.min(C.EXTRA_LIFE_MAX or 5, math.floor(tonumber(value) or 0)))
end

local function bodyHealth(player)
    if not player or not player.getBodyDamage then
        return 100
    end
    local ok, body = pcall(function()
        return player:getBodyDamage()
    end)
    if not ok or not body then
        return 100
    end

    if body.getHealth then
        local okHealth, value = pcall(function()
            return body:getHealth()
        end)
        value = tonumber(okHealth and value or nil)
        if value then
            return value
        end
    end

    if body.getOverallBodyHealth then
        local okHealth, value = pcall(function()
            return body:getOverallBodyHealth()
        end)
        value = tonumber(okHealth and value or nil)
        if value then
            return value
        end
    end

    return 100
end

local function canTriggerExtraLife(player)
    return bodyHealth(player) <= (tonumber(C.EXTRA_LIFE_HEALTH_THRESHOLD) or 5)
end

local function transientState(player)
    local key = YeseMarketServer.PlayerKey(player)
    local state = YeseMarketServer.ExtraLifeTransient[key]
    if not state then
        state = {}
        YeseMarketServer.ExtraLifeTransient[key] = state
    end
    return state
end

local function restorePlayer(player)
    if YeseMarket and YeseMarket.RestorePlayerHealth then
        YeseMarket.RestorePlayerHealth(player, { syncBodyParts = true })
    end
end

local function playerIsDead(player)
    if not player or not player.isDead then
        return false
    end
    local ok, dead = pcall(function()
        return player:isDead()
    end)
    return ok and dead == true
end

local function tryConsumeExtraLife(player, nonce)
    if not player or playerIsDead(player) or not canTriggerExtraLife(player) then
        return false
    end

    local data = YeseMarketServer.PlayerData(player)
    data.extraLifeCharges = clampCharges(data.extraLifeCharges)
    if data.extraLifeCharges <= 0 then
        return false
    end

    local state = transientState(player)
    local tick = math.floor(tonumber(YeseMarketServer.ExtraLifeMonitorTick) or 0)
    if state.guardUntilTick and state.guardUntilTick > tick then
        return false
    end
    if state.processing then
        return false
    end

    nonce = tostring(nonce or "")
    if nonce ~= "" and data.extraLifeLastNonce and data.extraLifeLastNonce == nonce then
        YeseMarketServer.SendPlayerState(player)
        return false
    end

    state.processing = true
    local okRestore, restoreErr = pcall(function()
        restorePlayer(player)
    end)
    if not okRestore then
        state.processing = false
        state.guardUntilTick = tick + 30
        print("[YeseMarket][ExtraLife] restore failed: " .. tostring(restoreErr))
        YeseMarketServer.SendPlayerState(player)
        return false
    end

    data.extraLifeCharges = clampCharges(data.extraLifeCharges - 1)
    if nonce ~= "" then
        data.extraLifeLastNonce = nonce
    end
    state.guardUntilTick = tick + 90
    state.processing = false
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    print(string.format("[YeseMarket][ExtraLife] consumed player=%s remaining=%d",
        tostring(YeseMarketServer.PlayerName(player)), data.extraLifeCharges))

    YeseMarketServer.Reply(player, "ExtraLifeTriggered", { data.extraLifeCharges, C.EXTRA_LIFE_MAX or 5 }, { player = true })
    return true
end


function YeseMarketServer.ConsumeExtraLife(player, args)
    args = YeseMarketServer.CommandArgs(args)
    local data = YeseMarketServer.PlayerData(player)
    if clampCharges(data.extraLifeCharges) <= 0 then
        YeseMarketServer.Reply(player, "ExtraLifeEmpty", nil, { player = true })
        return
    end
    local nonce = YeseMarketServer.SafeTrimmedString(args.nonce, 64)
    if not tryConsumeExtraLife(player, nonce) then
        YeseMarketServer.SendPlayerState(player)
    end
end

local function monitorPlayer(player)
    if not player or playerIsDead(player) then
        return
    end

    local data = YeseMarketServer.PlayerData(player)
    if clampCharges(data.extraLifeCharges) <= 0 then
        return
    end

    if bodyHealth(player) <= (tonumber(C.EXTRA_LIFE_HEALTH_THRESHOLD) or 5) then
        tryConsumeExtraLife(player, "")
    end
end

-- 坠落保护：致命坠落一帧结算完，5 tick 的低血量监视来不及介入。
-- 引擎 getFallSpeedSeverity() 判定为 Lethal 级（约 3.5m+）才介入，
-- 之后本次坠落每 tick 持续钳速到无伤阈值以下，落地后消耗一次次数。
local function isLethalFallSeverity(severity)
    if severity == nil then
        return false
    end
    if FallSeverity and FallSeverity.Lethal then
        return severity == FallSeverity.Lethal
    end
    return tostring(severity) == "Lethal"
end

local function consumeFallProtection(player)
    if playerIsDead(player) then
        return
    end
    local data = YeseMarketServer.PlayerData(player)
    data.extraLifeCharges = clampCharges(data.extraLifeCharges)
    if data.extraLifeCharges <= 0 then
        return
    end

    local state = transientState(player)
    local tick = math.floor(tonumber(YeseMarketServer.ExtraLifeMonitorTick) or 0)
    local okRestore, restoreErr = pcall(function()
        restorePlayer(player)
    end)
    if not okRestore then
        state.guardUntilTick = tick + 30
        print("[YeseMarket][ExtraLife] fall restore failed: " .. tostring(restoreErr))
        YeseMarketServer.SendPlayerState(player)
        return
    end

    data.extraLifeCharges = clampCharges(data.extraLifeCharges - 1)
    state.guardUntilTick = tick + 90
    YeseMarketServer.Transmit(YeseMarketServer.PlayerKey(player))
    print(string.format("[YeseMarket][ExtraLife] fall protected player=%s remaining=%d",
        tostring(YeseMarketServer.PlayerName(player)), data.extraLifeCharges))
    YeseMarketServer.Reply(player, "ExtraLifeFallProtected", { data.extraLifeCharges, C.EXTRA_LIFE_MAX or 5 }, { player = true })
end

local function protectFall(player)
    if not player or playerIsDead(player) then
        return
    end

    local okFalling, falling = pcall(function()
        return player:isbFalling()
    end)
    falling = okFalling and falling == true

    if falling then
        local data = YeseMarketServer.PlayerData(player)
        if clampCharges(data.extraLifeCharges) <= 0 then
            return
        end
        local state = transientState(player)
        if not state.fallProtected then
            local okSeverity, severity = pcall(function()
                return player:getFallSpeedSeverity()
            end)
            if not okSeverity or not isLethalFallSeverity(severity) then
                return
            end
        end
        -- 已判定致命的本次坠落持续钳速，防止速度重新爬升后漏出伤害
        pcall(function()
            player:setLastFallSpeed(tonumber(C.EXTRA_LIFE_FALL_SAFE_SPEED) or 2.0)
        end)
        state.fallProtected = true
        return
    end

    -- 已落地（或不再处于坠落状态）：若本次坠落被钳制过则消耗一次次数。
    local key = YeseMarketServer.PlayerKey(player)
    local state = YeseMarketServer.ExtraLifeTransient[key]
    if not state or not state.fallProtected then
        return
    end
    state.fallProtected = false
    consumeFallProtection(player)
end

local function onTick()
    YeseMarketServer.ExtraLifeMonitorTick = math.floor(tonumber(YeseMarketServer.ExtraLifeMonitorTick) or 0) + 1
    if not getOnlinePlayers then
        return
    end

    local players = getOnlinePlayers()
    if not players then
        return
    end

    local tick = math.floor(tonumber(YeseMarketServer.ExtraLifeMonitorTick) or 0)
    local monitorDue = (tick % EXTRA_LIFE_MONITOR_INTERVAL) == 0

    for i = 0, players:size() - 1 do
        local player = players:get(i)
        if player then
            local okFall, fallErr = pcall(function()
                protectFall(player)
            end)
            if not okFall then
                local state = transientState(player)
                if not state.lastFallErrorTick or tick - state.lastFallErrorTick >= 60 then
                    state.lastFallErrorTick = tick
                    print("[YeseMarket][ExtraLife] fall protect failed: " .. tostring(fallErr))
                end
            end
            if monitorDue then
                local ok, err = pcall(function()
                    monitorPlayer(player)
                end)
                if not ok then
                    local state = transientState(player)
                    if not state.lastMonitorErrorTick or tick - state.lastMonitorErrorTick >= 60 then
                        state.lastMonitorErrorTick = tick
                        print("[YeseMarket][ExtraLife] monitor failed: " .. tostring(err))
                    end
                end
            end
        end
    end
end

if Events.OnTick then
    Events.OnTick.Add(onTick)
end
