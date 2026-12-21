-- WinterHome Appearance Design Center: server-side price configuration.
-- Priority (highest first):
--   1. Server ModData admin overrides ("WinterHomeAppearance_Config_v1")
--   2. Optional SandboxVars.WinterHomeAppearance.<field>Price
--   3. Built-in default prices below
-- Client prices are never trusted.
local M = require "WinterHomeAppearance/Appearance"

local Config = {}

Config.DATA_KEY = "WinterHomeAppearance_Config_v1"
Config.SESSION_TTL_MS = 120000

Config.DEFAULTS = {
    hairModel = 100,
    hairColor = 100,
    beardModel = 60,
    beardColor = 60,
    skinIndex = 200,
    bodyHair = 50,
    hairStubble = 40,
    beardStubble = 40,
    voiceStyle = 120,
    voicePitch = 80,
}

local SANDBOX_KEYS = {
    hairModel = "HairModelPrice",
    hairColor = "HairColorPrice",
    beardModel = "BeardModelPrice",
    beardColor = "BeardColorPrice",
    skinIndex = "SkinTonePrice",
    bodyHair = "BodyHairPrice",
    hairStubble = "HairStubblePrice",
    beardStubble = "BeardStubblePrice",
    voiceStyle = "VoiceStylePrice",
    voicePitch = "VoicePitchPrice",
}

local function validPrice(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
        and v >= 0 and v <= M.MAX_PRICE and v == math.floor(v)
end

function Config.ValidatePrices(raw)
    if type(raw) ~= "table" then return nil, "invalid_price" end
    local out = {}
    local count = 0
    for k, v in pairs(raw) do
        if not M.allowed[k] then return nil, "invalid_field" end
        if not validPrice(v) then return nil, "invalid_price" end
        out[k] = v
        count = count + 1
    end
    if count == 0 then return nil, "invalid_price" end
    return out
end

local WH_Storage = require "Core/WH_Storage"
local _storeCache = nil
local function saveStore()
    if not _storeCache then return true, nil end
    return WH_Storage.saveDomainTable("progression", "appearance_config", _storeCache)
end
function Config.ResetCache() _storeCache = nil end
local function storeBucket()
    if _storeCache then return _storeCache end
    local loaded, srcTag, err = WH_Storage.loadDomainTable("progression", "appearance_config", Config.DATA_KEY, function()
        return { prices = {} }
    end)
    if err or type(loaded) ~= "table" then
        print("[WinterHomeAppearance] storage load failed: " .. tostring(err))
        return nil
    end
    loaded.prices = type(loaded.prices) == "table" and loaded.prices or {}
    _storeCache = loaded
    if srcTag == "legacy_gmd" then saveStore() end
    return _storeCache
end
if Events and Events.OnSave then
    Events.OnSave.Add(function() saveStore() end)
end

function Config.GetPrices()
    local result = {}
    local sb = SandboxVars and SandboxVars.WinterHomeAppearance
    local store = storeBucket()
    local overrides = store and store.prices or nil

    for _, field in ipairs(M.fields) do
        local price = Config.DEFAULTS[field] or 0
        if type(sb) == "table" then
            local sbVal = tonumber(sb[SANDBOX_KEYS[field]])
            if sbVal and validPrice(sbVal) then
                price = sbVal
            end
        end
        if type(overrides) == "table" and validPrice(overrides[field]) then
            price = overrides[field]
        end
        result[field] = price
    end
    return result
end

function Config.SetPrices(raw)
    local validated, err = Config.ValidatePrices(raw)
    if not validated then return nil, err end
    local store = storeBucket()
    if not store then return nil, "service_error" end
    local prevPrices = {}
    for k, v in pairs(store.prices) do prevPrices[k] = v end
    local prevUpdated = store.updatedAt
    for k, v in pairs(validated) do
        store.prices[k] = v
    end
    store.updatedAt = getTimestamp and getTimestamp() or 0
    local okS, sErr = saveStore()
    if not okS then
        store.prices = prevPrices
        store.updatedAt = prevUpdated
        return nil, "save_failed:" .. tostring(sErr)
    end
    return Config.GetPrices()
end

function Config.ResetPrices()
    local store = storeBucket()
    if store then
        local prevPrices = store.prices
        local prevUpdated = store.updatedAt
        store.prices = {}
        store.updatedAt = getTimestamp and getTimestamp() or 0
        local okS = saveStore()
        if not okS then
            store.prices = prevPrices
            store.updatedAt = prevUpdated
        end
    end
    return Config.GetPrices()
end

return Config
