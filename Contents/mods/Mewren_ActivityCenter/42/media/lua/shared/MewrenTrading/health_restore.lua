require "MewrenTrading/settings"

YeseMarket = YeseMarket or {}
if YeseMarket.HealthRestoreLoaded then
    return
end
YeseMarket.HealthRestoreLoaded = true

local call0 = YeseMarket.TryCall
local call1 = YeseMarket.TryCall

local function clearBodyInfection(body)
    if not body then
        return
    end
    call1(body, "SetInfected", false)
    call1(body, "setInfected", false)
    call1(body, "SetFakeInfected", false)
    call1(body, "setIsFakeInfected", false)
    call1(body, "setFakeInfected", false)
    call1(body, "setInfectionTime", -1.0)
    call1(body, "setInfectionMortalityDuration", -1.0)
    call1(body, "setInfectionLevel", 0)
end

local function clearBodyPartInfection(part)
    if not part then
        return
    end
    call1(part, "SetBitten", false)
    call1(part, "setBitten", false)
    call1(part, "SetInfected", false)
    call1(part, "setInfected", false)
    call1(part, "SetFakeInfected", false)
    call1(part, "setFakeInfected", false)
    call1(part, "setIsFakeInfected", false)
    call1(part, "setInfectedWound", false)
    call1(part, "setWoundInfectionLevel", 0)
end

local function clearStiffness(player, part)
    if not player or not part or not part.getStiffness or not part.setStiffness then
        return
    end

    local stiffness = 0
    local ok, value = pcall(function()
        return part:getStiffness()
    end)
    if ok then
        stiffness = tonumber(value) or 0
    end
    if stiffness <= 0 then
        return
    end

    call1(part, "setStiffness", 0)
    if player.getFitness and BodyPartType and BodyPartType.ToString and part.getType then
        pcall(function()
            player:getFitness():removeStiffnessValue(BodyPartType.ToString(part:getType()))
        end)
    end
end

local function syncRestoredBodyPart(part)
    if syncBodyPart and part then
        pcall(function()
            syncBodyPart(part, 0xFFFFFFFFFFF)
        end)
    end
end

local function restoreBodyParts(player, body, options)
    if not body or not body.getBodyParts then
        return
    end

    local ok, bodyParts = pcall(function()
        return body:getBodyParts()
    end)
    if not ok or not bodyParts then
        return
    end

    local shouldSync = true
    if options and options.syncBodyParts == false then
        shouldSync = false
    end

    for i = 0, bodyParts:size() - 1 do
        local part = bodyParts:get(i)
        if part then
            call0(part, "RestoreToFullHealth")
            clearBodyPartInfection(part)
            clearStiffness(player, part)
            if shouldSync then
                syncRestoredBodyPart(part)
            end
        end
    end
end

function YeseMarket.RestorePlayerHealth(player, options)
    if not player or not player.getBodyDamage then
        return false
    end

    local ok, body = pcall(function()
        return player:getBodyDamage()
    end)
    if not ok or not body then
        return false
    end

    call1(player, "setHealth", 1.0)
    call0(body, "RestoreToFullHealth")
    call1(body, "setHealth", 100)
    call1(body, "setOverallBodyHealth", 100)
    clearBodyInfection(body)
    restoreBodyParts(player, body, options)
    return true
end
