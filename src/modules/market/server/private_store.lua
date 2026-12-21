YeseMarketServer = YeseMarketServer or {}
if YeseMarketServer.PrivateStore then return end

-- Read-only v1/v2 sidecar migration. Current ledgers are stored in GlobalModData.
local Store = { generation = 0 }
YeseMarketServer.PrivateStore = Store
local MARKER = "YeseMarketPrivateStorage"
local MAGIC = "YeseMarket.private.v1"
local PACKED_MAGIC = "YeseMarket.private.v2"
local END_MAGIC = "YeseMarket.private.end"
local MAX_NODES = 5000000
local MAX_DEPTH = 64
local STRING_CHUNK = 16000 -- below DataOutputStream.writeUTF's modified-UTF byte limit

local function assertServer()
    if isClient and isClient() then error("[YeseMarket] private storage is server-only") end
end

local function fileName(id, slot)
    return "YeseMarket/private/" .. id .. "/state-" .. slot .. ".bin"
end

local function checkNode(budget, depth)
    budget.nodes = budget.nodes + 1
    if budget.nodes > MAX_NODES or depth > MAX_DEPTH then error("private storage size/depth limit") end
end


local function packedReader(stream)
    local block, position = "", 1
    local function ensureBlock()
        if position > string.len(block) then
            block = stream:readUTF()
            position = 1
            if string.len(block) == 0 or string.len(block) > STRING_CHUNK then error("invalid private block") end
        end
    end
    local function take(count)
        local parts = {}
        while count > 0 do
            ensureBlock()
            local size = math.min(count, string.len(block) - position + 1)
            parts[#parts + 1] = string.sub(block, position, position + size - 1)
            position = position + size
            count = count - size
        end
        return table.concat(parts)
    end
    local function number(maximum)
        local parts, length = {}, 0
        while true do
            ensureBlock()
            local stop = string.find(block, ":", position, true)
            local last = stop and stop - 1 or string.len(block)
            parts[#parts + 1] = string.sub(block, position, last)
            length = length + last - position + 1
            if length > 32 then error("invalid private numeric token") end
            position = stop and stop + 1 or last + 1
            if stop then break end
        end
        local value = tonumber(table.concat(parts))
        if value == nil or value ~= value or value == math.huge or value == -math.huge then error("invalid private number") end
        if maximum and (value < 0 or value > maximum or value ~= math.floor(value)) then error("invalid private length") end
        return value
    end
    local function read(budget, depth)
        checkNode(budget, depth)
        ensureBlock()
        local kind = string.sub(block, position, position)
        position = position + 1
        if kind == "1" then return true end
        if kind == "0" then return false end
        if kind == "N" then return number() end
        if kind == "S" then return take(number(65536 * STRING_CHUNK)) end
        if kind ~= "T" then error("invalid private value tag") end
        local result = {}
        for i = 1, number(MAX_NODES) do
            local key = read(budget, depth + 1)
            if type(key) == "table" or result[key] ~= nil then error("invalid/duplicate private key") end
            result[key] = read(budget, depth + 1)
        end
        return result
    end
    local result = read({ nodes = 0 }, 0)
    if position <= string.len(block) then error("trailing private block data") end
    return result
end

local function readCount(stream, maximum)
    local count = stream:readInt()
    if count < 0 or count > maximum then error("invalid private count") end
    return count
end

local function readValue(stream, budget, depth)
    checkNode(budget, depth)
    local kind = stream:readInt()
    if kind == 1 then return stream:readBoolean() end
    if kind == 2 then
        local value = stream:readDouble()
        if value ~= value or value == math.huge or value == -math.huge then error("non-finite private number") end
        return value
    end
    if kind == 3 then
        local parts = {}
        for i = 1, readCount(stream, 65536) do parts[i] = stream:readUTF() end
        return table.concat(parts)
    end
    if kind ~= 4 then error("invalid private value tag") end
    local result = {}
    for i = 1, readCount(stream, MAX_NODES) do
        local key = readValue(stream, budget, depth + 1)
        if type(key) == "table" or result[key] ~= nil then error("invalid/duplicate private key") end
        result[key] = readValue(stream, budget, depth + 1)
    end
    return result
end


local function readSlot(id, slot)
    local stream = getFileInput(fileName(id, slot))
    if stream == nil then return nil, nil, false end
    local ok, generation, data = pcall(function()
        local magic = stream:readUTF()
        if magic ~= MAGIC and magic ~= PACKED_MAGIC then error("private header mismatch") end
        local version = readCount(stream, 2147483647)
        if version < 1 then error("invalid private generation") end
        local value
        if magic == PACKED_MAGIC then value = packedReader(stream)
        else value = readValue(stream, { nodes = 0 }, 0) end
        if type(value) ~= "table" or stream:readUTF() ~= END_MAGIC or stream:read() ~= -1 then
            error("incomplete private snapshot")
        end
        return version, value
    end)
    local closed = pcall(function() stream:close() end)
    if not ok or not closed then return nil, nil, true end
    return generation, data, true
end

local function slotHeader(id, slot)
    local stream = getFileInput(fileName(id, slot))
    if stream == nil then return nil, false end
    local ok, generation = pcall(function()
        local magic = stream:readUTF()
        if magic ~= MAGIC and magic ~= PACKED_MAGIC then error("private header mismatch") end
        local version = readCount(stream, 2147483647)
        if version < 1 then error("invalid private generation") end
        return version
    end)
    local closed = pcall(function() stream:close() end)
    if not ok or not closed then return nil, true end
    return generation, true
end

function Store.Load()
    assertServer()
    if Store.id ~= nil then error("[YeseMarket] private storage already loaded") end
    local marker = ModData.get and ModData.get(MARKER) or nil
    if marker == nil then return nil end
    local id = marker.storageId
    if (marker.version ~= 1 and marker.version ~= 2) or type(id) ~= "string" or string.len(id) > 80 or not string.match(id, "^[%w_%-]+$") then
        error("[YeseMarket] invalid private storage marker; refusing empty accounts")
    end
    local ag = slotHeader(id, "a")
    local bg = slotHeader(id, "b")
    local first, second = "a", "b"
    if bg ~= nil and (ag == nil or bg > ag) then first, second = "b", "a" end
    for _, slot in ipairs({ first, second }) do
        local generation, data = readSlot(id, slot)
        if generation ~= nil then
            Store.id, Store.slot, Store.generation = id, slot, generation
            return data
        end
    end
    error("[YeseMarket] private files missing/corrupt; restore matching world and private storage backup")
end

-- P0-05: Repeatable read-only PrivateStorage loader for offline backup/migration/audit (never mutates Store.id/slot/generation).
function Store.ReadOnly()
    assertServer()
    local marker = ModData and ModData.get and ModData.get(MARKER) or nil
    if marker == nil then return nil, nil end
    local id = marker.storageId
    if (marker.version ~= 1 and marker.version ~= 2) or type(id) ~= "string" or string.len(id) > 80 or not string.match(id, "^[%w_%-]+$") then
        return nil, "invalid_private_storage_marker"
    end
    local ag = slotHeader(id, "a")
    local bg = slotHeader(id, "b")
    local first, second = "a", "b"
    if bg ~= nil and (ag == nil or bg > ag) then first, second = "b", "a" end
    for _, slot in ipairs({ first, second }) do
        local generation, data = readSlot(id, slot)
        if generation ~= nil and type(data) == "table" then
            return data, nil
        end
    end
    return nil, "private_files_missing_or_corrupt"
end
