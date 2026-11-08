require "MewrenTrading/settings"
require "MewrenTrading/client_api"

if YeseMarket.ExtraLifeLoaded then
    return
end
YeseMarket.ExtraLifeLoaded = true

local C = YeseMarket.Const
YeseMarket.ExtraLifeState = YeseMarket.ExtraLifeState or {
    processing = false,
    lastTriggerMs = 0,
    nonce = 0,
}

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

local function isDead(player)
    if not player or not player.isDead then
        return false
    end
    local ok, value = pcall(function()
        return player:isDead()
    end)
    return ok and value == true
end

local function playerIndexOf(player)
    local playerNum = 0
    if player and player.getPlayerNum then
        local ok, value = pcall(function()
            return player:getPlayerNum()
        end)
        playerNum = math.floor(tonumber(ok and value or nil) or 0)
    end
    return playerNum
end

local function hasPostDeathUI(player)
    if not player or not ISPostDeathUI or not ISPostDeathUI.instance then
        return false
    end
    return ISPostDeathUI.instance[playerIndexOf(player)] ~= nil
end

local function isLocalPlayer(player)
    if not player or not getSpecificPlayer then
        return false
    end
    for i = 0, 3 do
        if getSpecificPlayer(i) == player then
            return true
        end
    end
    return false
end

local function nowMs()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        value = tonumber(ok and value or nil)
        if value then
            return value
        end
    end
    if getTimestamp then
        local ok, value = pcall(getTimestamp)
        value = tonumber(ok and value or nil)
        if value then
            return math.floor(value * 1000)
        end
    end
    return 0
end

local function triggerExtraLife(player)
    local state = YeseMarket.ExtraLifeState
    if isDead(player) or hasPostDeathUI(player) then
        state.processing = false
        return
    end
    if state.processing then
        return
    end

    local ms = nowMs()
    if state.lastTriggerMs and ms > 0 and ms - state.lastTriggerMs < 1500 then
        return
    end
    -- 服务端拒绝（如次数已耗尽但本地缓存未同步）后背对一段时间，
    -- 避免低血量期间每 1.5s 重发注定失败的命令。
    local cooldownUntil = math.floor(tonumber(state.cooldownUntilMs) or 0)
    if ms > 0 and cooldownUntil > 0 and ms < cooldownUntil then
        return
    end

    state.processing = true
    state.lastTriggerMs = ms
    state.nonce = math.floor(tonumber(state.nonce) or 0) + 1

    YeseMarket.SendMarketCommand("ConsumeExtraLife", {
        source = "lowhealth",
        nonce = "lowhealth-" .. tostring(ms) .. "-" .. tostring(state.nonce),
    })

    state.processing = false
end

function YeseMarket.NoteExtraLifeRejected()
    local state = YeseMarket.ExtraLifeState
    local ms = nowMs()
    if ms > 0 then
        state.cooldownUntilMs = ms + 30000
    end
end

local function hasCharges(player)
    local pdata = YeseMarket.PlayerData(player)
    return clampCharges(pdata and pdata.extraLifeCharges) > 0
end

-- 高处坠落单帧致死时，低血量触发来不及介入（伤害一次结算完玩家已死亡）。
-- 这里在坠落过程中把下落速度钳制到无伤阈值以下，落地后由服务端消耗次数。
-- 致命判定直接问引擎：getFallSpeedSeverity() 与伤害结算共用 FallingConstants，
-- 只有 Lethal 级（约 3.5m+）才介入，普通跌落不消耗次数。
local function isLethalFallSeverity(severity)
    if severity == nil then
        return false
    end
    if FallSeverity and FallSeverity.Lethal then
        return severity == FallSeverity.Lethal
    end
    return tostring(severity) == "Lethal"
end

local function protectFall(player)
    local state = YeseMarket.ExtraLifeState
    local okFalling, falling = pcall(function()
        return player:isbFalling()
    end)
    if not (okFalling and falling == true) then
        state.fallProtected = false
        return
    end
    if not state.fallProtected then
        local okSeverity, severity = pcall(function()
            return player:getFallSpeedSeverity()
        end)
        if not okSeverity or not isLethalFallSeverity(severity) then
            return
        end
        state.fallProtected = true
    end
    -- 已判定致命的本次坠落持续钳速，防止速度重新爬升后漏出伤害
    pcall(function()
        player:setLastFallSpeed(tonumber(C.EXTRA_LIFE_FALL_SAFE_SPEED) or 2.0)
    end)
end

local function onPlayerUpdate(player)
    if not isLocalPlayer(player) or isDead(player) or hasPostDeathUI(player) then
        return
    end
    if not hasCharges(player) then
        return
    end
    protectFall(player)
    if bodyHealth(player) <= (tonumber(C.EXTRA_LIFE_HEALTH_THRESHOLD) or 5) then
        triggerExtraLife(player)
    end
end

function YeseMarket.HandleExtraLifePlayerState(player, pdata, previousCharges, newCharges)
    if not pdata then
        return
    end
    pdata.extraLifeCharges = clampCharges(newCharges)
end

if Events.OnPlayerUpdate then
    Events.OnPlayerUpdate.Add(onPlayerUpdate)
end
