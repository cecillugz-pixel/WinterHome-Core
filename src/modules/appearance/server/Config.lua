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

local function storeBucket()
    if not ModData or not ModData.getOrCreate then return nil end
    local ok, data = pcall(ModData.getOrCreate, Config.DATA_KEY)
    if ok and type(data) == "table" then
        data.prices = type(data.prices) == "table" and data.prices or {}
        return data
    end
    return nil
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
    for k, v in pairs(validated) do
        store.prices[k] = v
    end
    store.updatedAt = getTimestamp and getTimestamp() or 0
    return Config.GetPrices()
end

function Config.ResetPrices()
    local store = storeBucket()
    if store then
        store.prices = {}
        store.updatedAt = getTimestamp and getTimestamp() or 0
    end
    return Config.GetPrices()
end

return Config
