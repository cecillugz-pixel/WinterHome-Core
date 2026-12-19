-- WinterHome Core: shared task/activity/journal condition evaluator and event-hook registry.
-- Provides a single condition library reused by Survivor Handbook, Activities, and mini-games.
WH_Conditions = WH_Conditions or {}
local C = WH_Conditions

local evaluators = {}
local hooks = {}

function C.registerEvaluator(kind, fn)
    if type(kind) ~= "string" or kind == "" or type(fn) ~= "function" then return false end
    evaluators[kind] = fn
    return true
end

function C.evaluate(kind, ctx, spec)
    local fn = evaluators[kind]
    if not fn then return false, 0, 1, "unknown_condition" end
    local ok, met, current, target = pcall(fn, ctx or {}, spec or {})
    if not ok then return false, 0, 1, tostring(met) end
    return met == true, tonumber(current) or 0, tonumber(target) or 1, nil
end

function C.registerHook(eventName, id, fn)
    if type(eventName) ~= "string" or eventName == "" or type(id) ~= "string" or type(fn) ~= "function" then
        return false
    end
    hooks[eventName] = hooks[eventName] or {}
    hooks[eventName][id] = fn
    return true
end

function C.unregisterHook(eventName, id)
    if hooks[eventName] then
        hooks[eventName][id] = nil
    end
end

function C.emit(eventName, player, payload)
    local group = hooks[eventName]
    if not group then return 0 end
    local count = 0
    for id, fn in pairs(group) do
        count = count + 1
        local ok, err = pcall(fn, player, payload or {})
        if not ok then
            print("[WH_Conditions] hook '" .. tostring(eventName) .. ":" .. tostring(id) .. "' error: " .. tostring(err))
        end
    end
    return count
end

-- Built-in standard condition evaluators.
local function counterEval(ctx, spec)
    local target = math.max(1, math.floor(tonumber(spec.target or spec.count) or 1))
    local current = math.max(0, math.floor(tonumber(ctx.current or ctx.value) or 0))
    return current >= target, current, target
end

C.registerEvaluator("counter", counterEval)
C.registerEvaluator("zombie_kill", counterEval)
C.registerEvaluator("damage_dealt", counterEval)
C.registerEvaluator("item_submit", counterEval)

C.registerEvaluator("currency_balance", function(ctx, spec)
    local target = math.max(1, math.floor(tonumber(spec.target or spec.amount) or 1))
    local current = 0
    if type(ctx.balance) == "number" then
        current = math.max(0, math.floor(ctx.balance))
    elseif WH_Currency and ctx.player and spec.currency then
        current = WH_Currency.getBalance(ctx.player, spec.currency)
    end
    return current >= target, current, target
end)

return C
