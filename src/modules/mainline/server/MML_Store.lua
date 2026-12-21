-- WinterHome Survivor Handbook V3.2 ModStorage A/B dual-slot store (Rev 3.4.1).
-- Uses verified B42.23.0 ModStorage APIs (getModStorage, exists, reader, writer),
-- collision-free hex-escaped server/world namespace isolation, single read-back verification,
-- explicit missing/empty/corrupt/io_error classification, one-time lazy legacy migration,
-- dual-slot initialization on creation/migration, and post-migration missing-slot detection.
if isClient and isClient() then return {} end

local F = require "MewrenActivity/Tasks/MAT_Config"
local J = require "MewrenActivity/Tasks/MAT_JSON"
local Paths = require "Core/WH_StoragePaths"

MML_Store = MML_Store or {}
local D = MML_Store

D.legacyStateDir = "MewrenActivityCenter/tasks/mainline/state/"
local MAX_FILE_SIZE = 1048576

function D.namespace()
    return Paths.legacyNamespace(false)
end

function D.slotPath(account, slot)
    return "handbook/state_" .. tostring(account) .. "_" .. tostring(slot) .. ".json"
end

function D.markerPath(account)
    return "handbook/state_" .. tostring(account) .. ".migrated"
end

function D.legacyModStorageSlotPath(account, slot)
    local ns = D.namespace()
    if not ns then return nil end
    return "worlds/" .. ns .. "/handbook/state/" .. tostring(account) .. "_" .. tostring(slot) .. ".json"
end

function D.legacyModStorageMarkerPath(account)
    local ns = D.namespace()
    if not ns then return nil end
    return "worlds/" .. ns .. "/handbook/state/" .. tostring(account) .. ".migrated"
end

function D.legacySlotPath(account, slot)
    return D.legacyStateDir .. tostring(account) .. "_" .. tostring(slot) .. ".json"
end

local function openStorage()
    if type(getModStorage) ~= "function" then
        return nil, "modstorage_unavailable"
    end
    local ok, storage = pcall(getModStorage)
    if not ok or not storage then
        return nil, "modstorage_unavailable"
    end
    return storage, nil
end

local function msExists(storage, path)
    local ok, res = pcall(function() return storage:exists(path) end)
    if not ok then return nil, "storage_io_error" end
    return res == true, nil
end

local function msRead(storage, path)
    local ex, exErr = msExists(storage, path)
    if exErr then return nil, "io_error" end
    if not ex then return nil, "missing" end
    local reader
    local ok, text = pcall(function()
        reader = storage:reader(path)
        if not reader then error("reader_nil") end
        local lines, size = {}, 0
        while true do
            local line = reader:readLine()
            if line == nil then break end
            size = size + #line + 1
            if size > MAX_FILE_SIZE then error("file_too_large") end
            lines[#lines + 1] = line
        end
        return table.concat(lines, "\n")
    end)
    if reader then pcall(function() reader:close() end) end
    if not ok then return nil, "io_error" end
    if type(text) ~= "string" or #text == 0 then return nil, "empty" end
    return text, nil
end

local function msWriteVerified(storage, path, payload)
    if #payload + 1 > MAX_FILE_SIZE then return false, "file_too_large" end
    local writer
    local ok, err = pcall(function()
        writer = storage:writer(path)
        if not writer then error("writer_unavailable") end
        writer:write(payload)
        writer:close()
        writer = nil
    end)
    if writer then pcall(function() writer:close() end) end
    if not ok then
        print("[HandbookStore] write error: " .. tostring(err))
        return false, "storage_io_error"
    end
    -- Single read-back verification (replaces duplicate MAT_Config + Store verification)
    local readBack, readErr = msRead(storage, path)
    if readErr or readBack ~= payload then
        return false, "verify_failed"
    end
    return true, nil
end

local function readDualSlots(readFn, pathFn, account, strictSlotParity)
    local best, bestRaw = nil, nil
    local missingCount = 0
    local ioErrorCount = 0
    local damageCount = 0

    for slot = 0, 1 do
        local raw, rState = readFn(pathFn(account, slot))
        if rState == "missing" then
            missingCount = missingCount + 1
        elseif rState == "io_error" then
            ioErrorCount = ioErrorCount + 1
            damageCount = damageCount + 1
        elseif rState == "empty" then
            damageCount = damageCount + 1
        elseif raw then
            local ok, row = pcall(J.decode, raw)
            local valid = ok and type(row) == "table"
                and tostring(row.account) == tostring(account)
                and type(row.seq) == "number" and row.seq >= 0
                and (not strictSlotParity or (row.seq % 2) == slot)
            if valid then
                if not best or row.seq > best.seq then
                    best = row
                    bestRaw = raw
                end
            else
                damageCount = damageCount + 1
            end
        else
            damageCount = damageCount + 1
        end
    end

    local err = nil
    if not best and missingCount < 2 then
        err = ioErrorCount > 0 and "storage_io_error" or "corrupt_save"
    end
    return {
        best = best,
        bestRaw = bestRaw,
        missingCount = missingCount,
        allMissing = (missingCount == 2),
        hadOtherDamage = (best ~= nil and damageCount > 0),
        err = err,
    }
end

local function legacyRead(path)
    local ok, raw = pcall(F.read, path, false, true)
    if not ok then return nil, "io_error" end
    if raw == nil then return nil, "missing" end
    if #raw == 0 then return nil, "empty" end
    return raw, nil
end

-- Loads account save from ModStorage (authoritative), or reads legacy filesystem once if not yet migrated.
-- Returns: row, rawText, err, meta ({ source, needsMigration, recoveredFromOlderSlot })
function D.load(account)
    local storage, sErr = openStorage()
    if not storage then return nil, nil, sErr, nil end

    local marker = D.markerPath(account)
    local migrated, mErr = msExists(storage, marker)
    if mErr then return nil, nil, mErr, nil end

    local msRes = readDualSlots(function(p) return msRead(storage, p) end, D.slotPath, account, true)

    -- 1. Valid ModStorage save exists -> ALWAYS authoritative (never fall back to legacy files).
    if msRes.best then
        -- Once .migrated exists, both A/B slots were established; a single missing slot indicates file loss!
        local missingEstablishedSlot = (migrated == true and msRes.missingCount > 0)
        local recoveredFromOlderSlot = msRes.hadOtherDamage or missingEstablishedSlot or (msRes.best.recoveryLock == true)
        if not migrated then
            -- Complete unfinished initial creation/migration before returning usable account data.
            if msRes.missingCount > 0 then
                local partner = msRes.best
                local nextSeq = (tonumber(partner.seq) or 0) + 1
                partner.seq = nextSeq
                local pOk, pErr = msWriteVerified(storage, D.slotPath(account, nextSeq % 2), J.encode(partner))
                if not pOk then
                    partner.seq = nextSeq - 1
                    return nil, nil, pErr or "migration_incomplete", {
                        source = "modstorage",
                        migrated = false,
                    }
                end
            end
            local mOk, mErr = msWriteVerified(storage, marker, "1")
            if not mOk then
                return nil, nil, mErr or "migration_marker_write_failed", {
                    source = "modstorage",
                    migrated = false,
                }
            end
        end
        return msRes.best, msRes.bestRaw, nil, {
            source = "modstorage",
            needsMigration = false,
            recoveredFromOlderSlot = recoveredFromOlderSlot,
        }
    end

    -- 2. Already migrated OR ModStorage has damaged/unreadable slots -> NEVER re-read stale legacy files or reset!
    if migrated or not msRes.allMissing then
        return nil, nil, msRes.err or "corrupt_save", {
            source = "modstorage",
            migrated = migrated,
        }
    end

    -- 3a. Check pre-normalization ModStorage (worlds/<ns>/handbook/state/...) BEFORE legacy Lua.
    local oldMsMarker = D.legacyModStorageMarkerPath(account)
    if oldMsMarker then
    local oldMsMigrated, oldMsMErr = msExists(storage, oldMsMarker)
    if oldMsMErr then return nil, nil, oldMsMErr, nil end
    local oldMsRes = readDualSlots(function(p) return msRead(storage, p) end, D.legacyModStorageSlotPath, account, true)
    if oldMsRes.best then
        local missingEstablished = (oldMsMigrated == true and oldMsRes.missingCount > 0)
        local recFlag = oldMsRes.hadOtherDamage or missingEstablished or (oldMsRes.best.recoveryLock == true)
        return oldMsRes.best, oldMsRes.bestRaw, nil, {
            source = "legacy_modstorage",
            needsMigration = true,
            recoveredFromOlderSlot = recFlag,
        }
    end
    if oldMsMigrated or not oldMsRes.allMissing then
        return nil, nil, oldMsRes.err or "corrupt_save", {
            source = "legacy_modstorage",
            migrated = oldMsMigrated,
        }
    end

    end
    -- 3b. First access (neither flat nor pre-normalization ModStorage exists): check legacy Lua read-only.
    local legRes = readDualSlots(legacyRead, D.legacySlotPath, account, false)
    if legRes.best then
        return legRes.best, legRes.bestRaw, nil, {
            source = "legacy",
            needsMigration = true,
            recoveredFromOlderSlot = legRes.hadOtherDamage or (legRes.best.recoveryLock == true),
        }
    end
    if not legRes.allMissing then
        return nil, nil, legRes.err or "corrupt_save", { source = "legacy" }
    end

    -- 4. Brand-new account (absent in both ModStorage and legacy filesystem).
    return nil, nil, nil, {
        source = "fresh",
        needsMigration = false,
        recoveredFromOlderSlot = false,
    }
end

-- Retained as safe no-op: legacy filesystem files are preserved untouched as backup on migration.
function D.backupLegacy()
    return true
end

-- Writes exclusively to the non-active alternating ModStorage slot (row.seq % 2) with single read-back verification.
-- Pass markMigrated=true only on initial creation or one-time legacy migration (never on routine saves):
-- establishes BOTH A/B slots before writing .migrated so any later single-slot file loss is unambiguously detected.
function D.save(row, markMigrated)
    assert(type(row) == "table" and row.account, "invalid handbook save row")
    local storage, sErr = openStorage()
    if not storage then return false, sErr end

    local prevSeq = tonumber(row.seq) or 0
    row.seq = prevSeq + 1
    local encoded = J.encode(row)
    local path = D.slotPath(row.account, row.seq % 2)
    local ok, err = msWriteVerified(storage, path, encoded)
    if not ok then
        row.seq = prevSeq
        return false, err
    end
    if markMigrated then
        -- Establish partner slot AND .migrated marker atomically before allowing normal account use.
        row.seq = row.seq + 1
        local encoded2 = J.encode(row)
        local path2 = D.slotPath(row.account, row.seq % 2)
        local ok2, err2 = msWriteVerified(storage, path2, encoded2)
        if not ok2 then
            row.seq = row.seq - 1
            return false, err2 or "migration_partner_write_failed"
        end
        local mOk, mErr = msWriteVerified(storage, D.markerPath(row.account), "1")
        if not mOk then
            return false, mErr or "migration_marker_write_failed"
        end
    end
    return true, nil
end

return D
