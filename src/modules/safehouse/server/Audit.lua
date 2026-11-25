-- Event-driven safehouse lifecycle and respawn diagnostic logging.
-- Modeled on Core's VCM writeLog("VCM", ...) pattern: append-only via PZ's
-- LoggerManager, independent of safehouses_*.json state, zero periodic scans.
if isClient() and not isServer() then return {} end

local A = {}
local SAFEHOUSE_LOG = 'Safehouse'
local RESPAWN_LOG = 'SafehouseRespawn'

local function sanitize(value, maxLen)
    if value == nil then return '-' end
    local text = tostring(value)
    text = text:gsub('[%c]', ' '):gsub('%s+', ' '):match('^%s*(.-)%s*$') or ''
    if text == '' then return '-' end
    local limit = maxLen or 96
    if #text > limit then text = text:sub(1, limit) end
    return text
end

local function quote(value, maxLen)
    local text = sanitize(value, maxLen)
    if text:find('[%s=,"]') then
        return '"' .. text:gsub('"', "'") .. '"'
    end
    return text
end

local function boundsStr(b)
    if type(b) ~= 'table' then return '-' end
    return tostring(b.x or 0) .. ',' .. tostring(b.y or 0) .. ',' .. tostring(b.w or 0) .. ',' .. tostring(b.h or 0)
end

local function houseBoundsStr(h, fallback)
    if h then
        local ok, x, y, w, hh = pcall(function() return h:getX(), h:getY(), h:getW(), h:getH() end)
        if ok and x then return tostring(x) .. ',' .. tostring(y) .. ',' .. tostring(w) .. ',' .. tostring(hh) end
    end
    return boundsStr(fallback)
end

local function houseTitle(h, fallback)
    if h then
        local ok, t = pcall(function() return h:getTitle() end)
        if ok and t and t ~= '' then return t end
    end
    return fallback or '-'
end

local function houseOwner(h, fallback)
    if h then
        local ok, o = pcall(function() return h:getOwner() end)
        if ok and o and o ~= '' then return o end
    end
    return fallback or '-'
end

local function emit(loggerName, line)
    if writeLog then
        local ok = pcall(writeLog, loggerName, line)
        if ok then return true end
    end
    print('[' .. loggerName .. '] ' .. line)
    return false
end

local function ts()
    if getTimestampMs then return tostring(getTimestampMs()) end
    if getTimestamp then return tostring(getTimestamp() * 1000) end
    return '0'
end

local EXTRA_KEYS = {
    'role', 'target', 'oldOwner', 'newOwner', 'oldTitle', 'newTitle',
    'oldBounds', 'newBounds', 'addedArea', 'releasedArea', 'extraTiles', 'cost',
    'field', 'oldValue', 'newValue', 'prevLastVisited', 'newLastVisited',
    'expiresAt', 'reason', 'engine', 'engineVersion', 'removalHours',
    'allowRespawn', 'respawnWithSelf', 'houses', 'recovered', 'zombiesCleaned',
    'note',
}

function A.safehouse(event, info)
    info = type(info) == 'table' and info or {}
    local parts = {
        '[' .. ts() .. ']',
        'event=' .. sanitize(event, 48),
    }
    if info.houseId ~= nil then parts[#parts + 1] = 'id=' .. quote(info.houseId, 48) end
    if info.house ~= nil or info.title ~= nil then
        parts[#parts + 1] = 'title=' .. quote(houseTitle(info.house, info.title), 64)
    end
    if info.house ~= nil or info.bounds ~= nil then
        parts[#parts + 1] = 'bounds=' .. houseBoundsStr(info.house, info.bounds)
    end
    if info.house ~= nil or info.owner ~= nil then
        parts[#parts + 1] = 'owner=' .. quote(houseOwner(info.house, info.owner), 64)
    end
    if info.actor ~= nil then parts[#parts + 1] = 'actor=' .. quote(info.actor, 64) end
    if info.source ~= nil then parts[#parts + 1] = 'source=' .. quote(info.source, 48) end
    for _, key in ipairs(EXTRA_KEYS) do
        local val = info[key]
        if val ~= nil then
            if key == 'oldBounds' or key == 'newBounds' then
                parts[#parts + 1] = key .. '=' .. (type(val) == 'table' and boundsStr(val) or sanitize(val, 48))
            else
                parts[#parts + 1] = key .. '=' .. quote(val, 96)
            end
        end
    end
    return emit(SAFEHOUSE_LOG, table.concat(parts, ' '))
end

local RESPAWN_KEYS = {
    'user', 'deathPos', 'requestedRegion', 'resolvedMode', 'finalPos',
    'inSafehouseId', 'fallbackReason', 'source', 'engine', 'allowRespawn',
    'respawnWithSelf', 'note',
}

function A.respawn(event, info)
    info = type(info) == 'table' and info or {}
    local parts = {
        '[' .. ts() .. ']',
        'event=' .. sanitize(event, 48),
    }
    for _, key in ipairs(RESPAWN_KEYS) do
        local val = info[key]
        if val ~= nil then
            parts[#parts + 1] = key .. '=' .. quote(val, 96)
        end
    end
    return emit(RESPAWN_LOG, table.concat(parts, ' '))
end

A.boundsStr = boundsStr
return A
