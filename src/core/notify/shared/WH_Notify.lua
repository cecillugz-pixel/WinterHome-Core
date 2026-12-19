-- WinterHome Core: unified reward & notification banner protocol (supports all 6 currencies + icons).
-- All player-facing strings resolve via getText() from Translate/{CN,CH,EN}/IG_UI.json.
local CurrencyMeta = require "Core/WH_CurrencyMeta"

WH_Notify = WH_Notify or {}
local N = WH_Notify

N.MODULE = "WH_Notify"
N.SOUND = "MewrenBannerTaskV2"
N.SOUND_FILE = "media/sound/MewrenUI/task-notification-v2.wav"
N.FADE_IN = 120
N.FADE_OUT = 360
N.HOLD = 3000
N.REWARD_HOLD = 3000

local FALLBACK_TEXT = {
    new = "New Task: ",
    complete = "Task Complete: ",
    reward = "Reward Claimed: ",
    info = "",
    separator = ", ",
}

function N.text(key)
    local id = "IGUI_WH_Notify_" .. tostring(key)
    if type(getText) == "function" then
        local ok, val = pcall(getText, id)
        if ok and type(val) == "string" and val ~= "" and val ~= id then
            return val
        end
    end
    return FALLBACK_TEXT[key] or ""
end

function N.prefix(kind)
    return N.text(kind)
end

function N.top(height)
    return math.max(24, math.floor(height * 0.18) - 40)
end

function N.clean(value)
    if type(value) == "table" then
        value = value.CN or value.CH or value.EN or ""
    end
    return tostring(value or ""):gsub("[%c]", " ")
end

function N.alpha(elapsed, hold)
    hold = hold or N.HOLD
    if elapsed < 0 then return 0 end
    if elapsed < N.FADE_IN then return elapsed / N.FADE_IN end
    if elapsed < N.FADE_IN + hold then return 1 end
    return math.max(0, 1 - (elapsed - N.FADE_IN - hold) / N.FADE_OUT)
end

local function itemDisplayName(fullType)
    if type(getItemNameFromFullType) == "function" then
        local ok, name = pcall(getItemNameFromFullType, fullType)
        if ok and name and name ~= fullType then return name end
    end
    local ok, name = pcall(function()
        local sm = getScriptManager and getScriptManager() or (ScriptManager and ScriptManager.instance)
        local script = sm and ((sm.FindItem and sm:FindItem(fullType)) or (sm.getItem and sm:getItem(fullType)))
        return script and script:getDisplayName()
    end)
    return ok and name or nil
end

function N.label(entry)
    if type(entry) ~= "table" then return "" end
    if entry.currency then
        return N.clean(CurrencyMeta.getDisplayName(entry.currency))
    end
    return N.clean(entry.customName or (entry.item and itemDisplayName(entry.item)) or entry.label or entry.item)
end

-- Normalizes reward arrays or {currency=..., items=...} bundles into plain banner entries with icon paths.
function N.rewards(rewards)
    local result = {}
    local function add(r)
        if type(r) ~= "table" then return end
        local currency = r.currency
        local amount = tonumber(r.amount)
        if type(currency) == "table" then
            amount = tonumber(currency.amount)
            currency = currency.type or currency.id
        end
        if not amount or amount ~= amount or amount <= 0 or amount == math.huge then return end

        local normCur = (currency and CurrencyMeta.normalize(currency))
            or (r.provider and CurrencyMeta.normalize(r.provider))
            or nil
        if normCur then
            result[#result + 1] = {
                currency = normCur,
                label = N.clean(CurrencyMeta.getDisplayName(normCur)),
                icon = CurrencyMeta.iconPath(normCur),
                amount = amount,
            }
            return
        end

        local name
        if r.item then
            name = itemDisplayName(r.item) or r.label or r.item
        else
            name = r.label or r.provider
        end
        if name and name ~= "" then
            result[#result + 1] = {
                label = N.clean(name),
                amount = amount,
                item = r.item,
                customName = r.ticketName or r.customName,
            }
        end
    end

    if type(rewards) == "table" then
        if rewards.currency or rewards.items then
            if rewards.currency then add({ currency = rewards.currency }) end
            for _, r in ipairs(rewards.items or {}) do add(r) end
        else
            for _, r in ipairs(rewards) do add(r) end
        end
    end
    return result
end

function N.rewardText(entries)
    local parts = {}
    for _, r in ipairs(entries or {}) do
        if type(r) == "table" and type(r.amount) == "number" and r.amount > 0 then
            local lbl = N.label(r)
            if lbl ~= "" then
                parts[#parts + 1] = lbl .. " x" .. tostring(r.amount)
            end
        end
    end
    return N.prefix("reward") .. table.concat(parts, N.text("separator"))
end

return N
