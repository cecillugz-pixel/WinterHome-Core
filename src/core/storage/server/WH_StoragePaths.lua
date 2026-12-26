-- WinterHome Core: Canonical flat ModStorage path registry, human-readable
-- collision-safe key encoding, and read-only legacy path helpers.
-- Kahlua-safe (Lua 5.1): no next(), no os.clock(), no hardcoded CN strings.
if isClient and isClient() then return {} end

local J = require "Core/WH_Json"

WH_StoragePaths = WH_StoragePaths or {}
local P = WH_StoragePaths

P.MAX_ENCODED_LEN = 96

-- Approved 1-module-1-folder flat layout directly under ModStorage root.
P.DOMAINS = {
    currency         = "currency",
    market           = "market",
    market_listings  = "market_listings",
    market_buyorders = "market_buyorders",
    guild       = "guild",
    casino      = "casino",
    handbook    = "handbook",
    activity    = "activity",
    safehouse   = "safehouse",
    progression = "progression",
    leaderboard = "leaderboard",
    character   = "character",
    settlements = "settlements",
    tx          = "tx",
    logs        = "logs",
    backup      = "backup",
}

-- B42 engine-constrained external PNG media directories under Zomboid/Lua/
-- (getFileInput / listFilesInZomboidLuaDirectory only operate under Zomboid/Lua/).
P.EXTERNAL_MEDIA_DIRS = {
    activity = "activity",
    notices  = "notices",
}

-- Exact integer-safe dual 24-bit polynomial hash (Lua 5.1 / Kahlua IEEE-754 double safe).
-- Max intermediate values: h1*131+b < 2^31, h2*257+b+i < 2^33 (strictly below 2^53 exact integer limit).
local function dualHashHex(s)
    local h1, h2 = 5381, 216613
    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = (h1 * 131 + b) % 16777213
        h2 = (h2 * 257 + b + i) % 16777207
    end
    return string.format("%06x%06x", h1, h2)
end

-- Exact baseline WH_Storage encoding (kept for reading pre-normalization legacy files
-- without truncation so ultra-long legacy keys are always locatable).
function P.legacyEncodeSeg(raw)
    local s = tostring(raw or "")
    if s == "" then return "default" end
    return (s:gsub("[^A-Za-z0-9%-]", function(c)
        return string.format("_%02X", string.byte(c))
    end))
end

-- Canonical bijective/collision-safe key encoding:
-- 1. Empty key is explicitly rejected (never collides with "default").
-- 2. Keys <= 96 encoded bytes use exact _%02X encoding (human-readable for ASCII,
--    losslessly reversible via decodeKey, compatible with existing WH_Storage keys).
-- 3. Keys > 96 encoded bytes preserve a readable prefix + dual 24-bit hash + length.
function P.encodeKey(raw)
    if type(raw) ~= "string" and type(raw) ~= "number" then
        return nil, "invalid_key"
    end
    local s = tostring(raw)
    if s == "" then
        return nil, "empty_key"
    end
    local full = (s:gsub("[^A-Za-z0-9%-]", function(c)
        return string.format("_%02X", string.byte(c))
    end))
    if #full <= P.MAX_ENCODED_LEN then
        return full, nil, false
    end
    -- Keep readable ASCII-safe prefix (trim trailing partial _XX escape if cut mid-escape)
    local prefix = full:sub(1, 48)
    prefix = prefix:gsub("_[0-9A-Fa-f]?$", "")
    local hash = dualHashHex(s)
    local bounded = prefix .. "__h" .. hash .. "_l" .. tostring(#s)
    return bounded, nil, true
end

function P.decodeKey(encoded)
    if type(encoded) ~= "string" or encoded == "" then
        return nil, "invalid_encoded_key"
    end
    if encoded:find("__h[0-9a-f]+_l%d+$") then
        return nil, "truncated_key_requires_index"
    end
    local decoded = encoded:gsub("_([0-9A-Fa-f][0-9A-Fa-f])", function(hex)
        return string.char(tonumber(hex, 16))
    end)
    return decoded, nil
end

-- Persist reverse lookup & collision check for truncated ultra-long keys in backup/key_index.json.
function P.recordTruncatedKeyIndex(storage, domain, encoded, rawKey)
    if not storage or type(encoded) ~= "string" or type(rawKey) ~= "string" then
        return false, "invalid_args"
    end
    local idxPath = "backup/key_index_" .. tostring(domain or "core") .. ".json"
    local index = {}
    local okEx, exists = pcall(function() return storage:exists(idxPath) end)
    if not okEx then
        return false, "key_index_io_error"
    end
    if exists then
        local okR, reader = pcall(function() return storage:reader(idxPath) end)
        if not okR or not reader then
            return false, "key_index_io_error"
        end
        local parts = {}
        local okRead = pcall(function()
            local line = reader:readLine()
            while line ~= nil do
                parts[#parts + 1] = line
                line = reader:readLine()
            end
        end)
        pcall(function() reader:close() end)
        if not okRead then
            return false, "key_index_io_error"
        end
        local rawIdx = table.concat(parts, "\n")
        if rawIdx == "" then
            return false, "key_index_corrupt"
        end
        local okD, dec = pcall(J.decode, rawIdx)
        if not okD or type(dec) ~= "table" then
            return false, "key_index_corrupt"
        end
        index = dec
    end
    if index[encoded] ~= nil and index[encoded] ~= rawKey then
        return false, "encoded_key_collision"
    end
    if index[encoded] == rawKey then
        return true, nil
    end
    index[encoded] = rawKey
    local okE, payload = pcall(J.encode, index)
    if not okE then return false, "encode_error" end
    local okW, writer = pcall(function() return storage:writer(idxPath) end)
    if not okW or not writer then return false, "storage_io_error" end
    local okWr = pcall(function()
        writer:write(payload)
        writer:close()
    end)
    if not okWr then
        pcall(function() writer:close() end)
        return false, "storage_io_error"
    end
    -- P1-05: Mandatory read-back verification for truncated key index
    local okVr, vReader = pcall(function() return storage:reader(idxPath) end)
    if not okVr or not vReader then
        return false, "key_index_verify_failed"
    end
    local vParts = {}
    local okVRead = pcall(function()
        local line = vReader:readLine()
        while line ~= nil do
            vParts[#vParts + 1] = line
            line = vReader:readLine()
        end
    end)
    pcall(function() vReader:close() end)
    if not okVRead or table.concat(vParts, "\n") ~= payload then
        return false, "key_index_verify_failed"
    end
    return true, nil
end

-- Normalize domain name into flat canonical top-level folder.
-- Maps legacy "settlement_<sub >" domains cleanly into "settlements/<sub>".
function P.resolveDomainDir(domain)
    local d = tostring(domain or "")
    if d == "" then return nil, "empty_domain" end
    local sub = d:match("^settlement_(.+)$")
    if sub and sub ~= "" then
        local encSub, err = P.encodeKey(sub)
        if not encSub then return nil, err end
        return "settlements/" .. encSub, nil
    end
    if P.DOMAINS[d] then
        return P.DOMAINS[d], nil
    end
    local encDom, err = P.encodeKey(d)
    if not encDom then return nil, err end
    return encDom, nil
end

-- Canonical flat ModStorage path builders (1-level deep under ModStorage root).
function P.slotPath(domain, key, slot)
    local dir, dErr = P.resolveDomainDir(domain)
    if not dir then return nil, dErr end
    local enc, kErr = P.encodeKey(key)
    if not enc then return nil, kErr end
    return dir .. "/" .. enc .. "_" .. tostring(slot) .. ".json", nil
end

function P.markerPath(domain, key)
    local dir, dErr = P.resolveDomainDir(domain)
    if not dir then return nil, dErr end
    local enc, kErr = P.encodeKey(key)
    if not enc then return nil, kErr end
    return dir .. "/" .. enc .. ".migrated", nil
end

function P.txPath(domain, key)
    local dir, dErr = P.resolveDomainDir(domain)
    if not dir then return nil, dErr end
    local enc, kErr = P.encodeKey(key)
    if not enc then return nil, kErr end
    return dir .. "/" .. enc .. ".tx", nil
end

function P.businessTxPath(key)
    local raw = tostring(key or "")
    if raw:sub(1, 9) == "resource:" then
        local enc, kErr = P.encodeKey(raw:sub(10))
        if not enc then return nil, kErr end
        return "tx/resource/" .. enc .. ".biztx", nil
    end
    local enc, kErr = P.encodeKey(raw)
    if not enc then return nil, kErr end
    return "tx/" .. enc .. ".biztx", nil
end

function P.singlePath(domain, key)
    local dir, dErr = P.resolveDomainDir(domain)
    if not dir then return nil, dErr end
    local enc, kErr = P.encodeKey(key)
    if not enc then return nil, kErr end
    return dir .. "/" .. enc .. ".json", nil
end

function P.moduleConfigPath(moduleName, fileName)
    local dir, dErr = P.resolveDomainDir(moduleName)
    if not dir then return nil, dErr end
    local fname = tostring(fileName or "config.json")
    return dir .. "/" .. fname, nil
end

function P.marketTablePath(fileName)
    local fname = tostring(fileName or "")
    if fname == "" then return nil, "empty_filename" end
    return "market/tables/" .. fname, nil
end

function P.logPath(moduleName, dateTag)
    local mod = P.encodeKey(moduleName or "core") or "core"
    if type(dateTag) == "string" and dateTag ~= "" then
        return "logs/" .. mod .. "_" .. dateTag .. ".log", nil
    end
    return "logs/" .. mod .. ".log", nil
end

-- Pre-normalization legacy world namespace (STRICT read-only lookup; never defaults
-- silently to "default" if world identity cannot be verified unless allowDefault=true).
function P.legacyNamespace(allowDefault)
    local serverName = ""
    if type(getServerName) == "function" then
        local ok, s = pcall(getServerName)
        if ok and type(s) == "string" and s ~= "" then serverName = s end
    end
    local worldName = ""
    if type(getWorld) == "function" then
        local ok, w = pcall(function()
            local g = getWorld()
            return g and g:getWorld()
        end)
        if ok and type(w) == "string" and w ~= "" then worldName = w end
    end
    if serverName ~= "" and worldName ~= "" and serverName ~= worldName then
        return P.legacyEncodeSeg(serverName) .. "__" .. P.legacyEncodeSeg(worldName), nil
    end
    if serverName ~= "" then
        return P.legacyEncodeSeg(serverName), nil
    end
    if worldName ~= "" then
        return P.legacyEncodeSeg(worldName), nil
    end
    if allowDefault then
        return "default", nil
    end
    return nil, "world_name_unavailable"
end

function P.legacySlotPath(domain, key, slot, allowDefault)
    local ns, err = P.legacyNamespace(allowDefault)
    if not ns then return nil, err end
    return "worlds/" .. ns .. "/" .. P.legacyEncodeSeg(domain) .. "/" .. P.legacyEncodeSeg(key) .. "_" .. tostring(slot) .. ".json", nil
end

function P.legacyMarkerPath(domain, key, allowDefault)
    local ns, err = P.legacyNamespace(allowDefault)
    if not ns then return nil, err end
    return "worlds/" .. ns .. "/" .. P.legacyEncodeSeg(domain) .. "/" .. P.legacyEncodeSeg(key) .. ".migrated", nil
end

function P.legacyTxPath(domain, key, allowDefault)
    local ns, err = P.legacyNamespace(allowDefault)
    if not ns then return nil, err end
    return "worlds/" .. ns .. "/" .. P.legacyEncodeSeg(domain) .. "/" .. P.legacyEncodeSeg(key) .. ".tx", nil
end

function P.legacyBusinessTxPath(key, allowDefault)
    local ns, err = P.legacyNamespace(allowDefault)
    if not ns then return nil, err end
    return "worlds/" .. ns .. "/_tx/" .. P.legacyEncodeSeg(key) .. ".biztx", nil
end

function P.legacySinglePath(domain, key, allowDefault)
    local ns, err = P.legacyNamespace(allowDefault)
    if not ns then return nil, err end
    return "worlds/" .. ns .. "/" .. P.legacyEncodeSeg(domain) .. "/" .. P.legacyEncodeSeg(key) .. ".json", nil
end

return P
