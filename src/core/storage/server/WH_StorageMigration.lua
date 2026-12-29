-- WinterHome-Core: Offline Storage Migration, 6-Currency Reconciliation, Nested-Sharded Cold Backup & Prune Gate
-- Single-server / single-world flat ModStorage architecture.
-- STRICT RULES:
--   1. Kahlua Lua 5.1 safe (ZERO next(), ZERO os.clock(), ZERO UTF-8 BOM, ZERO hardcoded CJK).
--   2. NEVER touches VCM* GlobalModData keys or VCMVehicleStorage/ (hard redline).
--   3. dry_run is strictly read-only (uses WH_Storage.loadDualSlotReadOnly / loadSingleCanonicalReadOnly).
--   4. Migration targets match actual business module paths 1:1.
--   5. Migration requires verified cold backup bound to live sourceFingerprint & retains maintenance lock on failure.

local WH_Storage = require "Core/WH_Storage"
local J = require "Core/WH_Json"

local M = {}

local MANIFEST_PATH = "backup/migration_manifest.json"
local REPORT_PATH = "backup/migration_report.json"
local PRUNE_RESULT_PATH = "backup/migration_prune_result.json"
local COMMAND_PATH = "backup/migration_command.txt"
local COMMAND_LOCK_PATH = "backup/migration_command_lock.txt"
local MAINTENANCE_LOCK_PATH = "backup/migration_maintenance.lock"
local COLD_SHARD_MAX_BYTES = 262144 -- 256 KB per shard (well under WH_Storage 1 MB single-file limit)

-- P0-01: Single authoritative mapping aligned 1:1 with real business module paths in src/
local EXACT_GMD_RULES = {
    ["YeseMarketPrivateStorage"]      = { domain = "market",      key = "_private_storage",        kind = "market_private",  priority = 10 },
    ["MewrenCasino_V2"]               = { domain = "casino",      key = "accounts",                kind = "casino_v2",       priority = 20 },
    ["MewrenCasino_V1"]               = { domain = "casino",      key = "accounts",                kind = "casino_v1",       priority = 30 },
    ["MewrenCasino_CharacterTest_V1"] = { domain = "casino",      key = "accounts_character_test", kind = "casino_chartest", priority = 35 },
    ["KnoxGamble_Tickets"]            = { domain = "casino",      key = "accounts",                kind = "casino_tickets",  priority = 40 },
    ["KnoxGamble_Claims"]             = { domain = "casino",      key = "accounts",                kind = "casino_claims",   priority = 45 },
    ["KnoxGamble_Craps"]              = { domain = "casino",      key = "craps",                   kind = "casino_craps",    priority = 50 },
    ["Mewren_GuildSystem_v020"]       = { domain = "guild",       key = "registry",                kind = "guild_registry",  priority = 60 },
    ["NoticeBoardActivities_v1"]      = { domain = "activity",    key = "events",                  kind = "activity_events", priority = 70 },
    ["MewrenActivityCenter_v1"]       = { domain = "activity",    key = "accounts",                kind = "activity_accounts",priority = 75 },
    ["Mewren_CharacterProfiles_v1"]   = { domain = "character",   key = "profiles",                kind = "char_profiles",   priority = 80 },
    ["MewrenBanditServices_v1"]       = { domain = "character",   key = "npc_services",            kind = "npc_services",    priority = 85 },
    ["WinterHomeAppearance_Config_v1"]= { domain = "progression", key = "appearance_config",       kind = "appearance_cfg",  priority = 88 },
}

-- P0-08 & P1-03: Exact Market authoritative keys matching settings.lua:136-155 1:1 (NO broad wildcard!)
local EXACT_MARKET_KEYS = {
    ["MewrenMarketRedeemCodes"]      = true,
    ["MewrenMarketMewLedger"]        = true,
    ["economy"]                      = true,
    ["YeseMarketStats"]              = true,
    ["YeseMarketTrades"]             = true,
    ["YeseMarketBuyOrders"]          = true,
    ["YeseMarketVehiclePool"]        = true,
    ["YeseMarketAdminPriceOverrides"]= true,
    ["YeseMarketAnimalCatalog"]      = true,
    ["YeseMarketFurnitureCatalog"]   = true,
    ["managed_catalog"]              = true,
    ["YeseMarketManagedStock"]       = true,
    ["YeseMarketLottery"]            = true,
    ["YeseMarketAuctions"]           = true,
    ["YeseMarketPlayerIndex"]        = true,
}

M.BUSINESS_TARGETS = EXACT_GMD_RULES

local function nowTs()
    if type(getTimestamp) == "function" then
        local ok, v = pcall(getTimestamp)
        if ok and type(v) == "number" then return math.floor(v) end
    end
    return 0
end

local function isRedlineKey(name)
    if type(name) ~= "string" then return true end
    if name:sub(1, 3) == "VCM" then return true end
    return false
end

local function isMarketAuthoritativeKey(name)
    if type(name) ~= "string" or name == "" then return false end
    if YeseMarketServer and type(YeseMarketServer.IsAuthoritativeDataKey) == "function" then
        local ok, res = pcall(YeseMarketServer.IsAuthoritativeDataKey, name)
        if ok and res == true then return true end
    end
    if name:sub(1, 17) == "YeseMarketPlayer_" then return true end
    if name:sub(1, 20) == "MewrenMarketMewFlow_" then return true end
    return EXACT_MARKET_KEYS[name] == true
end

local function matchGmdRule(name)
    if type(name) ~= "string" or name == "" or isRedlineKey(name) then return nil end
    local exact = EXACT_GMD_RULES[name]
    if exact then
        return { domain = exact.domain, key = exact.key, kind = exact.kind, priority = exact.priority, gmdKey = name }
    end
    if isMarketAuthoritativeKey(name) then
        local isPlayer = (name:sub(1, 17) == "YeseMarketPlayer_")
        return {
            domain = "market",
            key = name,
            kind = isPlayer and "market_player" or "market_bucket",
            priority = isPlayer and 100 or 95,
            gmdKey = name,
        }
    end
    return nil
end

local function sortedKeys(tbl)
    local out = {}
    if type(tbl) ~= "table" then return out end
    for k in pairs(tbl) do out[#out + 1] = k end
    J.sortInPlace(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

local function countTableKeys(tbl)
    if type(tbl) ~= "table" then return 0 end
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function deepCopyPlain(val, seen)
    local t = type(val)
    if t == "nil" or t == "boolean" or t == "string" then return val end
    if t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then return 0 end
        return val
    end
    if t ~= "table" then return nil end
    seen = seen or {}
    if seen[val] then return nil end
    seen[val] = true
    local out = {}
    for k, v in pairs(val) do
        local kt = type(k)
        if kt == "string" or kt == "number" then
            local cv = deepCopyPlain(v, seen)
            if cv ~= nil then out[k] = cv end
        end
    end
    seen[val] = nil
    return out
end

-- P1-07: Kahlua double-precision safe canonical serializer & dual 31-bit deterministic fingerprint.
local function canonicalSerialize(val, buf, seen)
    buf = buf or {}
    seen = seen or {}
    local t = type(val)
    if t == "nil" then
        buf[#buf + 1] = "null"
    elseif t == "boolean" then
        buf[#buf + 1] = val and "true" or "false"
    elseif t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            buf[#buf + 1] = "0"
        elseif val == math.floor(val) and math.abs(val) < 9007199254740991 then
            buf[#buf + 1] = string.format("%.0f", val)
        else
            buf[#buf + 1] = tostring(val)
        end
    elseif t == "string" then
        buf[#buf + 1] = string.format("%q", val)
    elseif t == "table" then
        if seen[val] then
            buf[#buf + 1] = "\"<cycle>\""
        else
            seen[val] = true
            buf[#buf + 1] = "{"
            local ks = sortedKeys(val)
            for i = 1, #ks do
                if i > 1 then buf[#buf + 1] = "," end
                local k = ks[i]
                buf[#buf + 1] = string.format("%q", tostring(k))
                buf[#buf + 1] = ":"
                canonicalSerialize(val[k], buf, seen)
            end
            buf[#buf + 1] = "}"
            seen[val] = nil
        end
    else
        buf[#buf + 1] = "\"<" .. t .. ">\""
    end
    return buf
end

local function fingerprintString(str)
    local s = tostring(str or "")
    local h1 = 5381
    local h2 = 216613626
    local MOD1 = 2147483647
    local MOD2 = 2147483629
    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = (h1 * 131 + b + 1) % MOD1
        h2 = (h2 * 65599 + b + i) % MOD2
    end
    return string.format("%08x%08x_%d", h1, h2, #s)
end

local function fingerprintValue(val)
    return fingerprintString(table.concat(canonicalSerialize(val)))
end

local function readStorageText(relPath)
    local reader, src = WH_Storage.openTextReader(relPath, {})
    if not reader then
        if src == "missing" then return nil, "missing" end
        return nil, src or "storage_io_error"
    end
    local ok, text = pcall(function()
        local lines = {}
        while true do
            local line = reader:readLine()
            if not line then break end
            lines[#lines + 1] = line
        end
        return table.concat(lines, "\n")
    end)
    pcall(function() reader:close() end)
    if not ok then return nil, "read_error" end
    return text, nil
end

local function writeStorageText(relPath, content)
    return WH_Storage.writeText(relPath, content)
end

local function readJsonFile(relPath)
    local raw, rErr = readStorageText(relPath)
    if rErr then return nil, rErr end
    local ok, decoded = pcall(J.decode, raw)
    if not ok or type(decoded) ~= "table" then return nil, "json_decode_error" end
    return decoded, nil
end

local function writeJsonFile(relPath, tbl)
    local okEnc, encoded = pcall(J.encode, tbl)
    if not okEnc or type(encoded) ~= "string" then return false, "json_encode_error" end
    return writeStorageText(relPath, encoded)
end

-- P0-02: Normalize Casino V1 account key ("steam:<sid>" -> "<sid>") and convert V1 balance record -> V2 schema
local function normalizeCasinoV1Key(rawKey)
    local s = tostring(rawKey or "")
    local stripped = s:match("^steam:(.+)$")
    return stripped or s
end

local function convertCasinoV1Account(sid, rec)
    local bal = 0
    if type(rec) == "table" then
        bal = math.max(0, math.floor(tonumber(rec.balance) or tonumber(rec.r) or 0))
    end
    return {
        sid = sid,
        r = bal,
        b = 0,
        growth = 0,
        points = 0,
        remainder = 0,
        holds = {},
        stacks = {},
        stats = {},
        requests = {},
        requestOrder = {},
        importedV1 = true,
    }
end

-- Enumerate all whitelisted GlobalModData keys (fail-closed if ModData.getTableNames fails).
local function discoverLegacyGmdKeys()
    if type(ModData) ~= "table" or type(ModData.getTableNames) ~= "function" or type(ModData.get) ~= "function" then
        return nil, "moddata_unavailable"
    end
    local okNames, names = pcall(ModData.getTableNames)
    if not okNames or not names or type(names.size) ~= "function" then
        return nil, "moddata_enumerate_failed"
    end
    local matched = {}
    local unknown = {}
    local seen = {}
    for i = 0, names:size() - 1 do
        local name = names:get(i)
        if type(name) == "string" and not seen[name] then
            seen[name] = true
            if not isRedlineKey(name) then
                local rule = matchGmdRule(name)
                if rule then
                    matched[#matched + 1] = rule
                else
                    unknown[#unknown + 1] = name
                end
            end
        end
    end
    J.sortInPlace(matched, function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.gmdKey < b.gmdKey
    end)
    J.sortInPlace(unknown)
    return matched, nil, unknown
end

-- P0-05: Real PrivateStorage read-only loader distinguishing missing, unreadable, and real data.
local function readPrivateStorageBucketsReadOnly()
    if type(ModData) ~= "table" or type(ModData.exists) ~= "function" or type(ModData.get) ~= "function" then
        return nil, "moddata_unavailable"
    end
    local okEx, hasPriv = pcall(ModData.exists, "YeseMarketPrivateStorage")
    if not okEx then return nil, "private_storage_exists_error" end
    if hasPriv ~= true then return nil, nil end

    local okGet, marker = pcall(ModData.get, "YeseMarketPrivateStorage")
    if not okGet or type(marker) ~= "table" then
        return nil, "private_storage_marker_read_error"
    end
    -- Real marker has storageId -> MUST read via repeatable PrivateStore.ReadOnly() (fail closed if unavailable/errors!)
    if marker.storageId ~= nil then
        local ps = YeseMarketServer and YeseMarketServer.PrivateStore
        if not ps or type(ps.ReadOnly) ~= "function" then
            local okReq = pcall(require, "MewrenTrading/private_store")
            ps = okReq and YeseMarketServer and YeseMarketServer.PrivateStore or nil
        end
        if not ps or type(ps.ReadOnly) ~= "function" then
            return nil, "private_storage_reader_unavailable"
        end
        local okR, restored, rErr = pcall(ps.ReadOnly)
        if not okR then return nil, "private_storage_read_exception:" .. tostring(restored) end
        if rErr or type(restored) ~= "table" then
            return nil, "private_storage_unreadable:" .. tostring(rErr)
        end
        return restored, nil
    end
    -- Fallback only for direct-bucket mock marker without storageId
    if type(marker.buckets) == "table" then
        return marker.buckets, nil
    end
    return nil, "private_storage_marker_invalid"
end

local function readLegacySourceSnapshot(matchedRules)
    local snapshot = {}
    local keyFingerprints = {}
    for i = 1, #matchedRules do
        local rule = matchedRules[i]
        if rule.kind == "market_private" then
            local restored, pErr = readPrivateStorageBucketsReadOnly()
            if pErr then return nil, nil, nil, pErr end
            local plain = deepCopyPlain(restored or {}) or {}
            snapshot[rule.gmdKey] = plain
            keyFingerprints[rule.gmdKey] = fingerprintValue(plain)
        else
            local okGet, raw = pcall(ModData.get, rule.gmdKey)
            if not okGet or type(raw) ~= "table" then
                return nil, nil, nil, "moddata_read_failed:" .. rule.gmdKey
            end
            local plain = deepCopyPlain(raw) or {}
            snapshot[rule.gmdKey] = plain
            keyFingerprints[rule.gmdKey] = fingerprintValue(plain)
        end
    end
    local overallFp = fingerprintValue(keyFingerprints)
    return snapshot, keyFingerprints, overallFp, nil
end

local function loadCanonicalCasinoReadOnly(storeKey)
    local abRow, abErr, abMeta = WH_Storage.loadDualSlotReadOnly("casino", storeKey)
    if abErr then return nil, nil, abErr end
    if abMeta and (abMeta.persistedLock or abMeta.recoveredFromOlderSlot) then
        return nil, nil, "casino_ab_locked:" .. tostring(abMeta.lockReason or "corrupt")
    end
    if type(abRow) == "table" and abMeta and abMeta.source == "modstorage" then
        return abRow, "dual_slot", nil
    end
    local sRow, sErr, sSrc = WH_Storage.loadSingleCanonicalReadOnly("casino", storeKey)
    if sErr then return nil, nil, sErr end
    if type(sRow) == "table" and sSrc == "modstorage" then
        return sRow, "single_file", nil
    end
    return nil, "missing", nil
end

local function readMarketBucketIndexReadOnly()
    local idx, err, src = WH_Storage.loadSingleCanonicalReadOnly("market", "_bucket_index")
    if err then return nil, err end
    if src == "missing" then return nil, nil end
    if type(idx) ~= "table" or type(idx.keys) ~= "table" then
        return nil, "market_index_corrupt_schema"
    end
    return idx, nil
end

local function registerMarketBucketIndex(bucketKey)
    local idx, err = readMarketBucketIndexReadOnly()
    if err then
        return false, "market_index_corrupt:" .. tostring(err)
    end
    idx = idx or { schema = 1, keys = {} }
    idx.keys = idx.keys or {}
    if idx.keys[bucketKey] == true then return true, nil end
    idx.keys[bucketKey] = true
    return WH_Storage.saveSingle("market", "_bucket_index", idx)
end

-- =============================================================================
-- Maintenance Lock Management (P0-08 fail-closed & cached in WH_Storage)
-- =============================================================================
function M.acquireMaintenanceLock(reason)
    local locked, lockReason = WH_Storage.isMaintenanceLocked(true)
    if locked then
        return false, "maintenance_already_locked:" .. tostring(lockReason)
    end
    local ok, err = writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:" .. tostring(reason or "migration") .. ":" .. tostring(nowTs()))
    if not ok then return false, "maintenance_lock_write_failed:" .. tostring(err) end
    return true, nil
end

function M.releaseMaintenanceLock()
    local ok, err = writeStorageText(MAINTENANCE_LOCK_PATH, "UNLOCKED:" .. tostring(nowTs()))
    if not ok then return false, "maintenance_unlock_failed:" .. tostring(err) end
    return true, nil
end

-- =============================================================================
-- P1-01: Nested Record-Level Sharded Cold Backup (handles >1 MB nested tables!)
-- =============================================================================
function M.createColdBackup(opts)
    opts = opts or {}
    local matched, dErr = discoverLegacyGmdKeys()
    if dErr then return nil, dErr end
    local snapshot, keyFingerprints, overallFp, sErr = readLegacySourceSnapshot(matched)
    if sErr then return nil, sErr end

    local backupId = tostring(opts.backupId or ("cold_" .. tostring(nowTs()) .. "_" .. overallFp:sub(1, 8)))
    local shards = {}
    local curPayload = {}
    local curBytes = 2
    local shardIdx = 0

    local function persist(encoded, metaKeys, splitKey, splitField, partNum, fragment, lastFragment)
        shardIdx = shardIdx + 1
        local relPath = string.format("backup/%s_part_%03d.json", backupId, shardIdx)
        local okW, wErr = writeStorageText(relPath, encoded)
        if not okW then return false, "backup_shard_write_failed:" .. tostring(wErr) end
        shards[#shards + 1] = {
            path = relPath,
            bytes = #encoded,
            fingerprint = fingerprintString(encoded),
            keys = metaKeys,
            splitKey = splitKey,
            splitField = splitField,
            part = partNum,
            fragment = fragment,
            lastFragment = lastFragment,
        }
        return true, nil
    end

    local function writeRawShard(tbl, metaKeys, splitKey, splitField, partNum)
        -- A slice of a large array is usually sparse. Store its original
        -- numeric positions separately so a shard never needs leading padding.
        if splitKey ~= nil and type(tbl.entries) == "table" then
            local keys = sortedKeys(tbl.entries)
            if type(keys[1]) == "number" then
                local values = {}
                for i = 1, #keys do
                    if type(keys[i]) ~= "number" then return false, "backup_mixed_indices" end
                    values[i] = tbl.entries[keys[i]]
                end
                tbl._positions = keys
                tbl.entries = values
            end
        end
        local okEnc, encoded = pcall(J.encode, tbl)
        if not okEnc or type(encoded) ~= "string" then return false, "backup_encode_failed" end
        if #encoded <= COLD_SHARD_MAX_BYTES then
            return persist(encoded, metaKeys, splitKey, splitField, partNum)
        end
        -- One indivisible trade can exceed the file limit. Split the encoded
        -- text at ASCII boundaries and verify all pieces before decoding.
        local first, fragment = 1, 1
        while first <= #encoded do
            local last = math.min(first + 59999, #encoded)
            if last < #encoded then
                while last >= first and not string.sub(encoded, last, last):match("^[ -~]$") do
                    last = last - 1
                end
                if last < first then return false, "backup_no_safe_fragment_boundary" end
            end
            local raw = J.encode({ text = string.sub(encoded, first, last) })
            local ok, err = persist(raw, metaKeys, splitKey, splitField, partNum, fragment, last == #encoded)
            if not ok then return false, err end
            first, fragment = last + 1, fragment + 1
        end
        return true, nil
    end

    local function flushShard()
        if countTableKeys(curPayload) == 0 then return true, nil end
        local ok, err = writeRawShard(curPayload, sortedKeys(curPayload), nil, nil, nil)
        curPayload = {}
        curBytes = 2
        return ok, err
    end

    -- P1-01: Recursively shard oversized nested record maps (e.g. MewrenCasino_V2.accounts > 256 KB)
    local function shardNestedMap(parentKey, fieldName, mapTbl)
        local mKeys = sortedKeys(mapTbl)
        local chunk = {}
        local bytes = 96
        local part = 0
        for i = 1, #mKeys do
            local mk = mKeys[i]
            local okE, enc = pcall(J.encode, mapTbl[mk])
            if not okE or type(enc) ~= "string" then return false, "backup_nested_encode_failed" end
            local cost = #enc + #tostring(mk) + 8
            if bytes + cost > COLD_SHARD_MAX_BYTES and countTableKeys(chunk) > 0 then
                part = part + 1
                local okW, wErr = writeRawShard({ _splitKey = parentKey, _splitField = fieldName, _part = part, entries = chunk }, { parentKey }, parentKey, fieldName, part)
                if not okW then return false, wErr end
                chunk = {}
                bytes = 96
            end
            chunk[mk] = mapTbl[mk]
            bytes = bytes + cost
        end
        if countTableKeys(chunk) > 0 then
            part = part + 1
            local okW, wErr = writeRawShard({ _splitKey = parentKey, _splitField = fieldName, _part = part, entries = chunk }, { parentKey }, parentKey, fieldName, part)
            if not okW then return false, wErr end
        end
        return true, nil
    end

    local allKeys = sortedKeys(snapshot)
    for i = 1, #allKeys do
        local k = allKeys[i]
        local entry = snapshot[k]
        local okEnc, encEntry = pcall(J.encode, entry)
        if not okEnc or type(encEntry) ~= "string" then
            return nil, "backup_entry_encode_failed:" .. k
        end
        local entryCost = #encEntry + #k + 8
        if entryCost > COLD_SHARD_MAX_BYTES then
            local okF, fErr = flushShard()
            if not okF then return nil, fErr end
            local subKeys = sortedKeys(entry)
            local subChunk = {}
            local subBytes = 64
            local subPart = 0
            for j = 1, #subKeys do
                local sk = subKeys[j]
                local sv = entry[sk]
                local okSE, sEnc = pcall(J.encode, sv)
                if not okSE or type(sEnc) ~= "string" then return nil, "backup_subentry_encode_failed" end
                local sCost = #sEnc + #tostring(sk) + 8
                if sCost > COLD_SHARD_MAX_BYTES and type(sv) == "table" then
                    if countTableKeys(subChunk) > 0 then
                        subPart = subPart + 1
                        local okW, wErr = writeRawShard({ _splitKey = k, _part = subPart, entries = subChunk }, { k }, k, nil, subPart)
                        if not okW then return nil, wErr end
                        subChunk, subBytes = {}, 64
                    end
                    local okN, nErr = shardNestedMap(k, tostring(sk), sv)
                    if not okN then return nil, nErr end
                else
                    if subBytes + sCost > COLD_SHARD_MAX_BYTES and countTableKeys(subChunk) > 0 then
                        subPart = subPart + 1
                        local okW, wErr = writeRawShard({ _splitKey = k, _part = subPart, entries = subChunk }, { k }, k, nil, subPart)
                        if not okW then return nil, wErr end
                        subChunk, subBytes = {}, 64
                    end
                    subChunk[sk] = sv
                    subBytes = subBytes + sCost
                end
            end
            if countTableKeys(subChunk) > 0 then
                subPart = subPart + 1
                local okW, wErr = writeRawShard({ _splitKey = k, _part = subPart, entries = subChunk }, { k }, k, nil, subPart)
                if not okW then return nil, wErr end
            end
        else
            if curBytes + entryCost > COLD_SHARD_MAX_BYTES and countTableKeys(curPayload) > 0 then
                local okF, fErr = flushShard()
                if not okF then return nil, fErr end
            end
            curPayload[k] = entry
            curBytes = curBytes + entryCost
        end
    end
    local okFinal, finalErr = flushShard()
    if not okFinal then return nil, finalErr end

    local indexDoc = {
        schema = 3,
        backupId = backupId,
        createdAt = nowTs(),
        keyCount = #allKeys,
        shardCount = #shards,
        shards = shards,
        keyFingerprints = keyFingerprints,
        overallSourceFingerprint = overallFp,
    }
    indexDoc.indexFingerprint = fingerprintValue({
        backupId = indexDoc.backupId,
        shardCount = indexDoc.shardCount,
        shards = indexDoc.shards,
        keyFingerprints = indexDoc.keyFingerprints,
        overallSourceFingerprint = indexDoc.overallSourceFingerprint,
    })

    local okIdx, idxErr = writeJsonFile("backup/" .. backupId .. "_index.json", indexDoc)
    if not okIdx then return nil, "backup_index_write_failed:" .. tostring(idxErr) end
    local vOk, vErr = M.verifyColdBackup(backupId)
    if not vOk then return nil, "backup_verify_failed:" .. tostring(vErr) end
    return indexDoc, nil
end

function M.verifyColdBackup(backupId)
    if type(backupId) ~= "string" or backupId == "" then return false, "invalid_backup_id" end
    local idx, rErr = readJsonFile("backup/" .. backupId .. "_index.json")
    if rErr or type(idx) ~= "table" then return false, "backup_index_missing_or_corrupt:" .. tostring(rErr) end
    if idx.backupId ~= backupId or type(idx.shards) ~= "table" or type(idx.overallSourceFingerprint) ~= "string" then
        return false, "backup_index_invalid_schema"
    end
    local expectedFp = fingerprintValue({
        backupId = idx.backupId,
        shardCount = idx.shardCount,
        shards = idx.shards,
        keyFingerprints = idx.keyFingerprints,
        overallSourceFingerprint = idx.overallSourceFingerprint,
    })
    if idx.indexFingerprint ~= expectedFp then return false, "backup_index_tampered" end
    if #idx.shards ~= idx.shardCount then return false, "backup_shard_count_mismatch" end
    local reassembled, fragments = {}, {}
    for i = 1, #idx.shards do
        local sh = idx.shards[i]
        local raw, sErr = readStorageText(sh.path)
        if sErr or type(raw) ~= "string" then return false, "backup_shard_unreadable:" .. tostring(sh.path) end
        if #raw ~= sh.bytes or fingerprintString(raw) ~= sh.fingerprint then
            return false, "backup_shard_corrupt:" .. tostring(sh.path)
        end
        local okDec, dec = pcall(J.decode, raw)
        if not okDec or type(dec) ~= "table" then return false, "backup_shard_json_corrupt:" .. tostring(sh.path) end
        if sh.fragment ~= nil then
            if sh.fragment ~= #fragments + 1 or type(dec.text) ~= "string" then
                return false, "backup_fragment_order_invalid"
            end
            fragments[sh.fragment] = dec.text
            if sh.lastFragment then
                okDec, dec = pcall(J.decode, table.concat(fragments))
                if not okDec or type(dec) ~= "table" then return false, "backup_fragment_decode_failed" end
                fragments = {}
            end
        elseif #fragments > 0 then
            return false, "backup_fragment_interrupted"
        end
        if #fragments > 0 then
            -- Wait for the last verified fragment.
        elseif sh.splitKey ~= nil then
            local pk = sh.splitKey
            reassembled[pk] = type(reassembled[pk]) == "table" and reassembled[pk] or {}
            local entries = type(dec.entries) == "table" and dec.entries or {}
            if dec._positions ~= nil then
                local pos, restored = dec._positions, {}
                if type(pos) ~= "table" or #pos ~= #entries or #pos == 0 then
                    return false, "backup_invalid_positions"
                end
                for j = 1, #pos do
                    local k = pos[j]
                    if type(k) ~= "number" or k < 1 or math.floor(k) ~= k or restored[k] ~= nil or entries[j] == nil then
                        return false, "backup_invalid_position"
                    end
                    restored[k] = entries[j]
                end
                entries = restored
            end
            if sh.splitField ~= nil then
                local sf = sh.splitField
                reassembled[pk][sf] = type(reassembled[pk][sf]) == "table" and reassembled[pk][sf] or {}
                for ek, ev in pairs(entries) do reassembled[pk][sf][ek] = ev end
            else
                for ek, ev in pairs(entries) do reassembled[pk][ek] = ev end
            end
        else
            for dk, dv in pairs(dec) do reassembled[dk] = dv end
        end
    end
    if #fragments > 0 then return false, "backup_fragment_incomplete" end
    -- P1-04: Verify reassembled snapshot matches per-key and overall source fingerprints!
    local reFps = {}
    for _, rk in ipairs(sortedKeys(reassembled)) do
        reFps[rk] = fingerprintValue(reassembled[rk])
    end
    if type(idx.keyFingerprints) == "table" then
        for _, ek in ipairs(sortedKeys(idx.keyFingerprints)) do
            if reFps[ek] ~= idx.keyFingerprints[ek] then
                return false, "backup_reassembly_key_mismatch:" .. tostring(ek)
            end
        end
    end
    if fingerprintValue(reFps) ~= idx.overallSourceFingerprint then
        return false, "backup_reassembly_fingerprint_mismatch"
    end
    return true, nil, idx, reassembled
end

function M.reassembleColdBackup(backupId)
    local ok, err, _, reassembled = M.verifyColdBackup(backupId)
    if not ok then return nil, err end
    return reassembled, nil
end

-- =============================================================================
-- P0-03: Real Inner Record-ID Inspection & Non-Overwriting Merge Helpers
-- =============================================================================
local function inspectNestedContainers(legacyData, canonData, containerNames, missingList)
    local count = 0
    for i = 1, #containerNames do
        local cname = containerNames[i]
        local lSub = legacyData[cname]
        if type(lSub) == "table" then
            local cSub = type(canonData[cname]) == "table" and canonData[cname] or nil
            local lks = sortedKeys(lSub)
            count = count + #lks
            for j = 1, #lks do
                local id = lks[j]
                if not cSub or cSub[id] == nil then
                    missingList[#missingList + 1] = cname .. ":" .. tostring(id)
                end
            end
        elseif lSub ~= nil then
            count = count + 1
            if canonData[cname] == nil then
                missingList[#missingList + 1] = cname
            end
        end
    end
    return count
end

local function mergeMissingKeys(target, source)
    local changed = false
    if type(source) ~= "table" then return false end
    for k, v in pairs(source) do
        if target[k] == nil then
            target[k] = deepCopyPlain(v)
            changed = true
        end
    end
    return changed
end

local function mergeNestedContainers(target, source, containerNames)
    local changed = false
    for i = 1, #containerNames do
        local cname = containerNames[i]
        local lSub = source[cname]
        if type(lSub) == "table" then
            if type(target[cname]) ~= "table" then
                target[cname] = deepCopyPlain(lSub)
                changed = true
            else
                if mergeMissingKeys(target[cname], lSub) then changed = true end
            end
        elseif lSub ~= nil and target[cname] == nil then
            target[cname] = deepCopyPlain(lSub)
            changed = true
        end
    end
    if mergeMissingKeys(target, source) then changed = true end
    return changed
end

local MARKET_INNER_CONTAINERS = { "listings", "orders", "buyOrders", "accounts", "records", "pendingItems", "codes", "entries", "players", "auctions", "tickets" }
local ACTIVITY_EVENT_CONTAINERS = { "claims", "manual", "killWindows", "periods", "progress", "counters", "online", "globalClaims", "completed", "settlements", "noticeVersions", "eventReads", "campaigns", "activities", "events" }
local ACTIVITY_ACCOUNT_CONTAINERS = { "accounts", "usernameSteam" }
local NPC_CONTAINERS = { "entries", "carriers", "worldRemovedPosts" }
local CHAR_PROFILE_CONTAINERS = { "profiles" }
local APPEARANCE_CONTAINERS = { "prices" }

local function inspectKeyMigrationReadOnly(rule, legacyData)
    local res = {
        gmdKey = rule.gmdKey,
        domain = rule.domain,
        targetKey = rule.key,
        kind = rule.kind,
        status = "pending",
        legacyRecordCount = 0,
        missingRecords = {},
        reason = nil,
        canonicalFingerprint = "",
    }
    legacyData = type(legacyData) == "table" and legacyData or {}

    if rule.kind == "market_private" then
        local idx, idxErr = readMarketBucketIndexReadOnly()
        if idxErr then res.status = "error"; res.reason = idxErr; return res end
        local bKeys = sortedKeys(legacyData)
        res.legacyRecordCount = #bKeys
        local fps = {}
        for i = 1, #bKeys do
            local bk = bKeys[i]
            if not isMarketAuthoritativeKey(bk) then
                res.status = "error"
                res.reason = "non_authoritative_private_bucket:" .. tostring(bk)
                return res
            end
            local row, err, meta = WH_Storage.loadDualSlotReadOnly("market", bk)
            if err or not meta or meta.source ~= "modstorage" or type(row) ~= "table" then
                res.missingRecords[#res.missingRecords + 1] = bk
            elseif not idx or idx.keys[bk] ~= true then
                res.missingRecords[#res.missingRecords + 1] = bk .. ":missing_index"
            else
                inspectNestedContainers(legacyData[bk] or {}, row, MARKET_INNER_CONTAINERS, res.missingRecords)
                for rk in pairs(legacyData[bk] or {}) do
                    if row[rk] == nil then res.missingRecords[#res.missingRecords + 1] = bk .. "." .. tostring(rk) end
                end
                fps[bk] = fingerprintValue(row)
            end
        end
        res.canonicalFingerprint = fingerprintValue(fps)
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_private_records" end
        return res
    end

    if rule.kind == "market_bucket" or rule.kind == "market_player" then
        local idx, idxErr = readMarketBucketIndexReadOnly()
        if idxErr then res.status = "error"; res.reason = idxErr; return res end
        local row, err, meta = WH_Storage.loadDualSlotReadOnly("market", rule.key)
        if err then res.status = "error"; res.reason = err; return res end
        if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
            res.status = "locked"; res.reason = meta.lockReason or "ab_locked"; return res
        end
        if type(row) ~= "table" or not meta or meta.source ~= "modstorage" then
            res.status = "unmigrated"; res.reason = "canonical_dual_slot_missing"; return res
        end
        if not idx or idx.keys[rule.key] ~= true then
            res.status = "unmigrated"; res.reason = "missing_bucket_index"; return res
        end
        res.legacyRecordCount = inspectNestedContainers(legacyData, row, MARKET_INNER_CONTAINERS, res.missingRecords)
        for _, rk in ipairs(sortedKeys(legacyData)) do
            if row[rk] == nil then res.missingRecords[#res.missingRecords + 1] = tostring(rk) end
        end
        res.canonicalFingerprint = fingerprintValue(row)
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_market_records" end
        return res
    end

    if rule.kind == "casino_v2" or rule.kind == "casino_v1" or rule.kind == "casino_chartest" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly(rule.key)
        if err then res.status = "error"; res.reason = err; return res end
        if type(row) ~= "table" or srcMode ~= "dual_slot" then
            res.status = "unmigrated"; res.reason = "casino_dual_slot_missing"; return res
        end
        local accounts = type(legacyData.accounts) == "table" and legacyData.accounts or {}
        local canonAccs = type(row.accounts) == "table" and row.accounts or {}
        local accIds = sortedKeys(accounts)
        res.legacyRecordCount = #accIds
        for i = 1, #accIds do
            local rawId = accIds[i]
            -- P0-02: V1 keys use "steam:<sid>" -> must verify normalized <sid> exists in canonical V2 accounts!
            local targetId = (rule.kind == "casino_v1") and normalizeCasinoV1Key(rawId) or rawId
            if type(canonAccs[targetId]) ~= "table" then
                res.missingRecords[#res.missingRecords + 1] = "account:" .. tostring(targetId)
            end
        end
        if rule.kind == "casino_v2" and type(legacyData.tickets) == "table" then
            local canonTickets = type(row.tickets) == "table" and row.tickets or {}
            for _, tid in ipairs(sortedKeys(legacyData.tickets)) do
                res.legacyRecordCount = res.legacyRecordCount + 1
                if canonTickets[tid] == nil then res.missingRecords[#res.missingRecords + 1] = "ticket:" .. tostring(tid) end
            end
        end
        res.canonicalFingerprint = fingerprintValue(row)
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_casino_records" end
        return res
    end

    if rule.kind == "casino_tickets" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly("accounts")
        if err then res.status = "error"; res.reason = err; return res end
        if type(row) ~= "table" or srcMode ~= "dual_slot" then
            res.status = "unmigrated"; res.reason = "casino_dual_slot_missing"; return res
        end
        local openTbl = type(legacyData.open) == "table" and legacyData.open or {}
        local canonTickets = type(row.tickets) == "table" and row.tickets or {}
        local migTickets = type(row.migratedLegacyTickets) == "table" and row.migratedLegacyTickets or {}
        local tids = sortedKeys(openTbl)
        res.legacyRecordCount = #tids
        for i = 1, #tids do
            local tid = tids[i]
            if canonTickets[tid] == nil and not migTickets[tid] then
                res.missingRecords[#res.missingRecords + 1] = "legacy_ticket:" .. tostring(tid)
            end
        end
        res.canonicalFingerprint = fingerprintValue({ tickets = canonTickets, migratedLegacyTickets = migTickets })
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_legacy_tickets" end
        return res
    end

    if rule.kind == "casino_claims" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly("accounts")
        if err then res.status = "error"; res.reason = err; return res end
        if type(row) ~= "table" or srcMode ~= "dual_slot" then
            res.status = "unmigrated"; res.reason = "casino_dual_slot_missing"; return res
        end
        local migClaims = type(row.migratedLegacyClaims) == "table" and row.migratedLegacyClaims or {}
        local pendClaims = type(row.pendingLegacyClaims) == "table" and row.pendingLegacyClaims or {}
        local users = sortedKeys(legacyData)
        res.legacyRecordCount = #users
        for i = 1, #users do
            local uname = users[i]
            local list = legacyData[uname]
            local amt = 0
            if type(list) == "table" then
                for _, c in ipairs(list) do
                    if type(c) == "table" and type(c.amount) == "number" and c.amount > 0 and not c.mcMigrated then amt = amt + c.amount end
                end
            end
            if amt > 0 and migClaims[uname] == nil and pendClaims[uname] == nil then
                res.missingRecords[#res.missingRecords + 1] = "claim:" .. tostring(uname)
            end
        end
        res.canonicalFingerprint = fingerprintValue({ migratedLegacyClaims = migClaims, pendingLegacyClaims = pendClaims })
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_legacy_claims" end
        return res
    end

    if rule.kind == "casino_craps" then
        local row, err, meta = WH_Storage.loadDualSlotReadOnly("casino", "craps")
        if err then res.status = "error"; res.reason = err; return res end
        if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then
            res.status = "locked"; res.reason = meta.lockReason or "ab_locked"; return res
        end
        if type(row) ~= "table" or not meta or meta.source ~= "modstorage" then
            res.status = "unmigrated"; res.reason = "craps_dual_slot_missing"; return res
        end
        local lHeld = type(legacyData.held) == "table" and legacyData.held or {}
        local cHeld = type(row.held) == "table" and row.held or {}
        for _, u in ipairs(sortedKeys(lHeld)) do
            res.legacyRecordCount = res.legacyRecordCount + 1
            if cHeld[u] == nil then res.missingRecords[#res.missingRecords + 1] = "craps_held:" .. tostring(u) end
        end
        res.canonicalFingerprint = fingerprintValue(row)
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_craps_held" end
        return res
    end

    if rule.kind == "guild_registry" then
        local row, err, src = WH_Storage.loadSingleCanonicalReadOnly("guild", "registry")
        if err then res.status = "error"; res.reason = err; return res end
        if type(row) ~= "table" or src ~= "modstorage" then
            res.status = "unmigrated"; res.reason = "guild_registry_missing"; return res
        end
        -- P0-02: Verify all real guild root-level containers (MewrenGuild_Backend.lua:34-41, 633-635, 678-687)
        local GUILD_ROOT_CONTAINERS = {
            "requests", "dailyAccounts", "shopAccounts", "shopSold",
            "offlineWallets", "offlineGuilds", "pendingCreates",
        }
        res.legacyRecordCount = res.legacyRecordCount
            + inspectNestedContainers(legacyData, row, GUILD_ROOT_CONTAINERS, res.missingRecords)
        -- Also inspect nested shopAccounts[user].items[itemId]
        if type(legacyData.shopAccounts) == "table" then
            local cShopAccs = type(row.shopAccounts) == "table" and row.shopAccounts or {}
            for _, su in ipairs(sortedKeys(legacyData.shopAccounts)) do
                local lsa = legacyData.shopAccounts[su]
                local csa = cShopAccs[su]
                if type(lsa) == "table" and type(lsa.items) == "table" and type(csa) == "table" then
                    local cItems = type(csa.items) == "table" and csa.items or nil
                    for _, itemId in ipairs(sortedKeys(lsa.items)) do
                        res.legacyRecordCount = res.legacyRecordCount + 1
                        if not cItems or cItems[itemId] == nil then
                            res.missingRecords[#res.missingRecords + 1] = "shopAccounts." .. tostring(su) .. ".items." .. tostring(itemId)
                        end
                    end
                end
            end
        end
        local lGuilds = type(legacyData.guilds) == "table" and legacyData.guilds or {}
        local cGuilds = type(row.guilds) == "table" and row.guilds or {}
        for _, gn in ipairs(sortedKeys(lGuilds)) do
            res.legacyRecordCount = res.legacyRecordCount + 1
            local lg, cg = lGuilds[gn], cGuilds[gn]
            if type(cg) ~= "table" then
                res.missingRecords[#res.missingRecords + 1] = "guild:" .. tostring(gn)
            else
                local lContribs = type(lg.contributions) == "table" and lg.contributions or {}
                local cContribs = type(cg.contributions) == "table" and cg.contributions or {}
                local gid = cg.progressId or lg.progressId
                for _, ck in ipairs(sortedKeys(lContribs)) do
                    local hasInReg = cContribs[ck] ~= nil
                    local hasInLedger = false
                    if not hasInReg and gid then
                        local lRow, _, lMeta = WH_Storage.loadDualSlotReadOnly("guild", "contribution_" .. tostring(gid) .. "_" .. tostring(ck))
                        if type(lRow) == "table" and lMeta and lMeta.source == "modstorage" then hasInLedger = true end
                    end
                    if not hasInReg and not hasInLedger then
                        res.missingRecords[#res.missingRecords + 1] = "guild_contrib:" .. tostring(gn) .. ":" .. tostring(ck)
                    end
                end
                -- P0-02: Verify per-guild purchases[user][itemId], members, applications
                if type(lg.purchases) == "table" then
                    local cPurch = type(cg.purchases) == "table" and cg.purchases or {}
                    for _, pu in ipairs(sortedKeys(lg.purchases)) do
                        local lpu = lg.purchases[pu]
                        local cpu = cPurch[pu]
                        if type(cpu) ~= "table" then
                            res.missingRecords[#res.missingRecords + 1] = "guild_purchases:" .. tostring(gn) .. ":" .. tostring(pu)
                        elseif type(lpu) == "table" then
                            for _, itemId in ipairs(sortedKeys(lpu)) do
                                res.legacyRecordCount = res.legacyRecordCount + 1
                                if cpu[itemId] == nil then
                                    res.missingRecords[#res.missingRecords + 1] = "guild_purchases:" .. tostring(gn) .. ":" .. tostring(pu) .. ":" .. tostring(itemId)
                                end
                            end
                        end
                    end
                end
                for _, gSub in ipairs({ "members", "applications" }) do
                    if type(lg[gSub]) == "table" then
                        local cSub = type(cg[gSub]) == "table" and cg[gSub] or nil
                        for _, mk in ipairs(sortedKeys(lg[gSub])) do
                            res.legacyRecordCount = res.legacyRecordCount + 1
                            if not cSub or cSub[mk] == nil then
                                res.missingRecords[#res.missingRecords + 1] = "guild_" .. gSub .. ":" .. tostring(gn) .. ":" .. tostring(mk)
                            end
                        end
                    end
                end
            end
        end
        res.canonicalFingerprint = fingerprintValue(row)
        res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
        if #res.missingRecords > 0 then res.reason = "missing_guild_records" end
        return res
    end

    -- P0-01 & P0-03: Inner-record verification for activity/events, activity/accounts, character/profiles, character/npc_services, progression/appearance_config
    local row, err, src
    if rule.kind == "activity_accounts" and type(WH_Storage.loadDualSlotCanonicalReadOnly) == "function" then
        local dRow, dErr, dMeta = WH_Storage.loadDualSlotCanonicalReadOnly(rule.domain, rule.key)
        local incompleteFirst = (dErr == "corrupt_save") and type(dMeta) == "table" and dMeta.migrated == false
        if dErr and not incompleteFirst then res.status = "error"; res.reason = dErr; return res end
        if type(dRow) == "table" and type(dMeta) == "table" and dMeta.migrated == true then
            row, err, src = dRow, nil, dMeta.source or "modstorage"
        else
            row, err, src = WH_Storage.loadSingleCanonicalReadOnly(rule.domain, rule.key)
        end
    else
        row, err, src = WH_Storage.loadSingleCanonicalReadOnly(rule.domain, rule.key)
    end
    if err then res.status = "error"; res.reason = err; return res end
    if type(row) ~= "table" or src ~= "modstorage" then
        res.status = "unmigrated"; res.reason = "canonical_single_missing:" .. rule.domain .. "/" .. rule.key; return res
    end
    local containers = nil
    if rule.kind == "activity_events" then containers = ACTIVITY_EVENT_CONTAINERS
    elseif rule.kind == "activity_accounts" then containers = ACTIVITY_ACCOUNT_CONTAINERS
    elseif rule.kind == "char_profiles" then containers = CHAR_PROFILE_CONTAINERS
    elseif rule.kind == "npc_services" then containers = NPC_CONTAINERS
    elseif rule.kind == "appearance_cfg" then containers = APPEARANCE_CONTAINERS
    end
    if containers then
        res.legacyRecordCount = inspectNestedContainers(legacyData, row, containers, res.missingRecords)
    end
    for _, rk in ipairs(sortedKeys(legacyData)) do
        if row[rk] == nil then res.missingRecords[#res.missingRecords + 1] = tostring(rk) end
    end
    res.canonicalFingerprint = fingerprintValue(row)
    res.status = (#res.missingRecords == 0) and "verified" or "unmigrated"
    if #res.missingRecords > 0 then res.reason = "missing_inner_records" end
    return res
end

-- =============================================================================
-- P0-01, P0-02, P0-03, P0-04, P0-05: Non-Overwriting Offline Record Migration
-- =============================================================================
local function safeNum(v)
    local n = tonumber(v)
    if type(n) == "number" and n == n and n >= 0 then return math.floor(n) end
    return 0
end

local function migrateOfflineCurrencyAccount(uname, canonicalMarketBucket)
    if type(uname) ~= "string" or uname == "" or type(canonicalMarketBucket) ~= "table" then return true, nil end
    local okC, WH_Currency = pcall(require, "Core/WH_Currency")
    if not okC or type(WH_Currency) ~= "table" or type(WH_Currency.migrateOfflineAccount) ~= "function" then
        return false, "wh_currency_unavailable"
    end
    return WH_Currency.migrateOfflineAccount(uname, canonicalMarketBucket)
end

local function migrateSingleRule(rule, legacyData)
    legacyData = type(legacyData) == "table" and legacyData or {}

    if rule.kind == "market_private" then
        for _, bk in ipairs(sortedKeys(legacyData)) do
            if not isMarketAuthoritativeKey(bk) then
                return false, "non_authoritative_private_bucket:" .. tostring(bk)
            end
            local bData = legacyData[bk]
            if type(bData) == "table" then
                local row, err, meta = WH_Storage.loadDualSlot("market", bk)
                if err then return false, "market_private_load_err:" .. bk .. ":" .. tostring(err) end
                if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then return false, "market_private_locked:" .. bk end
                local isCanonMs = (type(row) == "table" and meta and meta.source == "modstorage")
                local isLegacyMs = (type(row) == "table" and meta and meta.source == "legacy_modstorage")
                local target
                if isCanonMs then
                    target = row
                    if mergeNestedContainers(target, bData, MARKET_INNER_CONTAINERS) then
                        local okS, sErr = WH_Storage.saveDualSlot("market", bk, target, false)
                        if not okS then return false, "market_private_merge_err:" .. bk .. ":" .. tostring(sErr) end
                    end
                elseif isLegacyMs then
                    -- P0-01: Preserve authoritative legacy_modstorage market bucket & promote to canonical flat path!
                    target = deepCopyPlain(row) or {}
                    mergeNestedContainers(target, bData, MARKET_INNER_CONTAINERS)
                    local okS, sErr = WH_Storage.saveDualSlot("market", bk, target, true)
                    if not okS then return false, "market_private_promote_err:" .. bk .. ":" .. tostring(sErr) end
                else
                    target = deepCopyPlain(bData) or {}
                    local okS, sErr = WH_Storage.saveDualSlot("market", bk, target, true)
                    if not okS then return false, "market_private_save_err:" .. bk .. ":" .. tostring(sErr) end
                end
                local okI, iErr = registerMarketBucketIndex(bk)
                if not okI then return false, "market_index_err:" .. tostring(iErr) end
                if bk:sub(1, 17) == "YeseMarketPlayer_" then
                    -- P0-01: Pass resolved canonical `target` bucket (never stale legacy bData)!
                    local okC, cErr = migrateOfflineCurrencyAccount(bk:sub(18), target)
                    if not okC then return false, cErr end
                end
            end
        end
        return true, nil
    end

    if rule.kind == "market_bucket" or rule.kind == "market_player" then
        local row, err, meta = WH_Storage.loadDualSlot("market", rule.key)
        if err then return false, "market_load_err:" .. rule.key .. ":" .. tostring(err) end
        if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then return false, "market_locked:" .. rule.key end
        local isCanonMs = (type(row) == "table" and meta and meta.source == "modstorage")
        local isLegacyMs = (type(row) == "table" and meta and meta.source == "legacy_modstorage")
        local target
        if isCanonMs then
            target = row
            if mergeNestedContainers(target, legacyData, MARKET_INNER_CONTAINERS) then
                local okS, sErr = WH_Storage.saveDualSlot("market", rule.key, target, false)
                if not okS then return false, "market_merge_err:" .. rule.key .. ":" .. tostring(sErr) end
            end
        elseif isLegacyMs then
            -- P0-01: Preserve authoritative legacy_modstorage market bucket & promote to canonical flat path!
            target = deepCopyPlain(row) or {}
            mergeNestedContainers(target, legacyData, MARKET_INNER_CONTAINERS)
            local okS, sErr = WH_Storage.saveDualSlot("market", rule.key, target, true)
            if not okS then return false, "market_promote_err:" .. rule.key .. ":" .. tostring(sErr) end
        else
            target = deepCopyPlain(legacyData) or {}
            local okS, sErr = WH_Storage.saveDualSlot("market", rule.key, target, true)
            if not okS then return false, "market_save_err:" .. rule.key .. ":" .. tostring(sErr) end
        end
        local okI, iErr = registerMarketBucketIndex(rule.key)
        if not okI then return false, "market_index_err:" .. tostring(iErr) end
        if rule.kind == "market_player" then
            -- P0-01: Pass resolved canonical `target` bucket (never stale legacyData)!
            local okC, cErr = migrateOfflineCurrencyAccount(rule.key:sub(18), target)
            if not okC then return false, cErr end
        end
        return true, nil
    end

    if rule.kind == "casino_v2" or rule.kind == "casino_v1" or rule.kind == "casino_chartest" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly(rule.key)
        if err then return false, err end
        local target = type(row) == "table" and deepCopyPlain(row) or { accounts = {}, seq = 0, aliases = {}, audit = {} }
        target.accounts = target.accounts or {}; target.aliases = target.aliases or {}; target.audit = target.audit or {}; target.seq = target.seq or 0
        local changed = (srcMode ~= "dual_slot")
        if type(legacyData.accounts) == "table" then
            if rule.kind == "casino_v1" then
                -- P0-02: Convert real V1 ("steam:<sid>", rec.balance) -> V2 account schema without overwriting V2/canonical!
                for rawId, rec in pairs(legacyData.accounts) do
                    local sid = normalizeCasinoV1Key(rawId)
                    if target.accounts[sid] == nil then
                        target.accounts[sid] = convertCasinoV1Account(sid, rec)
                        changed = true
                    end
                end
            else
                if mergeMissingKeys(target.accounts, legacyData.accounts) then changed = true end
            end
        end
        if rule.kind == "casino_v2" or rule.kind == "casino_chartest" then
            for rootK, rootV in pairs(legacyData) do
                if rootK ~= "accounts" and rootK ~= "_seq" and rootK ~= "_key" then
                    if type(rootV) == "table" then
                        if type(target[rootK]) ~= "table" then
                            target[rootK] = deepCopyPlain(rootV); changed = true
                        elseif mergeMissingKeys(target[rootK], rootV) then
                            changed = true
                        end
                    elseif target[rootK] == nil then
                        target[rootK] = rootV; changed = true
                    end
                end
            end
        end
        if changed then
            local initBoth = (tonumber(target._seq) or 0) == 0
            local okS, sErr = WH_Storage.saveDualSlot("casino", rule.key, target, initBoth)
            if not okS then return false, "casino_save_err:" .. tostring(sErr) end
        end
        return true, nil
    end

    if rule.kind == "casino_tickets" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly("accounts")
        if err then return false, err end
        local target = type(row) == "table" and deepCopyPlain(row) or { accounts = {}, seq = 0, aliases = {}, audit = {} }
        target.tickets = target.tickets or {}; target.migratedLegacyTickets = target.migratedLegacyTickets or {}
        local changed = (srcMode ~= "dual_slot")
        for tid, v in pairs(type(legacyData.open) == "table" and legacyData.open or {}) do
            if type(v) == "table" and target.tickets[tid] == nil and not target.migratedLegacyTickets[tid] then
                target.tickets[tid] = { kind = v.type or v.kind, prize = tonumber(v.prize) or 0, status = "scratched", legacy = true }
                target.migratedLegacyTickets[tid] = true
                changed = true
            end
        end
        if changed then
            local initBoth = (tonumber(target._seq) or 0) == 0
            local okS, sErr = WH_Storage.saveDualSlot("casino", "accounts", target, initBoth)
            if not okS then return false, "casino_tickets_save_err:" .. tostring(sErr) end
        end
        return true, nil
    end

    if rule.kind == "casino_claims" then
        local row, srcMode, err = loadCanonicalCasinoReadOnly("accounts")
        if err then return false, err end
        local target = type(row) == "table" and deepCopyPlain(row) or { accounts = {}, seq = 0, aliases = {}, audit = {} }
        target.migratedLegacyClaims = target.migratedLegacyClaims or {}; target.pendingLegacyClaims = target.pendingLegacyClaims or {}
        local changed = (srcMode ~= "dual_slot")
        for uname, list in pairs(legacyData) do
            if type(list) == "table" and target.migratedLegacyClaims[uname] == nil and target.pendingLegacyClaims[uname] == nil then
                local amt = 0
                for _, c in ipairs(list) do
                    if type(c) == "table" and type(c.amount) == "number" and c.amount > 0 and not c.mcMigrated then amt = amt + c.amount end
                end
                if amt > 0 then target.pendingLegacyClaims[uname] = amt; changed = true end
            end
        end
        if changed then
            local initBoth = (tonumber(target._seq) or 0) == 0
            local okS, sErr = WH_Storage.saveDualSlot("casino", "accounts", target, initBoth)
            if not okS then return false, "casino_claims_save_err:" .. tostring(sErr) end
        end
        return true, nil
    end

    if rule.kind == "casino_craps" then
        local row, err, meta = WH_Storage.loadDualSlot("casino", "craps")
        if err then return false, err end
        if meta and (meta.persistedLock or meta.recoveredFromOlderSlot) then return false, "craps_locked" end
        local isCanonOrLegacyMs = (type(row) == "table" and meta and (meta.source == "modstorage" or meta.source == "legacy_modstorage"))
        local target = isCanonOrLegacyMs and (meta.source == "legacy_modstorage" and deepCopyPlain(row) or row) or { held = {}, owed = {} }
        target.held = target.held or {}; target.owed = target.owed or {}
        local changed = (not meta or meta.source ~= "modstorage")
        if type(legacyData.held) == "table" and mergeMissingKeys(target.held, legacyData.held) then changed = true end
        if type(legacyData.owed) == "table" and mergeMissingKeys(target.owed, legacyData.owed) then changed = true end
        if changed then
            local initBoth = (tonumber(target._seq) or 0) == 0
            local okS, sErr = WH_Storage.saveDualSlot("casino", "craps", target, initBoth)
            if not okS then return false, "craps_save_err:" .. tostring(sErr) end
        end
        return true, nil
    end

    if rule.kind == "guild_registry" then
        local row, err, src = WH_Storage.loadSingleCanonicalReadOnly("guild", "registry")
        if err then return false, err end
        local target = (type(row) == "table" and src == "modstorage") and deepCopyPlain(row) or { guilds = {} }
        target.guilds = target.guilds or {}
        local changed = (src ~= "modstorage")
        local GUILD_ROOT_CONTAINERS = {
            "requests", "dailyAccounts", "shopAccounts", "shopSold",
            "offlineWallets", "offlineGuilds", "pendingCreates",
        }
        if mergeNestedContainers(target, legacyData, GUILD_ROOT_CONTAINERS) then changed = true end
        -- Merge nested shopAccounts[user].items[itemId] without overwriting canonical entries
        if type(legacyData.shopAccounts) == "table" then
            target.shopAccounts = type(target.shopAccounts) == "table" and target.shopAccounts or {}
            for su, lsa in pairs(legacyData.shopAccounts) do
                if type(lsa) == "table" and type(lsa.items) == "table" and type(target.shopAccounts[su]) == "table" then
                    target.shopAccounts[su].items = type(target.shopAccounts[su].items) == "table" and target.shopAccounts[su].items or {}
                    if mergeMissingKeys(target.shopAccounts[su].items, lsa.items) then changed = true end
                end
            end
        end
        if type(legacyData.guilds) == "table" then
            for gn, lg in pairs(legacyData.guilds) do
                if type(target.guilds[gn]) ~= "table" then
                    target.guilds[gn] = deepCopyPlain(lg); changed = true
                elseif type(lg) == "table" then
                    if mergeMissingKeys(target.guilds[gn], lg) then changed = true end
                    for _, gSub in ipairs({ "contributions", "members", "applications" }) do
                        if type(lg[gSub]) == "table" then
                            target.guilds[gn][gSub] = type(target.guilds[gn][gSub]) == "table" and target.guilds[gn][gSub] or {}
                            if mergeMissingKeys(target.guilds[gn][gSub], lg[gSub]) then changed = true end
                        end
                    end
                    if type(lg.purchases) == "table" then
                        target.guilds[gn].purchases = type(target.guilds[gn].purchases) == "table" and target.guilds[gn].purchases or {}
                        for pu, lpu in pairs(lg.purchases) do
                            if type(target.guilds[gn].purchases[pu]) ~= "table" then
                                target.guilds[gn].purchases[pu] = deepCopyPlain(lpu); changed = true
                            elseif type(lpu) == "table" then
                                if mergeMissingKeys(target.guilds[gn].purchases[pu], lpu) then changed = true end
                            end
                        end
                    end
                end
            end
        end
        if mergeMissingKeys(target, legacyData) then changed = true end
        if changed then
            local okS, sErr = WH_Storage.saveSingle("guild", "registry", target)
            if not okS then return false, "guild_save_err:" .. tostring(sErr) end
        end
        return true, nil
    end

    -- Single-file business domains with inner-record merging (activity/accounts uses dual-slot)
    local row, err, src
    local useDual = (rule.kind == "activity_accounts" and type(WH_Storage.loadDualSlotCanonicalReadOnly) == "function"
        and type(WH_Storage.saveDualSlot) == "function")
    local hadDual = false
    if useDual then
        local dRow, dErr, dMeta = WH_Storage.loadDualSlotCanonicalReadOnly(rule.domain, rule.key)
        local incompleteFirst = (dErr == "corrupt_save") and type(dMeta) == "table" and dMeta.migrated == false
        if dErr and not incompleteFirst then return false, dErr end
        if type(dRow) == "table" then
            row, err, src = dRow, nil, (type(dMeta) == "table" and dMeta.source) or "modstorage"
            hadDual = (type(dMeta) == "table" and dMeta.migrated == true)
        else
            row, err, src = WH_Storage.loadSingleCanonicalReadOnly(rule.domain, rule.key)
        end
    else
        row, err, src = WH_Storage.loadSingleCanonicalReadOnly(rule.domain, rule.key)
    end
    if err then return false, err end
    local target = (type(row) == "table" and src == "modstorage") and deepCopyPlain(row) or {}
    local changed = (src ~= "modstorage") or (useDual and not hadDual)
    local containers = nil
    if rule.kind == "activity_events" then containers = ACTIVITY_EVENT_CONTAINERS
    elseif rule.kind == "activity_accounts" then containers = ACTIVITY_ACCOUNT_CONTAINERS
    elseif rule.kind == "char_profiles" then containers = CHAR_PROFILE_CONTAINERS
    elseif rule.kind == "npc_services" then containers = NPC_CONTAINERS
    elseif rule.kind == "appearance_cfg" then containers = APPEARANCE_CONTAINERS
    end
    if containers then
        if mergeNestedContainers(target, legacyData, containers) then changed = true end
    else
        if mergeMissingKeys(target, legacyData) then changed = true end
    end
    if changed then
        if useDual then
            local initBoth = (not hadDual) or ((tonumber(target._seq) or 0) == 0)
            local okS, sErr = WH_Storage.saveDualSlot(rule.domain, rule.key, target, initBoth)
            if not okS then return false, "dual_save_err:" .. rule.domain .. "/" .. rule.key .. ":" .. tostring(sErr) end
        else
            local okS, sErr = WH_Storage.saveSingle(rule.domain, rule.key, target)
            if not okS then return false, "single_save_err:" .. rule.domain .. "/" .. rule.key .. ":" .. tostring(sErr) end
        end
    end
    return true, nil
end

-- =============================================================================
-- P0-04: Real 6-Currency Reconciliation (Exact WH_CurrencyMeta.ORDER IDs!)
-- =============================================================================
local function sumCrapsHeld(heldTbl)
    local byUser = {}
    if type(heldTbl) ~= "table" then return byUser end
    for uname, entry in pairs(heldTbl) do
        local tot = 0
        if type(entry) == "table" and type(entry.bets) == "table" then
            for _, b in ipairs(entry.bets) do
                if type(b) == "table" then tot = tot + safeNum(b.amount) + safeNum(b.odds) end
            end
        end
        if tot > 0 then byUser[tostring(uname)] = tot end
    end
    return byUser
end

local function sumCasinoAccountChips(acc)
    if type(acc) ~= "table" then return 0 end
    local tot = safeNum(acc.r) + safeNum(acc.b)
    if type(acc.holds) == "table" then
        for _, h in pairs(acc.holds) do
            if type(h) == "table" then tot = tot + safeNum(h.r) + safeNum(h.b)
            elseif type(h) == "number" then tot = tot + safeNum(h) end
        end
    end
    return tot
end

local function hasCrapsHoldInAccount(acc)
    if type(acc) ~= "table" or type(acc.holds) ~= "table" then return false end
    for hk in pairs(acc.holds) do
        if type(hk) == "string" and hk:sub(1, 6) == "craps:" then return true end
    end
    return false
end

function M.reconcileCurrencies(snapshot)
    -- Exact WH_CurrencyMeta.ORDER keys: coins, mew_coins, guild_contrib, casino_chips, recipe_pages, research_data
    local currencies = {
        coins          = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
        mew_coins      = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
        guild_contrib  = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
        casino_chips   = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
        recipe_pages   = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
        research_data  = { legacyTotal = 0, canonicalTotal = 0, migrated = 0, unmigrated = 0, unverifiable = 0, issues = {}, warnings = {} },
    }

    local playerLegacy = {}
    local function ensurePlayer(u)
        if not playerLegacy[u] then playerLegacy[u] = { coins = 0, mew_coins = 0, recipe_pages = 0, research_data = 0 } end
        return playerLegacy[u]
    end
    local guildShopErrors = {}
    local guildShopTotalsByUser = {}
    local guildShopWarnings = {}
    local function ingestMarketPlayerBucket(uname, data)
        if type(data) ~= "table" then return end
        local p = ensurePlayer(uname)
        p.coins = math.max(p.coins, safeNum(data.coins))
        p.mew_coins = math.max(p.mew_coins, safeNum(data.mewCoins))
        local pages, research, markP, markR = 0, 0, 0, 0
        if type(data.winterHomeGunsmith) == "table" then
            pages = safeNum(data.winterHomeGunsmith.recipePages)
            research = safeNum(data.winterHomeGunsmith.researchData)
            if type(data.winterHomeGunsmith.guildShopGranted) == "table" then
                markP = safeNum(data.winterHomeGunsmith.guildShopGranted.recipePages)
                markR = safeNum(data.winterHomeGunsmith.guildShopGranted.researchData)
            end
        end
        -- R7 P0-02: Strictly require pure read-only currencyShopTotalsReadOnly (NEVER write-capable currencyShopTotals!)
        -- Even if MewrenGuildServer itself is nil/uninitialized, fail closed as unverifiable instead of skipping.
        if type(MewrenGuildServer) ~= "table" or type(MewrenGuildServer.currencyShopTotalsReadOnly) ~= "function" then
            guildShopErrors[uname] = "guild_shop_readonly_api_missing"
        else
            local okG, totals, gErr = pcall(MewrenGuildServer.currencyShopTotalsReadOnly, uname)
            if not okG then
                guildShopErrors[uname] = "guild_shop_totals_exception:" .. tostring(totals)
            elseif gErr ~= nil or type(totals) ~= "table" then
                guildShopErrors[uname] = "guild_shop_totals_error:" .. tostring(gErr or "invalid_table")
            else
                local tp = tonumber(totals.recipePages)
                local tr = tonumber(totals.researchData)
                if type(tp) ~= "number" or tp < 0 or tp ~= math.floor(tp)
                    or type(tr) ~= "number" or tr < 0 or tr ~= math.floor(tr) then
                    guildShopErrors[uname] = "guild_shop_totals_invalid_number"
                else
                    guildShopTotalsByUser[uname] = { recipePages = tp, researchData = tr }
                    if tp < markP then
                        guildShopWarnings[uname] = guildShopWarnings[uname] or {}
                        guildShopWarnings[uname].recipe_pages = "guild_totals_regressed(shop=" .. tostring(tp) .. ",legacy_mark=" .. tostring(markP) .. ")"
                    end
                    if tr < markR then
                        guildShopWarnings[uname] = guildShopWarnings[uname] or {}
                        guildShopWarnings[uname].research_data = "guild_totals_regressed(shop=" .. tostring(tr) .. ",legacy_mark=" .. tostring(markR) .. ")"
                    end
                    pages = pages + math.max(0, tp - markP)
                    research = research + math.max(0, tr - markR)
                end
            end
        end
        p.recipe_pages = math.max(p.recipe_pages, pages)
        p.research_data = math.max(p.research_data, research)
    end

    for gKey, data in pairs(snapshot or {}) do
        if gKey:sub(1, 17) == "YeseMarketPlayer_" then
            ingestMarketPlayerBucket(gKey:sub(18), data)
        elseif gKey == "YeseMarketPrivateStorage" and type(data) == "table" then
            for bk, bData in pairs(data) do
                if type(bk) == "string" and bk:sub(1, 17) == "YeseMarketPlayer_" then
                    ingestMarketPlayerBucket(bk:sub(18), bData)
                end
            end
        -- Note: MewrenMarketMewLedger only stores global flow metadata { count, nextAccount }
        -- (mew_currency_service.lua:23-28), never player balances. Real player balances live in YeseMarketPlayer_*.
        end
    end

    for _, uname in ipairs(sortedKeys(playerLegacy)) do
        local leg = playerLegacy[uname]
        local cRow, cErr, cMeta = WH_Storage.loadDualSlotReadOnly("currency", uname)
        local isCanon = (cErr == nil and type(cRow) == "table" and cMeta and cMeta.source == "modstorage"
            and not cMeta.persistedLock and not cMeta.recoveredFromOlderSlot and type(cRow.balances) == "table")
        local isFreshEmptyShell = isCanon and (safeNum(cRow.revision) == 0 and safeNum(cRow.ledgerCount) == 0 and cRow.coinsMigrated ~= true)

        for _, field in ipairs({ "coins", "mew_coins", "recipe_pages", "research_data" }) do
            local bucket = currencies[field]
            local lVal = leg[field] or 0
            bucket.legacyTotal = bucket.legacyTotal + lVal
            if (field == "recipe_pages" or field == "research_data") and guildShopErrors[uname] then
                bucket.unverifiable = bucket.unverifiable + 1
                bucket.issues[#bucket.issues + 1] = uname .. ":" .. tostring(guildShopErrors[uname])
            elseif cErr or (cMeta and (cMeta.persistedLock or cMeta.recoveredFromOlderSlot)) then
                bucket.unverifiable = bucket.unverifiable + 1
                bucket.issues[#bucket.issues + 1] = uname .. ":currency_locked_or_error"
            elseif not isCanon then
                if lVal > 0 then
                    bucket.unmigrated = bucket.unmigrated + 1
                    bucket.issues[#bucket.issues + 1] = uname .. ":missing_canonical_currency(legacy=" .. tostring(lVal) .. ")"
                end
            else
                local cVal = safeNum(cRow.balances[field])
                bucket.canonicalTotal = bucket.canonicalTotal + cVal
                if field == "recipe_pages" or field == "research_data" then
                    local shopTotals = guildShopTotalsByUser[uname]
                    local gsg = type(cRow.guildShopGranted) == "table" and cRow.guildShopGranted or nil
                    local cMark = gsg and safeNum(field == "recipe_pages" and gsg.recipePages or gsg.researchData) or 0
                    local shopVal = shopTotals and (field == "recipe_pages" and shopTotals.recipePages or shopTotals.researchData) or nil
                    if shopVal ~= nil and shopVal < cMark then
                        bucket.warnings[#bucket.warnings + 1] = uname .. ":guild_totals_regressed(shop=" .. tostring(shopVal) .. ",canonical_mark=" .. tostring(cMark) .. ")"
                    elseif guildShopWarnings[uname] and guildShopWarnings[uname][field] then
                        bucket.warnings[#bucket.warnings + 1] = uname .. ":" .. tostring(guildShopWarnings[uname][field])
                    end
                end
                if lVal > 0 and cVal == 0 and (isFreshEmptyShell or (safeNum(cRow.revision) == 0 and safeNum(cRow.ledgerCount) == 0)) then
                    bucket.unverifiable = bucket.unverifiable + 1
                    bucket.issues[#bucket.issues + 1] = uname .. ":zero_balance_without_ledger_activity(legacy=" .. tostring(lVal) .. ")"
                else
                    bucket.migrated = bucket.migrated + 1
                end
            end
        end
    end

    -- 2. Guild Contribution (guild_contrib)
    local gBucket = currencies.guild_contrib
    local legGuildRoot = snapshot and snapshot["Mewren_GuildSystem_v020"]
    local legGuilds = type(legGuildRoot) == "table" and type(legGuildRoot.guilds) == "table" and legGuildRoot.guilds or {}
    local canonGuildRoot, gErr, gSrc = WH_Storage.loadSingleCanonicalReadOnly("guild", "registry")
    local canonGuilds = (gErr == nil and gSrc == "modstorage" and type(canonGuildRoot) == "table" and type(canonGuildRoot.guilds) == "table")
        and canonGuildRoot.guilds or nil

    for _, gn in ipairs(sortedKeys(legGuilds)) do
        local lg = legGuilds[gn]
        local cg = canonGuilds and canonGuilds[gn] or nil
        local gid = (type(cg) == "table" and cg.progressId) or (type(lg) == "table" and lg.progressId)
        local lContribs = type(lg) == "table" and type(lg.contributions) == "table" and lg.contributions or {}
        for _, ck in ipairs(sortedKeys(lContribs)) do
            local lEntry = lContribs[ck]
            local lAvail = type(lEntry) == "table" and safeNum(lEntry.available) or safeNum(lEntry)
            local lTotal = type(lEntry) == "table" and safeNum(lEntry.total) or lAvail
            local lEff = math.max(lAvail, lTotal)
            gBucket.legacyTotal = gBucket.legacyTotal + lAvail
            if gErr then
                gBucket.unverifiable = gBucket.unverifiable + 1
                gBucket.issues[#gBucket.issues + 1] = gn .. ":" .. ck .. ":guild_read_error"
            else
                local cAvail, hasCanon, hasRevision = nil, false, false
                if gid then
                    local lRow, lErr, lMeta = WH_Storage.loadDualSlotReadOnly("guild", "contribution_" .. tostring(gid) .. "_" .. tostring(ck))
                    if lErr or (lMeta and (lMeta.persistedLock or lMeta.recoveredFromOlderSlot)) then
                        gBucket.unverifiable = gBucket.unverifiable + 1
                        gBucket.issues[#gBucket.issues + 1] = gn .. ":" .. ck .. ":contrib_ledger_locked"
                        hasCanon = true
                    elseif type(lRow) == "table" and lMeta and lMeta.source == "modstorage" then
                        hasCanon = true
                        cAvail = type(lRow.value) == "table" and safeNum(lRow.value.available) or 0
                        if safeNum(lRow.poolRevision) > 0 then hasRevision = true end
                        if type(lRow.characters) == "table" then
                            for _, ch in pairs(lRow.characters) do
                                if type(ch) == "table" and type(ch.value) == "table" then
                                    cAvail = cAvail + safeNum(ch.value.available)
                                    if safeNum(ch.revision) > 0 then hasRevision = true end
                                end
                            end
                        end
                    end
                end
                if not hasCanon and type(cg) == "table" and type(cg.contributions) == "table" and cg.contributions[ck] ~= nil then
                    hasCanon = true
                    local ce = cg.contributions[ck]
                    cAvail = type(ce) == "table" and safeNum(ce.available) or safeNum(ce)
                end
                if not hasCanon then
                    if lEff > 0 then
                        gBucket.unmigrated = gBucket.unmigrated + 1
                        gBucket.issues[#gBucket.issues + 1] = gn .. ":" .. ck .. ":missing_canonical_contribution(legacy=" .. tostring(lAvail) .. ")"
                    end
                elseif cAvail ~= nil then
                    gBucket.canonicalTotal = gBucket.canonicalTotal + cAvail
                    if lAvail > 0 and cAvail == 0 and not hasRevision then
                        gBucket.unverifiable = gBucket.unverifiable + 1
                        gBucket.issues[#gBucket.issues + 1] = gn .. ":" .. ck .. ":zero_contribution_without_revision(legacy=" .. tostring(lAvail) .. ")"
                    else
                        gBucket.migrated = gBucket.migrated + 1
                    end
                end
            end
        end
    end

    -- 3. Casino Chips (V2 > V1 normalized, preventing Craps hold double-counting & blocking 0-balance shells!)
    local cBucket = currencies.casino_chips
    local legCasinoAccs = {}
    local legV2 = snapshot and snapshot["MewrenCasino_V2"]
    local legV1 = snapshot and snapshot["MewrenCasino_V1"]
    if type(legV2) == "table" and type(legV2.accounts) == "table" then
        for aid, acc in pairs(legV2.accounts) do legCasinoAccs[aid] = sumCasinoAccountChips(acc) end
    end
    if type(legV1) == "table" and type(legV1.accounts) == "table" then
        for rawId, rec in pairs(legV1.accounts) do
            local sid = normalizeCasinoV1Key(rawId)
            if legCasinoAccs[sid] == nil then
                legCasinoAccs[sid] = safeNum(type(rec) == "table" and (rec.balance or rec.r) or 0)
            end
        end
    end
    local canonCas, casMode, casErr = loadCanonicalCasinoReadOnly("accounts")
    local canonCasAccs = (casErr == nil and casMode == "dual_slot" and type(canonCas) == "table" and type(canonCas.accounts) == "table")
        and canonCas.accounts or nil
    -- P0-03: Per-account evidence only; another player's audit rows can NEVER validate aid's 0-balance!
    local function hasPerAccountCasinoActivity(casRoot, aid, acc)
        if type(acc) == "table" then
            if type(acc.stats) == "table" and countTableKeys(acc.stats) > 0 then return true end
            if safeNum(acc.growth) > 0 or safeNum(acc.points) > 0 then return true end
            if type(acc.requests) == "table" and countTableKeys(acc.requests) > 0 then return true end
        end
        if type(casRoot) == "table" and type(casRoot.audit) == "table" then
            for i = 1, #casRoot.audit do
                local row = casRoot.audit[i]
                if type(row) == "table" and tostring(row.sid or "") == tostring(aid) then
                    return true
                end
            end
        end
        return false
    end

    for _, aid in ipairs(sortedKeys(legCasinoAccs)) do
        local lAmt = legCasinoAccs[aid]
        cBucket.legacyTotal = cBucket.legacyTotal + lAmt
        if casErr then
            cBucket.unverifiable = cBucket.unverifiable + 1
            cBucket.issues[#cBucket.issues + 1] = "account:" .. aid .. ":casino_read_error"
        elseif not canonCasAccs or type(canonCasAccs[aid]) ~= "table" then
            if lAmt > 0 then
                cBucket.unmigrated = cBucket.unmigrated + 1
                cBucket.issues[#cBucket.issues + 1] = "account:" .. aid .. ":missing_canonical_casino(legacy=" .. tostring(lAmt) .. ")"
            end
        else
            local cAmt = sumCasinoAccountChips(canonCasAccs[aid])
            cBucket.canonicalTotal = cBucket.canonicalTotal + cAmt
            if lAmt > 0 and cAmt == 0 and not hasPerAccountCasinoActivity(canonCas, aid, canonCasAccs[aid]) then
                cBucket.unverifiable = cBucket.unverifiable + 1
                cBucket.issues[#cBucket.issues + 1] = "account:" .. aid .. ":zero_casino_balance_without_account_audit(legacy=" .. tostring(lAmt) .. ")"
            else
                cBucket.migrated = cBucket.migrated + 1
            end
        end
    end

    -- Craps escrows (avoid double-counting when account already holds craps:* escrows)
    local legCraps = snapshot and snapshot["KnoxGamble_Craps"]
    local legCrapsByUser = sumCrapsHeld(type(legCraps) == "table" and legCraps.held or nil)
    local canonCraps, crErr, crMeta = WH_Storage.loadDualSlotReadOnly("casino", "craps")
    local canonCrapsByUser = (crErr == nil and crMeta and crMeta.source == "modstorage" and type(canonCraps) == "table")
        and sumCrapsHeld(canonCraps.held) or nil
    local aliases = (type(canonCas) == "table" and type(canonCas.aliases) == "table") and canonCas.aliases or {}
    for _, u in ipairs(sortedKeys(legCrapsByUser)) do
        local lAmt = legCrapsByUser[u]
        local sid = aliases[u]
        local alreadyInHolds = sid and canonCasAccs and hasCrapsHoldInAccount(canonCasAccs[sid])
        if not alreadyInHolds then cBucket.legacyTotal = cBucket.legacyTotal + lAmt end
        if crErr or (crMeta and (crMeta.persistedLock or crMeta.recoveredFromOlderSlot)) then
            cBucket.unverifiable = cBucket.unverifiable + 1
            cBucket.issues[#cBucket.issues + 1] = "craps:" .. u .. ":craps_locked_or_error"
        elseif not canonCrapsByUser or canonCrapsByUser[u] == nil then
            cBucket.unmigrated = cBucket.unmigrated + 1
            cBucket.issues[#cBucket.issues + 1] = "craps:" .. u .. ":missing_canonical_craps(legacy=" .. tostring(lAmt) .. ")"
        else
            if not alreadyInHolds then cBucket.canonicalTotal = cBucket.canonicalTotal + canonCrapsByUser[u] end
            cBucket.migrated = cBucket.migrated + 1
        end
    end

    -- Legacy pending claims
    local legClaims = snapshot and snapshot["KnoxGamble_Claims"]
    if type(legClaims) == "table" then
        for _, u in ipairs(sortedKeys(legClaims)) do
            local list = legClaims[u]
            local lAmt = 0
            if type(list) == "table" then
                for _, c in ipairs(list) do
                    if type(c) == "table" and type(c.amount) == "number" and c.amount > 0 and not c.mcMigrated then lAmt = lAmt + math.floor(c.amount) end
                end
            end
            if lAmt > 0 then
                cBucket.legacyTotal = cBucket.legacyTotal + lAmt
                local paid = canonCas and type(canonCas.migratedLegacyClaims) == "table" and canonCas.migratedLegacyClaims[u] ~= nil
                local pend = canonCas and type(canonCas.pendingLegacyClaims) == "table" and safeNum(canonCas.pendingLegacyClaims[u]) or 0
                if paid then
                    cBucket.migrated = cBucket.migrated + 1
                elseif pend >= lAmt then
                    cBucket.canonicalTotal = cBucket.canonicalTotal + pend
                    cBucket.migrated = cBucket.migrated + 1
                else
                    cBucket.unmigrated = cBucket.unmigrated + 1
                    cBucket.issues[#cBucket.issues + 1] = "claim:" .. u .. ":missing_pending_claim(legacy=" .. tostring(lAmt) .. ")"
                end
            end
        end
    end

    local totalIssues = 0
    local totalWarnings = 0
    for _, b in pairs(currencies) do
        totalIssues = totalIssues + b.unmigrated + b.unverifiable
        totalWarnings = totalWarnings + #(b.warnings or {})
    end
    return {
        status = (totalIssues == 0) and "verified" or "blocked",
        mismatchCount = totalIssues,
        warningCount = totalWarnings,
        currencies = currencies,
    }
end

local function computeManifestHash(manifest)
    return fingerprintValue({
        schema = manifest.schema,
        mode = manifest.mode,
        backupId = manifest.backupId,
        sourceFingerprint = manifest.sourceFingerprint,
        status = manifest.status,
        summary = manifest.summary,
        keys = manifest.keys,
        currencyReconciliation = manifest.currencyReconciliation,
    })
end

function M.dryRun(opts)
    opts = opts or {}
    local matched, dErr, unknownKeys = discoverLegacyGmdKeys()
    if dErr then return nil, dErr end
    local snapshot, keyFingerprints, overallFp, sErr = readLegacySourceSnapshot(matched)
    if sErr then return nil, sErr end

    local keyResults = {}
    local verifiedCount, unmigratedCount, errorCount = 0, 0, 0
    for i = 1, #matched do
        local r = inspectKeyMigrationReadOnly(matched[i], snapshot[matched[i].gmdKey])
        r.sourceFingerprint = keyFingerprints[matched[i].gmdKey]
        keyResults[#keyResults + 1] = r
        if r.status == "verified" then verifiedCount = verifiedCount + 1
        elseif r.status == "unmigrated" then unmigratedCount = unmigratedCount + 1
        else errorCount = errorCount + 1 end
    end

    local currencyRec = M.reconcileCurrencies(snapshot)
    local overallStatus = (unmigratedCount == 0 and errorCount == 0 and currencyRec.status == "verified") and "verified" or "pending"

    local report = {
        schema = 4,
        mode = "dry_run",
        generatedAt = nowTs(),
        backupId = opts.backupId or "",
        sourceFingerprint = overallFp,
        status = overallStatus,
        summary = {
            totalWhitelistedKeys = #matched,
            verifiedKeys = verifiedCount,
            unmigratedKeys = unmigratedCount,
            errorKeys = errorCount,
            unknownKeysCount = #(unknownKeys or {}),
            currencyMismatches = currencyRec.mismatchCount,
            currencyWarnings = currencyRec.warningCount or 0,
        },
        keys = keyResults,
        unknownKeys = unknownKeys or {},
        currencyReconciliation = currencyRec,
    }
    report.manifestHash = computeManifestHash(report)
    if opts.writeReport == true then
        local okW, wErr = writeJsonFile(REPORT_PATH, report)
        if not okW then return nil, "report_write_failed:" .. tostring(wErr) end
    end
    return report, nil
end

function M.runOfflineMigration(opts)
    opts = opts or {}
    local matched, dErr, unknownKeys = discoverLegacyGmdKeys()
    if dErr then return nil, dErr end
    local snapshot, _, liveSourceFp, sErr = readLegacySourceSnapshot(matched)
    if sErr then return nil, sErr end

    local backupId = opts.backupId
    if type(backupId) ~= "string" or backupId == "" then
        if opts.autoBackup == true then
            local bDoc, bErr = M.createColdBackup()
            if bErr or not bDoc then return nil, "auto_backup_failed:" .. tostring(bErr) end
            backupId = bDoc.backupId
        else
            return nil, "cold_backup_required"
        end
    end
    local bOk, bErr, bIdx = M.verifyColdBackup(backupId)
    if not bOk or not bIdx then return nil, "cold_backup_invalid:" .. tostring(bErr) end
    if bIdx.overallSourceFingerprint ~= liveSourceFp then
        return nil, "source_data_changed_since_backup"
    end

    local lockOk, lockErr = M.acquireMaintenanceLock("offline_migration")
    if not lockOk then return nil, lockErr end

    WH_Storage.setMigrationBypass(true)
    local okRun, runErr = pcall(function()
        for i = 1, #matched do
            local rule = matched[i]
            local mOk, mErr = migrateSingleRule(rule, snapshot[rule.gmdKey])
            if not mOk then error("migrate_failed:" .. rule.gmdKey .. ":" .. tostring(mErr)) end
        end
        -- P1-04: Flush legacy activity claim journals into per-account A/B shards during offline migration!
        if MAC_Journal and type(MAC_Journal.migrateAllLegacyToShards) == "function" then
            local okJ, jErr = MAC_Journal.migrateAllLegacyToShards()
            if not okJ then error("mac_journal_migrate_failed:" .. tostring(jErr)) end
        end
    end)
    WH_Storage.setMigrationBypass(false)
    if not okRun then
        -- P0-08: Retain maintenance lock on failure so business modules cannot mutate half-migrated state!
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:migration_failed:" .. tostring(nowTs()))
        return nil, tostring(runErr)
    end

    -- P0-05: Invalidate any already-loaded business caches so subsequent reads/saves use migrated canonical files.
    if YeseMarketServer and type(YeseMarketServer.ResetAuthoritativeCache) == "function" then pcall(YeseMarketServer.ResetAuthoritativeCache) end
    if MewrenGuildServer and type(MewrenGuildServer.resetCache) == "function" then pcall(MewrenGuildServer.resetCache) end
    if MewrenCasino and MewrenCasino.Accounts and type(MewrenCasino.Accounts.resetCache) == "function" then pcall(MewrenCasino.Accounts.resetCache) end
    if KnoxGamble and KnoxGamble.CrapsServer and type(KnoxGamble.CrapsServer.resetStoreForTest) == "function" then pcall(KnoxGamble.CrapsServer.resetStoreForTest) end
    local okCurMod, curMod = pcall(require, "Core/WH_Currency")
    if okCurMod and type(curMod) == "table" and type(curMod.resetCache) == "function" then pcall(curMod.resetCache) end

    -- P0-06: Verify & persist manifest + report BEFORE releasing maintenance lock!
    local manifest, vErr = M.dryRun({ backupId = backupId, writeReport = false })
    if vErr or not manifest then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:post_verify_error:" .. tostring(nowTs()))
        return nil, "post_migration_verify_failed:" .. tostring(vErr)
    end
    manifest.mode = "offline_migration"
    manifest.backupId = backupId
    manifest.unknownKeys = unknownKeys or {}
    manifest.manifestHash = computeManifestHash(manifest)

    WH_Storage.setMigrationBypass(true)
    local okM, mErr = writeJsonFile(MANIFEST_PATH, manifest)
    local okR, rErr = okM and writeJsonFile(REPORT_PATH, manifest) or false, nil
    if okM and not okR then rErr = "report_write_failed" end
    WH_Storage.setMigrationBypass(false)
    if not okM then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:manifest_write_failed:" .. tostring(nowTs()))
        return nil, "manifest_write_failed:" .. tostring(mErr)
    end
    if not okR then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:report_write_failed:" .. tostring(nowTs()))
        return nil, "report_write_failed:" .. tostring(rErr)
    end
    if manifest.status ~= "verified" then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:migration_pending:" .. tostring(nowTs()))
        return manifest, "migration_verification_pending"
    end

    local relOk, relErr = M.releaseMaintenanceLock()
    if not relOk then return manifest, tostring(relErr) end
    return manifest, nil
end

function M.pruneLegacy(opts)
    opts = opts or {}
    if opts.confirm ~= "PRUNE_LEGACY_VERIFIED" then return nil, "missing_explicit_confirm_token" end

    local manifest, mErr = readJsonFile(MANIFEST_PATH)
    if mErr or type(manifest) ~= "table" then return nil, "migration_manifest_missing_or_corrupt:" .. tostring(mErr) end
    if manifest.status ~= "verified" then return nil, "manifest_not_verified" end
    if manifest.manifestHash ~= computeManifestHash(manifest) then return nil, "manifest_hash_mismatch" end
    if type(manifest.backupId) ~= "string" or manifest.backupId == "" then return nil, "manifest_missing_backup_id" end
    if opts.backupId and opts.backupId ~= manifest.backupId then return nil, "backup_id_mismatch" end

    local bOk, bErr, bIdx = M.verifyColdBackup(manifest.backupId)
    if not bOk or not bIdx then return nil, "cold_backup_verify_failed:" .. tostring(bErr) end

    local liveCheck, lErr = M.dryRun({ backupId = manifest.backupId, writeReport = false })
    if lErr or not liveCheck then return nil, "live_reverify_failed:" .. tostring(lErr) end
    if liveCheck.status ~= "verified" then return nil, "live_reverify_blocked" end
    if liveCheck.sourceFingerprint ~= bIdx.overallSourceFingerprint
        or liveCheck.sourceFingerprint ~= manifest.sourceFingerprint then
        return nil, "source_data_changed_since_backup"
    end

    local lockOk, lockErr = M.acquireMaintenanceLock("prune_legacy")
    if not lockOk then return nil, lockErr end

    local pruned, failed = {}, {}
    WH_Storage.setMigrationBypass(true)
    local okLoop, loopErr = pcall(function()
        for i = 1, #liveCheck.keys do
            local entry = liveCheck.keys[i]
            local gKey = entry.gmdKey
            if not isRedlineKey(gKey) and entry.status == "verified" then
                if type(ModData.remove) == "function" then
                    local okRem = pcall(ModData.remove, gKey)
                    local okEx, stillExists = pcall(ModData.exists, gKey)
                    if okRem and okEx and stillExists ~= true then
                        pruned[#pruned + 1] = gKey
                    else
                        failed[#failed + 1] = gKey
                    end
                else
                    failed[#failed + 1] = gKey
                end
            end
        end
    end)
    WH_Storage.setMigrationBypass(false)
    if not okLoop then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:prune_error:" .. tostring(nowTs()))
        return nil, "prune_runtime_error:" .. tostring(loopErr)
    end

    local result = {
        status = (#failed == 0) and "pruned" or "partial_failure",
        backupId = manifest.backupId,
        sourceFingerprint = liveCheck.sourceFingerprint,
        prunedCount = #pruned,
        prunedKeys = pruned,
        failedKeys = failed,
        completedAt = nowTs(),
    }
    -- P1-01: Verify prune result persistence BEFORE releasing maintenance lock!
    WH_Storage.setMigrationBypass(true)
    local okP, pErr = writeJsonFile(PRUNE_RESULT_PATH, result)
    WH_Storage.setMigrationBypass(false)
    if not okP then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:prune_result_write_failed:" .. tostring(nowTs()))
        return result, "prune_result_write_failed:" .. tostring(pErr)
    end
    if #failed > 0 then
        writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:prune_partial_failure:" .. tostring(nowTs()))
        return result, "prune_post_verify_failed"
    end
    local relOk, relErr = M.releaseMaintenanceLock()
    if not relOk then return result, tostring(relErr) end
    return result, nil
end

-- =============================================================================
-- P1-02 & P1-03: Crash-Safe One-Shot Command File Processor + Startup Event Hook
-- =============================================================================

local function isSlimMarker(s)
    if type(s) ~= "string" then return false end
    return s:sub(1, 25) == "IN_PROGRESS:SLIM_WH_CORE:"
        or s:sub(1, 20) == "FAILED:SLIM_WH_CORE:"
        or (s:sub(1, 18) == "DONE:SLIM_WH_CORE:" and s:find(":ERR:", 1, true) ~= nil)
end

-- One-shot verified GlobalModData slimming (no maintenance lock, no fingerprint block).
-- Strictly removes ONLY whitelisted migrated WinterHome-Core keys; NEVER touches VCM* or FMLR* or other mods.
function M.slimVerifiedLegacy(opts)
    opts = opts or {}
    if opts.confirm ~= "CONFIRM_SLIM_2059" then
        return nil, "missing_explicit_confirm_token"
    end
    if type(ModData) ~= "table" or type(ModData.remove) ~= "function" then
        return nil, "moddata_remove_unavailable"
    end
    local matched, dErr, unknown = discoverLegacyGmdKeys()
    if dErr or type(matched) ~= "table" then
        return nil, "discover_failed:" .. tostring(dErr)
    end
    local hasExists = (type(ModData.exists) == "function")
    local removed, failed = 0, 0
    for i = 1, #matched do
        local gKey = matched[i] and matched[i].gmdKey
        if type(gKey) == "string" and gKey ~= "" and not isRedlineKey(gKey) and gKey:sub(1, 5) ~= "FMLR_" then
            local okRem = pcall(ModData.remove, gKey)
            local stillExists = false
            if okRem and hasExists then
                local okEx, exVal = pcall(ModData.exists, gKey)
                stillExists = (not okEx) or (exVal == true)
            end
            if okRem and not stillExists then
                removed = removed + 1
            else
                failed = failed + 1
            end
        end
    end
    local unknownCount = type(unknown) == "table" and #unknown or 0
    local result = {
        status = (failed == 0) and "slimmed" or "partial_failure",
        removedCount = removed,
        failedCount = failed,
        untouchedCount = unknownCount,
        completedAt = nowTs(),
    }
    pcall(writeJsonFile, "backup/slim_wh_core_result.json", result)
    print(string.format("[WH_StorageMigration] SLIM_WH_CORE done: removed=%d failed=%d untouched=%d (VCM & FMLR untouched).",
        removed, failed, unknownCount))
    if failed > 0 then
        return result, "slim_partial_failure:" .. tostring(failed)
    end
    return result, nil
end

function M.processCommandFile()
    local lockRaw, lockState = readStorageText(COMMAND_LOCK_PATH)
    if lockState ~= nil and lockState ~= "missing" then
        return false, "command_lock_read_error:" .. tostring(lockState)
    end
    if type(lockRaw) == "string" and lockRaw:sub(1, 12) == "IN_PROGRESS:" then
        if isSlimMarker(lockRaw) then
            print("[WH_StorageMigration] Previous SLIM_WH_CORE interrupted (non-blocking, no maintenance lock): " .. lockRaw)
        else
            return false, "command_crashed_in_progress:" .. lockRaw
        end
    end

    local lockHasFailure = type(lockRaw) == "string" and (not isSlimMarker(lockRaw)) and (
        lockRaw:sub(1, 7) == "FAILED:"
        or (lockRaw:sub(1, 5) == "DONE:" and lockRaw:find(":ERR:", 1, true) ~= nil)
    )

    local raw, rState = readStorageText(COMMAND_PATH)
    if rState == "missing" then
        if lockHasFailure then
            return false, "previous_command_failed:" .. tostring(lockRaw)
        end
        return true, "no_command"
    end
    if rState then return false, "command_read_error:" .. tostring(rState) end

    local trimmed = tostring(raw or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed:sub(1, 7) == "FAILED:" or (trimmed:sub(1, 5) == "DONE:" and trimmed:find(":ERR:", 1, true) ~= nil) then
        if isSlimMarker(trimmed) then
            print("[WH_StorageMigration] Previous SLIM_WH_CORE failed (non-blocking, no maintenance lock): " .. trimmed)
            return true, "previous_slim_failed_nonblocking"
        end
        return false, "previous_command_failed:" .. trimmed
    end
    if trimmed == "" or trimmed:sub(1, 1) == "#" or trimmed:sub(1, 5) == "DONE:" then
        if lockHasFailure then
            return false, "previous_command_failed:" .. tostring(lockRaw)
        end
        return true, "no_pending_command"
    end

    local cmd, rest = trimmed:match("^(%S+)%s*(.*)$")
    if not cmd then return false, "invalid_command_syntax" end
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    -- P2-01: Support optional explicit one-time task ID (`JOB=<id>`) so admins can intentionally
    -- re-submit the same command on a later restart while still blocking accidental replay.
    local arg1 = rest:gsub("%s*JOB=%S+%s*", " "):gsub("^%s+", ""):gsub("%s+$", "")
    local cmdFp = fingerprintString(trimmed)

    -- P1-02 & R7 P0-03: Block duplicate replay of already-executed commands and preserve failed status across restarts.
    if type(lockRaw) == "string" then
        local failPrefix = "FAILED:" .. cmd .. ":" .. cmdFp .. ":"
        if lockRaw:sub(1, #failPrefix) == failPrefix then
            if cmd == "SLIM_WH_CORE" then
                print("[WH_StorageMigration] Previous SLIM_WH_CORE failed by lock (non-blocking, no maintenance lock): " .. lockRaw)
                return true, "previous_slim_failed_nonblocking"
            end
            return false, "previous_command_failed_by_lock:" .. lockRaw
        end
        local lockPrefix = "DONE:" .. cmd .. ":" .. cmdFp .. ":"
        if lockRaw:sub(1, #lockPrefix) == lockPrefix then
            if lockRaw:find(":ERR:", 1, true) ~= nil then
                if cmd == "SLIM_WH_CORE" then
                    print("[WH_StorageMigration] Previous SLIM_WH_CORE failed by lock (non-blocking, no maintenance lock): " .. lockRaw)
                    return true, "previous_slim_failed_nonblocking"
                end
                return false, "previous_command_failed_by_lock:" .. lockRaw
            end
            return true, "command_already_executed_by_lock"
        end
    end

    local ts = nowTs()
    local okPre, preErr = writeStorageText(COMMAND_LOCK_PATH, "IN_PROGRESS:" .. cmd .. ":" .. cmdFp .. ":" .. tostring(ts))
    if not okPre then
        if cmd == "SLIM_WH_CORE" then
            print("[WH_StorageMigration] SLIM_WH_CORE prelock write failed (non-blocking, no maintenance lock): " .. tostring(preErr))
            return true, "slim_prelock_failed_nonblocking:" .. tostring(preErr)
        end
        return false, "command_prelock_write_failed:" .. tostring(preErr)
    end

    local okExec, res, execErr
    if cmd == "DRY_RUN" then
        okExec, res, execErr = pcall(M.dryRun, { writeReport = true })
    elseif cmd == "BACKUP" then
        okExec, res, execErr = pcall(M.createColdBackup, arg1 ~= "" and { backupId = arg1 } or {})
    elseif cmd == "MIGRATE" then
        okExec, res, execErr = pcall(M.runOfflineMigration, { backupId = arg1 ~= "" and arg1 or nil, autoBackup = (arg1 == "") })
    elseif cmd == "PRUNE" then
        okExec, res, execErr = pcall(M.pruneLegacy, { confirm = arg1 })
    elseif cmd == "SLIM_WH_CORE" then
        okExec, res, execErr = pcall(M.slimVerifiedLegacy, { confirm = arg1 })
    else
        okExec, res, execErr = true, nil, "unknown_command:" .. tostring(cmd)
    end

    local succeeded = (okExec and execErr == nil)
    local statusTag = succeeded and "OK" or ("ERR:" .. tostring(execErr or res))
    local markerPrefix = succeeded and "DONE:" or "FAILED:"
    local finalMarker = markerPrefix .. cmd .. ":" .. cmdFp .. ":" .. statusTag .. ":" .. tostring(nowTs())
    local okPostLock = writeStorageText(COMMAND_LOCK_PATH, finalMarker)
    local okMark = writeStorageText(COMMAND_PATH, finalMarker)
    if not okPostLock and not okMark then
        if cmd == "SLIM_WH_CORE" then
            print("[WH_StorageMigration] SLIM_WH_CORE finalize write failed (non-blocking, no maintenance lock)")
            return true, "slim_finalize_failed_nonblocking"
        end
        return false, "command_finalize_lock_failed"
    end
    if not succeeded then
        if cmd == "SLIM_WH_CORE" then
            print("[WH_StorageMigration] SLIM_WH_CORE failed (non-blocking, no maintenance lock): " .. tostring(execErr or res))
            return true, "slim_failed_nonblocking:" .. tostring(execErr or res)
        end
        return false, tostring(execErr or res)
    end
    return true, res
end

function M.runRetentionCleanup(opts)
    opts = opts or {}
    local report = {
        ok = true,
        marketFlowBucketsCleaned = 0,
        marketFlowRowsPruned = 0,
        marketFlowPruned = 0,
        marketBuyOrdersPruned = 0,
        marketPersisted = false,
        casinoTicketsPruned = 0,
        casinoTicketsStripped = 0,
        casinoPersisted = false,
        persistedBuckets = 0,
        errors = {},
    }
    local marketTouched = false
    if YeseMarketServer and type(YeseMarketServer.SweepStaleAccountFlowLedgers) == "function" then
        local ok, bucketsCleaned, rowsRemoved = pcall(YeseMarketServer.SweepStaleAccountFlowLedgers)
        if ok then
            report.marketFlowBucketsCleaned = type(bucketsCleaned) == "number" and bucketsCleaned or 0
            report.marketFlowRowsPruned = type(rowsRemoved) == "number" and rowsRemoved or 0
            report.marketFlowPruned = report.marketFlowRowsPruned
            if report.marketFlowBucketsCleaned > 0 or report.marketFlowRowsPruned > 0 then
                marketTouched = true
            end
        else
            report.ok = false
            report.errors[#report.errors + 1] = "market_flow_sweep_error:" .. tostring(bucketsCleaned)
        end
    end
    if YeseMarketServer and type(YeseMarketServer.PruneSettledBuyOrders) == "function" then
        local ok, removed = pcall(YeseMarketServer.PruneSettledBuyOrders)
        if ok then
            report.marketBuyOrdersPruned = type(removed) == "number" and removed or 0
            if report.marketBuyOrdersPruned > 0 then
                marketTouched = true
            end
        else
            report.ok = false
            report.errors[#report.errors + 1] = "market_buy_order_prune_error:" .. tostring(removed)
        end
    end
    if marketTouched then
        local persistFn = YeseMarketServer and (YeseMarketServer.PersistDirtyBuckets or YeseMarketServer.PersistAllBuckets)
        if type(persistFn) == "function" then
            local okF, allOk, fErr = pcall(persistFn)
            if not okF then
                report.ok = false
                report.errors[#report.errors + 1] = "market_persist_error:" .. tostring(allOk)
            elseif allOk == false then
                report.ok = false
                report.errors[#report.errors + 1] = "market_persist_failed:" .. tostring(fErr)
            else
                report.marketPersisted = true
                report.persistedBuckets = report.marketFlowBucketsCleaned + (report.marketBuyOrdersPruned > 0 and 1 or 0)
            end
        else
            report.ok = false
            report.errors[#report.errors + 1] = "market_persist_unavailable"
        end
    end
    if MewrenCasino and MewrenCasino.Services and type(MewrenCasino.Services.pruneTerminalTickets) == "function" then
        local ok, deleted, stripped = pcall(MewrenCasino.Services.pruneTerminalTickets)
        if ok then
            report.casinoTicketsPruned = type(deleted) == "number" and deleted or 0
            report.casinoTicketsStripped = type(stripped) == "number" and stripped or 0
            if report.casinoTicketsPruned > 0 or report.casinoTicketsStripped > 0 then
                if MewrenCasino.Accounts and type(MewrenCasino.Accounts.saveDb) == "function" then
                    local okS, saved, sErr = pcall(MewrenCasino.Accounts.saveDb)
                    if not okS or saved == false then
                        report.ok = false
                        report.errors[#report.errors + 1] = "casino_save_failed:" .. tostring(okS and sErr or saved)
                    else
                        report.casinoPersisted = true
                    end
                else
                    report.ok = false
                    report.errors[#report.errors + 1] = "casino_save_unavailable"
                end
            end
        else
            report.ok = false
            report.errors[#report.errors + 1] = "casino_ticket_prune_error:" .. tostring(deleted)
        end
    end
    return report
end

-- P0-05: Idempotent startup migration entry invoked BEFORE business module cache preload
-- (called from Events.OnInitGlobalModData, business preload guards, and fallback OnServerStarted).
M._startupState = M._startupState or "unrun" -- "unrun" | "ok" | "failed"
M._startupErr = M._startupErr or nil

function M.ensureStartupMigration()
    if isClient and isClient() then return true, "client_skip" end
    if M._startupState == "ok" then return true, "already_ran" end
    if M._startupState == "failed" then return false, M._startupErr or "startup_migration_failed" end
    local ok, res = M.processCommandFile()
    if not ok then
        M._startupState = "failed"
        M._startupErr = tostring(res or "startup_migration_failed")
        -- R7 P0-03: Persist maintenance lock AND check its write result (never silently ignore write failure).
        local okLock, lockErr = writeStorageText(MAINTENANCE_LOCK_PATH, "LOCKED:startup_migration_failed:" .. tostring(nowTs()))
        if not okLock then
            M._startupErr = M._startupErr .. "|maintenance_lock_write_failed:" .. tostring(lockErr)
            print("[WH_StorageMigration] CRITICAL: failed to persist maintenance lock: " .. tostring(lockErr))
        end
        print("[WH_StorageMigration] Startup command error: " .. M._startupErr)
        return false, M._startupErr
    end
    -- R8 P0-02: Regardless of whether a command (e.g. read-only DRY_RUN / BACKUP) succeeded,
    -- NEVER report business-ready while maintenance lock is still active.
    local maintLocked, maintReason = WH_Storage.isMaintenanceLocked(true)
    if maintLocked then
        M._startupState = "failed"
        M._startupErr = "maintenance_locked:" .. tostring(maintReason or "active")
        print("[WH_StorageMigration] Startup blocked by active maintenance lock: " .. M._startupErr)
        return false, M._startupErr
    end
    M._startupState = "ok"
    M._startupErr = nil
    return true, res
end

function M.resetStartupGuardForTest()
    M._startupState = "unrun"
    M._startupErr = nil
end

if Events and not M._startupHooked then
    M._startupHooked = true
    if Events.OnInitGlobalModData then
        Events.OnInitGlobalModData.Add(function() M.ensureStartupMigration() end)
    end
    if Events.OnServerStarted then
        Events.OnServerStarted.Add(function() M.ensureStartupMigration() end)
    end
end

return M
