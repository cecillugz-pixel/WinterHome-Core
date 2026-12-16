-- WinterHome Survivor Handbook V3.2 trusted event source bridge.
-- Reuses MAC_ActionCore.registerEventSource + publishEvent (ZERO second event bus).
-- Authoritative server commit points call B.emit(source, player, evType, data, receiptId, amount).
if isClient and isClient() then return {} end

local Actions = require "MewrenActivity/MAC_ActionCore"

MAC_HandbookBridge = MAC_HandbookBridge or {}
local B = MAC_HandbookBridge

local SOURCES = {
    appearance = { "APPEARANCE_CHANGED" },
    fuel       = { "VEHICLE_REFUELED" },
    guild      = { "GUILD_DONATED", "GUILD_SHOP_PURCHASED" },
    building   = { "BUILD_ENTITY" },
    farming    = { "CROP_PLANTED", "CROP_HARVESTED" },
    animal     = { "ANIMAL_CLAIMED", "ANIMAL_STOWED", "ANIMAL_SUMMONED", "ANIMAL_BUTCHERED", "ANIMAL_PRODUCE_COLLECTED" },
    fishing    = { "FISH_CAUGHT" },
    firearm    = { "FIREARM_EQUIPPED", "FIREARM_RELOADED", "FIREARM_ATTACHMENT_INSTALLED" },
    autogate   = { "AUTOGATE_INSTALLED", "AUTOGATE_REMOTE_OPENED" },
    gunsmith   = { "GUNSMITH_OPERATION" },
    vehicle    = { "VEHICLE_CLAIM_CONFIRMED", "VEHICLE_STORAGE_CONFIRMED", "VEHICLE_SUMMON_CONFIRMED" },
}

local seq = 0
local activeProof = nil
local emitWarnCount = {}
local MAX_WARN_PER_KEY = 5

local function warnEmitFailure(sourceName, evType, reason)
    local key = tostring(sourceName) .. ":" .. tostring(evType) .. ":" .. tostring(reason)
    local n = (emitWarnCount[key] or 0) + 1
    emitWarnCount[key] = n
    if n <= MAX_WARN_PER_KEY then
        print("[HandbookBridge] emit failed source=" .. tostring(sourceName)
            .. " type=" .. tostring(evType) .. " reason=" .. tostring(reason)
            .. " count=" .. tostring(n))
    end
end

local function registerAll()
    if B._registered then return end
    for sourceName, kinds in pairs(SOURCES) do
        Actions.registerEventSource(sourceName, kinds, function(player, event)
            return activeProof ~= nil
                and activeProof.source == sourceName
                and activeProof.player == player
                and activeProof.event == event
        end)
    end
    B._registered = true
end

registerAll()

function B.emit(sourceName, player, evType, data, receiptId, amount)
    if not player or not SOURCES[sourceName] then return false, "invalid_source" end
    if not B._registered then registerAll() end

    seq = seq + 1
    local now = getTimestamp and getTimestamp() or os.time()
    local rid = receiptId
    if type(rid) ~= "string" or #rid == 0 then
        rid = string.format("hb_%s_%s_%d_%d", tostring(sourceName), tostring(evType), now, seq)
    end
    if #rid > 128 then rid = rid:sub(1, 128) end

    local event = {
        type = evType,
        receiptId = rid,
        occurredAt = math.floor(now),
        committed = true,
        amount = (type(amount) == "number" and amount >= 1) and math.floor(amount) or 1,
        data = type(data) == "table" and data or {},
    }

    activeProof = { source = sourceName, player = player, event = event }
    local ok, published, err = pcall(Actions.publishEvent, sourceName, player, event)
    activeProof = nil

    if not ok then
        local reason = tostring(published)
        warnEmitFailure(sourceName, evType, reason)
        return false, reason
    end
    if published == false then
        warnEmitFailure(sourceName, evType, err or "rejected")
    end
    return published, err
end

return B
