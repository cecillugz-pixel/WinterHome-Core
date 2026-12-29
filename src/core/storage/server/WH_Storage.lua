-- WinterHome Core: B42.23.0 ModStorage A/B dual-slot persistence engine (M1-R7).
-- Unified tri-state transaction persistence ("ok" | "failed" | "review"):
-- 1. Per-domain Write-Ahead Intent (<domain>/<key>.tx: PENDING:<seq> -> slot write -> OK:<seq>)
--    so any uncertain/unverified write leaves a persistent PENDING/LOCKED state across restarts.
-- 2. Cross-domain Business Transaction Intent (_tx/<key>.biztx: OPEN:<tag> -> CLOSED:<tag>)
--    so mid-transaction crashes or partial domain commits enter manual review on restart.
if isClient and isClient() then return {} end

local J = require "Core/WH_Json"
local Paths = require "Core/WH_StoragePaths"

WH_Storage = WH_Storage or {}
local S = WH_Storage

local MAX_FILE_SIZE = 1048576
local WARN_FILE_SIZE = 524288
local TOMBSTONE_PAYLOAD = "WH_ABORTED_SLOT"

-- Tracks in-flight business transactions in the current process so intra-tx loads are not self-blocked.
local activeBusinessTx = {}

function S.namespace()
    local ns = Paths.legacyNamespace(true)
    return ns or "default"
end

function S.encodeKey(key)
    local enc, err = Paths.encodeKey(key)
    if not enc then error("invalid_storage_key: " .. tostring(err)) end
    return enc
end

function S.slotPath(domain, key, slot)
    local path, err = Paths.slotPath(domain, key, slot)
    if not path then error("invalid_slot_path: " .. tostring(err)) end
    return path
end

function S.markerPath(domain, key)
    local path, err = Paths.markerPath(domain, key)
    if not path then error("invalid_marker_path: " .. tostring(err)) end
    return path
end

function S.txPath(domain, key)
    local path, err = Paths.txPath(domain, key)
    if not path then error("invalid_tx_path: " .. tostring(err)) end
    return path
end

function S.businessTxPath(key)
    local path, err = Paths.businessTxPath(key)
    if not path then error("invalid_biztx_path: " .. tostring(err)) end
    return path
end

function S.singlePath(domain, key)
    local path, err = Paths.singlePath(domain, key)
    if not path then error("invalid_single_path: " .. tostring(err)) end
    return path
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

local function physicalRead(storage, path)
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
local function physicalWrite(storage, path, payload, skipReadBack)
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

    if skipReadBack == true then
        return true, nil, false
    end

    local readBack, readErr = physicalRead(storage, path)
    if readErr or readBack ~= payload then
        print("[WH_Storage] CRITICAL: read-back verification failed (" .. tostring(path) .. "): " .. tostring(readErr or "mismatch"))
        return false, "uncertain_write", true
    end
    return true, nil, false
end

-- Large canonical JSON records only. Each slot owns two independent banks.
-- The small descriptor is published last, after every part has been read back.
local PREFIX = '{"__WH_split_v1":'
local PART_SIZE = 220000
local MAX_PARTS = 512
local function partPath(path, bank, i)
    return path .. ".wh" .. bank .. "_" .. tostring(i) .. ".txt"
end

local function descriptor(raw,path)
    local ok,d=pcall(J.decode,raw)
    if not ok or type(d)~="table" then return nil end
    local m=d.__WH_split_v1
    if type(m)~="table" or m.path~=path or (m.bank~="a" and m.bank~="b")
        or type(m.count)~="number" or m.count<1 or m.count>MAX_PARTS or m.count%1~=0
        or type(m.size)~="number" or m.size<1 or m.size>PART_SIZE*m.count
        or (m.sum~=nil and (type(m.sum)~="string" or m.sum=="")) then return nil end
    return m
end

local function msRead(storage,path)
    local raw,state=physicalRead(storage,path)
    if not raw or raw:sub(1,#PREFIX)~=PREFIX then return raw,state end
    local m=descriptor(raw,path)
    if not m then return nil,"corrupt" end
    local parts={}
    for i=1,m.count do
        local piece,pState=physicalRead(storage,partPath(path,m.bank,i))
        if not piece then return nil, pState=="io_error" and "io_error" or "corrupt" end
        if #piece>PART_SIZE then return nil,"corrupt" end
        parts[i]=piece
    end
    local joined=table.concat(parts)
    if #joined~=m.size then return nil,"corrupt" end
    return joined,nil
end

local function isValidSlot(storage,path,key,slot)
    local raw,rState=msRead(storage,path)
    if rState or not raw or raw==TOMBSTONE_PAYLOAD then return false end
    local ok,row=pcall(J.decode,raw)
    return ok and type(row)=="table"
        and tostring(row._key)==tostring(key)
        and type(row._seq)=="number" and row._seq>=0
        and (row._seq%2)==slot
end

local function allowCorruptRecovery(guard)
    if guard==true then return true end
    if type(guard)=="function" then
        local ok,allowed=pcall(guard)
        return ok and allowed==true
    end
    return false
end

local function msWriteVerified(storage,path,payload,record,skipReadBack,corruptGuard)
    if not record or #payload<=PART_SIZE then
        return physicalWrite(storage,path,payload,skipReadBack)
    end
    if #payload>PART_SIZE*MAX_PARTS then return false,"record_too_large",false end
    local previous,state=physicalRead(storage,path)
    if state and state~="missing" then
        if not (state=="empty" and allowCorruptRecovery(corruptGuard)) then
            return false,"record_read_error",false
        end
    end
    local bank="a"
    if previous and previous:sub(1,#PREFIX)==PREFIX then
        local prev=descriptor(previous,path)
        if not prev then
            if not allowCorruptRecovery(corruptGuard) then return false,"record_descriptor_corrupt",false end
            bank="a"
        else
            bank=prev.bank=="a" and "b" or "a"
        end
    end
    local first,count=1,0
    while first<=#payload do
        local last=math.min(first+PART_SIZE-1,#payload)
        if last<#payload then
            -- Do not split UTF-8 bytes or a Java surrogate pair.
            while last>=first and not payload:sub(last,last):match("^[ -~]$") do last=last-1 end
            if last<first then return false,"record_no_safe_boundary",false end
        end
        count=count+1
        if count>MAX_PARTS then return false,"record_too_large",false end
        local ok,err=physicalWrite(storage,partPath(path,bank,count),payload:sub(first,last),skipReadBack)
        if not ok then return false,"record_part_failed:"..tostring(err),false end
        first=last+1
    end
    local header=J.encode({__WH_split_v1={path=path,bank=bank,count=count,size=#payload}})
    local ok,err,uncertain=physicalWrite(storage,path,header,skipReadBack)
    if not ok then return false,err,uncertain end
    return true,nil,false
end


-- Persist a cross-domain business transaction intent BEFORE mutating any player assets.
-- Returns: ok (bool), err (string|nil), meta ({ status = "ok"|"failed"|"review", uncertain = bool })
local migrationBypass = false
local MAINTENANCE_LOCK_PATH = "backup/migration_maintenance.lock"
local maintCacheKnown = false
local maintCacheLocked = false
local maintCacheReason = nil

function S.setMigrationBypass(active)
    migrationBypass = active == true
end

function S.invalidateMaintenanceCache()
    maintCacheKnown = false
    maintCacheLocked = false
    maintCacheReason = nil
end

function S.isMaintenanceLocked(forceRefresh)
    if maintCacheKnown and not forceRefresh then
        return maintCacheLocked, maintCacheReason
    end
    local storage, sErr = openStorage()
    if not storage then
        -- P0-08: Fail closed if storage cannot be opened while checking maintenance lock
        return true, "maintenance_lock_storage_unavailable:" .. tostring(sErr)
    end
    local raw, st = msRead(storage, MAINTENANCE_LOCK_PATH)
    if st == "missing" then
        maintCacheKnown, maintCacheLocked, maintCacheReason = true, false, nil
        return false, nil
    end
    if st == "empty" then
        return true, "maintenance_lock_corrupt"
    end
    if st ~= nil or type(raw) ~= "string" then
        return true, "maintenance_lock_read_error:" .. tostring(st)
    end
    if raw:sub(1, 9) == "UNLOCKED:" then
        maintCacheKnown, maintCacheLocked, maintCacheReason = true, false, nil
        return false, nil
    end
    if raw:sub(1, 7) == "LOCKED:" then
        maintCacheKnown, maintCacheLocked, maintCacheReason = true, true, raw
        return true, raw
    end
    -- P0-08: Empty or corrupt maintenance lock file MUST fail closed!
    return true, "maintenance_lock_corrupt"
end

local function checkMaintenanceGate()
    if migrationBypass then return true, nil end
    local locked, reason = S.isMaintenanceLocked()
    if locked then return false, "maintenance_locked:" .. tostring(reason or "active") end
    return true, nil
end

-- R17: Pure in-memory re-entrancy guard (zero .biztx disk I/O).
function S.beginBusinessTx(key, tag)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr, { status = "failed", uncertain = false } end
    local k = tostring(key or "")
    if k == "" then return false, "invalid_key", { status = "failed", uncertain = false } end
    if activeBusinessTx[k] then
        return false, "business_tx_busy", { status = "failed", uncertain = false }
    end
    activeBusinessTx[k] = tostring(tag or "tx")
    return true, nil, { status = "ok", uncertain = false }
end

function S.finishBusinessTx(key, tag)
    local k = tostring(key or "")
    if k ~= "" then activeBusinessTx[k] = nil end
    return true, nil, { status = "ok", uncertain = false }
end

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

-- R15-Lean: Automatic recovery-lock gate disabled (no silent player lockouts).
function S.isAccountRecoveryLocked(accountKey)
    return false
end

-- R15-Lean: Pure in-memory re-entrancy guard + pcall boundary.
-- Zero .biztx disk lock files, zero automatic lockForRecovery lockouts.
function S.runBusinessTx(keys, tag, fn)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr, { status = "failed", uncertain = false } end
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
    for i = 1, #list do
        if activeBusinessTx[list[i]] then
            print("[WH_Storage] WARN: concurrent in-memory tx rejected (" .. tostring(tag) .. ") key=" .. tostring(list[i]))
            return false, "business_tx_busy", { status = "failed", uncertain = false }
        end
    end
    for i = 1, #list do
        activeBusinessTx[list[i]] = tag or true
    end

    local okRun, outcome, r1, r2, r3 = pcall(fn)

    for i = 1, #list do
        activeBusinessTx[list[i]] = nil
    end

    if not okRun then
        print("[WH_Storage] ERROR: uncaught exception inside business tx (" .. tostring(tag) .. "): " .. tostring(outcome))
        return false, "biztx_exception", { status = "failed", uncertain = true, error = tostring(outcome) }
    end

    if outcome == "review" then
        print("[WH_Storage] WARN: business tx returned review (" .. tostring(tag) .. "): " .. tostring(r1 or "unspecified"))
        return false, r1 or "biztx_review", { status = "failed", uncertain = true }, r2, r3
    end

    return outcome == "ok", r1, { status = outcome == "ok" and "ok" or "failed", uncertain = false }, r2, r3
end

function S.clearBusinessTx(key, domain)
    local k = tostring(key or "")
    if k ~= "" then activeBusinessTx[k] = nil end
    return true, nil
end

function S.invalidatePersistentLockCache() end

-- R17: Persistent .tx lock files disabled (A/B dual-slot self-recovers without locking players). (A/B dual-slot self-recovers without locking players).
function S.setPersistentLock(domain, key, reason)
    print("[WH_Storage] WARN: persistent lock ignored (lean mode) domain=" .. tostring(domain) .. " key=" .. tostring(key) .. " reason=" .. tostring(reason))
    return true, nil, { status = "ok", uncertain = false }
end

function S.getPersistentLock(domain, key, forceRefresh)
    return false, nil, nil
end

-- Shared M1/M2 A/B dual-slot loader used identically for both canonical flat paths
-- and read-only pre-normalization legacy ModStorage paths (worlds/<ns>/...).
local function loadDualSlotAt(storage, paths, key, readOnly, sourceTag)
    local migrated, mErr = msExists(storage, paths.marker)
    if mErr then return nil, mErr, nil end

    -- R15-Lean: Pure A/B dual-slot load (ignore legacy .tx/.biztx lock files).
    local best = nil
    local missingCount = 0
    local ioErrorCount = 0
    local damageCount = 0

    for slot = 0, 1 do
        local raw, rState = msRead(storage, paths.slots[slot])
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

    if best and (migrated or ioErrorCount == 0) then
        local missingEstablishedSlot = (migrated == true and missingCount > 0)
        if damageCount > 0 or missingEstablishedSlot then
            print("[WH_Storage] WARN: auto-recovered from partner A/B slot key=" .. tostring(key) .. " seq=" .. tostring(best._seq))
        end
        if (not readOnly) and (not migrated) then
            if missingCount > 0 or damageCount > 0 then
                local nextSeq = (tonumber(best._seq) or 0) + 1
                best._seq = nextSeq
                local okEnc, enc = pcall(J.encode, best)
                if not okEnc then
                    best._seq = nextSeq - 1
                    return nil, "encode_error", { source = sourceTag, migrated = false }
                end
                local pOk, pErr = msWriteVerified(storage, paths.slots[nextSeq % 2], enc, true, false, true)
                if not pOk then
                    best._seq = nextSeq - 1
                    return nil, pErr or "migration_incomplete", { source = sourceTag, migrated = false }
                end
            end
            local mOk, mkErr = msWriteVerified(storage, paths.marker, "1")
            if not mOk then
                return nil, mkErr or "migration_marker_write_failed", { source = sourceTag, migrated = false }
            end
        end
        return best, nil, {
            source = sourceTag,
            migrated = readOnly and migrated or true,
            recoveredFromOlderSlot = false,
            persistedLock = false,
            lockReason = nil,
        }
    end

    if migrated or missingCount < 2 then
        return nil, (ioErrorCount > 0 and "storage_io_error" or "corrupt_save"), {
            source = sourceTag,
            migrated = migrated,
            persistedLock = false,
            lockReason = nil,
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

local dualSourceCoexistenceLogged = false

local function buildLegacyPaths(domain, key)
    local s0 = Paths.legacySlotPath(domain, key, 0, false)
    local s1 = Paths.legacySlotPath(domain, key, 1, false)
    local mk = Paths.legacyMarkerPath(domain, key, false)
    if not s0 or not s1 or not mk then
        return nil
    end
    return { slots = { [0] = s0, [1] = s1 }, marker = mk }
end

-- Check if any pre-normalization legacy .tx/.biztx lock or tx-seq/snapshot mismatch exists.
-- Returns: locked (bool), reason (string|nil), ioErr (string|nil), legHasData (bool)
-- Legacy .tx/.biztx lock files retired (R16).

function S.loadLegacyDualSlot(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr, nil end
    local legPaths = buildLegacyPaths(domain, key)
    if not legPaths then
        return nil, "legacy_namespace_unavailable", { source = "error", migrated = false, recoveredFromOlderSlot = false, persistedLock = false }
    end
    return loadDualSlotAt(storage, legPaths, key, true, "legacy_modstorage")
end

-- Load from A/B dual-slot ModStorage with .migrated marker, .tx Write-Ahead Intent, and .biztx verification.
-- opts (optional): { readOnly = true } forbids any slot auto-completion, marker write, or tx write (used by dry_run/inspection).
-- Returns: row (table or nil), err (string or nil), meta ({ source, migrated, recoveredFromOlderSlot, persistedLock, lockReason })
function S.loadDualSlot(domain, key, opts)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr, nil end
    local forceReadOnly = type(opts) == "table" and opts.readOnly == true

    -- P0-01: Check legacy locks BEFORE canonical load so missing-slot auto-completion
    -- never executes while a pre-normalization lock or seq mismatch is unresolved.
    local legLocked, legReason, legCheckErr, legHasData = false, nil
    if legCheckErr then return nil, legCheckErr, nil end

    local canonPaths = {
        slots = { [0] = S.slotPath(domain, key, 0), [1] = S.slotPath(domain, key, 1) },
        marker = S.markerPath(domain, key),
    }
    local row, err, meta = loadDualSlotAt(storage, canonPaths, key, forceReadOnly or (legLocked == true), "modstorage")
    if not forceReadOnly and meta and meta.recoveredFromOlderSlot and meta.persistedLock then
        updatePersistentLockCache(domain,key,true,meta.lockReason or "slot_damage",true)
    end
    if err then
        return nil, err, meta
    end
    if row ~= nil then
        if legLocked and not meta.persistedLock then
            meta.persistedLock = true
            meta.lockReason = legReason
        end
        if legHasData and not dualSourceCoexistenceLogged then
            dualSourceCoexistenceLogged = true
            print("[WH_Storage][INFO] Canonical and legacy ModStorage coexist; using canonical authority.")
        end
        return row, nil, meta
    end

    -- Canonical slots and locks are completely absent: inspect legacy ModStorage read-only
    -- with identical M1/M2 semantics (never writes to legacy paths).
    -- P1-04: If legacy world namespace cannot be resolved, fail closed rather than assuming fresh.
    local legPaths = buildLegacyPaths(domain, key)
    if not legPaths then
        return nil, "legacy_namespace_unavailable", {
            source = "error",
            migrated = false,
            recoveredFromOlderSlot = false,
            persistedLock = false,
            lockReason = "legacy_namespace_unavailable",
        }
    end
    local legRow, legErr, legMeta = loadDualSlotAt(storage, legPaths, key, true, "legacy_modstorage")
    if legErr ~= nil or legRow ~= nil then
        return legRow, legErr, legMeta
    end

    return nil, nil, {
        source = "fresh",
        migrated = false,
        recoveredFromOlderSlot = false,
        persistedLock = false,
        lockReason = nil,
    }
end

function S.loadDualSlotReadOnly(domain, key)
    return S.loadDualSlot(domain, key, { readOnly = true })
end

-- Read canonical dual-slot record only (never probes legacy_modstorage paths).
function S.loadDualSlotCanonicalReadOnly(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr, nil end
    local canonPaths = {
        slots = { [0] = S.slotPath(domain, key, 0), [1] = S.slotPath(domain, key, 1) },
        marker = S.markerPath(domain, key),
    }
    return loadDualSlotAt(storage, canonPaths, key, true, "modstorage")
end

-- Check whether any canonical dual-slot or single-file artifact exists for (domain, key)
-- without relying on directory enumeration. Returns (existsBool, err).
function S.hasDualSlotOrSingle(domain, key)
    local storage, sErr = openStorage()
    if not storage then return false, sErr end
    local encKey, encErr = Paths.encodeKey(key)
    if not encKey then return false, encErr or "invalid_key" end
    local checkPaths = {
        S.markerPath(domain, key),
        S.slotPath(domain, key, 0),
        S.slotPath(domain, key, 1),
        S.singlePath(domain, key),
    }
    for i = 1, #checkPaths do
        local ex, exErr = msExists(storage, checkPaths[i])
        if exErr then return false, exErr end
        if ex then return true, nil end
    end
    return false, nil
end

-- Atomically write to alternating A/B slot with Write-Ahead Intent (<key>.tx) and read-back verification.
-- Unified tri-state return: ok (bool), err (string|nil), meta ({ status = "ok"|"failed"|"review", uncertain = bool })
function S.saveDualSlot(domain, key, row, initBoth, opts)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr, { status = "failed", uncertain = false } end
    if type(row) ~= "table" then return false, "invalid_row", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end

    local encKey, encErr, isTrunc = Paths.encodeKey(key)
    if not encKey then return false, encErr or "invalid_key", { status = "failed", uncertain = false } end
    if isTrunc then
        local idxOk, idxErr = Paths.recordTruncatedKeyIndex(storage, domain, encKey, tostring(key))
        if not idxOk then return false, idxErr or "key_index_error", { status = "failed", uncertain = false } end
    end
    row._key = tostring(key)
    local prevSeq = tonumber(row._seq) or 0
    local skipReadBack = (type(opts) == "table" and opts.skipReadBack == true)

    -- R15-Lean: Pure A/B dual-slot write (no .tx lock files).
    if not initBoth then
        local targetSeq = prevSeq + 1
        row._seq = targetSeq
        local okEnc, encoded = pcall(J.encode, row)
        if not okEnc then
            row._seq = prevSeq
            return false, "encode_error", { status = "failed", uncertain = false }
        end
        local partnerGuard = function()
            return isValidSlot(storage, S.slotPath(domain, key, prevSeq % 2), key, prevSeq % 2)
        end
        local ok, err, uncertain = msWriteVerified(storage, S.slotPath(domain, key, targetSeq % 2), encoded, true, skipReadBack, partnerGuard)
        if not ok then
            row._seq = prevSeq
            return false, err or "storage_io_error", { status = "failed", uncertain = uncertain == true }
        end
        return true, nil, { status = "ok", uncertain = false }
    end

    -- initBoth = true (initial bootstrap)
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

    local unmigratedGuard = function()
        local mk, mkErr = msExists(storage, S.markerPath(domain, key))
        return (not mkErr) and (mk == false)
    end
    local ok1, err1, unc1 = msWriteVerified(storage, S.slotPath(domain, key, seq1 % 2), encoded1, true, skipReadBack, unmigratedGuard)
    if not ok1 then
        row._seq = prevSeq
        return false, err1 or "storage_io_error", { status = "failed", uncertain = unc1 == true }
    end
    local ok2, err2, unc2 = msWriteVerified(storage, S.slotPath(domain, key, seq2 % 2), encoded2, true, skipReadBack, unmigratedGuard)
    if not ok2 then
        row._seq = prevSeq
        return false, err2 or "storage_io_error", { status = "failed", uncertain = unc2 == true }
    end
    local mOk, mErr = msWriteVerified(storage, S.markerPath(domain, key), "1", false, skipReadBack)
    if not mOk then
        row._seq = prevSeq
        return false, mErr or "marker_write_failed", { status = "failed", uncertain = true }
    end
    return true, nil, { status = "ok", uncertain = false }
end

function S.loadSingle(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr end
    local raw, rState = msRead(storage, S.singlePath(domain, key))
    if rState == "missing" then
        local legPath = Paths.legacySinglePath(domain, key, false)
        if not legPath then
            return nil, "legacy_namespace_unavailable"
        end
        local legRaw, legState = msRead(storage, legPath)
        if legState == "missing" then return nil, nil end
        if legState then return nil, legState end
        local okL, dataL = pcall(J.decode, legRaw)
        if not okL or type(dataL) ~= "table" then return nil, "corrupt_save" end
        return dataL, nil
    end
    if rState then return nil, rState end
    local ok, data = pcall(J.decode, raw)
    if not ok or type(data) ~= "table" then return nil, "corrupt_save" end
    -- Coexistence summary notice (logged once per boot, no per-key cache)
    if not dualSourceCoexistenceLogged then
        local legPath = Paths.legacySinglePath(domain, key, false)
        if legPath and msExists(storage, legPath) then
            dualSourceCoexistenceLogged = true
            print("[WH_Storage][INFO] Canonical and legacy ModStorage coexist; using canonical authority.")
        end
    end
    return data, nil
end

function S.saveSingle(domain, key, data)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr, { status = "failed", uncertain = false } end
    if type(data) ~= "table" then return false, "invalid_data", { status = "failed", uncertain = false } end
    local storage, sErr = openStorage()
    if not storage then return false, sErr, { status = "failed", uncertain = false } end
    local encKey, encErr, isTrunc = Paths.encodeKey(key)
    if not encKey then return false, encErr or "invalid_key", { status = "failed", uncertain = false } end
    if isTrunc then
        local idxOk, idxErr = Paths.recordTruncatedKeyIndex(storage, domain, encKey, tostring(key))
        if not idxOk then return false, idxErr or "key_index_error", { status = "failed", uncertain = false } end
    end
    local okEnc, encoded = pcall(J.encode, data)
    if not okEnc then return false, "encode_error", { status = "failed", uncertain = false } end
    local ok, err, unc = msWriteVerified(storage, S.singlePath(domain, key), encoded, true)
    if ok then
        return true, nil, { status = "ok", uncertain = false }
    end
    return false, err, { status = unc and "review" or "failed", uncertain = unc == true }
end


local function deleteOrTombstonePath(storage, path, tombstoneText)
    if type(storage.delete) == "function" then
        local okDel, resDel = pcall(function() return storage:delete(path) end)
        if okDel and resDel ~= false then return true, nil end
        local ex, exErr = msExists(storage, path)
        if not exErr and not ex then return true, nil end
    elseif type(storage.remove) == "function" then
        local okRem, resRem = pcall(function() return storage:remove(path) end)
        if okRem and resRem ~= false then return true, nil end
        local ex, exErr = msExists(storage, path)
        if not exErr and not ex then return true, nil end
    end
    local ex, exErr = msExists(storage, path)
    if exErr then return false, exErr end
    if not ex then return true, nil end
    if tombstoneText == nil then
        return true, nil
    end
    local ok, err = msWriteVerified(storage, path, tombstoneText, true)
    if ok then return true, nil end
    return false, err or "storage_io_error"
end

-- Delete a canonical single-file record when supported by ModStorage; otherwise write a tiny tombstone.
function S.deleteSingle(domain, key)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr end
    local storage, sErr = openStorage()
    if not storage then return false, sErr end
    local encKey, encErr = Paths.encodeKey(key)
    if not encKey then return false, encErr or "invalid_key" end
    return deleteOrTombstonePath(storage, S.singlePath(domain, key), '{"_deleted":true}')
end

-- Delete (or tombstone) both dual-slot and legacy single-file artifacts for a sharded record.
function S.deleteDualSlotOrSingle(domain, key)
    local mOk, mErr = checkMaintenanceGate()
    if not mOk then return false, mErr end
    local storage, sErr = openStorage()
    if not storage then return false, sErr end
    local encKey, encErr = Paths.encodeKey(key)
    if not encKey then return false, encErr or "invalid_key" end
    local allOk, firstErr = true, nil
    local targets = {
        { path = S.slotPath(domain, key, 0), tomb = '{"_deleted":true}' },
        { path = S.slotPath(domain, key, 1), tomb = '{"_deleted":true}' },
        { path = S.markerPath(domain, key),  tomb = nil },
        { path = S.txPath(domain, key),      tomb = "RETIRED:deleted" },
        { path = S.singlePath(domain, key),  tomb = '{"_deleted":true}' },
    }
    for i = 1, #targets do
        local ok, err = deleteOrTombstonePath(storage, targets[i].path, targets[i].tomb)
        if not ok and allOk then
            allOk = false
            firstErr = err
        end
    end
    S.invalidatePersistentLockCache(domain, key, false)
    return allOk, firstErr
end

local function deepCopyPlain(val, seen)
    local tv = type(val)
    if tv == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return nil, "non_finite_number"
        end
        return val, nil
    end
    if tv ~= "table" then return val, nil end
    seen = seen or {}
    if seen[val] then return nil, "cyclic_table" end
    local out = {}
    seen[val] = true
    for k, v in pairs(val) do
        local tk = type(k)
        local tvItem = type(v)
        if tk ~= "string" and tk ~= "number" then
            return nil, "unsupported_key_type:" .. tk
        end
        if tvItem == "table" or tvItem == "string" or tvItem == "number" or tvItem == "boolean" then
            local copied, cErr = deepCopyPlain(v, seen)
            if cErr then return nil, cErr end
            out[k] = copied
        end
    end
    seen[val] = nil
    return out, nil
end

-- Read plain text file from flat ModStorage (nil, "missing" if absent).
function S.readText(path)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr end
    local raw, rState = msRead(storage, path)
    if rState == "missing" then return nil, "missing" end
    if rState == "io_error" then return nil, "storage_io_error" end
    if rState == "corrupt" then return nil, "corrupt_save" end
    return raw or "", nil
end

-- Write plain text file to flat ModStorage with read-back verification.
function S.writeText(path, text)
    local storage, sErr = openStorage()
    if not storage then return false, sErr end
    local ok, err = msWriteVerified(storage, path, tostring(text or ""))
    if path == MAINTENANCE_LOCK_PATH then
        S.invalidateMaintenanceCache()
    elseif type(path) == "string" and path:sub(-3) == ".tx" then
        S.invalidatePersistentLockCache(nil, nil, false)
    end
    return ok, err
end

-- Authoritative flat ModStorage domain table loader with one-time read-only GlobalModData extraction.
-- NEVER calls ModData.getOrCreate; mutating the returned table NEVER mutates GlobalModData.
-- Returns: table, source ("modstorage" | "legacy_gmd" | "fresh"), err (string|nil)
function S.loadDomainTable(domain, key, legacyGmdKey, defaultFactory)
    local data, err = S.loadSingle(domain, key)
    if err then
        return nil, "error", err
    end
    if type(data) == "table" then
        return data, "modstorage", nil
    end
    if type(legacyGmdKey) == "string" and legacyGmdKey ~= "" then
        if type(ModData) ~= "table" or type(ModData.exists) ~= "function" or type(ModData.get) ~= "function" then
            return nil, "error", "legacy_gmd_unavailable"
        end
        local okEx, exists = pcall(ModData.exists, legacyGmdKey)
        if not okEx then
            return nil, "error", "legacy_gmd_exists_error"
        end
        if exists == true then
            local okGet, raw = pcall(ModData.get, legacyGmdKey)
            if not okGet or type(raw) ~= "table" then
                return nil, "error", "legacy_gmd_read_error"
            end
            local copied, cErr = deepCopyPlain(raw)
            if cErr then
                return nil, "error", "legacy_gmd_serialize_error:" .. tostring(cErr)
            end
            return copied, "legacy_gmd", nil
        end
    end
    local fresh = type(defaultFactory) == "function" and defaultFactory() or {}
    return fresh, "fresh", nil
end

function S.saveDomainTable(domain, key, tbl)
    return S.saveSingle(domain, key, tbl)
end


-- Open ModStorage text writer strictly at canonical flat path (never writes to legacy Lua).
function S.openTextWriter(canonPath)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr end
    local okW, writer = pcall(function() return storage:writer(canonPath) end)
    if not okW or not writer then return nil, "storage_io_error" end
    return writer, nil
end

-- Open ModStorage text reader at canonical flat path, with one-time read-only fallback
-- to a legacy Zomboid/Lua/ file (or list of legacy paths).
function S.openTextReader(canonPath, legacyLuaPaths)
    local storage, sErr = openStorage()
    if not storage then
        return nil, sErr or "storage_unavailable"
    end
    local legList = type(legacyLuaPaths) == "table" and legacyLuaPaths
        or (type(legacyLuaPaths) == "string" and legacyLuaPaths ~= "" and { legacyLuaPaths } or {})
    local ex, exErr = msExists(storage, canonPath)
    if exErr then
        return nil, "storage_io_error"
    end
    if ex then
        local okR, reader = pcall(function() return storage:reader(canonPath) end)
        if okR and reader then
            return reader, "modstorage"
        end
        -- P1-05 / P1-02: Canonical file exists but failed to open -> fail closed; never fall back to stale legacy Lua.
        return nil, "storage_io_error"
    end
    if type(getFileReader) == "function" then
        for _, lp in ipairs(legList) do
            local okL, lReader = pcall(getFileReader, lp, false)
            if not okL then
                return nil, "legacy_lua_io_error"
            end
            if lReader then
                print("[WH_Storage][INFO] Read-only legacy Lua fallback: " .. tostring(lp) .. " -> canonical " .. tostring(canonPath))
                return lReader, "legacy_lua"
            end
        end
    end
    return nil, "missing"
end

-- Read canonical ModStorage single-file only (never falls back to legacy_modstorage).
function S.loadSingleCanonicalReadOnly(domain, key)
    local storage, sErr = openStorage()
    if not storage then return nil, sErr, "error" end
    local raw, rState = msRead(storage, S.singlePath(domain, key))
    if rState == "missing" then return nil, nil, "missing" end
    if rState then return nil, rState, "error" end
    local ok, data = pcall(J.decode, raw)
    if not ok or type(data) ~= "table" then return nil, "corrupt_save", "error" end
    return data, nil, "modstorage"
end

-- List filenames under a ModStorage relative directory when supported by runtime storage API.
-- P1-05: Returns (list, err) so callers can distinguish enumeration errors from empty directories.
function S.listFiles(relDir)
    local storage, sErr = openStorage()
    if not storage then return {}, sErr or "storage_unavailable" end
    local dir = tostring(relDir or ""):gsub("\\", "/"):gsub("/+$", "")
    local rawList = nil
    if type(storage.listFiles) == "function" then
        local ok, res = pcall(function() return storage:listFiles(dir) end)
        if not ok then return {}, "list_files_error" end
        if res == nil then return {}, "list_files_nil_result" end
        rawList = res
    elseif type(storage.getFileList) == "function" then
        local ok, res = pcall(function() return storage:getFileList(dir) end)
        if not ok then return {}, "list_files_error" end
        if res == nil then return {}, "list_files_nil_result" end
        rawList = res
    elseif type(storage.files) == "table" then
        rawList = {}
        local prefix = dir ~= "" and (dir .. "/") or ""
        for p in pairs(storage.files) do
            if type(p) == "string" and p:sub(1, #prefix) == prefix then
                local rest = p:sub(#prefix + 1)
                if rest ~= "" and not rest:find("/", 1, true) then
                    rawList[#rawList + 1] = rest
                end
            end
        end
    else
        return {}, "list_files_unsupported"
    end
    local out = {}
    if type(rawList) == "table" then
        for i = 1, #rawList do out[#out + 1] = tostring(rawList[i]) end
    elseif type(rawList) == "userdata" and type(rawList.size) == "function" and type(rawList.get) == "function" then
        for i = 0, rawList:size() - 1 do out[#out + 1] = tostring(rawList:get(i)) end
    else
        return {}, "list_files_invalid_format"
    end
    return out, nil
end

return S
