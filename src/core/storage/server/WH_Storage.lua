-- WinterHome Core: B42.23.0 ModStorage A/B dual-slot persistence engine (M1-R7).
-- Unified tri-state transaction persistence ("ok" | "failed" | "review"):
-- 1. Per-domain Write-Ahead Intent (<domain>/<key>.tx: PENDING:<seq> -> slot write -> OK:<seq>)
--    so any uncertain/unverified write leaves a persistent PENDING/LOCKED state across restarts.
-- 2. Cross-domain Business Transaction Intent (_tx/<key>.biztx: OPEN:<tag> -> CLOSED:<tag>)
--    so mid-transaction crashes or partial domain commits enter manual review on restart.
if isClient and isClient() then return {} end

local J = require "Core/WH_Json"

WH_Storage = WH_Storage or {}
local S = WH_Storage

local MAX_FILE_SIZE = 1048576
local WARN_FILE_SIZE = 524288
local TOMBSTONE_PAYLOAD = "WH_ABORTED_SLOT"

-- Tracks in-flight business transactions in the current process so intra-tx loads are not self-blocked.
local activeBusinessTx = {}

local function encodeSeg(raw)
    local s = tostring(raw or "")
    if s == "" then return "default" end
    return (s:gsub("[^A-Za-z0-9%-]", function(c)
        return string.format("_%02X", string.byte(c))
    end))
end

function S.namespace()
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
        return encodeSeg(serverName) .. "__" .. encodeSeg(worldName)
    end
    return encodeSeg(serverName ~= "" and serverName or (worldName ~= "" and worldName or "default"))
end

function S.encodeKey(key)
    return encodeSeg(key)
end

function S.slotPath(domain, key, slot)
    return "worlds/" .. S.namespace() .. "/" .. encodeSeg(domain) .. "/" .. encodeSeg(key) .. "_" .. tostring(slot) .. ".json"
end

function S.markerPath(domain, key)
    return "worlds/" .. S.namespace() .. "/" .. encodeSeg(domain) .. "/" .. encodeSeg(key) .. ".migrated"
end

function S.txPath(domain, key)
    return "worlds/" .. S.namespace() .. "/" .. encodeSeg(domain) .. "/" .. encodeSeg(key) .. ".tx"
end

function S.businessTxPath(key)
    return "worlds/" .. S.namespace() .. "/_tx/" .. encodeSeg(key) .. ".biztx"
end

function S.singlePath(domain, key)
    return "worlds/" .. S.namespace() .. "/" .. encodeSeg(domain) .. "/" .. encodeSeg(key) .. ".json"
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

-- Returns: ok (bool), err (string|nil), uncertain (bool)
-- uncertain=true means the target file MAY contain the new payload on disk because write/readback failed ambiguously.
local function msWriteVerified(storage, path, payload)
    if #payload + 1 > MAX_FILE_SIZE then return false, "file_too_large", false end
    if #payload >= WARN_FILE_SIZE then
        print("[WH_Storage] WARN: payload approaching 1MB limit (" .. tostring(#payload) .. " bytes): " .. tostring(path))
    end
    local writer
    local opened = false
    local ok, err = pcall(function()
        writer = storage:writer(path)
        if not writer then error("writer_unavailable") end
        opened = true
        writer:write(payload)
        writer:close()
        writer = nil
    end)
    if writer then pcall(function() writer:close() end) end
    if not ok then
        print("[WH_Storage] write error (" .. tostring(path) .. "): " .. tostring(err))
        if not opened then
            return false, "storage_io_error", false
        end
        return false, "uncertain_write", true
    end

    local readBack, readErr = msRead(storage, path)
    if readErr or readBack ~= payload then
        print("[WH_Storage] CRITICAL: read-back verification failed (" .. tostring(path) .. "): " .. tostring(readErr or "mismatch"))
        return false, "uncertain_write", true
    end
    return true, nil, false
end

local function parseTxState(raw)
    if type(raw) ~= "string" then return "corrupt", nil, "tx_state_corrupt" end
    local okSeq = raw:match("^OK:(%d+)$")
    if okSeq then
        return "ok", tonumber(okSeq), nil
    end
    local pendSeq = raw:match("^PENDING:(%d+)$")
    if pendSeq then
        return "pending", tonumber(pendSeq), "uncommitted_tx_pending"
    end
    local lockReason = raw:match("^LOCKED:(.*)$")
    if lockReason then
        return "locked", nil, (lockReason ~= "" and lockReason or "persisted_lock")
    end
    return "corrupt", nil, "tx_state_corrupt"
end

local function readBusinessTxLock(storage, key)
    if activeBusinessTx[key] then
        return false, nil, nil
    end
    local raw, rState = msRead(storage, S.businessTxPath(key))
    if rState == "io_error" then
        return false, nil, "storage_io_error"
    end
    if rState == "missing" then
        return false, nil, nil
    end
    if rState == "empty" or type(raw) ~= "string" then
        return true, "biztx_state_corrupt", nil
    end
    if raw:match("^CLOSED:") then
        return false, nil, nil
    end
    local openTag = raw:match("^OPEN:(.*)$")
    if openTag then
        local reason = "uncommitted_business_tx" .. (openTag ~= "" and (":" .. openTag) or "")
        return true, reason, nil
    end
    return true, "biztx_state_corrupt", nil
end

-- Persist a cross-domain business transaction intent BEFORE mutating any player assets.
-- Returns: ok (bool), err (string|nil), meta ({ status = "ok"|"failed"|"review", uncertain = bool })
function S.beginBusinessTx(key, tag)
    local k = tostring(key or "")
    if k == "" then return false, "invalid_key", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end

    local bizPath = S.businessTxPath(k)
    local existing, exErr = msRead(storage, bizPath)
    if exErr == "io_error" then
        return false, "business_tx_read_error", { status = "review", uncertain = true }
    end
    if type(existing) == "string" and existing:sub(1, 5) == "OPEN:" then
        return false, "business_tx_already_open", { status = "review", uncertain = true }
    end

    local cleanTag = tostring(tag or "tx"):gsub("[\r\n]", "_")
    local ok, err, unc = msWriteVerified(storage, bizPath, "OPEN:" .. cleanTag)
    if not ok then
        if not unc then
            return false, err or "storage_io_error", { status = "failed", uncertain = false }
        end
        return false, "uncertain_write", { status = "review", uncertain = true }
    end
    activeBusinessTx[k] = cleanTag
    return true, nil, { status = "ok", uncertain = false }
end

-- Close a cross-domain business transaction intent AFTER all asset mutations (or full clean rollback) finish.
function S.finishBusinessTx(key, tag)
    local k = tostring(key or "")
    if k == "" then return false, "invalid_key", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then
        activeBusinessTx[k] = nil
        return false, sErr, { status = "review", uncertain = true }
    end
    local cleanTag = tostring(tag or activeBusinessTx[k] or "tx"):gsub("[\r\n]", "_")
    local ok, err = msWriteVerified(storage, S.businessTxPath(k), "CLOSED:" .. cleanTag)
    activeBusinessTx[k] = nil
    if not ok then
        return false, err or "uncertain_write", { status = "review", uncertain = true }
    end
    return true, nil, { status = "ok", uncertain = false }
end

-- Leave business transaction intent OPEN on disk (for manual audit) while releasing the in-process active flag.
function S.abortBusinessTx(key)
    local k = tostring(key or "")
    if k ~= "" then activeBusinessTx[k] = nil end
end

function S.isBusinessTxActive(key)
    local k = tostring(key or "")
    return k ~= "" and activeBusinessTx[k] ~= nil
end

-- Durable ModStorage settlement record so cross-medium ModData+ModStorage businesses
-- never close .biztx before a persistent settlement proof is on disk (P1-04).
function S.recordBusinessSettlement(domain, settlementId, payload)
    local d = "settlement_" .. tostring(domain or "tx")
    local id = tostring(settlementId or "")
    if id == "" then return false, "invalid_settlement_id", { status = "failed", uncertain = false } end
    local rec = type(payload) == "table" and payload or {}
    rec._settled = true
    local ok, err = S.saveSingle(d, id, rec)
    if not ok then
        return false, err or "settlement_write_failed", { status = "review", uncertain = true }
    end
    return true, nil, { status = "ok", uncertain = false }
end

-- Tri-state durable settlement query (P1-03):
--   "settled", rec, nil -> verified durable settlement record on disk
--   "absent",  nil, nil -> verified record does not exist on disk
--   "review",  nil, err -> storage / read / decode error; NEVER treat as "absent"
function S.lookupBusinessSettlement(domain, settlementId)
    local d = "settlement_" .. tostring(domain or "tx")
    local id = tostring(settlementId or "")
    if id == "" then return "review", nil, "invalid_settlement_id" end
    local rec, err = S.loadSingle(d, id)
    if err then
        return "review", nil, err
    end
    if rec == nil then
        return "absent", nil, nil
    end
    if type(rec) == "table" and rec._settled == true then
        return "settled", rec, nil
    end
    -- P1-05 (R5): An existing record on disk lacking _settled==true is malformed/abnormal -> "review"!
    return "review", nil, "invalid_settlement_record"
end

function S.hasBusinessSettlement(domain, settlementId)
    local st, rec, err = S.lookupBusinessSettlement(domain, settlementId)
    return st == "settled", st, err, rec
end

-- Unified exception-safe business transaction boundary (P1-06).
-- keys: string or array of canonical account keys.
-- fn(): returns outcome ("ok" | "failed" | "review"), ...results
-- Guarantees:
--   1. Opens .biztx on ALL keys before fn() executes.
--   2. Catches any Lua exception inside fn(), releases activeBusinessTx, preserves OPEN .biztx on disk,
--      and immediately locks all involved accounts via WH_Currency.lockForRecovery.
--   3. Checks every finishBusinessTx result on exit and locks any account whose close fails.
function S._resolveCurrencyMod()
    if type(WH_Currency) == "table" then return WH_Currency end
    if package and package.loaded and type(package.loaded["Core/WH_Currency"]) == "table" then
        return package.loaded["Core/WH_Currency"]
    end
    local okReq, mod = pcall(require, "Core/WH_Currency")
    if okReq and type(mod) == "table" then return mod end
    return nil
end

-- P1-01 (R9): Single fail-closed recovery-lock gate for ALL asset-mutating entry points.
-- If WH_Currency is unavailable or throws, ALWAYS fail closed (return true = locked).
function S.isAccountRecoveryLocked(accountKey)
    local k = tostring(accountKey or "")
    if k == "" then return true end
    local curMod = S._resolveCurrencyMod()
    if not curMod or type(curMod.isRecoveryLocked) ~= "function" then
        return true
    end
    local okChk, locked = pcall(curMod.isRecoveryLocked, k)
    if not okChk or locked == true then
        return true
    end
    return false
end

function S.runBusinessTx(keys, tag, fn)
    local list = {}
    local seen = {}
    if type(keys) == "string" then
        if keys ~= "" then list[1] = keys; seen[keys] = true end
    elseif type(keys) == "table" then
        for i = 1, #keys do
            local k = tostring(keys[i] or "")
            if k ~= "" and not seen[k] then
                seen[k] = true
                list[#list + 1] = k
            end
        end
    end
    if #list == 0 then
        return false, "invalid_key", { status = "failed", uncertain = false }
    end
    table.sort(list)

    local function lockAccount(k, reason)
        local curMod = S._resolveCurrencyMod()
        if curMod and type(curMod.lockForRecovery) == "function" then
            pcall(curMod.lockForRecovery, k, reason)
        end
    end

    -- P1-01 (R9): Fail-closed unified recovery-lock pre-check across ALL business transactions.
    for i = 1, #list do
        if S.isAccountRecoveryLocked(list[i]) then
            return false, "recovery_locked", { status = "review", uncertain = false }
        end
    end

    local opened = {}
    for i = 1, #list do
        local k = list[i]
        local okB, errB, metaB = S.beginBusinessTx(k, tag)
        if not okB then
            if metaB and metaB.status == "review" then
                lockAccount(k, "biztx_begin_review:" .. tostring(tag))
            end
            for j = 1, #opened do
                local okC = S.finishBusinessTx(opened[j], tag)
                if not okC then
                    lockAccount(opened[j], "biztx_close_failed:" .. tostring(tag))
                end
            end
            return false, errB or "biztx_begin_failed", metaB or { status = "failed", uncertain = false }
        end
        opened[#opened + 1] = k
    end

    local okRun, outcome, r1, r2, r3 = pcall(fn)
    if not okRun then
        print("[WH_Storage] CRITICAL: uncaught exception inside business tx (" .. tostring(tag) .. "): " .. tostring(outcome))
        for i = 1, #opened do
            S.abortBusinessTx(opened[i])
            lockAccount(opened[i], "biztx_exception:" .. tostring(tag))
        end
        return false, "biztx_exception", { status = "review", uncertain = true, error = tostring(outcome) }
    end

    if outcome == "review" then
        for i = 1, #opened do
            S.abortBusinessTx(opened[i])
            lockAccount(opened[i], "biztx_review:" .. tostring(tag))
        end
        return false, r1 or "biztx_review", { status = "review", uncertain = true }, r2, r3
    end

    local allClosed = true
    for i = 1, #opened do
        local okC = S.finishBusinessTx(opened[i], tag)
        if not okC then
            allClosed = false
            lockAccount(opened[i], "biztx_close_failed:" .. tostring(tag))
        end
    end
    if not allClosed then
        return false, "biztx_close_failed", { status = "review", uncertain = true }, r1, r2
    end
    return outcome == "ok", r1, { status = outcome == "ok" and "ok" or "failed", uncertain = false }, r2, r3
end

-- Admin helper: clear any persisted OPEN business-tx intent after audit.
function S.clearBusinessTx(key)
    local k = tostring(key or "")
    if k == "" then return false, "invalid_key" end
    local storage, sErr = openStorage()
    if not storage then return false, sErr end
    local ex, exErr = msExists(storage, S.businessTxPath(k))
    if exErr then return false, exErr end
    activeBusinessTx[k] = nil
    if not ex then return true, nil end
    local ok, err = msWriteVerified(storage, S.businessTxPath(k), "CLOSED:admin_cleared")
    if not ok then return false, err or "storage_io_error" end
    return true, nil
end

-- Persist an explicit recovery lock in <domain>/<key>.tx so it survives restarts without touching dual-slot data.
function S.setPersistentLock(domain, key, reason)
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end
    local payload = "LOCKED:" .. tostring(reason or "manual_lock"):gsub("[\r\n]", "_")
    local ok, err, unc = msWriteVerified(storage, S.txPath(domain, key), payload)
    if ok then
        return true, nil, { status = "ok", uncertain = false }
    end
    return false, err, { status = unc and "review" or "failed", uncertain = unc == true }
end

-- Load from A/B dual-slot ModStorage with .migrated marker, .tx Write-Ahead Intent, and .biztx verification.
-- Returns: row (table or nil), err (string or nil), meta ({ source, migrated, recoveredFromOlderSlot, persistedLock, lockReason })
function S.loadDualSlot(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr, nil end

    local migrated, mErr = msExists(storage, S.markerPath(domain, key))
    if mErr then return nil, mErr, nil end

    local bizLocked, bizReason, bizErr = readBusinessTxLock(storage, key)
    if bizErr then return nil, bizErr, nil end

    local txRaw, txReadState = msRead(storage, S.txPath(domain, key))
    if txReadState == "io_error" then
        return nil, "storage_io_error", nil
    end
    local txMissing = (txReadState == "missing")
    local txState, txSeq, txLockReason = "missing", nil, nil
    local txPersistedLock = false
    if not txMissing then
        if txReadState == "empty" then
            txState = "corrupt"
            txPersistedLock = true
            txLockReason = "tx_state_corrupt"
        else
            txState, txSeq, txLockReason = parseTxState(txRaw)
            if txState ~= "ok" then
                txPersistedLock = true
            end
        end
    end

    if bizLocked and not txPersistedLock then
        txPersistedLock = true
        txLockReason = bizReason
    end

    local best = nil
    local missingCount = 0
    local ioErrorCount = 0
    local damageCount = 0

    for slot = 0, 1 do
        local raw, rState = msRead(storage, S.slotPath(domain, key, slot))
        if rState == "missing" then
            missingCount = missingCount + 1
        elseif rState == "io_error" then
            ioErrorCount = ioErrorCount + 1
            damageCount = damageCount + 1
        elseif rState == "empty" then
            damageCount = damageCount + 1
        elseif raw == TOMBSTONE_PAYLOAD then
            damageCount = damageCount + 1
        elseif raw then
            local ok, row = pcall(J.decode, raw)
            local valid = ok and type(row) == "table"
                and tostring(row._key) == tostring(key)
                and type(row._seq) == "number" and row._seq >= 0
                and (row._seq % 2) == slot
            if valid then
                if not best or row._seq > best._seq then
                    best = row
                end
            else
                damageCount = damageCount + 1
            end
        else
            damageCount = damageCount + 1
        end
    end

    if best then
        local missingEstablishedSlot = (migrated == true and missingCount > 0)
        local recoveredFromOlderSlot = (damageCount > 0) or missingEstablishedSlot
        if not txMissing and not txPersistedLock and txSeq ~= best._seq then
            txPersistedLock = true
            txLockReason = "tx_seq_mismatch"
        end
        if not migrated then
            if missingCount > 0 then
                local nextSeq = (tonumber(best._seq) or 0) + 1
                best._seq = nextSeq
                local okEnc, enc = pcall(J.encode, best)
                if not okEnc then
                    best._seq = nextSeq - 1
                    return nil, "encode_error", { source = "modstorage", migrated = false }
                end
                local pOk, pErr = msWriteVerified(storage, S.slotPath(domain, key, nextSeq % 2), enc)
                if not pOk then
                    best._seq = nextSeq - 1
                    return nil, pErr or "migration_incomplete", { source = "modstorage", migrated = false }
                end
            end
            local mOk, mkErr = msWriteVerified(storage, S.markerPath(domain, key), "1")
            if not mOk then
                return nil, mkErr or "migration_marker_write_failed", { source = "modstorage", migrated = false }
            end
            if not txPersistedLock then
                msWriteVerified(storage, S.txPath(domain, key), "OK:" .. tostring(best._seq))
            end
        end
        return best, nil, {
            source = "modstorage",
            migrated = true,
            recoveredFromOlderSlot = recoveredFromOlderSlot,
            persistedLock = txPersistedLock,
            lockReason = txLockReason,
        }
    end

    if migrated or missingCount < 2 then
        return nil, (ioErrorCount > 0 and "storage_io_error" or "corrupt_save"), {
            source = "modstorage",
            migrated = migrated,
            persistedLock = txPersistedLock,
            lockReason = txLockReason,
        }
    end

    if txPersistedLock or (not txMissing and txSeq ~= 0) then
        return nil, "corrupt_save", {
            source = "modstorage",
            migrated = false,
            persistedLock = true,
            lockReason = txLockReason or "tx_seq_mismatch",
        }
    end

    return nil, nil, {
        source = "fresh",
        migrated = false,
        recoveredFromOlderSlot = false,
        persistedLock = false,
        lockReason = nil,
    }
end

-- Atomically write to alternating A/B slot with Write-Ahead Intent (<key>.tx) and read-back verification.
-- Unified tri-state return: ok (bool), err (string|nil), meta ({ status = "ok"|"failed"|"review", uncertain = bool })
function S.saveDualSlot(domain, key, row, initBoth)
    if type(row) ~= "table" then return false, "invalid_row", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end

    row._key = tostring(key)
    local prevSeq = tonumber(row._seq) or 0
    local txPath = S.txPath(domain, key)

    if not initBoth then
        local targetSeq = prevSeq + 1
        row._seq = targetSeq
        local okEnc, encoded = pcall(J.encode, row)
        if not okEnc then
            row._seq = prevSeq
            return false, "encode_error", { status = "failed", uncertain = false }
        end

        -- Phase 1: Persist Write-Ahead Intent BEFORE touching the target A/B slot.
        local txOk, txErr, txUnc = msWriteVerified(storage, txPath, "PENDING:" .. tostring(targetSeq))
        if not txOk then
            row._seq = prevSeq
            if not txUnc then
                return false, txErr or "storage_io_error", { status = "failed", uncertain = false }
            end
            local restoreOk = msWriteVerified(storage, txPath, "OK:" .. tostring(prevSeq))
            if restoreOk then
                return false, txErr or "storage_io_error", { status = "failed", uncertain = false }
            end
            return false, "uncertain_write", { status = "review", uncertain = true }
        end

        -- Phase 2: Write target A/B slot and verify read-back.
        local ok, err, uncertain = msWriteVerified(storage, S.slotPath(domain, key, targetSeq % 2), encoded)
        if not ok then
            row._seq = prevSeq
            if not uncertain then
                local restoreOk = msWriteVerified(storage, txPath, "OK:" .. tostring(prevSeq))
                if restoreOk then
                    return false, err or "storage_io_error", { status = "failed", uncertain = false }
                end
                return false, "uncertain_write", { status = "review", uncertain = true }
            end
            return false, "uncertain_write", { status = "review", uncertain = true }
        end

        -- Phase 3: Mark transaction cleanly committed in .tx.
        local commitOk = msWriteVerified(storage, txPath, "OK:" .. tostring(targetSeq))
        if not commitOk then
            return false, "uncertain_write", { status = "review", uncertain = true }
        end
        return true, nil, { status = "ok", uncertain = false }
    end

    -- initBoth = true (initial migration / dual-slot bootstrap)
    local seq1 = prevSeq + 1
    local seq2 = prevSeq + 2
    row._seq = seq1
    local okEnc1, encoded1 = pcall(J.encode, row)
    if not okEnc1 then
        row._seq = prevSeq
        return false, "encode_error", { status = "failed", uncertain = false }
    end
    row._seq = seq2
    local okEnc2, encoded2 = pcall(J.encode, row)
    if not okEnc2 then
        row._seq = prevSeq
        return false, "encode_error", { status = "failed", uncertain = false }
    end

    local txOk, txErr, txUnc = msWriteVerified(storage, txPath, "PENDING:" .. tostring(seq2))
    if not txOk then
        row._seq = prevSeq
        if not txUnc then
            return false, txErr or "storage_io_error", { status = "failed", uncertain = false }
        end
        local restoreOk = msWriteVerified(storage, txPath, "OK:" .. tostring(prevSeq))
        if restoreOk then
            return false, txErr or "storage_io_error", { status = "failed", uncertain = false }
        end
        return false, "uncertain_write", { status = "review", uncertain = true }
    end

    local ok1, err1, unc1 = msWriteVerified(storage, S.slotPath(domain, key, seq1 % 2), encoded1)
    if not ok1 then
        row._seq = prevSeq
        if not unc1 then
            local restoreOk = msWriteVerified(storage, txPath, "OK:" .. tostring(prevSeq))
            if restoreOk then
                return false, err1 or "storage_io_error", { status = "failed", uncertain = false }
            end
        end
        return false, "uncertain_write", { status = "review", uncertain = true }
    end

    local ok2 = msWriteVerified(storage, S.slotPath(domain, key, seq2 % 2), encoded2)
    if not ok2 then
        row._seq = prevSeq
        return false, "uncertain_write", { status = "review", uncertain = true }
    end

    local mOk = msWriteVerified(storage, S.markerPath(domain, key), "1")
    if not mOk then
        row._seq = prevSeq
        return false, "uncertain_write", { status = "review", uncertain = true }
    end

    local commitOk = msWriteVerified(storage, txPath, "OK:" .. tostring(seq2))
    if not commitOk then
        return false, "uncertain_write", { status = "review", uncertain = true }
    end

    return true, nil, { status = "ok", uncertain = false }
end

function S.loadSingle(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr end
    local raw, rState = msRead(storage, S.singlePath(domain, key))
    if rState == "missing" then return nil, nil end
    if rState then return nil, rState end
    local ok, data = pcall(J.decode, raw)
    if not ok or type(data) ~= "table" then return nil, "corrupt_save" end
    return data, nil
end

function S.saveSingle(domain, key, data)
    if type(data) ~= "table" then return false, "invalid_data", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end
    local okEnc, encoded = pcall(J.encode, data)
    if not okEnc then return false, "encode_error", { status = "failed", uncertain = false } end
    local ok, err, unc = msWriteVerified(storage, S.singlePath(domain, key), encoded)
    if ok then
        return true, nil, { status = "ok", uncertain = false }
    end
    return false, err, { status = unc and "review" or "failed", uncertain = unc == true }
end

return S
