-- WinterHome Survivor Handbook V3.2 objective evaluator (zero polling, server-authoritative).
-- Uses real MAC_Conditions.native(c, player) signature for safehouse, faction, casino card, and area checks.
local Core = require "MewrenActivity/Mainline/MML_Core"

MML_Objectives = MML_Objectives or {}
local O = MML_Objectives

function O.target(def)
    local obj = def and def.objective
    return (obj and tonumber(obj.target)) or 1
end

function O.isStateObjective(def)
    local obj = def and def.objective
    return obj ~= nil and obj.type == "STATE"
end

function O.isTurnIn(def)
    local obj = def and def.objective
    return obj ~= nil and obj.type == "TURN_IN_ITEM"
end

function O.isStart(def)
    local obj = def and def.objective
    return obj ~= nil and obj.type == "MAINLINE_START"
end

-- Check if a single server-pushed business event advances this task definition.
function O.matchEvent(def, event)
    if not def or not def.available or not event or event.committed == false then return 0 end
    local obj = def.objective
    if not obj then return 0 end

    if obj.type == "EVENT" or obj.type == "STATE" then
        if type(obj.events) ~= "table" or not Core.inList(obj.events, event.type) then
            return 0
        end
        if obj.filter and not Core.matchFilter(obj.filter, event.data) then
            return 0
        end
        if obj.sumField then
            local v = tonumber(event.data and event.data[obj.sumField]) or tonumber(event.amount) or 0
            return v > 0 and math.floor(v) or 0
        end
        local amt = tonumber(event.amount) or 1
        return amt > 0 and math.floor(amt) or 1
    end
    return 0
end

-- Check if a confirmed server kill advances this task definition.
-- isFirearm MUST come from the actual lethal weapon (never current primary hand after swap).
function O.matchKill(def, isFirearm)
    if not def or not def.available then return 0 end
    local obj = def.objective
    if not obj then return 0 end
    if obj.type == "KILL_ZOMBIE" then return 1 end
    if obj.type == "KILL_ZOMBIE_FIREARM" then
        return isFirearm == true and 1 or 0
    end
    return 0
end

-- One-shot bounded state verification using real MAC_Conditions.native(c, player).
function O.checkState(def, player, conditions)
    if not def or not def.available or not player then return false end
    local obj = def.objective
    if not obj or obj.type ~= "STATE" then return false end
    local cond = obj.condition

    if cond == "EQUIPPED_FIREARM" then
        local ok, result = pcall(function()
            local item = player.getPrimaryHandItem and player:getPrimaryHandItem() or nil
            if not item then return false end
            if item.isRanged and item:isRanged() then return true end
            if item.getSubCategory and item:getSubCategory() == "Firearm" then return true end
            return false
        end)
        return ok and result == true
    end

    if not conditions or type(conditions.native) ~= "function" then return false end

    local spec
    if cond == "IN_AREA" and type(obj.area) == "table" then
        spec = {
            type = "IN_AREA",
            x1 = obj.area.x1,
            y1 = obj.area.y1,
            x2 = obj.area.x2,
            y2 = obj.area.y2,
            z  = obj.area.z,
        }
    else
        spec = { type = cond }
    end

    local ok, current, target = pcall(conditions.native, spec, player)
    if not ok or type(current) ~= "number" or type(target) ~= "number" then
        return false
    end
    return current >= target and target > 0
end

return O
