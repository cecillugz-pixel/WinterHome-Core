-- Double-buffered, verified snapshots stored in flat ModStorage (progression/<key>).
-- Read-only one-time fallback from legacy Zomboid/Lua/WinterHome/<key>_<slot>.json;
-- NEVER writes back to legacy Lua files (fail-closed if ModStorage is unavailable).
local F = require 'MewrenActivity/Tasks/MAT_Config'
local J = require 'MewrenActivity/Tasks/MAT_JSON'
local Storage = require 'Core/WH_Storage'

local S = {}
local cache = {}

function S.characterKey(username)
    assert(type(username) == 'string' and username ~= '', 'invalid_character')
    return (username:gsub('.', function(c) return string.format('%02x', string.byte(c)) end))
end

function S.clearCache(key)
    if key ~= nil then
        cache[key] = nil
    else
        cache = {}
    end
end

local function loadLegacyLuaSlots(key)
    local row = nil
    for slot = 0, 1 do
        local raw = F.read('WinterHome/' .. key .. '_' .. slot .. '.json', false, true)
        if raw then
            local candidate = J.decode(raw)
            assert(type(candidate) == 'table' and type(candidate.seq) == 'number' and candidate.seq % 2 == slot,
                'corrupt WinterHome ledger ' .. key)
            if not row or candidate.seq > row.seq then
                row = candidate
            end
        end
    end
    return row
end

function S.load(key, initial)
    if cache[key] then
        assert(not cache[key].broken, 'ledger locked')
        return cache[key]
    end
    assert(type(key) == 'string' and key:match('^[%w_]+$'), 'invalid ledger key')

    local row, err, meta = Storage.loadDualSlot('progression', key)
    if err then
        error('corrupt WinterHome ledger ' .. key .. ': ' .. tostring(err))
    end
    if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
        local reason = meta.persistedLock and tostring(meta.lockReason or 'persisted_lock') or 'ab_slot_corrupt'
        error('ledger locked ' .. key .. ': ' .. reason)
    end

    if row == nil then
        -- Canonical ModStorage has no record yet: read-only fallback from legacy Lua files.
        local leg = loadLegacyLuaSlots(key)
        if leg ~= nil then
            row = leg
            row._seq = tonumber(row._seq) or tonumber(row.seq) or 0
        else
            row = initial or {}
            row.seq = tonumber(row.seq) or 0
            row._seq = tonumber(row._seq) or row.seq
        end
    else
        row.seq = tonumber(row.seq) or tonumber(row._seq) or 0
    end

    cache[key] = row
    return row
end

function S.save(key, row)
    assert(type(row) == 'table' and not row.broken, 'ledger locked')
    assert(type(key) == 'string' and key:match('^[%w_]+$'), 'invalid ledger key')
    local prevSeq = tonumber(row.seq) or 0
    row.seq = prevSeq + 1
    row._seq = tonumber(row._seq) or prevSeq
    local ok, err = Storage.saveDualSlot('progression', key, row, false)
    if not ok then
        row.seq = prevSeq
        row.broken = true
        error('WH_Store save failed (' .. key .. '): ' .. tostring(err))
    end
end

-- Pure read-only load (no slot auto-completion, no marker/tx writes, no cache mutation).
function S.loadReadOnly(key, initial)
    if type(key) ~= 'string' or not key:match('^[%w_]+$') then
        return nil, 'invalid_ledger_key'
    end
    local row, err, meta = Storage.loadDualSlotReadOnly('progression', key)
    if err then
        return nil, 'corrupt_ledger:' .. tostring(err)
    end
    if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
        local reason = meta.persistedLock and tostring(meta.lockReason or 'persisted_lock') or 'ab_slot_corrupt'
        return nil, 'ledger_locked:' .. reason
    end
    if row == nil then
        local okLeg, leg = pcall(loadLegacyLuaSlots, key)
        if not okLeg then return nil, 'legacy_ledger_corrupt:' .. tostring(leg) end
        if leg ~= nil then
            return leg, nil
        end
        return initial or {}, nil
    end
    return row, nil
end

return S
